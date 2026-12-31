import SwiftUI
import UniformTypeIdentifiers
import VolcaCore

struct PatternLibraryView: View {
    @ObservedObject var connection: MIDIConnection
    @ObservedObject var player: AudioPreviewPlayer
    @State private var selection: Int? = 0
    @State private var partEditor: PartSelection?
    @State private var nameEditor: VolcaPattern?
    @State private var newPattern: NewPatternSelection?
    @State private var midiImport: MIDIImportSelection?
    @State private var readingMIDI = false
    @State private var confirmSend = false
    @State private var confirmDiscard = false
    @State private var error: String?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    private var palette: FacettePalette { .of(contrast == .increased ? .contrast : scheme == .dark ? .dark : .light) }
    private var library: VolcaLibrary { connection.library! }
    private var selected: VolcaPattern? { library.patterns.first { $0.id == selection } }
    private var canEdit: Bool { connection.canEditPatterns }

    private struct PartSelection: Identifiable {
        let pattern: VolcaPattern
        let part: Int
        let libraryDate: Date
        var id: String { "\(pattern.id)-\(part)" }
    }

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
        VStack(alignment: .leading, spacing: Facette.Space.s4) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    patternHeading
                    Spacer(minLength: Facette.Space.s3)
                    patternActions
                }
                VStack(alignment: .leading, spacing: Facette.Space.s2) {
                    patternHeading
                    patternActions
                }
            }
            if !connection.pendingPatterns.isEmpty {
                HStack {
                    Label("\(connection.pendingPatterns.count) staged pattern\(connection.pendingPatterns.count == 1 ? "" : "s")", systemImage: "circle.fill")
                        .foregroundStyle(Color(nsColor: palette.caution))
                    Spacer()
                    Button("Discard Pattern Changes…") { confirmDiscard = true }
                        .disabled(connection.isBusy || connection.isTransmittingSysEx || connection.fileOperation != nil)
                }
                .facetteType(Facette.Style.caption)
            }
            patternTransport
            Table(library.patterns, selection: $selection) {
                TableColumn("Pattern") { pattern in Text(String(format: "%02d", pattern.id + 1)).facetteType(Facette.Style.readout) }.width(55)
                TableColumn("Name") { pattern in Text(pattern.displayName).facetteType(Facette.Style.body).lineLimit(1).help(pattern.displayName) }
                TableColumn("Hits") { pattern in Text("\(pattern.hitCount)").facetteType(Facette.Style.readout).frame(maxWidth: .infinity, alignment: .trailing) }.width(45)
                TableColumn("Active steps") { pattern in Text("\(pattern.activeSteps.nonzeroBitCount)/16").facetteType(Facette.Style.readout).frame(maxWidth: .infinity, alignment: .trailing) }.width(80)
                TableColumn("Status") { pattern in
                    let uncertain = connection.uncertainPatterns.contains(pattern.id)
                    let staged = connection.pendingPatterns.contains(pattern.id)
                    Text(uncertain ? "Unverified" : staged ? "Staged" : connection.isUnsavedPattern(pattern) ? "Edited" : "Ready")
                        .facetteType(Facette.Style.caption)
                        .foregroundStyle(Color(nsColor: uncertain || staged ? palette.caution : palette.inkMuted))
                }.width(74)
            }
            .contextMenu(forSelectionType: Int.self) { ids in
                if let pattern = library.patterns.first(where: { ids.contains($0.id) }) {
                    Button("Play Pattern") { player.playPattern(pattern, samples: library.samples) }.disabled(pattern.activeSteps == 0)
                    Button("Export WAV…") { exportPattern(pattern) }
                        .disabled(!connection.canExportAudio)
                    Button("Export Part Stems…") { exportStems(pattern) }
                        .disabled(!connection.canExportAudio)
                    Button("Export MIDI Pattern & Parts…") { exportMIDI(pattern) }
                        .disabled(!connection.canExportMIDI)
                    Button("Import MIDI…") { beginMIDIImport(pattern) }
                        .disabled(!canEdit || readingMIDI)
                    Button("New Pattern Here…") { beginNewPattern(in: pattern) }
                        .disabled(!canEdit || readingMIDI)
                    Button("Rename Pattern…") { nameEditor = pattern }.disabled(!canEdit)
                    Button("Clear All Hits") { edit(pattern) { $0.clearHits() } }.disabled(!canEdit || pattern.hitCount == 0)
                    if connection.pendingPatterns.contains(pattern.id) {
                        Button("Discard Pattern Change") { connection.discardPatternChanges([pattern.id]) }.disabled(!canEdit)
                    }
                }
            } primaryAction: { ids in
                if let pattern = library.patterns.first(where: { ids.contains($0.id) }), pattern.activeSteps != 0 {
                    player.playPattern(pattern, samples: library.samples)
                }
            }
            .frame(minHeight: 85)
            .clipShape(RoundedRectangle(cornerRadius: Facette.Radius.md))
            .overlay(alignment: .top) { Rectangle().fill(Color(nsColor: palette.edge)).frame(height: Facette.Stroke.rule) }
            if let selected {
                PatternGrid(pattern: selected, samples: library.samples, palette: palette,
                            currentStep: player.playhead.target == .pattern(selected.id) ? player.playhead.step : nil,
                            editable: canEdit,
                            rename: { nameEditor = selected },
                            clearHits: { edit(selected) { $0.clearHits() } },
                            toggleStep: { step in edit(selected) { try $0.setActiveStep(step, enabled: !selected.isStepActive(step)) } },
                            toggleHit: { part, step in edit(selected) { try $0.setHit(part: part, step: step, enabled: !selected.tracks[part].hasHit(at: step)) } },
                            toggleMute: { part in edit(selected) { try $0.setFlag(.enabled, part: part, enabled: !selected.tracks[part].enabled) } },
                            editPart: { part in partEditor = PartSelection(pattern: selected, part: part, libraryDate: library.readAt) })
            } else {
                Text("Select a pattern to edit its sequence").facetteType(Facette.Style.body)
                    .foregroundStyle(Color(nsColor: palette.inkMuted))
                    .frame(maxWidth: .infinity, minHeight: 260)
            }
        }
        .padding(Facette.Space.s5)
        .onChange(of: selection) { _, _ in
            if let target = player.playhead.target, target != selected.map({ .pattern($0.id) }) { player.stop() }
        }
        .onChange(of: selected) { _, pattern in if let pattern { player.updatePattern(pattern, samples: library.samples) } }
        .sheet(item: $partEditor) { item in
            PatternPartEditor(pattern: item.pattern, part: item.part, samples: library.samples) { pattern in
                try connection.stagePattern(pattern, replacing: item.pattern, libraryDate: item.libraryDate)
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
        .alert("Send staged patterns to Volca?", isPresented: $confirmSend) {
            Button("Cancel", role: .cancel) {}
            Button("Send Patterns") { player.stop(); connection.transferPatterns() }
        } message: {
            Text("The following stored patterns will be replaced: \(connection.pendingPatterns.sorted().map { String(format: "%02d", $0 + 1) }.joined(separator: ", ")). Stop the Volca sequencer and keep USB and power connected. Each pattern is read back in full for verification." + (connection.pendingSamples.isEmpty ? "" : " You also have \(connection.pendingSamples.count) staged sample changes. Patterns use sample slot numbers. Send any required samples separately."))
        }
        .alert("Discard staged pattern changes?", isPresented: $confirmDiscard) {
            Button("Cancel", role: .cancel) {}
            Button("Discard Pattern Changes", role: .destructive) { player.stop(); connection.discardPatternChanges(connection.pendingPatterns) }
        } message: { Text("Restore the last downloaded or verified patterns in the local library.") }
        .alert("Pattern edit failed", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) { error = nil }
        } message: { Text(error ?? "") }
    }

    private var patternHeading: some View {
        VStack(alignment: .leading, spacing: Facette.Space.s1) {
            Text("Patterns").facetteType(Facette.Style.title)
            Text("\(library.patterns.count) stored sequences · 10 parts · 16 steps")
                .facetteType(Facette.Style.body).foregroundStyle(Color(nsColor: palette.inkMuted))
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private var patternActions: some View {
        HStack(spacing: Facette.Space.s2) {
            Button { beginNewPattern() } label: {
                Label("New Pattern…", systemImage: "plus")
            }
            .disabled(!canEdit || library.patterns.isEmpty || readingMIDI)
            .help("Create a blank pattern in a chosen Volca slot")
            Button {
                if let selected { beginMIDIImport(selected) }
            } label: {
                Label(readingMIDI ? "Reading MIDI…" : "Import MIDI…", systemImage: "square.and.arrow.down")
            }
            .disabled(!canEdit || selected == nil || readingMIDI)
            .help("Import editable MIDI notes into one or more Volca patterns")
            Menu {
                if let selected {
                    Button("Mix WAV…") { exportPattern(selected) }
                        .disabled(!connection.canExportAudio)
                    Button("Part Stems…") { exportStems(selected) }
                        .disabled(!connection.canExportAudio)
                    Divider()
                    Button("MIDI Pattern & Parts…") { exportMIDI(selected) }
                        .disabled(!connection.canExportMIDI)
                }
                Button("Batch MIDI Export…") { connection.exportLibraryMIDI(tempo: player.tempo) }
                    .disabled(!connection.canExportAllMIDI)
            } label: {
                Label("Export", systemImage: "square.and.arrow.up")
            }
            .disabled((!connection.canExportAudio && !connection.canExportMIDI) || (selected == nil && !connection.canExportAllMIDI))
            .help("Export pattern WAV mixes, part stems or editable MIDI files")
            Spacer(minLength: 0)
            if connection.requiresDeviceComparison {
                Button(action: connection.compareLocalLibrary) { Label("Compare with Volca", systemImage: "arrow.left.arrow.right") }
                    .buttonStyle(.borderedProminent).disabled(!connection.canCompareLocalLibrary)
                    .help("Read the connected device and stage pattern differences")
            } else {
                Button { confirmSend = true } label: { Label("Send Patterns", systemImage: "arrow.up.to.line") }
                    .buttonStyle(.borderedProminent).disabled(!connection.canTransferPatterns)
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private func beginNewPattern(in explicitDestination: VolcaPattern? = nil) {
        guard canEdit, !readingMIDI else { return }
        let snapshot = library
        let initialized = snapshot.patterns.filter { $0.hitCount == 0 && $0.name == "Init Pattern" }
        let destination = explicitDestination ?? initialized.first(where: { $0.id == selection }) ?? initialized.first ?? selected ?? snapshot.patterns.first
        guard let destination else { return }
        newPattern = NewPatternSelection(library: snapshot, destination: destination)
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

    private var patternTransport: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Facette.Space.s3) {
                transportControls
                Spacer(minLength: Facette.Space.s1)
                historyControls
                PreviewReverbMix(player: player, palette: palette)
                PreviewVolume(player: player, palette: palette)
            }
            VStack(alignment: .leading, spacing: Facette.Space.s2) {
                HStack(spacing: Facette.Space.s3) {
                    transportControls
                    Spacer()
                    historyControls
                }
                HStack(spacing: Facette.Space.s3) {
                    PreviewReverbMix(player: player, palette: palette)
                    Spacer()
                    PreviewVolume(player: player, palette: palette)
                }
            }
        }
        .padding(Facette.Space.s3)
        .background(Color(nsColor: palette.surface), in: RoundedRectangle(cornerRadius: Facette.Radius.md))
        .overlay(alignment: .top) { Rectangle().fill(Color(nsColor: palette.edge)).frame(height: Facette.Stroke.rule) }
    }

    private var transportControls: some View {
        HStack(spacing: Facette.Space.s3) {
            PreviewControls(player: player, target: selected.map { .pattern($0.id) }, title: "Play pattern", enabled: selected?.activeSteps != 0 && selected != nil) {
                if let selected { player.togglePattern(selected, samples: library.samples) }
            }
            Stepper(value: $player.tempo, in: 40...240) {
                Text("\(player.tempo) BPM").facetteType(Facette.Style.readout).monospacedDigit()
            }
            .fixedSize()
            .help("Preview tempo")
            .accessibilityLabel("Preview tempo")
            Toggle("Loop", isOn: $player.loopPattern).toggleStyle(.checkbox)
        }.fixedSize()
    }

    private var historyControls: some View {
        HStack(spacing: Facette.Space.s2) {
            Button { if let selected { connection.undoPattern(selected.id) } } label: { Image(systemName: "arrow.uturn.backward") }
                .disabled(selected.map { !connection.canUndoPattern($0.id) } ?? true)
                .help("Undo pattern edit").accessibilityLabel("Undo pattern edit")
                .keyboardShortcut("z", modifiers: .command)
            Button { if let selected { connection.redoPattern(selected.id) } } label: { Image(systemName: "arrow.uturn.forward") }
                .disabled(selected.map { !connection.canRedoPattern($0.id) } ?? true)
                .help("Redo pattern edit").accessibilityLabel("Redo pattern edit")
                .keyboardShortcut("z", modifiers: [.command, .shift])
        }.fixedSize()
    }
}

private struct PatternGrid: View {
    let pattern: VolcaPattern
    let samples: [VolcaSample]
    let palette: FacettePalette
    let currentStep: Int?
    let editable: Bool
    let rename: () -> Void
    let clearHits: () -> Void
    let toggleStep: (Int) -> Void
    let toggleHit: (Int, Int) -> Void
    let toggleMute: (Int) -> Void
    let editPart: (Int) -> Void
    private let rowLabelWidth: CGFloat = 148
    private let cellWidth: CGFloat = 21
    private let rowHeight: CGFloat = 20

    var body: some View {
        VStack(alignment: .leading, spacing: Facette.Space.s3) {
            HStack {
                Text("\(String(format: "%02d", pattern.id + 1)) · \(pattern.displayName)").facetteType(Facette.Style.heading).lineLimit(1)
                Button(action: rename) { Image(systemName: "pencil") }
                    .disabled(!editable).help("Rename pattern").accessibilityLabel("Rename pattern")
                Spacer()
                Text("\(pattern.activeSteps.nonzeroBitCount) active steps").facetteType(Facette.Style.caption).foregroundStyle(Color(nsColor: palette.inkMuted))
                Button("Clear Hits", action: clearHits).disabled(!editable || pattern.hitCount == 0)
                    .help("Clear the hit mask of all ten parts")
            }
            ScrollView([.horizontal, .vertical]) {
                VStack(alignment: .leading, spacing: Facette.Space.s1) {
                    HStack(spacing: Facette.Space.s1) {
                        Text("PART / SAMPLE").facetteType(Facette.Style.legend).foregroundStyle(Color(nsColor: palette.inkMuted))
                            .frame(width: rowLabelWidth, alignment: .leading)
                        ForEach(0..<16, id: \.self) { step in
                            Button { toggleStep(step) } label: {
                                Text(String(format: "%02d", step + 1)).facetteType(Facette.Style.micro)
                                    .foregroundStyle(Color(nsColor: currentStep == step ? palette.onSignal : pattern.isStepActive(step) ? palette.ink : palette.caution))
                                    .frame(width: cellWidth, height: rowHeight)
                                    .background(currentStep == step ? Color(nsColor: palette.signalFill) : Color(nsColor: pattern.isStepActive(step) ? palette.stone100 : palette.well), in: RoundedRectangle(cornerRadius: Facette.Radius.xs))
                            }
                            .buttonStyle(.plain).disabled(!editable)
                            .help(pattern.isStepActive(step) ? "Skip step \(step + 1) for every part" : "Enable step \(step + 1)")
                            .accessibilityLabel("Step \(step + 1), \(pattern.isStepActive(step) ? "active" : "skipped")")
                        }
                    }
                    ForEach(pattern.tracks) { track in
                        HStack(spacing: Facette.Space.s1) {
                            HStack(spacing: Facette.Space.s1_5) {
                                Text(String(format: "%02d", track.id + 1)).facetteType(Facette.Style.readout)
                                    .foregroundStyle(Color(nsColor: palette.inkMuted))
                                Button { toggleMute(track.id) } label: {
                                    Image(systemName: track.enabled ? "speaker.wave.1" : "speaker.slash")
                                        .foregroundStyle(Color(nsColor: track.enabled ? palette.ink : palette.inkMuted))
                                }
                                .buttonStyle(.plain).disabled(!editable)
                                .help(track.enabled ? "Mute part \(track.id + 1)" : "Unmute part \(track.id + 1)")
                                .accessibilityLabel("\(track.enabled ? "Mute" : "Unmute") part \(track.id + 1)")
                                let sample = samples[track.sampleIndex]
                                Button { editPart(track.id) } label: {
                                    HStack(spacing: Facette.Space.s1) {
                                        Text("\(String(format: "%03d", sample.id)) \(sample.name)").facetteType(Facette.Style.label).lineLimit(1)
                                        Spacer(minLength: 0)
                                        Image(systemName: "slider.horizontal.3").font(.system(size: 10))
                                    }
                                    .foregroundStyle(Color(nsColor: palette.ink))
                                }
                                .buttonStyle(.plain).disabled(!editable)
                                .help("Edit part \(track.id + 1) · \(sample.name)")
                                .accessibilityLabel("Edit part \(track.id + 1), sample \(sample.id), \(sample.name)")
                            }
                            .frame(width: rowLabelWidth, alignment: .leading)
                            ForEach(0..<16, id: \.self) { step in cell(track, step) }
                        }
                    }
                }
                .padding(Facette.Space.s1)
            }
            .frame(minHeight: 266, idealHeight: 266, maxHeight: 275)
            .background(Color(nsColor: palette.well), in: RoundedRectangle(cornerRadius: Facette.Radius.sm))
            HStack(spacing: Facette.Space.s3) {
                legend("Hit", color: palette.signal)
                legend("Off", color: palette.stone100)
                legend("Skipped / muted", color: palette.stone300)
                Spacer(minLength: 0)
                Text("Click step numbers to skip. Select a part to edit its sound.")
                    .lineLimit(1)
            }
            .facetteType(Facette.Style.caption).foregroundStyle(Color(nsColor: palette.inkMuted))
        }
        .padding(Facette.Space.s4)
        .background(Color(nsColor: palette.surface), in: RoundedRectangle(cornerRadius: Facette.Radius.md))
        .overlay(alignment: .top) { Rectangle().fill(Color(nsColor: palette.edge)).frame(height: Facette.Stroke.rule) }
    }

    private func cell(_ track: VolcaPattern.Track, _ step: Int) -> some View {
        let hit = track.hasHit(at: step)
        let plays = pattern.isStepActive(step) && track.enabled
        return Button { toggleHit(track.id, step) } label: {
            RoundedRectangle(cornerRadius: Facette.Radius.xs)
                .fill(Color(nsColor: currentStep == step ? palette.stone200 : palette.stone100))
                .overlay {
                    RoundedRectangle(cornerRadius: Facette.Radius.xs)
                        .strokeBorder(Color(nsColor: currentStep == step ? palette.signalText : step.isMultiple(of: 4) ? palette.edgeQuiet : palette.rule), lineWidth: currentStep == step ? Facette.Stroke.rule : Facette.Stroke.hairline)
                    if hit {
                        RoundedRectangle(cornerRadius: Facette.Radius.xs)
                            .fill(Color(nsColor: plays ? palette.signal : palette.stone300))
                            .frame(width: 10, height: 10)
                    }
                }
                .frame(width: cellWidth, height: rowHeight)
        }
        .buttonStyle(.plain).disabled(!editable)
        .help(hit ? "Remove hit" : "Add hit")
        .accessibilityLabel("Part \(track.id + 1), step \(step + 1), \(hit ? (plays ? "hit" : "skipped or muted hit") : "off")")
    }

    private func legend(_ title: String, color: NSColor) -> some View {
        HStack(spacing: Facette.Space.s1_5) {
            RoundedRectangle(cornerRadius: Facette.Radius.xs).fill(Color(nsColor: color)).frame(width: 10, height: 10)
            Text(title)
        }
    }
}
