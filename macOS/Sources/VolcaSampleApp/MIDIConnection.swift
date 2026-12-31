import CoreMIDI
import AppKit
import Foundation
import SwiftUI
import UniformTypeIdentifiers
import VolcaCore

@MainActor
final class MIDIConnection: ObservableObject {
    enum State: Equatable {
        case starting, waiting, incomplete, ambiguous, ready, checking, connected(UInt8), failed(String)
    }

    @Published private(set) var state: State = .starting { didSet { updateClock() } }
    @Published private(set) var endpoints: [MIDIEndpoint] = []
    @Published private(set) var ports: VolcaPorts? { didSet { updateClock() } }
    @Published private(set) var activity: [Activity] = []

    struct Activity: Identifiable {
        let id = UUID()
        let date = Date()
        let message: String
    }

    struct ExportedFolder {
        let directory: URL
        let message: String
    }

    @Published private(set) var library: VolcaLibrary?
    /// A pattern's name while it is being typed. Nil when nobody is typing.
    @Published var patternNameDraft: PatternNameDraft?

    struct PatternNameDraft {
        let patternID: Int
        var name: String
    }

    @Published private(set) var isBusy = false {
        didSet {
            updateClock()
            if oldValue, !isBusy { openWaitingLibrary() }
        }
    }
    /// A library double-clicked while the app was starting and still finding the Volca.
    private var waitingLibrary: URL?
    @Published private(set) var readProgress: LibraryReadProgress?
    @Published private(set) var readError: String?
    @Published private(set) var pendingSamples: Set<Int> = []
    @Published private(set) var uncertainSamples: Set<Int> = []
    @Published private(set) var pendingPatterns: Set<Int> = []
    @Published private(set) var uncertainPatterns: Set<Int> = []
    @Published private(set) var transferProgress: SampleTransferProgress?
    @Published private(set) var transferMessage: String?
    @Published private(set) var transferFailed = false
    @Published private(set) var isTransmittingSysEx = false { didSet { updateClock() } }
    /// Whether the Volca follows the app's tempo.
    @Published var syncsTempo = UserDefaults.standard.bool(forKey: "syncVolcaTempo") {
        didSet {
            UserDefaults.standard.set(syncsTempo, forKey: "syncVolcaTempo")
            updateClock()
        }
    }
    private let clock = MIDIClock()
    @Published private(set) var libraryFileURL: URL? {
        didSet { if let libraryFileURL { RecentLibraries.add(libraryFileURL) } }
    }
    @Published private(set) var fileOperation: String?
    @Published private(set) var fileError: String?
    @Published private(set) var batchExportProgress: WAVLibraryExport.Progress?
    @Published private(set) var batchExportResult: ExportedFolder?
    @Published private(set) var requiresDeviceComparison = false
    @Published private var savedLibrary: VolcaLibrary?
    @Published private var patternUndo: [Int: [VolcaPattern]] = [:]
    @Published private var patternRedo: [Int: [VolcaPattern]] = [:]
    private var originals: [Int: VolcaSample] = [:]
    private var originalPatterns: [Int: VolcaPattern] = [:]
    private var stopAfterSlot = false
    private var fileExportTask: Task<Void, Never>?
    private var lastBatchProgressUpdate = Date.distantPast

    private var client = MIDIClientRef()
    private var input = MIDIPortRef()
    private var output = MIDIPortRef()
    private var source = MIDIEndpointRef()
    private var generation = 0
    private var operation: Task<Void, Never>?
    private var pending: PendingRequest?
    private var timeout: Task<Void, Never>?
    private var assembler = SysExAccumulator()
    private var recoveredEndMarkers = 0
    private var activeTransmission: SysExTransmission?
    private var activeTransmissionID: UUID?

    private struct PendingRequest {
        let id = UUID()
        let continuation: CheckedContinuation<[UInt8], Error>
        let accepts: ([UInt8]) -> Bool
        var waitingForTransmission: Bool = false
        var receivedReply: [UInt8]?
    }

    private enum ConnectionError: LocalizedError {
        case message(String)
        case timeout(Int)

        var errorDescription: String? {
            switch self {
            case .message(let message): message
            case .timeout(let bytes): bytes == 0 ? "The Volca did not reply." : "The Volca returned an incomplete message (\(bytes) bytes)."
            }
        }
    }

    init() { start() }

    deinit {
        operation?.cancel()
        fileExportTask?.cancel()
        timeout?.cancel()
        activeTransmission?.cancel()
        if input != 0 { MIDIPortDispose(input) }
        if output != 0 { MIDIPortDispose(output) }
        if client != 0 { MIDIClientDispose(client) }
    }

    func setClockTempo(_ tempo: Int) { clock.setTempo(tempo) }

    /// The clock rests during every exchange with the Volca, so it never mixes with one.
    var isSendingClock: Bool {
        guard syncsTempo, ports != nil, !isBusy, !isTransmittingSysEx, case .connected = state else { return false }
        return true
    }

    private func updateClock() {
        if isSendingClock, let ports { clock.start(from: output, to: ports.output.id) } else { clock.stop() }
    }

    private var idle: Bool { !isBusy && !isTransmittingSysEx && fileOperation == nil }
    var canCheck: Bool { ports != nil && idle }
    var hasStagedChanges: Bool { !pendingSamples.isEmpty || !pendingPatterns.isEmpty }
    var canRead: Bool { ports != nil && idle && !hasStagedChanges }
    var canEditSamples: Bool { library != nil && idle && uncertainSamples.isSubset(of: pendingSamples) }
    var canEditPatterns: Bool { library != nil && idle && uncertainPatterns.isSubset(of: pendingPatterns) }
    var isOverSampleMemory: Bool { !pendingSamples.isEmpty && (library?.audioBytes ?? 0) > VolcaLibrary.writableAudioBytes }
    var canSend: Bool { ports != nil && canEditSamples && canEditPatterns && !requiresDeviceComparison && hasStagedChanges && !isOverSampleMemory }
    var canCompareLocalLibrary: Bool { ports != nil && canEditSamples && canEditPatterns && requiresDeviceComparison && library?.isComplete == true }
    var canOpenLibrary: Bool { idle }
    var canCloseLibrary: Bool { idle && library != nil }
    var canSaveLibrary: Bool { idle && library?.isComplete == true }
    var canExportAudio: Bool { idle && library != nil }
    var canExportLibrary: Bool { canExportAudio && library?.isComplete == true }
    var canExportMIDI: Bool { idle && library?.patterns.isEmpty == false }
    var canExportAllMIDI: Bool { canExportMIDI && library?.patterns.count == 16 }
    var isExportingFiles: Bool { fileExportTask != nil }
    var hasUnsavedChanges: Bool {
        guard let library else { return false }
        if let savedLibrary { return !library.sameContents(as: savedLibrary) }
        return hasStagedChanges || isUnsavedRead
    }

    /// Read from the Volca and never saved. One with missing audio cannot be saved.
    private var isUnsavedRead: Bool { savedLibrary == nil && library?.isComplete == true }

    func isUnsavedSample(_ sample: VolcaSample) -> Bool {
        guard let savedLibrary else { return false }
        return !sample.matchesDevice(savedLibrary.samples[sample.id])
    }

    func isUnsavedPattern(_ pattern: VolcaPattern) -> Bool {
        guard let savedLibrary else { return false }
        return pattern != savedLibrary.patterns[pattern.id]
    }

    func stagePattern(_ pattern: VolcaPattern, replacing expected: VolcaPattern, libraryDate: Date? = nil) throws {
        try stagePatterns([pattern], replacing: [expected], libraryDate: libraryDate)
    }

    /// Preflight all destinations together before changing the working library.
    /// Each imported pattern remains independently undoable and transferable.
    func stagePatterns(_ patterns: [VolcaPattern], replacing expected: [VolcaPattern], libraryDate: Date? = nil) throws {
        guard canEditPatterns, let library, patterns.count == expected.count,
              Set(patterns.map(\.id)).count == patterns.count,
              libraryDate == nil || libraryDate == library.readAt,
              zip(patterns, expected).allSatisfy({ pattern, original in
                  pattern.id == original.id && library.patterns.first(where: { $0.id == pattern.id }) == original
              }) else {
            throw ConnectionError.message("The working pattern changed while the edit was being prepared.")
        }
        let changes = zip(patterns, expected).filter { $0 != $1 }
        guard !changes.isEmpty else { return }
        var undo = patternUndo
        var redo = patternRedo
        for (pattern, original) in changes {
            Self.appendHistory(original, to: &undo)
            redo.removeValue(forKey: pattern.id)
        }
        patternUndo = undo
        patternRedo = redo
        applyPatterns(changes, library: library)
    }

    /// Uses the typed name. An empty one leaves the name as it was.
    func commitPatternName() {
        guard let draft = patternNameDraft else { return }
        patternNameDraft = nil
        let name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let pattern = library?.patterns.first(where: { $0.id == draft.patternID }), name != pattern.name else { return }
        do {
            var edit = PatternEdit(pattern)
            try edit.rename(name)
            try stagePattern(edit.pattern(), replacing: pattern)
        } catch { fileError = error.localizedDescription }
    }

    /// The pattern as it is now, with any name still being typed.
    func current(_ pattern: VolcaPattern) -> VolcaPattern {
        commitPatternName()
        return library?.patterns.first { $0.id == pattern.id } ?? pattern
    }

    func canUndoPattern(_ index: Int) -> Bool { canEditPatterns && !(patternUndo[index] ?? []).isEmpty }
    func canRedoPattern(_ index: Int) -> Bool { canEditPatterns && !(patternRedo[index] ?? []).isEmpty }

    func undoPattern(_ index: Int) {
        guard canUndoPattern(index), let library, let previous = patternUndo[index]?.popLast() else { return }
        let current = library.patterns[index]
        Self.appendHistory(current, to: &patternRedo)
        applyPatterns([(previous, current)], library: library)
    }

    func redoPattern(_ index: Int) {
        guard canRedoPattern(index), let library, let next = patternRedo[index]?.popLast() else { return }
        let current = library.patterns[index]
        Self.appendHistory(current, to: &patternUndo)
        applyPatterns([(next, current)], library: library)
    }

    private static func appendHistory(_ pattern: VolcaPattern, to history: inout [Int: [VolcaPattern]]) {
        var entries = history[pattern.id] ?? []
        entries.append(pattern)
        if entries.count > 64 { entries.removeFirst() }
        history[pattern.id] = entries
    }

    private func applyPatterns(_ changes: [(VolcaPattern, VolcaPattern)], library: VolcaLibrary) {
        var next = library
        var baseline = originalPatterns
        for (pattern, current) in changes {
            if !requiresDeviceComparison, baseline[pattern.id] == nil { baseline[pattern.id] = current }
            if baseline[pattern.id] == pattern, !uncertainPatterns.contains(pattern.id) {
                baseline.removeValue(forKey: pattern.id)
            }
            next = next.replacingPattern(pattern)
        }
        originalPatterns = baseline
        pendingPatterns = Set(originalPatterns.keys)
        self.library = next
        transferMessage = nil
        transferFailed = false
    }

    private func resetPatternTracking() {
        originalPatterns = [:]
        pendingPatterns = []
        uncertainPatterns = []
        patternUndo = [:]
        patternRedo = [:]
    }

    func stageSamples(_ samples: [VolcaSample], replacing expected: [Int: VolcaSample], libraryDate: Date? = nil) throws {
        guard canEditSamples, var next = library else { throw ConnectionError.message("Finish the current device operation or read the Volca again before editing.") }
        guard libraryDate == nil || next.readAt == libraryDate else { throw ConnectionError.message("A different library was opened while the sample was being prepared.") }
        let capacity = max(next.audioBytes, VolcaLibrary.writableAudioBytes)
        var before = originals
        for sample in samples {
            let current = next.samples[sample.id]
            guard current == expected[sample.id] else { throw ConnectionError.message(String(format: "Slot %03d changed while the sample was being prepared. Choose its destination again.", sample.id)) }
            guard current.isEmpty || current.hasAudio else { throw SampleEditError.unavailable(sample.id) }
            if !requiresDeviceComparison, before[sample.id] == nil { before[sample.id] = current }
            next = next.replacingSample(sample)
            if let original = before[sample.id], sample.matchesDevice(original), !uncertainSamples.contains(sample.id) {
                before.removeValue(forKey: sample.id)
            }
        }
        guard next.audioBytes <= capacity else { throw SampleEditError.tooLarge }
        originals = before
        pendingSamples = Set(before.keys)
        library = next
        transferMessage = nil
        transferFailed = false
    }

    // MARK: Local library files

    private static let libraryType = UTType(importedAs: "com.jmousseau.volcasample.library", conformingTo: .data)

    func openLibrary() {
        guard canOpenLibrary else { return }
        let panel = NSOpenPanel()
        panel.title = "Open Volca Sample 2 Library"
        panel.allowedContentTypes = [Self.libraryType]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.directoryURL = libraryFileURL?.deletingLastPathComponent()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        openLibrary(at: url)
    }

    func openLibrary(at url: URL) {
        guard url.isFileURL else { return }
        guard canOpenLibrary else {
            if library == nil, isBusy { waitingLibrary = url }
            return
        }
        Task {
            // The first Volca check can start between the double-click and this task.
            if library == nil, isBusy { waitingLibrary = url; return }
            guard canOpenLibrary, await confirmLibraryReplacement(action: "Open Library"), canOpenLibrary else { return }
            fileOperation = "Opening \(url.lastPathComponent)…"
            fileError = nil
            defer { fileOperation = nil }
            do {
                let loaded = try await Task.detached(priority: .userInitiated) { try VolcaLibraryArchive.read(from: url) }.value
                show(loaded, from: url)
                record("Opened \(url.lastPathComponent): \(loaded.occupiedCount) samples, 16 patterns.")
            } catch { fileError = error.localizedDescription }
        }
    }

    private func openWaitingLibrary() {
        guard let url = waitingLibrary else { return }
        waitingLibrary = nil
        // Something else may have filled the library meanwhile.
        Task { if library == nil { openLibrary(at: url) } }
    }

    /// Starts with empty slots and blank patterns. Nothing on the Volca changes.
    func newLibrary() {
        guard canOpenLibrary else { return }
        Task {
            guard await confirmLibraryReplacement(action: "Create New Library"), canOpenLibrary else { return }
            do {
                show(try VolcaLibrary.empty(), from: nil)
                record("Created an empty library.")
            } catch { fileError = error.localizedDescription }
        }
    }

    /// Back to the first screen. Nothing on the Volca changes.
    func closeLibrary() {
        guard canCloseLibrary else { return }
        Task {
            guard await confirmLibraryReplacement(action: "Close", heading: "Close this library?"), canCloseLibrary else { return }
            show(nil, from: nil)
            record("Closed the library.")
        }
    }

    /// A library that did not come from the Volca must be compared before it can be sent.
    private func show(_ next: VolcaLibrary?, from url: URL?) {
        libraryFileURL = url
        savedLibrary = next
        originals = [:]
        pendingSamples = []
        uncertainSamples = []
        patternNameDraft = nil
        resetPatternTracking()
        requiresDeviceComparison = next != nil
        readError = nil
        transferFailed = false
        transferMessage = nil
        library = next
    }

    func saveLibrary(asNew: Bool = false) {
        commitPatternName()
        guard canSaveLibrary else { return }
        Task { _ = await saveLibraryNow(asNew: asNew) }
    }

    private func saveLibraryNow(asNew: Bool) async -> Bool {
        guard canSaveLibrary, let snapshot = library else { return false }
        let url: URL
        if !asNew, let existing = libraryFileURL {
            url = existing
        } else {
            let panel = NSSavePanel()
            panel.title = "Save Volca Sample 2 Library"
            panel.allowedContentTypes = [Self.libraryType]
            panel.canCreateDirectories = true
            panel.directoryURL = libraryFileURL?.deletingLastPathComponent()
            panel.nameFieldStringValue = libraryFileURL?.deletingPathExtension().lastPathComponent ?? "Volca Sample 2 Library"
            guard panel.runModal() == .OK, let selected = panel.url else { return false }
            url = selected.pathExtension.lowercased() == VolcaLibraryArchive.fileExtension ? selected : selected.appendingPathExtension(VolcaLibraryArchive.fileExtension)
        }
        guard canSaveLibrary, library?.sameContents(as: snapshot) == true, library?.readAt == snapshot.readAt else { return false }
        fileOperation = "Saving \(url.lastPathComponent)…"
        fileError = nil
        defer { fileOperation = nil }
        do {
            try await Task.detached(priority: .userInitiated) { try VolcaLibraryArchive.write(snapshot, to: url) }.value
            libraryFileURL = url
            savedLibrary = snapshot
            record("Saved and verified \(url.lastPathComponent) (\(snapshot.occupiedCount) samples, 16 patterns).")
            return true
        } catch {
            fileError = error.localizedDescription
            return false
        }
    }

    func clearFileError() { fileError = nil }

    func exportSample(_ sample: VolcaSample, mode: WAVExport.SampleMode) {
        guard canExportAudio, sample.hasAudio else { return }
        let slot = String(format: "%03d", sample.id)
        let suffix = mode == .preview ? "Preview" : "Source"
        let format = mode == .preview
            ? "48 kHz · 16-bit mono · level and speed applied"
            : "31,250 Hz · 16-bit mono · current source PCM"
        exportWAV(name: "\(slot) - \(sample.name) - \(suffix)", format: format) { url in
            try WAVExport.writeSample(sample, mode: mode, to: url)
        }
    }

    func exportPattern(_ pattern: VolcaPattern, tempo: Int, reverbMix: Double) {
        let pattern = current(pattern)
        guard canExportAudio, let library else { return }
        do {
            let plan = try WAVExport.preparePattern(pattern, samples: library.samples)
            let slot = String(format: "%02d", pattern.id + 1)
            let wet = Int((reverbMix * 100).rounded())
            exportWAV(name: "\(slot) - \(pattern.displayName) - \(tempo) BPM",
                      format: "48 kHz · 16-bit stereo · one cycle at \(tempo) BPM · \(wet)% reverb mix with decay tail") { url in
                try WAVExport.writePattern(plan, tempo: tempo, reverbMix: reverbMix, to: url)
            }
        } catch {
            fileError = error.localizedDescription
        }
    }

    private func exportWAV(name: String, format: String, showsResult: Bool = false, render: @escaping @Sendable (URL) throws -> WAVExport.Result) {
        guard canExportAudio else { return }
        let panel = NSSavePanel()
        panel.title = "Export WAV"
        panel.message = format
        panel.prompt = "Export"
        panel.allowedContentTypes = [.wav]
        panel.canCreateDirectories = true
        panel.directoryURL = libraryFileURL?.deletingLastPathComponent()
        panel.nameFieldStringValue = WAVExport.fileNameComponent(name)
        guard panel.runModal() == .OK, let url = panel.url, canExportAudio else { return }
        let destination = url.pathExtension.lowercased() == "wav" ? url : url.appendingPathExtension("wav")
        if showsResult { batchExportResult = nil }
        startFileExport(message: "Exporting \(destination.lastPathComponent)…", render: {
            try render(destination)
        }) { result in
            self.record(String(format: "Exported %@ · %.3f s · %d Hz · %d channel(s).",
                               destination.lastPathComponent, result.duration, result.sampleRate, result.channels))
            if showsResult { self.batchExportResult = ExportedFolder(directory: destination, message: "Exported \(destination.lastPathComponent)") }
        }
    }

    func exportLibraryWAV(tempo: Int, reverbMix: Double) {
        commitPatternName()
        guard canExportLibrary, let library else { return }
        let panel = exportFolderPanel(title: "Batch WAV Export",
                                     message: "Export \(library.occupiedCount) samples and all \(library.patterns.count) patterns into a new folder. Patterns include the preview effects at \(tempo) BPM and \(Int((reverbMix * 100).rounded()))% reverb mix.")
        let format = NSPopUpButton(frame: .zero, pullsDown: false)
        format.addItems(withTitles: ["Preview · 48 kHz mono", "Source PCM · 31,250 Hz mono"])
        let formatRow = NSStackView(views: [NSTextField(labelWithString: "Sample WAV format"), format])
        formatRow.orientation = .horizontal
        formatRow.spacing = 12
        let stemCount = library.patterns.reduce(0) { $0 + $1.tracks.count }
        let stems = NSButton(checkboxWithTitle: "Include \(stemCount) pattern stems · 48 kHz, 32-bit float stereo", target: nil, action: nil)
        let options = NSStackView(views: [formatRow, stems])
        options.orientation = .vertical
        options.alignment = .leading
        options.spacing = 8
        options.edgeInsets = NSEdgeInsets(top: 8, left: 12, bottom: 8, right: 12)
        options.frame = NSRect(origin: .zero, size: options.fittingSize)
        panel.accessoryView = options
        panel.isAccessoryViewDisclosed = true
        guard panel.runModal() == .OK, let parent = panel.url, canExportLibrary,
              let snapshot = self.library else { return }

        let mode: WAVExport.SampleMode = format.indexOfSelectedItem == 1 ? .source : .preview
        let includeStems = stems.state == .on
        let name = libraryFileURL?.deletingPathExtension().lastPathComponent ?? "Volca Sample 2 Library"
        let total = snapshot.occupiedCount + snapshot.patterns.count + (includeStems ? stemCount : 0)
        prepareFolderExport(total: total)
        startFileExport(message: "Exporting library WAV files…", render: { [weak self] in
            try await WAVLibraryExport.write(snapshot, sampleMode: mode, tempo: tempo, reverbMix: reverbMix,
                                             includeStems: includeStems,
                                             in: parent, name: name) { progress in
                await self?.updateBatchExportProgress(progress)
            }
        }) { result in
            let message = result.stemCount == 0
                ? "Exported \(result.sampleCount) samples and \(result.patternCount) patterns"
                : "Exported \(result.sampleCount) samples, \(result.patternCount) patterns and \(result.stemCount) stems"
            self.finishFolderExport(directory: result.directory, message: message)
        }
    }

    func exportPatternStems(_ pattern: VolcaPattern, tempo: Int, reverbMix: Double) {
        let pattern = current(pattern)
        guard canExportAudio, let library else { return }
        let panel = exportFolderPanel(title: "Export Pattern Stems",
                                     message: "Export \(pattern.displayName) as 10 aligned stereo, 48 kHz, 32-bit float WAVs at \(tempo) BPM with preview effects and reverb tails. Muted and unused parts export as silence.")
        guard panel.runModal() == .OK, let parent = panel.url, canExportAudio else { return }
        let samples = library.samples
        prepareFolderExport(total: pattern.tracks.count)
        startFileExport(message: "Exporting pattern stems…", render: { [weak self] in
            try await WAVStemExport.write(pattern, samples: samples, tempo: tempo, reverbMix: reverbMix, in: parent) { progress in
                await self?.updateBatchExportProgress(progress)
            }
        }) { result in
            self.finishFolderExport(directory: result.directory, message: "Exported \(result.stemCount) stems · \(pattern.displayName)")
        }
    }

    func exportPatternMIDI(_ pattern: VolcaPattern, tempo: Int) {
        let pattern = current(pattern)
        guard canExportMIDI, let library else { return }
        guard let (parent, mapping) = chooseMIDIFolder(title: "Export MIDI Pattern & Parts",
                                                     message: "Export \(pattern.displayName) at \(tempo) BPM as one multitrack MIDI file and ten separate part MIDI files."),
              canExportMIDI else { return }
        let samples = library.samples
        prepareFolderExport(total: 1 + pattern.tracks.count)
        startFileExport(message: "Exporting pattern MIDI files…", render: { [weak self] in
            try await MIDIExport.writePattern(pattern, samples: samples, tempo: tempo, mapping: mapping, in: parent) { progress in
                await self?.updateBatchExportProgress(progress)
            }
        }) { result in
            self.finishFolderExport(directory: result.directory, message: "Exported pattern MIDI and \(result.partCount) parts · \(pattern.displayName)")
        }
    }

    func exportLibraryMIDI(tempo: Int) {
        commitPatternName()
        guard canExportAllMIDI, let library else { return }
        let parts = library.patterns.reduce(0) { $0 + $1.tracks.count }
        guard let (parent, mapping) = chooseMIDIFolder(title: "Batch MIDI Export",
                                                      message: "Export all \(library.patterns.count) multitrack pattern MIDI files and \(parts) individual part MIDI files at \(tempo) BPM."),
              canExportAllMIDI, let snapshot = self.library else { return }
        let name = libraryFileURL?.deletingPathExtension().lastPathComponent ?? "Volca Sample 2 Library"
        prepareFolderExport(total: snapshot.patterns.count + parts)
        startFileExport(message: "Exporting library MIDI files…", render: { [weak self] in
            try await MIDIExport.writeLibrary(snapshot, tempo: tempo, mapping: mapping, in: parent, name: name) { progress in
                await self?.updateBatchExportProgress(progress)
            }
        }) { result in
            self.finishFolderExport(directory: result.directory, message: "Exported \(result.patternCount) pattern and \(result.partCount) part MIDI files")
        }
    }

    // MARK: Full backup

    func backUp(songs: [LibraryBackup.Song], tempo: Int, reverbMix: Double) {
        commitPatternName()
        guard canExportLibrary, let snapshot = library else { return }
        let count = songs.count == 1 ? "1 song" : "\(songs.count) songs"
        guard let (parent, mapping) = chooseMIDIFolder(title: "Full Backup", prompt: "Back Up",
                                                      message: "Save the library, \(count), and WAV and MIDI copies in a new dated folder. Patterns play at \(tempo) BPM. Nothing is sent to the Volca."),
              canExportLibrary else { return }
        let name = libraryFileURL?.deletingPathExtension().lastPathComponent ?? "Volca Sample 2 Library"
        prepareFolderExport(total: LibraryBackup.stepCount(snapshot, songs: songs))
        startFileExport(message: "Backing up…", render: { [weak self] in
            try await LibraryBackup.write(snapshot, songs: songs, tempo: tempo, reverbMix: reverbMix, mapping: mapping, in: parent, name: name) { progress in
                await self?.updateBatchExportProgress(progress)
            }
        }) { result in
            self.finishFolderExport(directory: result.directory, message: "Backed up \(result.sampleCount) samples, 16 patterns and \(count)")
        }
    }

    // MARK: Song exports

    func exportSongMix(_ song: VolcaSong, reverbMix: Double) {
        guard canExportAudio, let library else { return }
        let wet = Int((reverbMix * 100).rounded())
        exportWAV(name: SongExport.fileName(song), format: "48 kHz · 16-bit stereo · the whole song at \(song.tempo) BPM · \(wet)% reverb mix with decay tail",
                  showsResult: true) { url in
            try SongExport.writeMix(song, library: library, reverbMix: reverbMix, to: url)
        }
    }

    func exportSongStems(_ song: VolcaSong, reverbMix: Double) {
        guard canExportAudio, let library else { return }
        let panel = exportFolderPanel(title: "Export Song Stems",
                                     message: "Export \(song.displayName) as 10 stereo, 48 kHz, 32-bit float WAVs, one for each part and all as long as the song. Muted and unused parts export as silence.")
        guard panel.runModal() == .OK, let parent = panel.url, canExportAudio else { return }
        prepareFolderExport(total: 10)
        startFileExport(message: "Exporting song stems…", render: { [weak self] in
            try await SongExport.writeStems(song, library: library, reverbMix: reverbMix, in: parent) { progress in
                await self?.updateBatchExportProgress(progress)
            }
        }) { result in
            self.finishFolderExport(directory: result.directory, message: "Exported \(result.fileCount) stems · \(song.displayName)")
        }
    }

    func exportSongMIDI(_ song: VolcaSong) {
        guard canExportMIDI, let library else { return }
        let panel = NSSavePanel()
        panel.title = "Export Song MIDI"
        panel.message = "One MIDI file with a track for each of the ten parts and a marker at every section."
        panel.prompt = "Export"
        panel.allowedContentTypes = [.midi]
        panel.canCreateDirectories = true
        panel.directoryURL = libraryFileURL?.deletingLastPathComponent()
        panel.nameFieldStringValue = SongExport.fileName(song)
        let selectedMapping = addMappingChoice(to: panel)
        guard panel.runModal() == .OK, let url = panel.url, let mapping = selectedMapping(), canExportMIDI else { return }
        let destination = ["mid", "midi"].contains(url.pathExtension.lowercased()) ? url : url.appendingPathExtension("mid")
        batchExportResult = nil
        startFileExport(message: "Exporting \(destination.lastPathComponent)…", render: {
            try MIDIExport.writeSong(song, library: library, mapping: mapping, to: destination)
        }) { _ in
            self.finishFolderExport(directory: destination, message: "Exported \(destination.lastPathComponent)")
        }
    }

    func exportSongMIDIParts(_ song: VolcaSong) {
        guard canExportMIDI, let library else { return }
        guard let (parent, mapping) = chooseMIDIFolder(title: "Export Song MIDI Parts",
                                                      message: "Export \(song.displayName) as ten MIDI files, one for each part and all as long as the song."),
              canExportMIDI else { return }
        prepareFolderExport(total: 10)
        startFileExport(message: "Exporting song MIDI parts…", render: { [weak self] in
            try await MIDIExport.writeSongParts(song, library: library, mapping: mapping, in: parent) { progress in
                await self?.updateBatchExportProgress(progress)
            }
        }) { result in
            self.finishFolderExport(directory: result.directory, message: "Exported \(result.fileCount) MIDI parts · \(song.displayName)")
        }
    }

    private func chooseMIDIFolder(title: String, prompt: String = "Export", message: String) -> (URL, MIDIExport.Mapping)? {
        let panel = exportFolderPanel(title: title, message: message)
        panel.prompt = prompt
        let mapping = addMappingChoice(to: panel)
        guard panel.runModal() == .OK, let parent = panel.url, let selected = mapping() else { return nil }
        return (parent, selected)
    }

    /// Adds the note mapping menu to a panel. Call the result once the panel has closed.
    private func addMappingChoice(to panel: NSSavePanel) -> () -> MIDIExport.Mapping? {
        let mapping = NSPopUpButton(frame: .zero, pullsDown: false)
        mapping.addItems(withTitles: MIDIExport.Mapping.allCases.map(\.rawValue))
        let options = NSStackView(views: [NSTextField(labelWithString: "MIDI note mapping"), mapping])
        options.orientation = .horizontal
        options.spacing = 12
        options.edgeInsets = NSEdgeInsets(top: 8, left: 12, bottom: 8, right: 12)
        options.frame = NSRect(origin: .zero, size: options.fittingSize)
        panel.accessoryView = options
        (panel as? NSOpenPanel)?.isAccessoryViewDisclosed = true
        return { mapping.titleOfSelectedItem.flatMap(MIDIExport.Mapping.init) }
    }

    private func exportFolderPanel(title: String, message: String) -> NSOpenPanel {
        let panel = NSOpenPanel()
        panel.title = title
        panel.message = message
        panel.prompt = "Export"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = libraryFileURL?.deletingLastPathComponent()
        return panel
    }

    private func prepareFolderExport(total: Int) {
        batchExportResult = nil
        lastBatchProgressUpdate = .distantPast
        batchExportProgress = .init(completed: 0, total: total, currentFile: "Preparing export…")
    }

    private func finishFolderExport(directory: URL, message: String) {
        batchExportResult = ExportedFolder(directory: directory, message: message)
        record("\(message) to \(directory.path).")
    }

    private func updateBatchExportProgress(_ progress: WAVLibraryExport.Progress) {
        let now = Date()
        guard isExportingFiles else { return }
        // Each file is tracked by the worker. Publish at a comfortable UI rate.
        if progress.completed == progress.total || now.timeIntervalSince(lastBatchProgressUpdate) >= 0.1 {
            batchExportProgress = progress
            lastBatchProgressUpdate = now
        }
    }

    func revealBatchExport() {
        guard let result = batchExportResult else { return }
        NSWorkspace.shared.activateFileViewerSelecting([result.directory])
    }

    func dismissBatchExportResult() { batchExportResult = nil }

    private func startFileExport<Result: Sendable>(message: String, render: @escaping @Sendable () async throws -> Result,
                                                     completed: @escaping (Result) -> Void) {
        let worker = Task.detached(priority: .userInitiated) { try await render() }
        fileExportTask = Task {
            defer {
                fileExportTask = nil
                batchExportProgress = nil
                fileOperation = nil
            }
            do {
                let result = try await withTaskCancellationHandler(operation: { try await worker.value },
                                                                   onCancel: { worker.cancel() })
                completed(result)
            } catch is CancellationError {
                record("Cancelled file export.")
            } catch {
                fileError = error.localizedDescription
            }
        }
        fileError = nil
        fileOperation = message
    }

    func cancelFileExport() {
        fileExportTask?.cancel()
    }

    var canQuitImmediately: Bool { idle && !hasUnsavedChanges && !hasStagedChanges }

    func confirmQuit() async -> Bool {
        commitPatternName()
        guard idle else {
            let alert = NSAlert()
            alert.messageText = "Library operation in progress"
            alert.informativeText = "Finish or cancel the current operation before quitting VolcaSample."
            alert.addButton(withTitle: "OK")
            alert.runModal()
            return false
        }
        return await confirmLibraryReplacement(action: "Quit", heading: "Quit VolcaSample?")
    }

    private func confirmLibraryReplacement(action: String, heading: String = "Replace the current working library?") async -> Bool {
        commitPatternName()
        guard hasUnsavedChanges || hasStagedChanges else { return true }
        let alert = NSAlert()
        alert.messageText = heading
        alert.informativeText = isUnsavedRead && !hasStagedChanges
            ? "This library was read from the Volca and has not been saved to a file. Save it to keep a copy on this Mac."
            : hasUnsavedChanges
            ? "The current library contains unsaved changes. Save a local copy to preserve them."
            : "The current library has staged device changes. Its saved file preserves the samples and patterns."
        if hasUnsavedChanges, canSaveLibrary {
            alert.addButton(withTitle: "Save and \(action)")
            alert.addButton(withTitle: "\(action) Without Saving")
            alert.addButton(withTitle: "Cancel")
            switch alert.runModal() {
            case .alertFirstButtonReturn: return await saveLibraryNow(asNew: false)
            case .alertSecondButtonReturn: return true
            default: return false
            }
        }
        alert.addButton(withTitle: action)
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    func discardSampleChanges(_ slots: Set<Int>) {
        guard idle, var next = library else { return }
        // Unconfirmed device contents require a new download. Preserve the staged versions
        // of other slots until the user has resolved them.
        for slot in slots {
            guard let original = originals.removeValue(forKey: slot) else { continue }
            next = next.replacingSample(original)
        }
        pendingSamples = Set(originals.keys)
        if !uncertainSamples.isDisjoint(with: slots) {
            transferMessage = "A previously attempted write is unverified. Read the Volca again before making further changes."
            transferFailed = true
        }
        library = next
    }

    func discardPatternChanges(_ indices: Set<Int>) {
        guard idle, var next = library else { return }
        for index in indices {
            guard let original = originalPatterns.removeValue(forKey: index) else { continue }
            next = next.replacingPattern(original)
            patternUndo.removeValue(forKey: index)
            patternRedo.removeValue(forKey: index)
        }
        pendingPatterns = Set(originalPatterns.keys)
        if !uncertainPatterns.isDisjoint(with: indices) {
            transferMessage = "A previously attempted pattern write is unverified. Read the Volca again before making further pattern changes."
            transferFailed = true
        }
        library = next
    }

    /// Sends every staged change: samples first, then the patterns that may use them.
    func sendChanges() {
        commitPatternName()
        guard canSend, let ports, let library else { return }
        let samples = library.samples.filter { pendingSamples.contains($0.id) }
        let patterns = library.patterns.filter { pendingPatterns.contains($0.id) }
        let sampleOriginals = originals
        let patternOriginals = originalPatterns
        stopAfterSlot = false
        transferFailed = false
        transferMessage = nil
        transferProgress = SampleTransferProgress(completed: 0, total: 1, detail: "Identifying Volca…")
        beginOperation(ports) { [weak self] in
            guard let self else { return }
            let channel = try await self.identify()
            self.state = .connected(channel)
            try await VolcaLibraryWriter.transfer(channel: channel, samples: samples, sampleOriginals: sampleOriginals,
                patterns: patterns, patternOriginals: patternOriginals,
                query: self.query, send: self.sendWrite, shouldStop: { self.stopAfterSlot },
                progress: { self.transferProgress = $0 }, startingSample: { slot in
                    self.uncertainSamples.insert(slot)
                }, verifiedSample: { sample in
                    self.originals.removeValue(forKey: sample.id)
                    self.pendingSamples.remove(sample.id)
                    self.uncertainSamples.remove(sample.id)
                    self.record(String(format: "Verified write to sample slot %03d (%d PCM bytes).", sample.id, sample.audioByteCount))
                }, startingPattern: { index in
                    self.uncertainPatterns.insert(index)
                }, verifiedPattern: { pattern in
                    self.originalPatterns.removeValue(forKey: pattern.id)
                    self.pendingPatterns.remove(pattern.id)
                    self.uncertainPatterns.remove(pattern.id)
                    self.record(String(format: "Verified write to pattern %02d (%d bytes).", pattern.id + 1, pattern.raw.count))
                })
            let sent = Self.countText(samples: samples.count - self.pendingSamples.count, patterns: patterns.count - self.pendingPatterns.count)
            self.transferMessage = self.hasStagedChanges
                ? "Transfer stopped. \(sent) of \(Self.countText(samples: samples.count, patterns: patterns.count)) sent and verified."
                : "\(sent) sent and verified."
            self.record(self.transferMessage!)
            self.transferProgress = nil
        }
    }

    /// For example "3 samples and 1 pattern". Leaves out a kind with none.
    static func countText(samples: Int, patterns: Int) -> String {
        let parts = [samples > 0 ? "\(samples) sample\(samples == 1 ? "" : "s")" : nil,
                     patterns > 0 ? "\(patterns) pattern\(patterns == 1 ? "" : "s")" : nil].compactMap { $0 }
        return parts.isEmpty ? "Nothing" : parts.joined(separator: " and ")
    }

    /// Staged slots that Send would empty on the Volca although they hold a sample there.
    var samplesClearedBySending: Int {
        guard let library else { return 0 }
        return originals.filter { !$0.value.isEmpty && library.samples[$0.key].isEmpty }.count
    }

    func stopTransfer() {
        guard let progress = transferProgress else { return }
        stopAfterSlot = true
        transferProgress = SampleTransferProgress(completed: progress.completed, total: progress.total,
                                                 detail: "Stopping after the current write…")
    }

    func refresh() {
        if client == 0 { start() }
        else { discover(forceCheck: true) }
    }

    private func start() {
        let status = MIDIClientCreateWithBlock("VolcaSample" as CFString, &client) { [weak self] _ in
            DispatchQueue.main.async { self?.discover(forceCheck: false) }
        }
        guard status == noErr else {
            client = 0
            fail("CoreMIDI could not start (\(status)).")
            return
        }
        let outputStatus = MIDIOutputPortCreate(client, "VolcaSample Out" as CFString, &output)
        guard outputStatus == noErr else {
            MIDIClientDispose(client)
            client = 0
            output = 0
            fail("Could not create MIDI output (\(outputStatus)).")
            return
        }
        record("CoreMIDI is ready.")
        discover(forceCheck: false)
    }

    private func discover(forceCheck: Bool) {
        guard client != 0 else { return }
        let found = Self.enumerateEndpoints()
        if found != endpoints {
            endpoints = found
            record("MIDI ports updated: \(found.filter { $0.direction == .input }.count) input, \(found.filter { $0.direction == .output }.count) output.")
        }
        switch VolcaPorts.discover(in: found) {
        case .available(let pair):
            let changed = pair != ports
            if changed {
                interruptOperation("The Volca MIDI ports changed.")
                ports = pair
                state = .ready
                record("Detected Volca MIDI input and output.")
            }
            if (changed || forceCheck) && canCheck { checkConnection() }
        case .missing: resetConnection(to: .waiting)
        case .incomplete: resetConnection(to: .incomplete)
        case .ambiguous: resetConnection(to: .ambiguous)
        }
    }

    private func resetConnection(to next: State) {
        if ports != nil { record("Volca MIDI connection lost.") }
        interruptOperation("The Volca MIDI connection was lost.")
        ports = nil
        state = next
    }

    func checkConnection() {
        guard let ports, canCheck else { return }
        state = .checking
        beginOperation(ports) { [weak self] in
            guard let self else { return }
            let channel = try await self.identify()
            self.state = .connected(channel)
            self.record("Volca Sample 2 identified on MIDI channel \(Int(channel) + 1).")
        }
    }

    var canReadAudio: Bool {
        guard let library else { return false }
        return canRead && library.downloadedAudioCount < library.occupiedCount
    }

    func readLibrary() {
        commitPatternName()
        guard canRead else { return }
        if hasUnsavedChanges {
            Task {
                guard await confirmLibraryReplacement(action: "Read from Volca"), canRead else { return }
                startLibraryRead(catalog: nil)
            }
        } else { startLibraryRead(catalog: nil) }
    }

    /// Compare the local working copy with the connected instrument without replacing it.
    /// Only device-confirmed differences are staged for a later explicitly confirmed upload.
    func compareLocalLibrary() {
        commitPatternName()
        guard canCompareLocalLibrary, let ports, let local = library else { return }
        readError = nil
        transferMessage = nil
        readProgress = LibraryReadProgress(detail: "Comparing library with Volca…")
        recoveredEndMarkers = 0
        beginOperation(ports) { [weak self] in
            guard let self else { return }
            let channel = try await self.identify()
            self.state = .connected(channel)
            let catalog = try await VolcaLibraryReader.readCatalog(channel: channel, query: self.query) { self.readProgress = $0 }
            let actual = try await VolcaLibraryReader.readAudio(in: catalog, channel: channel, query: self.query,
                                                              progress: { self.readProgress = $0 }, update: { _ in })
            try Task.checkCancellation()
            guard actual.isComplete else { throw VolcaLibraryArchiveError.incomplete }
            let originals = Dictionary(uniqueKeysWithValues: zip(local.samples, actual.samples).filter {
                !$0.0.matchesDevice($0.1)
            }.map { ($0.1.id, $0.1) })
            self.originals = originals
            self.pendingSamples = Set(originals.keys)
            self.uncertainSamples = []
            self.requiresDeviceComparison = false
            self.originalPatterns = Dictionary(uniqueKeysWithValues: zip(local.patterns, actual.patterns).filter { $0.0 != $0.1 }.map { ($0.1.id, $0.1) })
            self.pendingPatterns = Set(self.originalPatterns.keys)
            self.uncertainPatterns = []
            self.transferFailed = false
            self.transferMessage = "Compared with Volca. \(originals.count) sample slot\(originals.count == 1 ? "" : "s") and \(self.pendingPatterns.count) pattern\(self.pendingPatterns.count == 1 ? "" : "s") differ."
            self.record(self.transferMessage!)
            self.readProgress = nil
        }
    }

    func retryMissingAudio() {
        guard canReadAudio, let library else { return }
        startLibraryRead(catalog: library)
    }

    private func startLibraryRead(catalog: VolcaLibrary?) {
        guard let ports, canRead else { return }
        readError = nil
        recoveredEndMarkers = 0
        readProgress = LibraryReadProgress()
        beginOperation(ports) { [weak self] in
            guard let self else { return }
            let channel = try await self.identify()
            self.state = .connected(channel)
            let snapshot: VolcaLibrary
            if let catalog {
                snapshot = catalog
                self.record("Retrying missing sample audio.")
            } else {
                self.record("Reading all 200 sample headers and 16 patterns.")
                snapshot = try await VolcaLibraryReader.readCatalog(channel: channel, query: self.query) {
                    self.readProgress = $0
                }
                try Task.checkCancellation()
                self.library = snapshot
                self.libraryFileURL = nil
                self.savedLibrary = nil
                self.requiresDeviceComparison = false
                self.resetPatternTracking()
                self.originals = [:]
                self.pendingSamples = []
                self.uncertainSamples = []
                self.transferMessage = nil
                self.transferFailed = false
                self.record("Catalog read: \(snapshot.occupiedCount) occupied slots, \(snapshot.patterns.count) patterns.")
            }
            let result = try await VolcaLibraryReader.readAudio(in: snapshot, channel: channel, query: self.query) {
                self.readProgress = $0
            } update: { self.library = $0 }
            try Task.checkCancellation()
            self.library = result
            self.record("Audio read: \(result.downloadedAudioCount)/\(result.occupiedCount) samples, \(result.downloadedAudioBytes) bytes.")
            self.record("Recovered \(self.recoveredEndMarkers) premature SysEx end markers.")
            if let digest = result.pcmSHA256 {
                self.record("PCM SHA-256 \(digest)")
            }
            if result.downloadedAudioCount < result.occupiedCount {
                self.readError = "Audio received for \(result.downloadedAudioCount) of \(result.occupiedCount) samples. The remaining replies were incomplete. Retry missing audio."
            }
            self.readProgress = nil
        }
    }

    private func query(_ request: VolcaReadRequest) async throws -> [UInt8] {
        do {
            return try await exchange(bytes: request.bytes, timeoutMilliseconds: request.timeoutMilliseconds,
                                      maximumLength: min(10_000_000, request.expectedReplyLength + 65_536),
                                      expectedReply: request) { message in
                message.starts(with: [0xF0, 0x42]) && !message.starts(with: [0xF0, 0x42, 0x50])
            }
        } catch ConnectionError.timeout(let received) {
            // A missing terminator leaves the old transaction uncertain. Synchronize with
            // a new echoed identity reply before allowing a read retry or moving to another slot.
            record("Read timed out after \(received) bytes. Re-identifying the device.")
            try await Task.sleep(for: .milliseconds(350))
            let channel = try await identify()
            guard channel == request.channel else { throw ConnectionError.message("The device MIDI channel changed during the read.") }
            throw VolcaReadError.incompleteReply(received: received)
        }
    }

    private func sendWrite(_ request: VolcaWriteRequest) async throws -> [UInt8] {
        record(String(format: "Sending %@ SysEx %02X (%d bytes).", request.itemLabel, request.command.rawValue, request.bytes.count))
        let seconds = Int(request.transmissionSeconds.rounded(.up))
        let detail = request.command == .pattern
            ? "Sending \(request.itemLabel) · \(formatBytes(request.bytes.count)) SysEx"
            : "Sending \(request.payloadLabel) · \(request.itemLabel) · \(formatBytes(request.bytes.count)) SysEx"
        updateTransferDetail(seconds >= 5 ? detail + " · ~\(seconds) s" : detail)
        do {
            let reply = try await exchange(bytes: request.bytes, timeoutMilliseconds: request.transmissionTimeoutMilliseconds,
                                           maximumLength: 128, writeRequest: request, accepts: request.accepts)
            record(String(format: "%@ SysEx %02X replied with status %02X.", request.itemLabel.capitalized, request.command.rawValue, reply[6]))
            return reply
        } catch VolcaWriteError.acknowledgementTimeout(let slot, let command) {
            // A final write can have succeeded despite a lost ACK. Establish a new echoed
            // identity before any readback, so a delayed status cannot be mistaken for it.
            record(String(format: "%@ SysEx %02X completed transmission without an ACK. Re-identifying the Volca.", request.itemLabel.capitalized, command.rawValue))
            try await Task.sleep(for: .milliseconds(350))
            let channel = try await identify()
            guard channel == request.channel else { throw ConnectionError.message("The device MIDI channel changed during the write.") }
            throw VolcaWriteError.acknowledgementTimeout(slot: slot, command: command)
        }
    }

    private func updateTransferDetail(_ detail: String) {
        guard let progress = transferProgress, !stopAfterSlot else { return }
        transferProgress = SampleTransferProgress(completed: progress.completed, total: progress.total, detail: detail)
    }

    func cancelRead() {
        guard readProgress != nil else { return }
        interruptOperation("Library read cancelled.")
        record("Library read cancelled.")
        state = .ready
        // A fresh model exchange on a new port prevents late data from a cancelled read
        // from being interpreted as a response to the next download.
        checkConnection()
    }

    private func beginOperation(_ ports: VolcaPorts, work: @escaping @MainActor () async throws -> Void) {
        closeInput()
        let current = generation
        isBusy = true
        operation = Task { [weak self] in
            guard let self else { return }
            do {
                try self.openInput(ports.input.id, generation: current)
                try await Task.sleep(for: .milliseconds(150))
                try await work()
            } catch {
                guard current == self.generation else { return }
                if self.transferProgress != nil {
                    self.transferFailed = true
                    self.transferMessage = error.localizedDescription + (self.uncertainSamples.isEmpty && self.uncertainPatterns.isEmpty ? "" : " A write may have started. Check the device before discarding the staged changes.")
                    self.record("Transfer failed: \(self.transferMessage!)")
                    self.transferProgress = nil
                } else if self.readProgress != nil {
                    self.readError = error.localizedDescription
                    self.record("Read failed: \(error.localizedDescription)")
                    self.readProgress = nil
                    // The next read always re-identifies the model. The catalog remains available
                    // when the device has already confirmed its connection.
                    if case .connected = self.state {} else { self.state = .failed(error.localizedDescription) }
                } else {
                    self.state = .failed(error.localizedDescription)
                    self.record(error.localizedDescription)
                }
            }
            guard current == self.generation else { return }
            self.closeInput()
            self.operation = nil
            self.isBusy = false
        }
    }

    private func openInput(_ endpoint: MIDIEndpointRef, generation current: Int) throws {
        let status = MIDIInputPortCreateWithProtocol(client, "VolcaSample In" as CFString, ._1_0, &input) { [weak self] packetList, _ in
            let bytes = Self.copyBytes(packetList)
            DispatchQueue.main.async { self?.receive(bytes, generation: current) }
        }
        guard status == noErr else { throw ConnectionError.message("Could not create MIDI input (\(status)).") }
        let connected = MIDIPortConnectSource(input, endpoint, nil)
        guard connected == noErr else { throw ConnectionError.message("Could not open Volca MIDI input (\(connected)).") }
        source = endpoint
    }

    private func identify() async throws -> UInt8 {
        var echo = UInt8.random(in: 1...126)
        for attempt in 1...2 {
            try Task.checkCancellation()
            let requestedEcho = echo
            record("Sent identification request (\(attempt)/2).")
            do {
                let reply = try await exchange(bytes: VolcaIdentity.request(echo: echo), timeoutMilliseconds: 2200, maximumLength: 128) {
                    VolcaIdentity.parse($0, echo: requestedEcho) != .unrelated
                }
                guard case .identified(let channel) = VolcaIdentity.parse(reply, echo: echo) else {
                    throw ConnectionError.message("The instrument did not confirm the Volca Sample 2 model.")
                }
                return channel
            } catch ConnectionError.timeout(0) where attempt == 1 {
                record("No reply. Retrying identification.")
                echo = echo % 126 + 1
                try await Task.sleep(for: .milliseconds(350))
            }
        }
        throw ConnectionError.timeout(0)
    }

    private func exchange(bytes: [UInt8], timeoutMilliseconds: Int, maximumLength: Int,
                          expectedReply: VolcaReadRequest? = nil, writeRequest: VolcaWriteRequest? = nil,
                          accepts: @escaping ([UInt8]) -> Bool) async throws -> [UInt8] {
        try Task.checkCancellation()
        guard let ports, pending == nil, activeTransmission == nil else { throw ConnectionError.message("The MIDI session is unavailable while a SysEx send is active.") }
        return try await withCheckedThrowingContinuation { continuation in
            let request = PendingRequest(continuation: continuation, accepts: accepts, waitingForTransmission: writeRequest != nil)
            pending = request
            // Allow a small protocol error reply, or the full expected data message.
            assembler = SysExAccumulator(maximumLength: max(128, maximumLength), expectedReply: expectedReply)
            var status = noErr
            if let writeRequest {
                let id = request.id
                let started = Date()
                let transmission = SysExTransmission(bytes: bytes, bytesPerSecond: VolcaWriteRequest.bytesPerSecond) { [weak self] remaining in
                    Task { @MainActor in
                        self?.transmissionFinished(id: id, writeRequest: writeRequest, remaining: remaining, started: started)
                    }
                }
                activeTransmission = transmission
                activeTransmissionID = id
                isTransmittingSysEx = true
                transmission.start(from: output, to: ports.output.id)
            } else {
                var list = MIDIPacketList()
                status = withUnsafeMutablePointer(to: &list) { listPointer in
                    let packet = MIDIPacketListInit(listPointer)
                    MIDIPacketListAdd(listPointer, MemoryLayout<MIDIPacketList>.size, packet, 0, bytes.count, bytes)
                    return MIDISend(output, ports.output.id, listPointer)
                }
            }
            guard status == noErr else {
                finishRequest(.failure(ConnectionError.message("MIDI send failed (\(status)).")))
                return
            }
            timeout = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(timeoutMilliseconds))
                guard !Task.isCancelled, let self, self.pending?.id == request.id else { return }
                if let writeRequest, self.pending?.waitingForTransmission == true {
                    self.activeTransmission?.cancel()
                    self.finishRequest(.failure(VolcaWriteError.transmissionTimeout(slot: writeRequest.index, command: writeRequest.command)))
                } else {
                    self.finishRequest(.failure(ConnectionError.timeout(self.assembler.pendingByteCount)))
                }
            }
        }
    }

    private func releaseTransmission() {
        activeTransmission = nil
        activeTransmissionID = nil
        isTransmittingSysEx = false
    }

    private func transmissionFinished(id: UUID, writeRequest: VolcaWriteRequest, remaining: Int, started: Date) {
        guard activeTransmissionID == id else { return }
        releaseTransmission()
        record(String(format: "%@ SysEx %02X transmission completed in %.2f s (%d bytes remaining).", writeRequest.itemLabel.capitalized, writeRequest.command.rawValue, Date().timeIntervalSince(started), remaining))
        guard pending?.id == id else { return }
        timeout?.cancel()
        if remaining != 0 {
            finishRequest(.failure(VolcaWriteError.transmissionIncomplete(slot: writeRequest.index, command: writeRequest.command, remainingBytes: remaining)))
            return
        }
        pending?.waitingForTransmission = false
        if let reply = pending?.receivedReply {
            finishRequest(.success(reply))
            return
        }
        updateTransferDetail("Waiting for Volca acknowledgement · \(writeRequest.itemLabel)")
        // The instrument's acknowledgement period starts only when the whole message is sent.
        timeout = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(writeRequest.replyTimeoutMilliseconds))
            guard !Task.isCancelled, let self, self.pending?.id == id else { return }
            self.finishRequest(.failure(VolcaWriteError.acknowledgementTimeout(slot: writeRequest.index, command: writeRequest.command)))
        }
    }

    private func receive(_ bytes: [UInt8], generation receivedGeneration: Int) {
        guard receivedGeneration == generation, let request = pending else { return }
        for message in assembler.append(bytes) where request.accepts(message) {
            recoveredEndMarkers += assembler.prematureEndCount
            if request.waitingForTransmission {
                pending?.receivedReply = message
            } else {
                finishRequest(.success(message))
            }
            return
        }
    }

    private func finishRequest(_ result: Result<[UInt8], Error>) {
        guard let request = pending else { return }
        pending = nil
        timeout?.cancel()
        timeout = nil
        request.continuation.resume(with: result)
    }

    private func closeInput() {
        generation += 1
        finishRequest(.failure(CancellationError()))
        activeTransmission?.cancel()
        if source != 0, input != 0 { MIDIPortDisconnectSource(input, source) }
        if input != 0 { MIDIPortDispose(input) }
        input = 0
        source = 0
        assembler = SysExAccumulator()
    }

    private func interruptOperation(_ reason: String) {
        operation?.cancel()
        operation = nil
        isBusy = false
        closeInput()
        if readProgress != nil {
            readProgress = nil
            readError = reason
        }
        if transferProgress != nil {
            transferProgress = nil
            transferFailed = true
            transferMessage = reason + " Unverified device changes remain staged."
        }
    }

    private func fail(_ message: String) {
        interruptOperation(message)
        state = .failed(message)
        record(message)
    }

    private func record(_ message: String) {
        activity.append(Activity(message: message))
        if activity.count > 100 { activity.removeFirst(activity.count - 100) }
    }

    private nonisolated static func copyBytes(_ list: UnsafePointer<MIDIEventList>) -> [UInt8] {
        let packetOffset = MemoryLayout<MIDIEventList>.offset(of: \.packet)!
        let wordsOffset = MemoryLayout<MIDIEventPacket>.offset(of: \.words)!
        var packet = UnsafeRawPointer(list).advanced(by: packetOffset).assumingMemoryBound(to: MIDIEventPacket.self)
        var bytes: [UInt8] = []
        for _ in 0..<list.pointee.numPackets {
            let words = UnsafeRawPointer(packet).advanced(by: wordsOffset).assumingMemoryBound(to: UInt32.self)
            bytes.append(contentsOf: MIDIUniversalPacket.sysExBytes(UnsafeBufferPointer(start: words, count: Int(packet.pointee.wordCount))))
            packet = UnsafePointer(MIDIEventPacketNext(packet))
        }
        return bytes
    }

    private static func enumerateEndpoints() -> [MIDIEndpoint] {
        func string(_ object: MIDIObjectRef, _ property: CFString) -> String? {
            var result: Unmanaged<CFString>?
            guard MIDIObjectGetStringProperty(object, property, &result) == noErr,
                  let result else { return nil }
            return result.takeRetainedValue() as String
        }
        func offline(_ object: MIDIObjectRef) -> Bool {
            var value: Int32 = 0
            return MIDIObjectGetIntegerProperty(object, kMIDIPropertyOffline, &value) == noErr && value != 0
        }
        func describe(_ reference: MIDIEndpointRef, direction: MIDIEndpoint.Direction) -> MIDIEndpoint? {
            guard reference != 0, !offline(reference) else { return nil }
            var entity = MIDIEntityRef()
            var device = MIDIDeviceRef()
            if MIDIEndpointGetEntity(reference, &entity) == noErr, entity != 0 {
                guard !offline(entity) else { return nil }
                MIDIEntityGetDevice(entity, &device)
            }
            if device != 0, offline(device) { return nil }
            let name = string(reference, kMIDIPropertyDisplayName) ?? string(reference, kMIDIPropertyName) ?? "Unnamed port"
            let deviceName = device == 0 ? "" : string(device, kMIDIPropertyName) ?? ""
            return MIDIEndpoint(id: reference, name: name, deviceName: deviceName, deviceID: device == 0 ? nil : device, direction: direction)
        }
        let inputs = (0..<MIDIGetNumberOfSources()).compactMap { describe(MIDIGetSource($0), direction: .input) }
        let outputs = (0..<MIDIGetNumberOfDestinations()).compactMap { describe(MIDIGetDestination($0), direction: .output) }
        return inputs + outputs
    }
}
