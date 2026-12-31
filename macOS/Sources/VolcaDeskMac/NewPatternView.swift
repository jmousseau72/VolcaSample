import SwiftUI
import VolcaCore

struct NewPatternView: View {
    let library: VolcaLibrary
    let apply: (VolcaPattern, VolcaPattern) throws -> Void
    @State private var destination: Int
    @State private var name = "New Pattern"
    @State private var stepCount = 16
    @State private var sampleSlots: [Int]
    @State private var error: String?
    @FocusState private var nameFocused: Bool
    @Environment(\.dismiss) private var dismiss

    init(library: VolcaLibrary, destination: VolcaPattern, apply: @escaping (VolcaPattern, VolcaPattern) throws -> Void) {
        self.library = library
        self.apply = apply
        _destination = State(initialValue: destination.id)
        _sampleSlots = State(initialValue: PatternEdit.initialSampleSlots(availableSlots: library.samples.filter { !$0.isEmpty }.map(\.id)))
    }

    private var target: VolcaPattern { library.patterns.first { $0.id == destination }! }
    private var occupiedSamples: [VolcaSample] { library.samples.filter { !$0.isEmpty } }
    private var sampleChoices: [VolcaSample] { occupiedSamples.isEmpty ? library.samples : occupiedSamples }
    private var validName: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && name.utf8.count <= 32 &&
        name.utf8.allSatisfy { (32...126).contains($0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SheetTitleField(caption: "New pattern · name", label: "Pattern name", name: $name, limit: 32, isFocused: $nameFocused, submit: create)
            Text(validName ? "Create a blank sequence with ten parts and neutral sound settings." : "Enter 1–32 printable ASCII characters.")
                .themeText(Theme.Text.body).foregroundStyle(validName ? Theme.soft : Theme.ink)
                .padding(.top, Theme.Space.x8)
            VStack(spacing: 0) {
                lane("Destination") {
                    LaneMenu(label: "Destination", value: describe(target), selection: $destination) {
                        ForEach(library.patterns) { pattern in Text(describe(pattern)).tag(pattern.id) }
                    }
                }
                lane("Active steps") {
                    LaneStepper(label: "Active steps", value: $stepCount, range: 1...16) {
                        Text("\(stepCount)").frame(width: Theme.Layout.target)
                    }
                    // Lines the minus sign up with the text above.
                    .padding(.leading, -Theme.Space.x8)
                    Spacer(minLength: 0)
                }
            }
            .overlay(alignment: .bottom) { LaneRule() }
            .padding(.top, Theme.Space.x20)
            HStack {
                Text("Sample assignments").themeText(Theme.Text.small).foregroundStyle(Theme.soft).accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Reset assignments") {
                    sampleSlots = PatternEdit.initialSampleSlots(availableSlots: occupiedSamples.map(\.id))
                }
                .buttonStyle(TextButtonStyle(role: Theme.Text.small))
            }
            .frame(height: Theme.Layout.headerRow)
            .padding(.top, Theme.Space.x20)
            if occupiedSamples.isEmpty {
                Text("The library has no samples yet. Assign slots now and import audio before auditioning.")
                    .themeText(Theme.Text.small).padding(.bottom, Theme.Space.x8)
            }
            HStack(spacing: Theme.Space.x32) {
                assignments(0..<5)
                assignments(5..<10)
            }
            Text(String(format: "Pattern %02d · %@ will be replaced in the working library. Undo restores its original settings.", target.id + 1, target.displayName))
                .themeText(Theme.Text.small)
                .foregroundStyle(target.hitCount == 0 && target.name == "Init Pattern" ? Theme.muted : Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, Theme.Space.x16)
            SheetFooter(action: "Create pattern", isEnabled: validName, perform: create, cancel: { dismiss() }) { EmptyView() }
                .padding(.top, Theme.Space.x28)
        }
        .padding(Theme.Space.x32)
        .frame(width: Theme.Layout.newPatternSheet)
        .themeGround()
        .focusEffectDisabled()
        .onAppear { nameFocused = true }
        .alert("Pattern creation failed", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) { error = nil }
        } message: { Text(error ?? "") }
    }

    private func create() {
        guard validName else { return }
        do {
            let draft = try PatternEdit(blankIn: target, name: name, stepCount: stepCount, sampleSlots: sampleSlots)
            try apply(draft.pattern(), target)
            dismiss()
        } catch { self.error = error.localizedDescription }
    }

    private func describe(_ pattern: VolcaPattern) -> String {
        String(format: "%02d · %@ · %d hits", pattern.id + 1, pattern.displayName, pattern.hitCount)
    }

    private func lane(_ label: String, @ViewBuilder control: () -> some View) -> some View {
        HStack(spacing: 0) {
            Text(label).themeText(Theme.Text.body).accessibilityHidden(true)
                .frame(width: Theme.Layout.editLabel, alignment: .leading)
            control()
        }
        .frame(height: Theme.Layout.editLane)
        .overlay(alignment: .top) { LaneRule() }
    }

    private func assignments(_ parts: Range<Int>) -> some View {
        VStack(spacing: 0) {
            ForEach(parts, id: \.self) { part in
                HStack(spacing: 0) {
                    Text(String(format: "%02d", part + 1)).themeText(Theme.Text.readout).foregroundStyle(Theme.soft)
                        .accessibilityHidden(true)
                        .frame(width: Theme.Layout.slotNumber, alignment: .leading)
                    LaneMenu(label: "Sample for part \(part + 1)", value: sampleName(sampleSlots[part]), selection: $sampleSlots[part]) {
                        ForEach(sampleChoices) { sample in Text(sampleName(sample.id)).tag(sample.id) }
                    }
                }
                .frame(height: Theme.Layout.sampleLane)
                .overlay(alignment: .top) { LaneRule() }
            }
        }
        .overlay(alignment: .bottom) { LaneRule() }
        .frame(maxWidth: .infinity)
    }

    private func sampleName(_ slot: Int) -> String {
        String(format: "%03d · %@", slot, library.samples[slot].name)
    }
}
