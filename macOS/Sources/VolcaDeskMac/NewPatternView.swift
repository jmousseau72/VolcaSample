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
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    init(library: VolcaLibrary, destination: VolcaPattern, apply: @escaping (VolcaPattern, VolcaPattern) throws -> Void) {
        self.library = library
        self.apply = apply
        _destination = State(initialValue: destination.id)
        _sampleSlots = State(initialValue: PatternEdit.initialSampleSlots(availableSlots: library.samples.filter { !$0.isEmpty }.map(\.id)))
    }

    private var palette: FacettePalette { .of(contrast == .increased ? .contrast : scheme == .dark ? .dark : .light) }
    private var target: VolcaPattern { library.patterns.first { $0.id == destination }! }
    private var occupiedSamples: [VolcaSample] { library.samples.filter { !$0.isEmpty } }
    private var sampleChoices: [VolcaSample] { occupiedSamples.isEmpty ? library.samples : occupiedSamples }
    private var validName: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && name.utf8.count <= 32 &&
        name.utf8.allSatisfy { (32...126).contains($0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Facette.Space.s4) {
            VStack(alignment: .leading, spacing: Facette.Space.s1) {
                Text("New Pattern").facetteType(Facette.Style.title)
                Text("Create a blank sequence with ten parts and neutral sound settings.")
                    .facetteType(Facette.Style.body).foregroundStyle(Color(nsColor: palette.inkMuted))
            }

            VStack(alignment: .leading, spacing: Facette.Space.s3) {
                HStack {
                    TextField("Name", text: $name).textFieldStyle(.roundedBorder)
                    Text("\(name.utf8.count)/32").facetteType(Facette.Style.readout)
                        .foregroundStyle(Color(nsColor: validName ? palette.inkMuted : palette.caution))
                }
                if !validName {
                    Text("Enter 1–32 printable ASCII characters.")
                        .facetteType(Facette.Style.caption).foregroundStyle(Color(nsColor: palette.caution))
                }
                HStack(spacing: Facette.Space.s4) {
                    Picker("Destination", selection: $destination) {
                        ForEach(library.patterns) { pattern in
                            Text(String(format: "%02d · %@ · %d hits", pattern.id + 1, pattern.displayName, pattern.hitCount)).tag(pattern.id)
                        }
                    }
                    Stepper(value: $stepCount, in: 1...16) {
                        Text("\(stepCount) active steps").facetteType(Facette.Style.readout).monospacedDigit()
                    }
                    .fixedSize().accessibilityLabel("Active steps")
                }
            }
            .padding(Facette.Space.s3)
            .background(Color(nsColor: palette.surface), in: RoundedRectangle(cornerRadius: Facette.Radius.md))

            VStack(alignment: .leading, spacing: Facette.Space.s3) {
                HStack {
                    Text("Sample assignments").facetteType(Facette.Style.heading)
                    Spacer()
                    Button("Reset Assignments") {
                        sampleSlots = PatternEdit.initialSampleSlots(availableSlots: occupiedSamples.map(\.id))
                    }
                }
                if occupiedSamples.isEmpty {
                    Text("The library has no samples yet. Assign slots now and import audio before auditioning.")
                        .facetteType(Facette.Style.caption).foregroundStyle(Color(nsColor: palette.caution))
                }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: Facette.Space.s4), GridItem(.flexible())], spacing: Facette.Space.s3) {
                    ForEach(0..<10, id: \.self) { part in
                        HStack(spacing: Facette.Space.s2) {
                            Text(String(format: "%02d", part + 1)).facetteType(Facette.Style.readout)
                                .foregroundStyle(Color(nsColor: palette.inkMuted))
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
            .padding(Facette.Space.s3)
            .background(Color(nsColor: palette.surface), in: RoundedRectangle(cornerRadius: Facette.Radius.md))

            Label(String(format: "Pattern %02d · %@ will be replaced in the working library. Undo restores its original settings.", target.id + 1, target.displayName),
                  systemImage: target.hitCount == 0 && target.name == "Init Pattern" ? "info.circle" : "exclamationmark.circle")
                .facetteType(Facette.Style.caption)
                .foregroundStyle(Color(nsColor: target.hitCount == 0 && target.name == "Init Pattern" ? palette.inkMuted : palette.caution))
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
                .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            }
        }
        .padding(Facette.Space.s5)
        .frame(width: 660)
        .background(Color(nsColor: palette.ground))
        .foregroundStyle(Color(nsColor: palette.ink))
        .tint(Color(nsColor: palette.signalText))
        .alert("Pattern creation failed", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) { error = nil }
        } message: { Text(error ?? "") }
    }
}
