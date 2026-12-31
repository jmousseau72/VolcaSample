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
        VStack(alignment: .leading, spacing: Theme.Space.x16) {
            VStack(alignment: .leading, spacing: Theme.Space.x4) {
                Text("New Pattern").themeText(Theme.Text.titleSmall)
                Text("Create a blank sequence with ten parts and neutral sound settings.")
                    .themeText(Theme.Text.body).foregroundStyle(Theme.muted)
            }

            VStack(alignment: .leading, spacing: Theme.Space.x12) {
                HStack {
                    TextField("Name", text: $name).textFieldStyle(.roundedBorder)
                    Text("\(name.utf8.count)/32").themeText(Theme.Text.readout)
                        .foregroundStyle(validName ? Theme.muted : Theme.ink)
                }
                if !validName {
                    Text("Enter 1–32 printable ASCII characters.")
                        .themeText(Theme.Text.small).foregroundStyle(Theme.ink)
                }
                HStack(spacing: Theme.Space.x16) {
                    Picker("Destination", selection: $destination) {
                        ForEach(library.patterns) { pattern in
                            Text(String(format: "%02d · %@ · %d hits", pattern.id + 1, pattern.displayName, pattern.hitCount)).tag(pattern.id)
                        }
                    }
                    Stepper(value: $stepCount, in: 1...16) {
                        Text("\(stepCount) active steps").themeText(Theme.Text.readout).monospacedDigit()
                    }
                    .fixedSize().accessibilityLabel("Active steps")
                }
            }
            .padding(Theme.Space.x12)
            .background(Theme.fill, in: RoundedRectangle(cornerRadius: Theme.Radius.pad))

            VStack(alignment: .leading, spacing: Theme.Space.x12) {
                HStack {
                    Text("Sample assignments").themeText(Theme.Text.bodyStrong)
                    Spacer()
                    Button("Reset Assignments") {
                        sampleSlots = PatternEdit.initialSampleSlots(availableSlots: occupiedSamples.map(\.id))
                    }
                }
                if occupiedSamples.isEmpty {
                    Text("The library has no samples yet. Assign slots now and import audio before auditioning.")
                        .themeText(Theme.Text.small).foregroundStyle(Theme.ink)
                }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: Theme.Space.x16), GridItem(.flexible())], spacing: Theme.Space.x12) {
                    ForEach(0..<10, id: \.self) { part in
                        HStack(spacing: Theme.Space.x8) {
                            Text(String(format: "%02d", part + 1)).themeText(Theme.Text.readout)
                                .foregroundStyle(Theme.muted)
                            Picker("Sample for part \(part + 1)", selection: $sampleSlots[part]) {
                                ForEach(sampleChoices) { sample in
                                    Text(String(format: "%03d · %@", sample.id, sample.name)).tag(sample.id)
                                }
                            }
                            .labelsHidden().frame(maxWidth: .infinity)
                        }
                    }
                }
            }
            .padding(Theme.Space.x12)
            .background(Theme.fill, in: RoundedRectangle(cornerRadius: Theme.Radius.pad))

            Label(String(format: "Pattern %02d · %@ will be replaced in the working library. Undo restores its original settings.", target.id + 1, target.displayName),
                  systemImage: target.hitCount == 0 && target.name == "Init Pattern" ? "info.circle" : "exclamationmark.circle")
                .themeText(Theme.Text.small)
                .foregroundStyle(target.hitCount == 0 && target.name == "Init Pattern" ? Theme.muted : Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Create Pattern") {
                    do {
                        let draft = try PatternEdit(blankIn: target, name: name, stepCount: stepCount, sampleSlots: sampleSlots)
                        try apply(draft.pattern(), target)
                        dismiss()
                    } catch { self.error = error.localizedDescription }
                }
                .disabled(!validName)
                .buttonStyle(.filled).keyboardShortcut(.defaultAction)
            }
        }
        .padding(Theme.Space.x24)
        .frame(width: 660)
        .themeGround()
        .alert("Pattern creation failed", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) { error = nil }
        } message: { Text(error ?? "") }
    }
}
