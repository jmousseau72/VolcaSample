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
        VStack(alignment: .leading, spacing: 0) {
            Text("Import MIDI").themeText(Theme.Text.readout).foregroundStyle(Theme.soft)
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.x16) {
                Text(sequence.name).themeText(Theme.Text.titleSmall).lineLimit(1).help(sequence.name)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Text("\(sequence.notes.count) note triggers · \(grid.sectionCount) section\(grid.sectionCount == 1 ? "" : "s")")
                    .themeText(Theme.Text.readout).foregroundStyle(Theme.soft).fixedSize()
            }
            .padding(.top, Theme.Layout.titleGap)
            importControls.padding(.top, Theme.Space.x12)
            mappingTable.padding(.top, Theme.Space.x8)
            conversionStatus(conversion).padding(.top, Theme.Space.x12)
            SheetFooter(action: sectionQuantity == 1 ? "Stage pattern" : "Stage \(sectionQuantity) patterns", isEnabled: canStage(conversion),
                        perform: stage, cancel: { dismiss() }) {
                if let tempo = sequence.initialTempo {
                    PillToggle(title: "Use \(max(40, min(240, tempo))) BPM for preview", isOn: $useMIDITempo)
                }
            }
            .padding(.top, Theme.Space.x16)
        }
        .padding(Theme.Space.x32)
        .frame(width: Theme.Layout.importSheet)
        .themeGround()
        .focusEffectDisabled()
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

    /// Converts on the press: SwiftUI can run Return with the action from an earlier render,
    /// and a conversion passed in would then be out of date.
    private func stage() {
        do {
            let result = try candidate.get()
            let tempo = useMIDITempo ? sequence.initialTempo.map { max(40, min(240, $0)) } : nil
            try apply(result, targets, tempo)
            dismiss()
        } catch { self.error = error.localizedDescription }
    }

    private var importControls: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Theme.Space.x32) {
                control("Mapping") {
                    PillChoice(label: "Mapping", options: MIDIPatternImport.Mapping.allCases.map { ($0, $0.rawValue) },
                               selection: Binding(get: { grid.mapping }, set: { rebuild(mapping: $0, timing: grid.timing) }))
                }
                control("Timing") {
                    PillChoice(label: "Timing", options: MIDIPatternImport.Timing.allCases.map { ($0, $0.rawValue) },
                               selection: Binding(get: { grid.timing }, set: { rebuild(mapping: grid.mapping, timing: $0) }))
                }
            }
            .frame(height: Theme.Layout.editLane)
            .overlay(alignment: .top) { LaneRule() }
            HStack(spacing: Theme.Space.x32) {
                control("First section") {
                    LaneStepper(label: "First MIDI section", value: firstSectionNumber, range: 1...max(1, grid.sectionCount)) {
                        NumberField(label: "First MIDI section", value: firstSectionNumber, range: 1...max(1, grid.sectionCount))
                    }
                    Text("of \(grid.sectionCount)").themeText(Theme.Text.small).foregroundStyle(Theme.soft)
                        .padding(.leading, Theme.Space.x4)
                }
                control("Patterns") {
                    LaneStepper(label: "Number of patterns to import", value: $sectionQuantity, range: 1...maximumSections) {
                        Text("\(sectionQuantity)").frame(width: Theme.Layout.target)
                    }
                }
            }
            .frame(height: Theme.Layout.editLane)
            .overlay(alignment: .top) { LaneRule() }
            control("Destination") {
                LaneMenu(label: "Destination", value: describe(template), selection: $destination) {
                    ForEach(library.patterns) { pattern in Text(describe(pattern)).tag(pattern.id) }
                }
            }
            .frame(height: Theme.Layout.editLane)
            .overlay(alignment: .top) { LaneRule() }
            .overlay(alignment: .bottom) { LaneRule() }
            if let tempo = sequence.initialTempo, sequence.hasTempoChanges || tempo < 40 || tempo > 240 {
                Text(sequence.hasTempoChanges ? "The file contains tempo changes. The first tempo is used for local preview." : "The MIDI tempo is outside the preview's 40–240 BPM range.")
                    .themeText(Theme.Text.small).foregroundStyle(Theme.ink)
                    .padding(.top, Theme.Space.x8)
            }
        }
    }

    private var firstSectionNumber: Binding<Int> {
        Binding(get: { firstSection + 1 }, set: { firstSection = max(0, min(grid.sectionCount - 1, $0 - 1)) })
    }

    private func describe(_ pattern: VolcaPattern) -> String {
        String(format: "%02d · %@", pattern.id + 1, pattern.displayName)
    }

    private func control(_ label: String, @ViewBuilder content: () -> some View) -> some View {
        HStack(spacing: 0) {
            Text(label).themeText(Theme.Text.body).accessibilityHidden(true)
                .frame(width: Theme.Layout.editLabel, alignment: .leading)
            content()
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
    }

    private var mappingTable: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Theme.Space.x16) {
                Text("Part").frame(width: Theme.Layout.slotNumber, alignment: .leading)
                HStack {
                    Text("MIDI lane")
                    Spacer()
                    Button("Auto map", action: autoMap).buttonStyle(TextButtonStyle(role: Theme.Text.small))
                        .help("Choose lanes and samples for every part again")
                }
                .frame(width: Theme.Layout.midiLane)
                Text("Sample slot").frame(maxWidth: .infinity, alignment: .leading)
                if grid.mapping == .samplerTracks { Text("Root").frame(width: Theme.Layout.numberField) }
                Text("Section \(firstSection + 1) · steps 1–16").frame(width: Theme.Layout.previewStep * 16, alignment: .leading)
            }
            .themeText(Theme.Text.small).foregroundStyle(Theme.soft)
            .frame(height: Theme.Layout.headerRow)
            ForEach(0..<10, id: \.self) { part in
                HStack(spacing: Theme.Space.x16) {
                    Text(String(format: "%02d", part + 1)).themeText(Theme.Text.readout).foregroundStyle(Theme.soft)
                        .accessibilityHidden(true)
                        .frame(width: Theme.Layout.slotNumber, alignment: .leading)
                    LaneMenu(label: "MIDI lane for part \(part + 1)", value: laneName(assignments[part].lane),
                             selection: Binding(get: { assignments[part].lane }, set: { lane in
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
                    }
                    .frame(width: Theme.Layout.midiLane)
                    LaneMenu(label: "Sample for part \(part + 1)", value: sampleName(assignments[part].sampleSlot),
                             selection: Binding(get: { assignments[part].sampleSlot }, set: {
                        manuallyMapped = true
                        assignments[part].sampleSlot = $0
                    })) {
                        Text("Choose sample…").tag(nil as Int?)
                        ForEach(samples) { sample in Text(sampleName(sample.id)).tag(Optional(sample.id)) }
                    }
                    .disabled(assignments[part].lane == nil)
                    .frame(maxWidth: .infinity)
                    if grid.mapping == .samplerTracks {
                        NumberField(label: "Root note for part \(part + 1)", value: Binding(get: { assignments[part].rootNote }, set: {
                            manuallyMapped = true
                            assignments[part].rootNote = $0
                        }), range: 0...127)
                        .disabled(assignments[part].lane == nil)
                    }
                    stepPreview(part: part)
                }
                .frame(height: Theme.Layout.importLane)
                .overlay(alignment: .top) { LaneRule() }
            }
        }
        .overlay(alignment: .bottom) { LaneRule() }
    }

    private func laneName(_ id: MIDIPatternImport.LaneID?) -> String {
        id.flatMap { id in grid.lanes.first { $0.id == id }?.label } ?? "Unassigned"
    }

    private func sampleName(_ slot: Int?) -> String {
        slot.map { String(format: "%03d · %@", $0, library.samples[$0].name) } ?? "Choose sample…"
    }

    private func stepPreview(part: Int) -> some View {
        let mask = assignments[part].lane.map { grid.stepMask(in: firstSection, lane: $0) } ?? 0
        return HStack(spacing: 0) {
            ForEach(0..<16, id: \.self) { step in
                let isHit = mask & (1 << step) != 0
                let size = isHit ? Theme.Layout.previewHit : Theme.Layout.offDot
                Circle()
                    .fill(isHit ? Theme.accent : step < grid.steps(in: firstSection) ? Theme.dot : Theme.line)
                    .frame(width: size, height: size)
                    .frame(width: Theme.Layout.previewStep)
            }
        }
        .accessibilityElement()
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
