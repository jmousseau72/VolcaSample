import SwiftUI
import UniformTypeIdentifiers
import VolcaCore

struct SampleLibraryView: View {
    @ObservedObject var connection: MIDIConnection
    @ObservedObject var player: AudioPreviewPlayer
    private var library: VolcaLibrary { connection.library! }
    @AppStorage("auditionOnSelection") private var auditionOnSelection = true
    @State private var selectionSetByView = false
    @State private var selection: Int?
    @State private var search = ""
    @State private var showEmpty = false
    @State private var importing = false
    @State private var importTarget: Int?
    @State private var conversionStatus: String?
    @State private var importSummary: String?
    @State private var dropTargeted = false
    @State private var editing: VolcaSample?
    @State private var confirmSend = false
    @State private var confirmDiscard = false
    @State private var error: String?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    private var palette: FacettePalette { .of(contrast == .increased ? .contrast : scheme == .dark ? .dark : .light) }
    private var visible: [VolcaSample] {
        library.samples.filter { sample in
            (showEmpty || !sample.isEmpty || connection.pendingSamples.contains(sample.id) || connection.isUnsavedSample(sample)) && (search.isEmpty || sample.name.localizedCaseInsensitiveContains(search) || String(format: "%03d", sample.id).contains(search))
        }
    }
    private var selected: VolcaSample? { selection.flatMap { id in visible.first { $0.id == id } } }
    private var converting: Bool { conversionStatus != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: Facette.Space.s4) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: Facette.Space.s1) {
                    Text("Samples").facetteType(Facette.Style.title)
                    Text("\(library.occupiedCount) occupied slots · 200 total · \(formatBytes(library.audioBytes)) PCM · \(library.downloadedAudioCount)/\(library.occupiedCount) audio available")
                        .facetteType(Facette.Style.body).foregroundStyle(Color(nsColor: palette.inkMuted))
                }
                Spacer()
                Button { beginImport(target: nil) } label: { Label("Import Audio…", systemImage: "square.and.arrow.down") }
                    .disabled(!canEdit || !library.samples.contains(where: \.isEmpty))
                    .help("Import audio files and automatically convert them to 31,250 Hz, 16-bit mono PCM")
                if connection.requiresDeviceComparison {
                    Button(action: connection.compareLocalLibrary) { Label("Compare with Volca", systemImage: "arrow.left.arrow.right") }
                        .buttonStyle(.borderedProminent)
                        .disabled(!connection.canCompareLocalLibrary || converting)
                        .help("Read the connected device and stage sample differences without replacing the local library")
                } else {
                    Button { confirmSend = true } label: { Label("Send to Volca", systemImage: "arrow.up.to.line") }
                        .buttonStyle(.borderedProminent)
                        .disabled(!connection.canTransfer || converting)
                }
            }
            importPanel
            if !connection.pendingSamples.isEmpty {
                HStack {
                    Label("\(connection.pendingSamples.count) staged change\(connection.pendingSamples.count == 1 ? "" : "s")", systemImage: "circle.fill")
                        .foregroundStyle(Color(nsColor: palette.caution))
                    Spacer()
                    Text("\(formatBytes(library.audioBytes)) / \(formatBytes(VolcaLibrary.writableAudioBytes))")
                        .facetteType(Facette.Style.readout)
                    if !connection.pendingSamples.isEmpty {
                        Button("Discard Changes…") { confirmDiscard = true }.disabled(connection.isBusy || connection.isTransmittingSysEx || converting)
                    }
                }
                .facetteType(Facette.Style.caption)
            }
            HStack(spacing: Facette.Space.s3) {
                TextField("Search samples or slot", text: $search).textFieldStyle(.roundedBorder).frame(maxWidth: 280)
                Spacer()
                Toggle("Audition on select", isOn: $auditionOnSelection).toggleStyle(.checkbox)
                Toggle("Show empty slots", isOn: $showEmpty).toggleStyle(.checkbox)
            }
            Table(visible, selection: $selection) {
                TableColumn("Slot") { sample in Text(String(format: "%03d", sample.id)).facetteType(Facette.Style.readout) }.width(42)
                TableColumn("Name") { sample in Text(sample.name).facetteType(Facette.Style.body).lineLimit(1).help(sample.name) }.width(min: 110, ideal: 135)
                TableColumn("Duration") { sample in metric(sample, String(format: "%.3f s", sample.duration)) }.width(76)
                TableColumn("Size") { sample in metric(sample, formatBytes(sample.audioByteCount)) }.width(65)
                TableColumn("Level") { sample in metric(sample, String(format: "%.0f%%", sample.levelPercent)) }.width(45)
                TableColumn("Speed") { sample in metric(sample, String(format: "%.2f×", sample.speedRatio)) }.width(48)
                TableColumn("Audio") { sample in
                    Text(connection.uncertainSamples.contains(sample.id) ? "Unverified" : connection.pendingSamples.contains(sample.id) ? "Staged" : connection.isUnsavedSample(sample) ? "Edited" : sample.isEmpty ? "—" : sample.hasAudio ? "Ready" : sample.audioError != nil ? "Incomplete" : "Pending")
                        .facetteType(Facette.Style.caption)
                        .foregroundStyle(Color(nsColor: sample.audioError != nil || connection.pendingSamples.contains(sample.id) ? palette.caution : palette.inkMuted))
                        .help(sample.audioError ?? "")
                }.width(75)
            }
            .contextMenu(forSelectionType: Int.self) { ids in
                if let sample = library.samples.first(where: { ids.contains($0.id) }) {
                    if sample.hasAudio {
                        Button("Audition Sample") { player.playSample(sample) }
                        Menu("Export WAV") { sampleExportActions(sample) }
                            .disabled(!connection.canExportAudio || converting)
                        Button("Edit Sample…") { beginEdit(sample) }.disabled(!canEdit)
                        Button("Clear Slot", role: .destructive) { clear(sample) }.disabled(!canEdit)
                    }
                    Button(sample.isEmpty ? "Import into Slot…" : "Replace Sample…") { beginImport(target: sample.id) }
                        .disabled(!canEdit || (!sample.isEmpty && !sample.hasAudio))
                    if connection.pendingSamples.contains(sample.id) {
                        Button("Discard Slot Change") { player.stop(); connection.discardSampleChanges([sample.id]) }.disabled(connection.isBusy || connection.isTransmittingSysEx || converting)
                    }
                }
            } primaryAction: { ids in
                if let sample = library.samples.first(where: { ids.contains($0.id) }), sample.hasAudio {
                    player.playSample(sample)
                }
            }
            .frame(minHeight: 150)
            .clipShape(RoundedRectangle(cornerRadius: Facette.Radius.md))
            .overlay(alignment: .top) { Rectangle().fill(Color(nsColor: palette.edge)).frame(height: Facette.Stroke.rule) }
            waveformPanel
        }
        .padding(Facette.Space.s5)
        .onAppear { selectFirst() }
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
        .alert("Send staged samples to Volca?", isPresented: $confirmSend) {
            Button("Cancel", role: .cancel) {}
            Button("Send to Volca") { player.stop(); connection.transferSamples() }
        } message: {
            Text("The following \(connection.pendingSamples.count) slots will be written to device memory: \(connection.pendingSamples.sorted().map { String(format: "%03d", $0) }.joined(separator: ", ")). Existing samples in those slots will be replaced or cleared. Stop the Volca sequencer and keep USB and power connected. Each write is read back for verification.")
        }
        .alert("Discard staged sample changes?", isPresented: $confirmDiscard) {
            Button("Cancel", role: .cancel) {}
            Button("Discard Changes", role: .destructive) { player.stop(); connection.discardSampleChanges(connection.pendingSamples) }
        } message: { Text("Restore the last downloaded or verified versions in the local library. Any unverified device write will require another read.") }
        .alert("Sample operation failed", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) { error = nil }
        } message: { Text(error ?? "") }
    }

    private var canEdit: Bool { connection.canEditSamples && !converting }

    private var importPanel: some View {
        HStack(spacing: Facette.Space.s3) {
            if converting {
                ProgressView().controlSize(.small)
            } else {
                Image(systemName: "waveform.badge.plus")
                    .foregroundStyle(Color(nsColor: palette.signalText))
            }
            VStack(alignment: .leading, spacing: Facette.Space.s1) {
                Text(conversionStatus ?? importSummary ?? "Drop audio files here to import")
                    .facetteType(Facette.Style.bodyStrong)
                    .lineLimit(1)
                Text("Automatic conversion to 31,250 Hz · 16-bit mono PCM")
                    .facetteType(Facette.Style.caption)
                    .foregroundStyle(Color(nsColor: palette.inkMuted))
            }
            Spacer()
            Text("\(library.samples.filter(\.isEmpty).count) free slots")
                .facetteType(Facette.Style.readout)
                .foregroundStyle(Color(nsColor: palette.inkMuted))
        }
        .padding(Facette.Space.s3)
        .background(Color(nsColor: dropTargeted && canEdit ? palette.well : palette.surface), in: RoundedRectangle(cornerRadius: Facette.Radius.sm))
        .overlay {
            RoundedRectangle(cornerRadius: Facette.Radius.sm)
                .strokeBorder(Color(nsColor: dropTargeted && canEdit ? palette.signal : palette.rule), style: StrokeStyle(lineWidth: Facette.Stroke.hairline, dash: [5, 4]))
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard canEdit, !urls.isEmpty, urls.allSatisfy(\.isFileURL) else { return false }
            player.stop()
            importFiles(urls, target: nil)
            return true
        } isTargeted: { targeted in dropTargeted = targeted }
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
        importSummary = nil
        conversionStatus = "Preparing \(jobs.count) audio file\(jobs.count == 1 ? "" : "s")…"
        Task {
            defer { conversionStatus = nil }
            do {
                var samples: [VolcaSample] = []
                var usedBytes = 0
                for (index, job) in jobs.enumerated() {
                    let (url, slot) = job
                    conversionStatus = "Converting \(index + 1) of \(jobs.count) · \(url.lastPathComponent)"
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
                importSummary = "Imported \(samples.count) sample\(samples.count == 1 ? "" : "s") · \(formatBytes(usedBytes)) PCM"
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

    private func metric(_ sample: VolcaSample, _ value: String) -> some View {
        Text(sample.isEmpty ? "—" : value).facetteType(Facette.Style.readout).frame(maxWidth: .infinity, alignment: .trailing)
    }

    @ViewBuilder
    private func sampleExportActions(_ sample: VolcaSample) -> some View {
        Button("Preview (level and speed)…") { connection.exportSample(sample, mode: .preview) }
        Button("Source PCM…") { connection.exportSample(sample, mode: .source) }
    }

    private var waveformPanel: some View {
        VStack(alignment: .leading, spacing: Facette.Space.s3) {
            HStack {
                Text(selected.map { "\(String(format: "%03d", $0.id)) · \($0.name)" } ?? "Waveform").facetteType(Facette.Style.heading).lineLimit(1)
                Spacer()
                if let selected {
                    Button("Edit…") { beginEdit(selected) }.disabled(!canEdit || !selected.hasAudio)
                    Button(selected.isEmpty ? "Import here…" : "Replace…") { beginImport(target: selected.id) }
                        .disabled(!canEdit || (!selected.isEmpty && !selected.hasAudio))
                }
                if let selected, !selected.isEmpty { Text("31,250 Hz · 16-bit mono").facetteType(Facette.Style.readout).foregroundStyle(Color(nsColor: palette.inkMuted)) }
            }
            if let selected, selected.hasAudio {
                SampleWaveform(sample: selected, palette: palette, playhead: currentPreview?.fraction).id(selected.id)
            } else {
                Text(selected?.audioError ?? (selected?.isEmpty == false ? "Audio is waiting to be downloaded" : "No audio in the selected slot")).facetteType(Facette.Style.body)
                    .foregroundStyle(Color(nsColor: palette.inkMuted))
                    .frame(maxWidth: .infinity, minHeight: 105)
            }
            HStack(spacing: Facette.Space.s3) {
                PreviewControls(player: player, target: selectedTarget, title: "Play sample", enabled: selected?.hasAudio == true) {
                    if let selected { player.toggleSample(selected) }
                }
                Text(String(format: "%.3f / %.3f s", currentPreview?.elapsed ?? 0, selected?.duration ?? 0))
                    .facetteType(Facette.Style.readout)
                    .foregroundStyle(Color(nsColor: palette.inkMuted))
                    .monospacedDigit()
                Spacer()
                if let selected {
                    Menu {
                        sampleExportActions(selected)
                    } label: {
                        Label("Export WAV", systemImage: "square.and.arrow.up")
                    }
                    .fixedSize()
                    .disabled(!selected.hasAudio || !connection.canExportAudio || converting)
                    .help("Export the sample preview or its original-format PCM as a WAV file")
                }
                PreviewVolume(player: player, palette: palette)
            }
        }
        .padding(Facette.Space.s4)
        .background(Color(nsColor: palette.surface), in: RoundedRectangle(cornerRadius: Facette.Radius.md))
        .overlay(alignment: .top) { Rectangle().fill(Color(nsColor: palette.edge)).frame(height: Facette.Stroke.rule) }
    }
}

struct SampleWaveform: View {
    let sample: VolcaSample
    let palette: FacettePalette
    let playhead: Double?
    var trimRange: ClosedRange<Double>? = nil
    @State private var envelope: [VolcaSample.WaveformRange] = []
    private var displayedDuration: Double {
        trimRange == nil ? sample.duration : Double(sample.header.frameCount) / VolcaSample.sampleRate
    }

    var body: some View {
        VStack(spacing: Facette.Space.s1) {
            let values = envelope
            Canvas { context, size in
                let center = size.height / 2
                let scale = center - 5
                var baseline = Path()
                baseline.move(to: CGPoint(x: 0, y: center))
                baseline.addLine(to: CGPoint(x: size.width, y: center))
                context.stroke(baseline, with: .color(Color(nsColor: palette.rule)), lineWidth: Facette.Stroke.hairline)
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
                let color = Color(nsColor: palette.ink)
                context.fill(path, with: .color(color))
            }
            .frame(height: 105)
            .background(Color(nsColor: palette.well), in: RoundedRectangle(cornerRadius: Facette.Radius.sm))
            .overlay {
                if let trimRange {
                    GeometryReader { geometry in
                        let width = geometry.size.width
                        ZStack(alignment: .leading) {
                            Rectangle().fill(Color(nsColor: palette.ground).opacity(0.7)).frame(width: width * trimRange.lowerBound)
                            Rectangle().fill(Color(nsColor: palette.ground).opacity(0.7)).frame(width: width * (1 - trimRange.upperBound)).offset(x: width * trimRange.upperBound)
                            Rectangle().fill(Color(nsColor: palette.signal)).frame(width: 2).offset(x: min(width - 2, width * trimRange.lowerBound))
                            Rectangle().fill(Color(nsColor: palette.signal)).frame(width: 2).offset(x: min(width - 2, width * trimRange.upperBound))
                        }
                    }.allowsHitTesting(false).accessibilityHidden(true)
                }
                if let playhead {
                    GeometryReader { geometry in
                        Rectangle().fill(Color(nsColor: palette.signal))
                            .frame(width: Facette.Stroke.rule, height: geometry.size.height)
                            .offset(x: max(0, min(geometry.size.width - Facette.Stroke.rule, geometry.size.width * playhead)))
                    }.allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .onAppear { envelope = sample.waveformEnvelope(count: 900) }
            .onChange(of: sample) { _, updated in envelope = updated.waveformEnvelope(count: 900) }
            .accessibilityLabel("Waveform of \(sample.name), \(String(format: "%.3f", displayedDuration)) seconds")
            HStack {
                Text("0.000 s")
                Spacer()
                Text(String(format: "%.3f s", displayedDuration))
            }.facetteType(Facette.Style.readout).foregroundStyle(Color(nsColor: palette.inkMuted))
        }
    }
}
