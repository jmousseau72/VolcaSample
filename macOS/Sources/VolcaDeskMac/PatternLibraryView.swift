import SwiftUI
import UniformTypeIdentifiers
import VolcaCore

struct PatternLibraryView: View {
    @ObservedObject var connection: MIDIConnection
    @ObservedObject var player: AudioPreviewPlayer
    /// Used for the last redraw while the library is being closed.
    let shownLibrary: VolcaLibrary
    @ObservedObject var workspace: WorkspaceState
    private var selection: Int? { get { workspace.patternID } nonmutating set { workspace.patternID = newValue } }
    @State private var selectedPart = 0
    @State private var editedPart: Int?
    @State private var auditionedPart: Int?
    @State private var editingTempo = false
    @FocusState private var lanesFocused: Bool
    @State private var nameEditor: VolcaPattern?
    @State private var newPattern: NewPatternSelection?
    @State private var midiImport: MIDIImportSelection?
    @State private var readingMIDI = false
    @State private var error: String?
    private var library: VolcaLibrary { connection.library ?? shownLibrary }
    private var selected: VolcaPattern? { library.patterns.first { $0.id == selection } }
    private var canEdit: Bool { connection.canEditPatterns }

    private struct MIDIImportSelection: Identifiable {
        let id = UUID()
        let sequence: MIDIImportSequence
        let library: VolcaLibrary
        let destination: VolcaPattern
    }

    private struct NewPatternSelection: Identifiable {
        let id = UUID()
        let library: VolcaLibrary
        let destination: VolcaPattern
    }

    var body: some View {
        TwoColumnScreen { leftColumn } right: { rightColumn }
        .onChange(of: selection) { _, _ in
            editedPart = nil
            if let target = player.playhead.target, target != selected.map({ .pattern($0.id) }) { player.stop() }
        }
        .onChange(of: selected) { _, pattern in if let pattern { player.updatePattern(pattern, samples: library.samples) } }
        .onChange(of: workspace.request, initial: true) { _, request in
            guard let request else { return }
            workspace.request = nil
            switch request {
            case .newPattern: beginNewPattern()
            case .importMIDI: if let selected { beginMIDIImport(selected) }
            }
        }
        .sheet(item: $nameEditor) { pattern in
            PatternNameEditor(pattern: pattern) { name in
                var draft = PatternEdit(pattern)
                try draft.rename(name)
                try connection.stagePattern(draft.pattern(), replacing: pattern)
            }
        }
        .sheet(item: $newPattern) { item in
            NewPatternView(library: item.library, destination: item.destination) { pattern, target in
                player.stop()
                try connection.stagePattern(pattern, replacing: target, libraryDate: item.library.readAt)
                selection = pattern.id
            }
        }
        .sheet(item: $midiImport) { item in
            MIDIPatternImportView(sequence: item.sequence, library: item.library, destination: item.destination) { converted, targets, tempo in
                player.stop()
                try connection.stagePatterns(converted.patterns, replacing: targets, libraryDate: item.library.readAt)
                if let tempo { player.tempo = tempo }
                selection = converted.patterns.first?.id
            }
        }
        .alert("Pattern edit failed", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) { error = nil }
        } message: { Text(error ?? "") }
    }

    @ViewBuilder
    private var leftColumn: some View {
        ColumnHeader(caption: selected.map { String(format: "Pattern %02d", $0.id + 1) } ?? "Patterns",
                     title: selected?.displayName ?? "No pattern", meta: selected.map(meta) ?? "Choose a pattern below")
        HStack(spacing: Theme.Space.x12) {
            RoundPlayButton(isPlaying: isPlaying, label: "Play pattern") {
                if let selected { player.togglePattern(selected, samples: library.samples) }
            }
            .disabled((selected?.activeSteps ?? 0) == 0)
            // Space belongs to the step under the cursor while the lanes have focus.
            .keyboardShortcut(lanesFocused || editingTempo ? nil : KeyboardShortcut(.space, modifiers: []))
            .popover(isPresented: $workspace.showsPreviewLevels, arrowEdge: .trailing) { PreviewLevels(player: player) }
            TempoReadout(tempo: $player.tempo, isEditing: $editingTempo)
            Spacer(minLength: 0)
            Button("Loop") { player.loopPattern.toggle() }
                .buttonStyle(PillButtonStyle(kind: player.loopPattern ? .outline : .off))
                .accessibilityValue(player.loopPattern ? "On" : "Off")
                .accessibilityAddTraits(.isToggle)
        }
        .padding(.top, Theme.Space.x28)
        HStack(spacing: Theme.Space.x16) {
            Button("Rename") { nameEditor = selected }.disabled(!canEdit || selected == nil)
            Button("Clear hits") { if let selected { edit(selected) { $0.clearHits() } } }
                .disabled(!canEdit || (selected?.hitCount ?? 0) == 0)
                .help("Clear every hit in all ten parts")
        }
        .buttonStyle(TextButtonStyle())
        .padding(.top, Theme.Space.x16)
        Spacer(minLength: Theme.Space.x24)
        PatternPad(patterns: library.patterns, selection: selection, tooltip: { "\($0.displayName) · \(meta($0))" },
                   select: { workspace.patternID = $0 }, menu: { padMenu($0) })
    }

    @ViewBuilder
    private var rightColumn: some View {
        if let selected {
            PatternLanes(pattern: selected, samples: library.samples, editable: canEdit,
                         showsPlayhead: player.playhead.target == .pattern(selected.id) && player.playhead.state != .stopped && player.playhead.step != nil,
                         isPlaying: isPlaying, loops: player.loopPattern, fraction: player.sequenceFraction,
                         auditionedPart: isAuditioning ? auditionedPart : nil,
                         selectedPart: $selectedPart, editedPart: $editedPart, isFocused: $lanesFocused,
                         toggleStep: { step in editSelected { try $0.setActiveStep(step, enabled: !$1.isStepActive(step)) } },
                         toggleHit: { part, step in editSelected { try $0.setHit(part: part, step: step, enabled: !$1.tracks[part].hasHit(at: step)) } },
                         toggleMute: { part in editSelected { try $0.setFlag(.enabled, part: part, enabled: !$1.tracks[part].enabled) } },
                         audition: audition) { part in
                PatternPartEditor(pattern: selected, part: part, samples: library.samples, player: player) { pattern in
                    try connection.stagePattern(pattern, replacing: selected, libraryDate: library.readAt)
                }
            }
        }
    }

    private var isPlaying: Bool {
        selected.map { player.playhead.target == .pattern($0.id) && player.playhead.state == .playing } ?? false
    }

    private var isAuditioning: Bool {
        guard player.playhead.state == .playing, case .sample = player.playhead.target else { return false }
        return true
    }

    private func audition(_ part: Int) {
        guard let selected else { return }
        let sample = library.samples[selected.tracks[part].sampleIndex]
        auditionedPart = part
        if sample.hasAudio { player.playSample(sample) } else { NSSound.beep() }
    }

    private func meta(_ pattern: VolcaPattern) -> String {
        let steps = pattern.activeSteps.nonzeroBitCount
        let state = connection.uncertainPatterns.contains(pattern.id) ? "Unverified"
            : connection.pendingPatterns.contains(pattern.id) ? "Staged"
            : connection.isUnsavedPattern(pattern) ? "Edited" : nil
        return ["\(pattern.hitCount) hit\(pattern.hitCount == 1 ? "" : "s")", "\(steps) step\(steps == 1 ? "" : "s")", state]
            .compactMap { $0 }.joined(separator: " · ")
    }

    @ViewBuilder
    private func padMenu(_ pattern: VolcaPattern) -> some View {
        Button("Play Pattern") { workspace.patternID = pattern.id; player.playPattern(pattern, samples: library.samples) }.disabled(pattern.activeSteps == 0)
        Button("New Pattern Here…") { beginNewPattern(in: pattern) }.disabled(!canEdit || readingMIDI)
        Button("Import MIDI…") { beginMIDIImport(pattern) }.disabled(!canEdit || readingMIDI)
        Button("Rename Pattern…") { nameEditor = pattern }.disabled(!canEdit)
        Button("Clear All Hits") { edit(pattern) { $0.clearHits() } }.disabled(!canEdit || pattern.hitCount == 0)
        if connection.pendingPatterns.contains(pattern.id) {
            Button("Discard Pattern Change") { connection.discardPatternChanges([pattern.id]) }.disabled(!canEdit)
        }
        Divider()
        Button("Export WAV…") { exportPattern(pattern) }.disabled(!connection.canExportAudio)
        Button("Export Part Stems…") { exportStems(pattern) }.disabled(!connection.canExportAudio)
        Button("Export MIDI Pattern & Parts…") { exportMIDI(pattern) }.disabled(!connection.canExportMIDI)
    }

    private func beginNewPattern(in explicitDestination: VolcaPattern? = nil) {
        guard canEdit, !readingMIDI else { return }
        let snapshot = library
        let initialized = snapshot.patterns.filter { $0.hitCount == 0 && $0.name == "Init Pattern" }
        let destination = explicitDestination ?? initialized.first(where: { $0.id == selection }) ?? initialized.first ?? selected ?? snapshot.patterns.first
        guard let destination else { return }
        newPattern = NewPatternSelection(library: snapshot, destination: destination)
    }

    /// Edits the pattern as it is now. A lane is only redrawn when its own part changes,
    /// so its actions must not hold on to the pattern they were made with.
    private func editSelected(_ change: (inout PatternEdit, VolcaPattern) throws -> Void) {
        guard let selected else { return }
        edit(selected) { try change(&$0, selected) }
    }

    private func edit(_ pattern: VolcaPattern, change: (inout PatternEdit) throws -> Void) {
        do {
            var draft = PatternEdit(pattern)
            try change(&draft)
            try connection.stagePattern(draft.pattern(), replacing: pattern, libraryDate: library.readAt)
        } catch { self.error = error.localizedDescription }
    }

    private func exportPattern(_ pattern: VolcaPattern) {
        connection.exportPattern(pattern, tempo: player.tempo, reverbMix: player.reverbMix)
    }

    private func exportStems(_ pattern: VolcaPattern) {
        connection.exportPatternStems(pattern, tempo: player.tempo, reverbMix: player.reverbMix)
    }

    private func exportMIDI(_ pattern: VolcaPattern) {
        connection.exportPatternMIDI(pattern, tempo: player.tempo)
    }

    private func beginMIDIImport(_ pattern: VolcaPattern) {
        guard canEdit, !readingMIDI else { return }
        let snapshot = library
        let panel = NSOpenPanel()
        panel.title = "Import Standard MIDI File"
        panel.prompt = "Import"
        panel.allowedContentTypes = ["mid", "midi"].compactMap { UTType(filenameExtension: $0) }
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.directoryURL = connection.libraryFileURL?.deletingLastPathComponent()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        player.stop()
        readingMIDI = true
        Task {
            defer { readingMIDI = false }
            do {
                let sequence = try await Task.detached(priority: .userInitiated) { try MIDIImportSequence.read(from: url) }.value
                guard connection.canEditPatterns, connection.library?.readAt == snapshot.readAt else {
                    error = "The working library changed while the MIDI file was being read."
                    return
                }
                midiImport = MIDIImportSelection(sequence: sequence, library: snapshot, destination: pattern)
            } catch { self.error = error.localizedDescription }
        }
    }
}
