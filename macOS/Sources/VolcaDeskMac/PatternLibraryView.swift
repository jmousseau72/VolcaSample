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
        VStack(alignment: .leading, spacing: Theme.Space.x16) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    patternHeading
                    Spacer(minLength: Theme.Space.x12)
                    patternActions
                }
                VStack(alignment: .leading, spacing: Theme.Space.x8) {
                    patternHeading
                    patternActions
                }
            }
            if !connection.pendingPatterns.isEmpty {
                HStack {
                    Label("\(connection.pendingPatterns.count) staged pattern\(connection.pendingPatterns.count == 1 ? "" : "s")", systemImage: "circle.fill")
                        .foregroundStyle(Theme.ink)
                    Spacer()
                    Button("Discard Pattern Changes…") { confirmDiscard = true }
                        .disabled(connection.isBusy || connection.isTransmittingSysEx || connection.fileOperation != nil)
                }
                .themeText(Theme.Text.small)
            }
            patternTransport
            Table(library.patterns, selection: $selection) {
                TableColumn("Pattern") { pattern in Text(String(format: "%02d", pattern.id + 1)).themeText(Theme.Text.readout) }.width(55)
                TableColumn("Name") { pattern in Text(pattern.displayName).themeText(Theme.Text.body).lineLimit(1).help(pattern.displayName) }
                TableColumn("Hits") { pattern in Text("\(pattern.hitCount)").themeText(Theme.Text.readout).frame(maxWidth: .infinity, alignment: .trailing) }.width(45)
                TableColumn("Active steps") { pattern in Text("\(pattern.activeSteps.nonzeroBitCount)/16").themeText(Theme.Text.readout).frame(maxWidth: .infinity, alignment: .trailing) }.width(80)
                TableColumn("Status") { pattern in
                    let uncertain = connection.uncertainPatterns.contains(pattern.id)
                    let staged = connection.pendingPatterns.contains(pattern.id)
                    Text(uncertain ? "Unverified" : staged ? "Staged" : connection.isUnsavedPattern(pattern) ? "Edited" : "Ready")
                        .themeText(Theme.Text.small)
                        .foregroundStyle(uncertain || staged ? Theme.ink : Theme.muted)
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
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.pad))
            .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: Theme.Stroke.rule) }
            if let selected {
                PatternGrid(pattern: selected, samples: library.samples,
                            currentStep: player.playhead.target == .pattern(selected.id) ? player.playhead.step : nil,
                            editable: canEdit,
                            rename: { nameEditor = selected },
                            clearHits: { edit(selected) { $0.clearHits() } },
                            toggleStep: { step in edit(selected) { try $0.setActiveStep(step, enabled: !selected.isStepActive(step)) } },
                            toggleHit: { part, step in edit(selected) { try $0.setHit(part: part, step: step, enabled: !selected.tracks[part].hasHit(at: step)) } },
                            toggleMute: { part in edit(selected) { try $0.setFlag(.enabled, part: part, enabled: !selected.tracks[part].enabled) } },
                            editPart: { part in partEditor = PartSelection(pattern: selected, part: part, libraryDate: library.readAt) })
            } else {
                Text("Select a pattern to edit its sequence").themeText(Theme.Text.body)
                    .foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, minHeight: 260)
            }
        }
        .padding(Theme.Space.x24)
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
        VStack(alignment: .leading, spacing: Theme.Space.x4) {
            Text("Patterns").themeText(Theme.Text.titleSmall)
            Text("\(library.patterns.count) stored sequences · 10 parts · 16 steps")
                .themeText(Theme.Text.body).foregroundStyle(Theme.muted)
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private var patternActions: some View {
        HStack(spacing: Theme.Space.x8) {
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
                    .buttonStyle(.filled).disabled(!connection.canCompareLocalLibrary)
                    .help("Read the connected device and stage pattern differences")
            } else {
                Button { confirmSend = true } label: { Label("Send Patterns", systemImage: "arrow.up.to.line") }
                    .buttonStyle(.filled).disabled(!connection.canTransferPatterns)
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
            HStack(spacing: Theme.Space.x12) {
                transportControls
                Spacer(minLength: Theme.Space.x4)
                historyControls
                PreviewReverbMix(player: player)
                PreviewVolume(player: player)
            }
            VStack(alignment: .leading, spacing: Theme.Space.x8) {
                HStack(spacing: Theme.Space.x12) {
                    transportControls
                    Spacer()
                    historyControls
                }
                HStack(spacing: Theme.Space.x12) {
                    PreviewReverbMix(player: player)
                    Spacer()
                    PreviewVolume(player: player)
                }
            }
        }
        .padding(Theme.Space.x12)
        .background(Theme.fill, in: RoundedRectangle(cornerRadius: Theme.Radius.pad))
        .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: Theme.Stroke.rule) }
    }

    private var transportControls: some View {
        HStack(spacing: Theme.Space.x12) {
            PreviewControls(player: player, target: selected.map { .pattern($0.id) }, title: "Play pattern", enabled: selected?.activeSteps != 0 && selected != nil) {
                if let selected { player.togglePattern(selected, samples: library.samples) }
            }
            Stepper(value: $player.tempo, in: 40...240) {
                Text("\(player.tempo) BPM").themeText(Theme.Text.readout).monospacedDigit()
            }
            .fixedSize()
            .help("Preview tempo")
            .accessibilityLabel("Preview tempo")
            Toggle("Loop", isOn: $player.loopPattern).toggleStyle(.checkbox)
        }.fixedSize()
    }

    private var historyControls: some View {
        HStack(spacing: Theme.Space.x8) {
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
        VStack(alignment: .leading, spacing: Theme.Space.x12) {
            HStack {
                Text("\(String(format: "%02d", pattern.id + 1)) · \(pattern.displayName)").themeText(Theme.Text.bodyStrong).lineLimit(1)
                Button(action: rename) { Image(systemName: "pencil") }
                    .disabled(!editable).help("Rename pattern").accessibilityLabel("Rename pattern")
                Spacer()
                Text("\(pattern.activeSteps.nonzeroBitCount) active steps").themeText(Theme.Text.small).foregroundStyle(Theme.muted)
                Button("Clear Hits", action: clearHits).disabled(!editable || pattern.hitCount == 0)
                    .help("Clear the hit mask of all ten parts")
            }
            ScrollView([.horizontal, .vertical]) {
                VStack(alignment: .leading, spacing: Theme.Space.x4) {
                    HStack(spacing: Theme.Space.x4) {
                        Text("Part").themeText(Theme.Text.small).foregroundStyle(Theme.muted)
                            .frame(width: rowLabelWidth, alignment: .leading)
                        ForEach(0..<16, id: \.self) { step in
                            Button { toggleStep(step) } label: {
                                Text(String(format: "%02d", step + 1)).themeText(Theme.Text.step)
                                    .foregroundStyle(currentStep == step ? Theme.bg : pattern.isStepActive(step) ? Theme.ink : Theme.faint)
                                    .frame(width: cellWidth, height: rowHeight)
                                    .background(currentStep == step ? Theme.ink : (pattern.isStepActive(step) ? Theme.fill : Theme.bg), in: RoundedRectangle(cornerRadius: Theme.Radius.pad))
                            }
                            .buttonStyle(.plain).disabled(!editable)
                            .help(pattern.isStepActive(step) ? "Skip step \(step + 1) for every part" : "Enable step \(step + 1)")
                            .accessibilityLabel("Step \(step + 1), \(pattern.isStepActive(step) ? "active" : "skipped")")
                        }
                    }
                    ForEach(pattern.tracks) { track in
                        HStack(spacing: Theme.Space.x4) {
                            HStack(spacing: Theme.Space.x8) {
                                Text(String(format: "%02d", track.id + 1)).themeText(Theme.Text.readout)
                                    .foregroundStyle(Theme.muted)
                                Button { toggleMute(track.id) } label: {
                                    Image(systemName: track.enabled ? "speaker.wave.1" : "speaker.slash")
                                        .foregroundStyle(track.enabled ? Theme.ink : Theme.muted)
                                }
                                .buttonStyle(.plain).disabled(!editable)
                                .help(track.enabled ? "Mute part \(track.id + 1)" : "Unmute part \(track.id + 1)")
                                .accessibilityLabel("\(track.enabled ? "Mute" : "Unmute") part \(track.id + 1)")
                                let sample = samples[track.sampleIndex]
                                Button { editPart(track.id) } label: {
                                    HStack(spacing: Theme.Space.x4) {
                                        Text("\(String(format: "%03d", sample.id)) \(sample.name)").themeText(Theme.Text.bodyStrong).lineLimit(1)
                                        Spacer(minLength: 0)
                                        Image(systemName: "slider.horizontal.3").font(Theme.Text.small.font).imageScale(.small)
                                    }
                                    .foregroundStyle(Theme.ink)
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
                .padding(Theme.Space.x4)
            }
            .frame(minHeight: 266, idealHeight: 266, maxHeight: 275)
            .background(Theme.bg, in: RoundedRectangle(cornerRadius: Theme.Radius.pad))
            HStack(spacing: Theme.Space.x12) {
                legend("Hit", color: Theme.accent)
                legend("Off", color: Theme.dot)
                legend("Skipped / muted", color: Theme.faint)
                Spacer(minLength: 0)
                Text("Click step numbers to skip. Select a part to edit its sound.")
                    .lineLimit(1)
            }
            .themeText(Theme.Text.small).foregroundStyle(Theme.muted)
        }
        .padding(Theme.Space.x16)
        .background(Theme.fill, in: RoundedRectangle(cornerRadius: Theme.Radius.pad))
        .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: Theme.Stroke.rule) }
    }

    private func cell(_ track: VolcaPattern.Track, _ step: Int) -> some View {
        let hit = track.hasHit(at: step)
        let plays = pattern.isStepActive(step) && track.enabled
        return Button { toggleHit(track.id, step) } label: {
            RoundedRectangle(cornerRadius: Theme.Radius.pad)
                .fill(currentStep == step ? Theme.dot : Theme.fill)
                .overlay {
                    RoundedRectangle(cornerRadius: Theme.Radius.pad)
                        .strokeBorder(currentStep == step ? Theme.ink : step.isMultiple(of: 4) ? Theme.faint : Theme.line, lineWidth: currentStep == step ? Theme.Stroke.strong : Theme.Stroke.rule)
                    if hit {
                        RoundedRectangle(cornerRadius: Theme.Radius.pad)
                            .fill(plays ? Theme.accent : Theme.faint)
                            .frame(width: 10, height: 10)
                    }
                }
                .frame(width: cellWidth, height: rowHeight)
        }
        .buttonStyle(.plain).disabled(!editable)
        .help(hit ? "Remove hit" : "Add hit")
        .accessibilityLabel("Part \(track.id + 1), step \(step + 1), \(hit ? (plays ? "hit" : "skipped or muted hit") : "off")")
    }

    private func legend(_ title: String, color: Color) -> some View {
        HStack(spacing: Theme.Space.x8) {
            RoundedRectangle(cornerRadius: Theme.Radius.pad).fill(color).frame(width: 10, height: 10)
            Text(title)
        }
    }
}
