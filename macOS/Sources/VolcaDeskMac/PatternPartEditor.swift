import SwiftUI
import VolcaCore

struct PatternPartEditor: View {
    let pattern: VolcaPattern
    let part: Int
    let samples: [VolcaSample]
    let apply: (VolcaPattern) throws -> Void
    @State private var draft: PatternEdit
    @State private var search = ""
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    init(pattern: VolcaPattern, part: Int, samples: [VolcaSample], apply: @escaping (VolcaPattern) throws -> Void) {
        self.pattern = pattern
        self.part = part
        self.samples = samples
        self.apply = apply
        _draft = State(initialValue: PatternEdit(pattern))
    }

    private var palette: FacettePalette { .of(contrast == .increased ? .contrast : scheme == .dark ? .dark : .light) }
    private var matchingSamples: [VolcaSample] {
        samples.filter { sample in
            search.isEmpty || sample.id == draft.sampleSlot(part: part) || sample.name.localizedCaseInsensitiveContains(search) || String(format: "%03d", sample.id).contains(search)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Facette.Space.s4) {
            HStack {
                VStack(alignment: .leading, spacing: Facette.Space.s1) {
                    Text(String(format: "Edit part %02d", part + 1)).facetteType(Facette.Style.title)
                    Text(String(format: "Pattern %02d · %@", pattern.id + 1, pattern.displayName))
                        .facetteType(Facette.Style.body).foregroundStyle(Color(nsColor: palette.inkMuted))
                }
                Spacer()
            }
            VStack(alignment: .leading, spacing: Facette.Space.s3) {
                Text("Sample assignment").facetteType(Facette.Style.heading)
                HStack(spacing: Facette.Space.s2) {
                    TextField("Find sample or slot", text: $search).textFieldStyle(.roundedBorder).frame(width: 190)
                    Picker("Sample", selection: Binding(get: { draft.sampleSlot(part: part) }, set: { slot in update { try $0.setSample(part: part, slot: slot) } })) {
                        ForEach(matchingSamples) { sample in
                            Text(String(format: "%03d · %@", sample.id, sample.name)).tag(sample.id)
                        }
                    }
                    .labelsHidden()
                    .accessibilityLabel("Assigned sample")
                    .frame(maxWidth: .infinity)
                }
                HStack(spacing: Facette.Space.s3) {
                    Toggle("Mute", isOn: Binding(get: { !draft.flag(.enabled, part: part) }, set: { muted in update { try $0.setFlag(.enabled, part: part, enabled: !muted) } }))
                    ForEach([PatternPartFlag.loop, .reverse, .motion, .reverb]) { flag in
                        Toggle(flag.title, isOn: Binding(get: { draft.flag(flag, part: part) }, set: { on in update { try $0.setFlag(flag, part: part, enabled: on) } }))
                    }
                    Spacer()
                }
                .toggleStyle(.checkbox)
                if draft.flag(.motion, part: part) {
                    Text("Recorded motion can override the base values. Existing motion data is preserved.")
                        .facetteType(Facette.Style.caption).foregroundStyle(Color(nsColor: palette.inkMuted))
                }
            }
            .padding(Facette.Space.s3)
            .background(Color(nsColor: palette.surface), in: RoundedRectangle(cornerRadius: Facette.Radius.md))

            VStack(alignment: .leading, spacing: Facette.Space.s3) {
                HStack {
                    Text("Part parameters").facetteType(Facette.Style.heading)
                    Spacer()
                    Picker("Speed mode", selection: Binding(get: { draft.speedMode(part: part) }, set: { mode in update { try $0.setSpeedMode(mode, part: part) } })) {
                        ForEach(PatternSpeedMode.allCases) { mode in Text(mode.rawValue).tag(mode) }
                    }
                    .pickerStyle(.segmented).frame(width: 240)
                }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: Facette.Space.s4), GridItem(.flexible())], spacing: Facette.Space.s3) {
                    ForEach(PatternParameter.allCases) { parameter in parameterControl(parameter) }
                }
            }
            .padding(Facette.Space.s3)
            .background(Color(nsColor: palette.surface), in: RoundedRectangle(cornerRadius: Facette.Radius.md))
            HStack {
                Button("Reset Draft") { draft = PatternEdit(pattern); search = "" }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Apply Part Edit") {
                    do { try apply(draft.pattern()); dismiss() }
                    catch { self.error = error.localizedDescription }
                }
                .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            }
        }
        .padding(Facette.Space.s5)
        .frame(width: 680)
        .background(Color(nsColor: palette.ground))
        .foregroundStyle(Color(nsColor: palette.ink))
        .tint(Color(nsColor: palette.signalText))
        .alert("Part edit failed", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) { error = nil }
        } message: { Text(error ?? "") }
    }

    private func update(_ change: (inout PatternEdit) throws -> Void) {
        do { try change(&draft) } catch { self.error = error.localizedDescription }
    }

    private func parameterControl(_ parameter: PatternParameter) -> some View {
        let range = draft.parameterRange(parameter, part: part)
        let current = draft.parameter(parameter, part: part)
        let title = parameter == .speed && draft.speedMode(part: part) == .chromatic ? "Pitch / semitones" : parameter.title
        return VStack(alignment: .leading, spacing: Facette.Space.s1) {
            HStack {
                Text(title).facetteType(Facette.Style.label)
                Spacer()
                Text("\(current)").facetteType(Facette.Style.readout).monospacedDigit()
            }
            Slider(value: Binding(get: { Double(max(range.lowerBound, min(range.upperBound, draft.parameter(parameter, part: part)))) },
                                  set: { value in update { try $0.setParameter(parameter, part: part, value: Int(value.rounded())) } }),
                   in: Double(range.lowerBound)...Double(range.upperBound), step: 1)
                .accessibilityLabel(title)
        }
    }
}

struct PatternNameEditor: View {
    let pattern: VolcaPattern
    let apply: (String) throws -> Void
    @State private var name: String
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    init(pattern: VolcaPattern, apply: @escaping (String) throws -> Void) {
        self.pattern = pattern
        self.apply = apply
        _name = State(initialValue: pattern.name)
    }

    private var palette: FacettePalette { .of(contrast == .increased ? .contrast : scheme == .dark ? .dark : .light) }

    var body: some View {
        VStack(alignment: .leading, spacing: Facette.Space.s4) {
            Text(String(format: "Rename pattern %02d", pattern.id + 1)).facetteType(Facette.Style.title)
            HStack {
                TextField("Pattern name", text: $name)
                Text("\(name.utf8.count)/32").facetteType(Facette.Style.readout)
                    .foregroundStyle(Color(nsColor: name.utf8.count > 32 ? palette.caution : palette.inkMuted))
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Apply Name") {
                    do { try apply(name); dismiss() }
                    catch { self.error = error.localizedDescription }
                }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            }
        }
        .padding(Facette.Space.s5)
        .frame(width: 420)
        .background(Color(nsColor: palette.ground))
        .foregroundStyle(Color(nsColor: palette.ink))
        .tint(Color(nsColor: palette.signalText))
        .alert("Pattern rename failed", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) { error = nil }
        } message: { Text(error ?? "") }
    }
}
