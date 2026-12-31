import SwiftUI
import VolcaCore

struct MIDIPatternImportView: View {
    let sequence: MIDIImportSequence
    let library: VolcaLibrary
    let apply: (MIDIPatternImport.Conversion, [VolcaPattern], Int?) throws -> Void
    @State private var grid: MIDIPatternImport
    @State private var assignments: [MIDIPatternImport.Assignment]
    @State private var destination: Int
    @State private var firstSection = 0
    @State private var sectionQuantity = 1
    @State private var manuallyMapped = false
    @State private var useMIDITempo = true
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss

    init(sequence: MIDIImportSequence, library: VolcaLibrary, destination: VolcaPattern,
         apply: @escaping (MIDIPatternImport.Conversion, [VolcaPattern], Int?) throws -> Void) {
        self.sequence = sequence
        self.library = library
        self.apply = apply
        let grid = MIDIPatternImport(sequence: sequence, mapping: MIDIPatternImport.suggestedMapping(for: sequence), timing: .preserve)
        _grid = State(initialValue: grid)
        _destination = State(initialValue: destination.id)
        _assignments = State(initialValue: grid.defaultAssignments(template: destination, samples: library.samples, sections: 0..<1))
    }

    private var samples: [VolcaSample] { library.samples.filter { !$0.isEmpty } }
    private var template: VolcaPattern { library.patterns.first { $0.id == destination }! }
    private var sectionRange: Range<Int> { firstSection..<(firstSection + sectionQuantity) }
    private var targets: [VolcaPattern] {
        (destination..<(destination + sectionQuantity)).compactMap { id in library.patterns.first { $0.id == id } }
    }
    private var maximumSections: Int {
        let available = (destination..<16).prefix { id in library.patterns.contains { $0.id == id } }.count
        return max(1, min(grid.sectionCount - firstSection, available))
    }
    private var candidate: Result<MIDIPatternImport.Conversion, Error> {
        Result { try grid.convert(sections: sectionRange, targets: targets, assignments: assignments, samples: library.samples) }
    }

    var body: some View {
        let conversion = candidate
        VStack(alignment: .leading, spacing: Theme.Space.x16) {
            VStack(alignment: .leading, spacing: Theme.Space.x4) {
                Text("Import MIDI").themeText(Theme.Text.titleSmall)
                Text("\(sequence.name) · \(sequence.notes.count) note triggers · \(grid.sectionCount) section\(grid.sectionCount == 1 ? "" : "s")")
                    .themeText(Theme.Text.body).foregroundStyle(Theme.muted).lineLimit(1)
            }
            importControls
            mappingTable
            conversionStatus(conversion)
            HStack {
                if let tempo = sequence.initialTempo {
                    Toggle("Use \(max(40, min(240, tempo))) BPM for preview", isOn: $useMIDITempo)
                        .toggleStyle(.checkbox)
                }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(sectionQuantity == 1 ? "Stage Pattern" : "Stage \(sectionQuantity) Patterns") {
                    do {
                        let result = try conversion.get()
                        let tempo = useMIDITempo ? sequence.initialTempo.map { max(40, min(240, $0)) } : nil
                        try apply(result, targets, tempo)
                        dismiss()
                    } catch { self.error = error.localizedDescription }
                }
                .disabled(!canStage(conversion))
                .buttonStyle(.filled).keyboardShortcut(.defaultAction)
            }
        }
        .padding(Theme.Space.x24)
        .frame(width: 950)
        .themeGround()
        .onChange(of: destination) { _, _ in
            sectionQuantity = min(sectionQuantity, maximumSections)
            autoMap()
        }
        .onChange(of: firstSection) { _, _ in
            sectionQuantity = min(sectionQuantity, maximumSections)
            if !manuallyMapped { autoMap() }
        }
        .onChange(of: sectionQuantity) { _, _ in
            if !manuallyMapped { autoMap() }
        }
        .alert("MIDI import failed", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) { error = nil }
        } message: { Text(error ?? "") }
    }

    private var importControls: some View {
        VStack(alignment: .leading, spacing: Theme.Space.x12) {
            HStack(spacing: Theme.Space.x16) {
                Picker("Mapping", selection: Binding(get: { grid.mapping }, set: { rebuild(mapping: $0, timing: grid.timing) })) {
                    ForEach(MIDIPatternImport.Mapping.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                Picker("Timing", selection: Binding(get: { grid.timing }, set: { rebuild(mapping: grid.mapping, timing: $0) })) {
                    ForEach(MIDIPatternImport.Timing.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            HStack(spacing: Theme.Space.x16) {
                HStack(spacing: Theme.Space.x4) {
                    Text("First section").themeText(Theme.Text.bodyStrong)
                    TextField("Section", value: Binding(get: { firstSection + 1 }, set: { firstSection = max(0, min(grid.sectionCount - 1, $0 - 1)) }), format: .number.grouping(.never))
                        .frame(width: 50).monospacedDigit()
                    Stepper(value: $firstSection, in: 0...max(0, grid.sectionCount - 1)) { EmptyView() }
                        .labelsHidden().accessibilityLabel("First MIDI section")
                    Text("of \(grid.sectionCount)").themeText(Theme.Text.small).foregroundStyle(Theme.muted)
                }
                Picker("Destination", selection: $destination) {
                    ForEach(library.patterns) { pattern in
                        Text(String(format: "%02d · %@", pattern.id + 1, pattern.displayName)).tag(pattern.id)
                    }
                }.frame(maxWidth: 340)
                Stepper(value: $sectionQuantity, in: 1...maximumSections) {
                    Text("\(sectionQuantity) pattern\(sectionQuantity == 1 ? "" : "s")")
                        .themeText(Theme.Text.readout)
                }
                .fixedSize().accessibilityLabel("Number of patterns to import")
                Spacer()
                Button("Auto Map", action: autoMap)
            }
            if let tempo = sequence.initialTempo, sequence.hasTempoChanges || tempo < 40 || tempo > 240 {
                Text(sequence.hasTempoChanges ? "The file contains tempo changes. The first tempo is used for local preview." : "The MIDI tempo is outside the preview's 40–240 BPM range.")
                    .themeText(Theme.Text.small).foregroundStyle(Theme.ink)
            }
        }
        .padding(Theme.Space.x12)
        .background(Theme.fill, in: RoundedRectangle(cornerRadius: Theme.Radius.pad))
    }

    private var mappingTable: some View {
        VStack(alignment: .leading, spacing: Theme.Space.x8) {
            HStack(spacing: Theme.Space.x8) {
                Text("Part").frame(width: 40, alignment: .leading)
                Text("MIDI lane").frame(width: 300, alignment: .leading)
                Text("Sample slot").frame(maxWidth: .infinity, alignment: .leading)
                if grid.mapping == .samplerTracks { Text("Root").frame(width: 50) }
                Text("Section \(firstSection + 1) · steps 1–16").frame(width: 192, alignment: .leading)
            }
            .themeText(Theme.Text.small).foregroundStyle(Theme.muted)
            ForEach(0..<10, id: \.self) { part in
                HStack(spacing: Theme.Space.x8) {
                    Text(String(format: "%02d", part + 1)).themeText(Theme.Text.readout).frame(width: 40, alignment: .leading)
                    Picker("MIDI lane for part \(part + 1)", selection: Binding(get: { assignments[part].lane }, set: { lane in
                        manuallyMapped = true
                        if let lane {
                            for other in assignments.indices where other != part && assignments[other].lane == lane {
                                assignments[other].lane = nil
                            }
                        }
                        assignments[part].lane = lane
                    })) {
                        Text("Unassigned").tag(nil as MIDIPatternImport.LaneID?)
                        ForEach(grid.lanes) { lane in Text(lane.label).tag(Optional(lane.id)) }
                    }.labelsHidden().frame(width: 300)
                    Picker("Sample for part \(part + 1)", selection: Binding(get: { assignments[part].sampleSlot }, set: {
                        manuallyMapped = true
                        assignments[part].sampleSlot = $0
                    })) {
                        Text("Choose sample…").tag(nil as Int?)
                        ForEach(samples) { sample in
                            Text(String(format: "%03d · %@", sample.id, sample.name)).tag(Optional(sample.id))
                        }
                    }.labelsHidden().disabled(assignments[part].lane == nil).frame(maxWidth: .infinity)
                    if grid.mapping == .samplerTracks {
                        TextField("Root note", value: Binding(get: { assignments[part].rootNote },
                                                               set: {
                                                                   manuallyMapped = true
                                                                   assignments[part].rootNote = max(0, min(127, $0))
                                                               }),
                                  format: .number.grouping(.never))
                            .frame(width: 50).monospacedDigit().disabled(assignments[part].lane == nil)
                    }
                    stepPreview(part: part)
                }
            }
        }
        .padding(Theme.Space.x12)
        .background(Theme.fill, in: RoundedRectangle(cornerRadius: Theme.Radius.pad))
    }

    private func stepPreview(part: Int) -> some View {
        let mask = assignments[part].lane.map { grid.stepMask(in: firstSection, lane: $0) } ?? 0
        return HStack(spacing: Theme.Stroke.strong) {
            ForEach(0..<16, id: \.self) { step in
                RoundedRectangle(cornerRadius: Theme.Radius.pad)
                    .fill(mask & (1 << step) != 0 ? Theme.accent :
                                step < grid.steps(in: firstSection) ? Theme.dot : Theme.line)
                    .frame(width: 10, height: 15)
            }
        }
        .frame(width: 192, alignment: .leading)
        .accessibilityLabel("Part \(part + 1), \(mask.nonzeroBitCount) hits in section \(firstSection + 1)")
    }

    @ViewBuilder
    private func conversionStatus(_ result: Result<MIDIPatternImport.Conversion, Error>) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.x4) {
            switch result {
            case .success(let converted):
                let summary = converted.summary
                Text("\(summary.hits) hits · \(summary.delayed) delayed · \(summary.timingAdjusted) timing adjustments · \(summary.merged) merged · \(summary.pitchClamped) pitch limits")
                    .themeText(Theme.Text.readout)
                if summary.unmapped + summary.outsideSections > 0 || summary.merged + summary.pitchClamped > 0 {
                    Text("\(summary.unmapped) unmapped notes · \(summary.outsideSections) notes outside the selected sections")
                        .themeText(Theme.Text.small).foregroundStyle(Theme.ink)
                }
            case .failure(let error):
                Text(error.localizedDescription).themeText(Theme.Text.body).foregroundStyle(Theme.ink)
            }
            Text("Replace the steps and recorded motion in pattern \(targets.map { String(format: "%02d", $0.id + 1) }.joined(separator: ", ")). Base sound settings use the first destination as the template.")
                .themeText(Theme.Text.small).foregroundStyle(Theme.muted)
            Text("MIDI notes become one trigger per part per step. Velocity, timing and sampler pitch are recorded as Volca motion.")
                .themeText(Theme.Text.small).foregroundStyle(Theme.muted)
        }
    }

    private func canStage(_ result: Result<MIDIPatternImport.Conversion, Error>) -> Bool {
        guard case .success(let converted) = result else { return false }
        return converted.summary.hits > 0 || converted.summary.unmapped == 0
    }

    private func rebuild(mapping: MIDIPatternImport.Mapping, timing: MIDIPatternImport.Timing) {
        let mappingChanged = grid.mapping != mapping
        grid = MIDIPatternImport(sequence: sequence, mapping: mapping, timing: timing)
        firstSection = min(firstSection, grid.sectionCount - 1)
        sectionQuantity = min(sectionQuantity, maximumSections)
        if mappingChanged || !manuallyMapped { autoMap() }
    }

    private func autoMap() {
        assignments = grid.defaultAssignments(template: template, samples: library.samples, sections: sectionRange)
        manuallyMapped = false
    }
}
