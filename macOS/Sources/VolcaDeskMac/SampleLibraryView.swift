import SwiftUI
import UniformTypeIdentifiers
import VolcaCore

struct SampleLibraryView: View {
    @ObservedObject var connection: MIDIConnection
    @ObservedObject var player: AudioPreviewPlayer
    private var library: VolcaLibrary { connection.library! }
    @AppStorage("auditionOnSelection") private var auditionOnSelection = true
    @State private var selectionSetByView = false
    @ObservedObject var workspace: WorkspaceState
    private var selection: Int? { get { workspace.sampleID } nonmutating set { workspace.sampleID = newValue } }
    @State private var search = ""
    @AppStorage("showEmptySlots") private var showEmpty = false
    @State private var importing = false
    @State private var importTarget: Int?
    @State private var dropTargeted = false
    @State private var editing: VolcaSample?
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
                player.playSample(selected)
            } else if let target = player.playhead.target, target != selected.map({ .sample($0.id) }) {
                player.stop()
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
                do { try connection.stageSamples([updated], replacing: [sample.id: sample], libraryDate: libraryDate); player.stop(); editing = nil }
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
            RoundPlayButton(isPlaying: currentPreview?.state == .playing, label: "Play sample") {
                if let selected { player.toggleSample(selected) }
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
            SampleWaveform(sample: selected, playhead: currentPreview?.fraction, showsTimes: false).id(selected.id)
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
        let showsDrop = dropTargeted && canEdit
        let samples = visible
        let longest = library.samples.map(\.duration).max() ?? 0
        return VStack(spacing: 0) {
            HStack(spacing: Theme.Space.x16) {
                searchField
                Spacer(minLength: 0)
                Text(showsDrop ? "Drop to import · \(freeSlots) free" : "\(library.occupiedCount) of \(library.samples.count) slots · \(freeSlots) free")
                    .themeText(Theme.Text.small).foregroundStyle(showsDrop ? Theme.ink : Theme.soft)
                    .lineLimit(1).fixedSize()
                Button("Import audio") { beginImport(target: nil) }
                    .buttonStyle(TextButtonStyle(color: Theme.ink, role: Theme.Text.smallStrong))
                    .disabled(!canEdit || freeSlots == 0)
                    .help("Import audio files into the free slots. You can also drop them on this list")
            }
            .frame(height: Theme.Layout.headerRow)
            LaneRule()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(samples) { sample in
                            SampleLane(sample: sample, longest: longest, state: state(sample), isSelected: sample.id == selection) {
                                selection = sample.id
                                focus = .lanes
                            } play: { if sample.hasAudio { player.playSample(sample) } }
                                .contextMenu { laneMenu(sample) }
                                .id(sample.id)
                        }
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
                .onChange(of: selection) { _, id in if let id { proxy.scrollTo(id) } }
                .accessibilityLabel("Samples")
            }
        }
        .contentShape(Rectangle())
        .overlay {
            if showsDrop { Rectangle().strokeBorder(Theme.ink, lineWidth: Theme.Stroke.rule).padding(-Theme.Space.x8) }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard canEdit, !urls.isEmpty, urls.allSatisfy(\.isFileURL) else { return false }
            player.stop()
            importFiles(urls, target: nil)
            return true
        } isTargeted: { targeted in dropTargeted = targeted }
    }

    private var searchField: some View {
        TextField("Search samples or slot", text: $search, prompt: Text("Search samples or slot").foregroundStyle(Theme.soft))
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
            Button("Audition Sample") { player.playSample(sample) }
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
            Button("Discard Slot Change") { player.stop(); connection.discardSampleChanges([sample.id]) }
                .disabled(connection.isBusy || connection.isTransmittingSysEx || converting)
        }
    }

    private func beginImport(target: Int?) {
        player.stop()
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
                workspace.importSummary = "Imported \(samples.count) sample\(samples.count == 1 ? "" : "s") · \(formatBytes(usedBytes)) PCM"
                search = ""
                if selection != samples.first?.id {
                    selectionSetByView = true
                    selection = samples.first?.id
                }
            } catch { self.error = error.localizedDescription }
        }
    }

    private func beginEdit(_ sample: VolcaSample) { player.stop(); editing = sample }

    private func clear(_ sample: VolcaSample) {
        player.stop()
        do { try connection.stageSamples([.empty(slot: sample.id)], replacing: [sample.id: sample]) }
        catch { self.error = error.localizedDescription }
    }

    private func selectFirst() {
        guard selected == nil, selection != visible.first?.id else { return }
        selectionSetByView = true
        player.stop()
        selection = visible.first?.id
    }

    private var selectedTarget: PreviewTarget? { selected.map { .sample($0.id) } }
    private var currentPreview: PreviewPlayhead? {
        guard let selectedTarget, player.playhead.target == selectedTarget else { return nil }
        return player.playhead
    }

}

/// One slot: its name, a line as long as its sound, and its duration.
private struct SampleLane: View {
    let sample: VolcaSample
    let longest: Double
    let state: String?
    let isSelected: Bool
    let select: () -> Void
    let play: () -> Void
    @State private var isHovered = false

    private var textColor: Color { sample.isEmpty && !isSelected ? Theme.faint : isSelected || isHovered ? Theme.ink : Theme.muted }
    private var showsLevel: Bool { sample.hasAudio && String(format: "%.0f", sample.levelPercent) != "100" }
    private var showsSpeed: Bool { sample.hasAudio && String(format: "%.2f", sample.speedRatio) != "1.00" }

    var body: some View {
        Button(action: select) {
            HStack(spacing: 0) {
                HStack(spacing: 0) {
                    Text(String(format: "%03d", sample.id)).themeText(Theme.Text.readout).foregroundStyle(Theme.soft)
                        .frame(width: Theme.Layout.slotNumber, alignment: .leading)
                    Text(sample.isEmpty ? "Empty" : sample.name)
                        .themeText(isSelected ? Theme.Text.bodyStrong : Theme.Text.body)
                        .lineLimit(1).help(sample.name)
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
        .simultaneousGesture(TapGesture(count: 2).onEnded(play))
        .accessibilityLabel("Slot \(sample.id), \(sample.isEmpty ? "empty" : sample.name)")
        .accessibilityValue(accessibilityValue)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityAction(named: "Audition", play)
    }

    private var accessibilityValue: String {
        if sample.isEmpty { return state ?? "" }
        return [String(format: "%.3f seconds", sample.duration), sample.hasAudio ? nil : "No audio",
                showsLevel ? String(format: "level %.0f percent", sample.levelPercent) : nil,
                showsSpeed ? String(format: "speed %.2f", sample.speedRatio) : nil, state]
            .compactMap { $0 }.joined(separator: ", ")
    }

    private var durationLine: some View {
        let dot = isSelected ? Theme.Layout.selectedDurationDot : Theme.Layout.durationDot
        let color = isSelected ? Theme.accent : Theme.faint
        return GeometryReader { geometry in
            // Dots of both sizes end on the same centre.
            let travel = geometry.size.width - Theme.Layout.selectedDurationDot / 2
            let end = longest > 0 ? travel * CGFloat(sample.duration / longest) : 0
            ZStack(alignment: .leading) {
                Rectangle().fill(color).frame(width: end, height: isSelected ? Theme.Stroke.strong : Theme.Stroke.rule)
                Circle().fill(color).frame(width: dot, height: dot).offset(x: end - dot / 2)
            }
            .frame(maxHeight: .infinity)
        }
        .accessibilityHidden(true)
    }
}

struct SampleWaveform: View {
    let sample: VolcaSample
    let playhead: Double?
    var trimRange: ClosedRange<Double>? = nil
    var showsTimes = true
    @State private var envelope: [VolcaSample.WaveformRange] = []
    private var displayedDuration: Double {
        trimRange == nil ? sample.duration : Double(sample.header.frameCount) / VolcaSample.sampleRate
    }

    var body: some View {
        VStack(spacing: Theme.Space.x4) {
            let values = envelope
            Canvas { context, size in
                let center = size.height / 2
                let scale = center
                var baseline = Path()
                baseline.move(to: CGPoint(x: 0, y: center))
                baseline.addLine(to: CGPoint(x: size.width, y: center))
                context.stroke(baseline, with: .color(Theme.ink), lineWidth: Theme.Stroke.rule)
                guard !values.isEmpty else { return }

                let spacing = size.width / CGFloat(values.count)
                func point(_ index: Int, amplitude: Double) -> CGPoint {
                    CGPoint(x: (CGFloat(index) + 0.5) * spacing, y: center - CGFloat(amplitude) * scale)
                }
                var path = Path()
                path.move(to: CGPoint(x: 0, y: center - CGFloat(max(0, values[0].maximum)) * scale))
                for index in values.indices {
                    path.addLine(to: point(index, amplitude: max(0, values[index].maximum)))
                }
                path.addLine(to: CGPoint(x: size.width, y: center - CGFloat(max(0, values[values.count - 1].maximum)) * scale))
                path.addLine(to: CGPoint(x: size.width, y: center - CGFloat(min(0, values[values.count - 1].minimum)) * scale))
                for index in values.indices.reversed() {
                    path.addLine(to: point(index, amplitude: min(0, values[index].minimum)))
                }
                path.addLine(to: CGPoint(x: 0, y: center - CGFloat(min(0, values[0].minimum)) * scale))
                path.closeSubpath()
                let color = Theme.ink
                context.fill(path, with: .color(color))
            }
            .frame(height: Theme.Layout.waveform)
            .overlay {
                if let trimRange {
                    GeometryReader { geometry in
                        let width = geometry.size.width
                        ZStack(alignment: .leading) {
                            Rectangle().fill(Theme.bg.opacity(Theme.Opacity.trimmed)).frame(width: width * trimRange.lowerBound)
                            Rectangle().fill(Theme.bg.opacity(Theme.Opacity.trimmed)).frame(width: width * (1 - trimRange.upperBound)).offset(x: width * trimRange.upperBound)
                            Rectangle().fill(Theme.accent).frame(width: Theme.Stroke.rule).offset(x: min(width - Theme.Stroke.rule, width * trimRange.lowerBound))
                            Rectangle().fill(Theme.accent).frame(width: Theme.Stroke.rule).offset(x: min(width - Theme.Stroke.rule, width * trimRange.upperBound))
                        }
                    }.allowsHitTesting(false).accessibilityHidden(true)
                }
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
            .accessibilityLabel("Waveform of \(sample.name), \(String(format: "%.3f", displayedDuration)) seconds")
            if showsTimes {
                HStack {
                    Text("0.000 s")
                    Spacer()
                    Text(String(format: "%.3f s", displayedDuration))
                }.themeText(Theme.Text.readout).foregroundStyle(Theme.muted)
            }
        }
    }
}
