import SwiftUI
import UniformTypeIdentifiers
import VolcaCore

struct SampleLibraryView: View {
    @ObservedObject var connection: MIDIConnection
    @ObservedObject var player: AudioPreviewPlayer
    /// Used for the last redraw while the library is being closed.
    let shownLibrary: VolcaLibrary
    private var library: VolcaLibrary { connection.library ?? shownLibrary }
    @AppStorage("auditionOnSelection") private var auditionOnSelection = true
    @State private var selectionSetByView = false
    @ObservedObject var workspace: WorkspaceState
    private var selection: Int? { get { workspace.sampleID } nonmutating set { workspace.sampleID = newValue } }
    @State private var search = ""
    @AppStorage("showEmptySlots") private var showEmpty = false
    @State private var importing = false
    @State private var importTarget: Int?
    @State private var dropTargeted = false
    /// The slot under a dragged file, which the file would replace.
    @State private var dropSlot: Int?
    /// The sample just selected with a click. It is already in view, so the list stays where it is.
    @State private var clicked: VolcaSample.ID?
    @State private var editing: VolcaSample?
    /// The sample that was just asked to play, until the player has started it.
    @State private var starting: VolcaSample.ID?
    @State private var startTask: Task<Void, Never>?
    @FocusState private var focus: Field?
    private enum Field { case search, lanes }
    @State private var error: String?
    private var visible: [VolcaSample] {
        library.samples.filter { sample in
            (showEmpty || !sample.isEmpty || connection.pendingSamples.contains(sample.id) || connection.isUnsavedSample(sample)) && (search.isEmpty || sample.name.localizedCaseInsensitiveContains(search) || String(format: "%03d", sample.id).contains(search))
        }
    }
    private var selected: VolcaSample? { selection.flatMap { id in visible.first { $0.id == id } } }
    private var converting: Bool { workspace.isConverting }
    private var freeSlots: Int { library.samples.filter(\.isEmpty).count }

    var body: some View {
        TwoColumnScreen { leftColumn } right: { rightColumn }
        // Anywhere but on a sample, dropped files are added to the free slots.
        .contentShape(Rectangle())
        .dropDestination(for: URL.self) { urls, _ in drop(urls, on: nil) } isTargeted: { dropTargeted = $0 }
        .onDisappear { startTask?.cancel(); starting = nil }
        .onAppear {
            selectFirst()
            Task { focus = .lanes }
        }
        .onChange(of: visible.map(\.id)) { _, _ in selectFirst() }
        .onChange(of: selection) { _, _ in
            if selectionSetByView {
                selectionSetByView = false
                return
            }
            if auditionOnSelection, let selected, selected.hasAudio {
                audition(selected)
            } else if starting != nil || (player.playhead.target != nil && player.playhead.target != selected.map({ .sample($0.id) })) {
                stopPreview()
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.audio], allowsMultipleSelection: importTarget == nil) { result in
            switch result {
            case .success(let urls): importFiles(urls, target: importTarget)
            case .failure(let failure): error = failure.localizedDescription
            }
        }
        .sheet(item: $editing) { sample in
            let libraryDate = library.readAt
            SampleEditorView(sample: sample, player: player) { updated in
                do { try connection.stageSamples([updated], replacing: [sample.id: sample], libraryDate: libraryDate); stopPreview(); editing = nil }
                catch { self.error = error.localizedDescription; editing = nil }
            }
        }
        .alert("Sample operation failed", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) { error = nil }
        } message: { Text(error ?? "") }
    }

    private var canEdit: Bool { connection.canEditSamples && !converting }

    // MARK: Left column

    @ViewBuilder
    private var leftColumn: some View {
        ColumnHeader(caption: selected.map { String(format: "Slot %03d", $0.id) } ?? "Samples",
                     title: selected.map { $0.isEmpty ? "Empty" : $0.name } ?? "No sample",
                     meta: selected.map(meta) ?? (search.isEmpty ? "This library has no samples" : "Nothing matches your search"))
        HStack(spacing: Theme.Space.x12) {
            RoundPlayButton(isPlaying: selected.map(isPlaying) ?? false, label: "Play sample") {
                if let selected { toggle(selected) }
            }
            .disabled(selected?.hasAudio != true)
            .keyboardShortcut(focus == .search ? nil : KeyboardShortcut(.space, modifiers: []))
            .popover(isPresented: $workspace.showsPreviewLevels, arrowEdge: .trailing) { PreviewLevels(player: player) }
            Text(String(format: "%.3f / %.3f s", currentPreview?.elapsed ?? 0, selected?.duration ?? 0))
                .themeText(Theme.Text.readout).foregroundStyle(Theme.muted)
                .accessibilityLabel("Playback time")
        }
        .padding(.top, Theme.Space.x28)
        HStack(spacing: Theme.Space.x16) {
            Button("Edit") { if let selected { beginEdit(selected) } }
                .disabled(!canEdit || selected?.hasAudio != true)
            Button(selected?.isEmpty == true ? "Import here" : "Replace") { beginImport(target: selected?.id) }
                .disabled(!canEdit || selected == nil || (selected?.isEmpty == false && selected?.hasAudio == false))
        }
        .buttonStyle(TextButtonStyle())
        .padding(.top, Theme.Space.x16)
        Spacer(minLength: Theme.Space.x24)
        if let selected, selected.hasAudio {
            SampleWaveform(sample: selected, playhead: currentPreview?.fraction).id(selected.id)
        } else if let selected, !selected.isEmpty {
            Text(selected.audioError ?? "Audio is waiting to be downloaded")
                .themeText(Theme.Text.small).foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func meta(_ sample: VolcaSample) -> String {
        if sample.isEmpty { return state(sample) ?? "Free slot" }
        return [String(format: "%.3f s", sample.duration), formatBytes(sample.audioByteCount), state(sample)]
            .compactMap { $0 }.joined(separator: " · ")
    }

    /// Only what differs from a plain, sent and complete sample.
    private func state(_ sample: VolcaSample) -> String? {
        connection.uncertainSamples.contains(sample.id) ? "Unverified"
            : connection.pendingSamples.contains(sample.id) ? "Staged"
            : connection.isUnsavedSample(sample) ? "Edited" : nil
    }

    // MARK: Right column

    private var rightColumn: some View {
        let showsDrop = dropTargeted && dropSlot == nil && canEdit
        let dropText = canEdit ? dropSlot.map(replaceText) ?? (dropTargeted ? "Drop to add · \(freeSlots) free" : nil) : nil
        let samples = visible
        let longest = library.samples.map(\.duration).max() ?? 0
        return VStack(spacing: 0) {
            HStack(spacing: Theme.Space.x16) {
                searchField
                Spacer(minLength: 0)
                Text(dropText ?? "\(library.occupiedCount) of \(library.samples.count) slots · \(freeSlots) free")
                    .themeText(Theme.Text.small).foregroundStyle(dropText != nil ? Theme.ink : Theme.soft)
                    .lineLimit(1)
                Button("Import audio") { beginImport(target: nil) }
                    .buttonStyle(TextButtonStyle(color: Theme.ink, role: Theme.Text.smallStrong))
                    .disabled(!canEdit || freeSlots == 0)
                    .help("Import audio files into the free slots. You can also drop them here. Drop one on a sample to replace it")
            }
            .frame(height: Theme.Layout.headerRow)
            // Space instead of a rule, which would crowd the line under the search field.
            .padding(.bottom, Theme.Space.x12)
            ScrollViewReader { proxy in
                LaneScroll {
                    ForEach(samples) { sample in
                        SampleLane(sample: sample, longest: longest, state: state(sample), isSelected: sample.id == selection, isPlaying: isPlaying(sample)) {
                            if selection != sample.id {
                                clicked = sample.id
                                selection = sample.id
                            } else if auditionOnSelection, sample.hasAudio {
                                // Nothing changes, so the click itself plays the sample.
                                audition(sample)
                            }
                            focus = .lanes
                        } play: { if sample.hasAudio { audition(sample) } } doubleClick: {
                            // With audition on, each of the two clicks has already played it.
                            if !auditionOnSelection, sample.hasAudio { audition(sample) }
                        }
                            .equatable()
                            .overlay {
                                if dropSlot == sample.id, canEdit {
                                    Rectangle().strokeBorder(Theme.ink, lineWidth: Theme.Stroke.rule).padding(.horizontal, -Theme.Space.x8)
                                }
                            }
                            .dropDestination(for: URL.self) { urls, _ in drop(urls, on: sample) } isTargeted: { targeted in
                                if targeted { dropSlot = sample.id } else if dropSlot == sample.id { dropSlot = nil }
                            }
                            .contextMenu { laneMenu(sample) }
                            .id(sample.id)
                    }
                }
                .focusable()
                .focused($focus, equals: .lanes)
                .focusEffectDisabled()
                .onMoveCommand { direction in
                    switch direction {
                    case .up: move(-1, in: samples)
                    case .down: move(1, in: samples)
                    default: break
                    }
                }
                .onKeyPress(.pageUp) { move(-10, in: samples); return .handled }
                .onKeyPress(.pageDown) { move(10, in: samples); return .handled }
                .onKeyPress(.home) { move(-samples.count, in: samples); return .handled }
                .onKeyPress(.end) { move(samples.count, in: samples); return .handled }
                .onChange(of: selection) { _, id in
                    if let id, id != clicked { proxy.scrollTo(id) }
                    clicked = nil
                }
                .accessibilityLabel("Samples")
            }
        }
        .overlay {
            if showsDrop { Rectangle().strokeBorder(Theme.ink, lineWidth: Theme.Stroke.rule).padding(-Theme.Space.x8) }
        }
    }

    private func replaceText(_ slot: Int) -> String {
        let sample = library.samples[slot]
        return sample.isEmpty ? String(format: "Drop to import into slot %03d", slot) : String(format: "Drop to replace %03d · %@", slot, sample.name)
    }

    /// One file dropped on a sample takes its slot. Several files always go to the free slots.
    private func drop(_ urls: [URL], on sample: VolcaSample?) -> Bool {
        dropSlot = nil
        guard canEdit, !urls.isEmpty, urls.allSatisfy(\.isFileURL) else { return false }
        stopPreview()
        importFiles(urls, target: urls.count == 1 ? sample?.id : nil)
        return true
    }

    private var searchField: some View {
        TextField("Search samples or slot", text: $search, prompt: Text(verbatim: ""))
            .placeholder("Search samples or slot", isShown: search.isEmpty)
            .accessibilityLabel("Search samples or slot")
            .textFieldStyle(.plain)
            .themeText(Theme.Text.small)
            .focused($focus, equals: .search)
            .onExitCommand { search = ""; focus = .lanes }
            .onSubmit { focus = .lanes }
            .frame(width: Theme.Layout.sampleSearch, height: Theme.Layout.target)
            .overlay(alignment: .bottom) {
                Rectangle().fill(focus == .search ? Theme.ink : Theme.faint)
                    .frame(height: focus == .search ? Theme.Stroke.strong : Theme.Stroke.rule)
            }
    }

    private func move(_ change: Int, in samples: [VolcaSample]) {
        guard !samples.isEmpty else { return }
        let index = samples.firstIndex { $0.id == selection } ?? 0
        selection = samples[max(0, min(samples.count - 1, index + change))].id
    }

    @ViewBuilder
    private func laneMenu(_ sample: VolcaSample) -> some View {
        if sample.hasAudio {
            Button("Audition Sample") { audition(sample) }
            Menu("Export WAV") {
                Button("Preview (level and speed)…") { connection.exportSample(sample, mode: .preview) }
                Button("Source PCM…") { connection.exportSample(sample, mode: .source) }
            }
            .disabled(!connection.canExportAudio || converting)
            Button("Edit Sample…") { beginEdit(sample) }.disabled(!canEdit)
            Button("Clear Slot", role: .destructive) { clear(sample) }.disabled(!canEdit)
        }
        Button(sample.isEmpty ? "Import into Slot…" : "Replace Sample…") { beginImport(target: sample.id) }
            .disabled(!canEdit || (!sample.isEmpty && !sample.hasAudio))
        if connection.pendingSamples.contains(sample.id) {
            Button("Discard Slot Change") { stopPreview(); connection.discardSampleChanges([sample.id]) }
                .disabled(connection.isBusy || connection.isTransmittingSysEx || converting)
        }
    }

    private func beginImport(target: Int?) {
        stopPreview()
        importTarget = target
        importing = true
    }

    private func importFiles(_ urls: [URL], target: Int?) {
        guard canEdit, !urls.isEmpty else { return }
        // A batch uses free slots in ascending order. Replacement always names one explicit slot.
        let slots = target.map { [$0] } ?? library.samples.filter(\.isEmpty).map(\.id)
        guard urls.count <= slots.count else { error = "There are only \(slots.count) empty sample slots available."; return }
        let jobs = Array(zip(urls, slots))
        let expected = Dictionary(uniqueKeysWithValues: jobs.map { ($0.1, library.samples[$0.1]) })
        let libraryDate = library.readAt
        let availableBytes = VolcaLibrary.writableAudioBytes - library.audioBytes + expected.values.reduce(0) { $0 + $1.audioByteCount }
        workspace.importSummary = nil
        workspace.conversionStatus = "Preparing \(jobs.count) audio file\(jobs.count == 1 ? "" : "s")…"
        Task {
            defer { workspace.conversionStatus = nil }
            do {
                var samples: [VolcaSample] = []
                var usedBytes = 0
                for (index, job) in jobs.enumerated() {
                    let (url, slot) = job
                    workspace.conversionStatus = "Converting \(index + 1) of \(jobs.count) · \(url.lastPathComponent)"
                    let remaining = availableBytes - usedBytes
                    do {
                        let sample = try await Task.detached(priority: .userInitiated) {
                            try AudioSampleImport.read(url, slot: slot, maximumBytes: remaining)
                        }.value
                        samples.append(sample)
                        usedBytes += sample.audioByteCount
                    } catch {
                        throw VolcaReadError.item(url.lastPathComponent, error.localizedDescription)
                    }
                }
                // No partial local commit if conversion or capacity validation fails.
                try connection.stageSamples(samples, replacing: expected, libraryDate: libraryDate)
                let replaced = target.flatMap { expected[$0] }.flatMap { $0.isEmpty ? nil : $0 }
                workspace.importSummary = replaced.map { String(format: "Replaced %03d · %@", $0.id, $0.name) } ?? "Imported \(samples.count) sample\(samples.count == 1 ? "" : "s") · \(formatBytes(usedBytes)) PCM"
                search = ""
                if selection != samples.first?.id {
                    selectionSetByView = true
                    selection = samples.first?.id
                }
            } catch { self.error = error.localizedDescription }
        }
    }

    private func beginEdit(_ sample: VolcaSample) { stopPreview(); editing = sample }

    private func clear(_ sample: VolcaSample) {
        stopPreview()
        do { try connection.stageSamples([.empty(slot: sample.id)], replacing: [sample.id: sample]) }
        catch { self.error = error.localizedDescription }
    }

    private func selectFirst() {
        guard selected == nil, selection != visible.first?.id else { return }
        selectionSetByView = true
        stopPreview()
        selection = visible.first?.id
    }

    private func isPlaying(_ sample: VolcaSample) -> Bool {
        if let starting { return starting == sample.id }
        return player.playhead.state == .playing && player.playhead.target == .sample(sample.id)
    }

    private func audition(_ sample: VolcaSample) { begin(sample) { player.playSample(sample) } }

    private func toggle(_ sample: VolcaSample) {
        if isPlaying(sample), starting == nil { player.toggleSample(sample) }
        else { begin(sample) { player.toggleSample(sample) } }
    }

    /// Opening the Mac's audio output holds up the window for about a tenth of a
    /// second, so the row and its speaker are drawn first and the sound starts a frame later.
    private func begin(_ sample: VolcaSample, start: @escaping () -> Void) {
        startTask?.cancel()
        if player.isOutputOpen {
            starting = nil
            start()
            return
        }
        starting = sample.id
        startTask = Task {
            try? await Task.sleep(for: .milliseconds(20))
            guard !Task.isCancelled else { return }
            start()
            starting = nil
        }
    }

    private func stopPreview() {
        startTask?.cancel()
        starting = nil
        player.stop()
    }

    private var selectedTarget: PreviewTarget? { selected.map { .sample($0.id) } }
    private var currentPreview: PreviewPlayhead? {
        guard let selectedTarget, player.playhead.target == selectedTarget else { return nil }
        return player.playhead
    }

}

/// One slot: its name, a line as long as its sound, and its duration.
private struct SampleLane: View, Equatable {
    let sample: VolcaSample
    let longest: Double
    let state: String?
    let isSelected: Bool
    let isPlaying: Bool
    let select: () -> Void
    let play: () -> Void
    let doubleClick: () -> Void
    @State private var isHovered = false

    /// Only a lane that looks different is redrawn. The actions must therefore depend on nothing
    /// but the sample; what needs the current library, like the menu and drops, stays outside.
    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.isSelected == b.isSelected && a.isPlaying == b.isPlaying && a.longest == b.longest && a.state == b.state && a.sample == b.sample
    }

    private var textColor: Theme.Token { sample.isEmpty && !isSelected ? Theme.faint : isSelected || isHovered ? Theme.ink : Theme.muted }
    private var showsLevel: Bool { sample.hasAudio && String(format: "%.0f", sample.levelPercent) != "100" }
    private var showsSpeed: Bool { sample.hasAudio && String(format: "%.2f", sample.speedRatio) != "1.00" }

    var body: some View {
        Button(action: select) {
            HStack(spacing: 0) {
                HStack(spacing: 0) {
                    Text(String(format: "%03d", sample.id)).themeText(Theme.Text.readout).foregroundStyle(Theme.soft)
                        .frame(width: Theme.Layout.slotNumber, alignment: .leading)
                    Text(sample.isEmpty ? "Empty" : sample.name)
                        .themeText(Theme.Text.body)
                        .lineLimit(1).help(sample.name)
                    if isPlaying {
                        Image(systemName: "speaker.wave.2.fill")
                            .font(.system(size: Theme.Layout.speakerIcon))
                            .fixedSize()
                            .padding(.leading, Theme.Space.x8)
                            .accessibilityHidden(true)
                    }
                    Spacer(minLength: Theme.Space.x8)
                }
                .frame(width: Theme.Layout.sampleName)
                if sample.hasAudio {
                    durationLine
                } else {
                    Text(sample.isEmpty ? "" : "No audio").themeText(Theme.Text.body).foregroundStyle(Theme.muted)
                        .help(sample.audioError ?? "Audio is waiting to be downloaded")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack(spacing: Theme.Space.x12) {
                    if let state { Text(state).themeText(Theme.Text.small).foregroundStyle(Theme.muted) }
                    if showsLevel { Text(String(format: "%.0f%%", sample.levelPercent)).help("Level") }
                    if showsSpeed { Text(String(format: "%.2f×", sample.speedRatio)).help("Speed") }
                }
                .themeText(Theme.Text.readout).lineLimit(1).fixedSize()
                .padding(.leading, Theme.Space.x16)
                Text(sample.isEmpty ? "" : String(format: "%.3f s", sample.duration)).themeText(Theme.Text.readout)
                    .frame(width: Theme.Layout.sampleReadout, alignment: .trailing)
            }
            .foregroundStyle(textColor)
            .frame(height: Theme.Layout.sampleLane)
            .overlay(alignment: .bottom) { LaneRule() }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .onHover { isHovered = $0 }
        .simultaneousGesture(TapGesture(count: 2).onEnded(doubleClick))
        .accessibilityLabel("Slot \(sample.id), \(sample.isEmpty ? "empty" : sample.name)")
        .accessibilityValue(accessibilityValue)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityAction(named: "Audition", play)
    }

    private var accessibilityValue: String {
        if sample.isEmpty { return state ?? "" }
        return [isPlaying ? "Playing" : nil, String(format: "%.3f seconds", sample.duration), sample.hasAudio ? nil : "No audio",
                showsLevel ? String(format: "level %.0f percent", sample.levelPercent) : nil,
                showsSpeed ? String(format: "speed %.2f", sample.speedRatio) : nil, state]
            .compactMap { $0 }.joined(separator: ", ")
    }

    private var durationLine: some View {
        let dot = Theme.Layout.durationDot
        let color = isSelected ? Theme.accent : Theme.faint
        return GeometryReader { geometry in
            let travel = geometry.size.width - dot / 2
            let end = longest > 0 ? travel * CGFloat(sample.duration / longest) : 0
            ZStack(alignment: .leading) {
                LaneWaveform(sample: sample, isPlaying: isPlaying).equatable()
                    .frame(width: end, height: Theme.Layout.laneWaveform)
                Rectangle().fill(color).frame(width: end, height: isSelected ? Theme.Stroke.strong : Theme.Stroke.rule)
                Circle().fill(color).frame(width: dot, height: dot).offset(x: end - dot / 2)
            }
            .frame(maxHeight: .infinity)
        }
        .accessibilityHidden(true)
    }
}

/// The signal behind a lane's duration line. It lights up while the sample plays.
private struct LaneWaveform: View, Equatable {
    let sample: VolcaSample
    let isPlaying: Bool
    @State private var envelope: [VolcaSample.WaveformRange] = []

    /// The list is redrawn many times a second during playback; the shape only when it changes.
    nonisolated static func == (a: Self, b: Self) -> Bool { a.isPlaying == b.isPlaying && a.sample == b.sample }

    var body: some View {
        let values = envelope
        Canvas { context, size in
            let shape = SampleWaveform.shape(values, in: size)
            if isPlaying {
                context.fill(shape, with: .style(Theme.accent.opacity(Theme.Opacity.playingWaveform)))
            } else {
                context.fill(shape, with: .style(Theme.dot))
            }
        }
        .onAppear { envelope = sample.waveformEnvelope(count: Self.points) }
        .onChange(of: sample) { _, updated in envelope = updated.waveformEnvelope(count: Self.points) }
    }

    private static let points = 240
}

/// The signal as one filled shape around a centre line. Outside the trim it is faint.
struct SampleWaveform: View {
    let sample: VolcaSample
    let playhead: Double?
    var trimRange: ClosedRange<Double> = 0...1
    @State private var envelope: [VolcaSample.WaveformRange] = []

    var body: some View {
        let values = envelope
        Canvas { context, size in
            let shape = Self.shape(values, in: size)
            if trimRange != 0...1 { Self.draw(shape, in: context, size: size, color: Theme.faint) }
            var kept = context
            kept.clip(to: Path(CGRect(x: size.width * trimRange.lowerBound, y: 0,
                                      width: size.width * (trimRange.upperBound - trimRange.lowerBound), height: size.height)))
            if trimRange != 0...1 { kept.fill(Path(CGRect(origin: .zero, size: size)), with: .style(Theme.bg)) }
            Self.draw(shape, in: kept, size: size, color: Theme.accent)
        }
        .frame(height: Theme.Layout.waveform)
        .overlay {
            if let playhead {
                GeometryReader { geometry in
                    Rectangle().fill(Theme.ink)
                        .frame(width: Theme.Stroke.rule, height: geometry.size.height)
                        .offset(x: max(0, min(geometry.size.width - Theme.Stroke.rule, geometry.size.width * playhead)))
                }.allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .onAppear { envelope = sample.waveformEnvelope(count: 900) }
        .onChange(of: sample) { _, updated in envelope = updated.waveformEnvelope(count: 900) }
        .accessibilityElement()
        .accessibilityLabel("Waveform of \(sample.name), \(String(format: "%.3f", sample.duration)) seconds")
    }

    private static func draw(_ shape: Path, in context: GraphicsContext, size: CGSize, color: Theme.Token) {
        var baseline = Path()
        baseline.move(to: CGPoint(x: 0, y: size.height / 2))
        baseline.addLine(to: CGPoint(x: size.width, y: size.height / 2))
        context.stroke(baseline, with: .style(color), lineWidth: Theme.Stroke.rule)
        context.fill(shape, with: .style(color))
    }

    fileprivate static func shape(_ values: [VolcaSample.WaveformRange], in size: CGSize) -> Path {
        var path = Path()
        guard let first = values.first, let last = values.last else { return path }
        let center = size.height / 2
        let spacing = size.width / CGFloat(values.count)
        func point(_ x: CGFloat, _ amplitude: Double) -> CGPoint { CGPoint(x: x, y: center - CGFloat(amplitude) * center) }
        path.move(to: point(0, max(0, first.maximum)))
        for index in values.indices { path.addLine(to: point((CGFloat(index) + 0.5) * spacing, max(0, values[index].maximum))) }
        path.addLine(to: point(size.width, max(0, last.maximum)))
        path.addLine(to: point(size.width, min(0, last.minimum)))
        for index in values.indices.reversed() { path.addLine(to: point((CGFloat(index) + 0.5) * spacing, min(0, values[index].minimum))) }
        path.addLine(to: point(0, min(0, first.minimum)))
        path.closeSubpath()
        return path
    }
}
