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

    init(pattern: VolcaPattern, part: Int, samples: [VolcaSample], apply: @escaping (VolcaPattern) throws -> Void) {
        self.pattern = pattern
        self.part = part
        self.samples = samples
        self.apply = apply
        _draft = State(initialValue: PatternEdit(pattern))
    }

    private var matchingSamples: [VolcaSample] {
        samples.filter { sample in
            search.isEmpty || sample.id == draft.sampleSlot(part: part) || sample.name.localizedCaseInsensitiveContains(search) || String(format: "%03d", sample.id).contains(search)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.x16) {
            HStack {
                VStack(alignment: .leading, spacing: Theme.Space.x4) {
                    Text(String(format: "Edit part %02d", part + 1)).themeText(Theme.Text.titleSmall)
                    Text(String(format: "Pattern %02d · %@", pattern.id + 1, pattern.displayName))
                        .themeText(Theme.Text.body).foregroundStyle(Theme.muted)
                }
                Spacer()
            }
            VStack(alignment: .leading, spacing: Theme.Space.x12) {
                Text("Sample assignment").themeText(Theme.Text.bodyStrong)
                HStack(spacing: Theme.Space.x8) {
                    TextField("Find sample or slot", text: $search).textFieldStyle(.roundedBorder).frame(width: Theme.Layout.sampleSearch)
                    Picker("Sample", selection: Binding(get: { draft.sampleSlot(part: part) }, set: { slot in update { try $0.setSample(part: part, slot: slot) } })) {
                        ForEach(matchingSamples) { sample in
                            Text(String(format: "%03d · %@", sample.id, sample.name)).tag(sample.id)
                        }
                    }
                    .labelsHidden()
                    .accessibilityLabel("Assigned sample")
                    .frame(maxWidth: .infinity)
                }
                HStack(spacing: Theme.Space.x12) {
                    Toggle("Mute", isOn: Binding(get: { !draft.flag(.enabled, part: part) }, set: { muted in update { try $0.setFlag(.enabled, part: part, enabled: !muted) } }))
                    ForEach([PatternPartFlag.loop, .reverse, .motion, .reverb]) { flag in
                        Toggle(flag.title, isOn: Binding(get: { draft.flag(flag, part: part) }, set: { on in update { try $0.setFlag(flag, part: part, enabled: on) } }))
                    }
                    Spacer()
                }
                .toggleStyle(.checkbox)
                if draft.flag(.motion, part: part) {
                    Text("Recorded motion can override the base values. Existing motion data is preserved.")
                        .themeText(Theme.Text.small).foregroundStyle(Theme.muted)
                }
            }
            .padding(.top, Theme.Space.x16)
            .overlay(alignment: .top) { LaneRule() }

            VStack(alignment: .leading, spacing: Theme.Space.x12) {
                HStack {
                    Text("Part parameters").themeText(Theme.Text.bodyStrong)
                    Spacer()
                    Picker("Speed mode", selection: Binding(get: { draft.speedMode(part: part) }, set: { mode in update { try $0.setSpeedMode(mode, part: part) } })) {
                        ForEach(PatternSpeedMode.allCases) { mode in Text(mode.rawValue).tag(mode) }
                    }
                    .pickerStyle(.segmented).fixedSize()
                }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: Theme.Space.x16), GridItem(.flexible())], spacing: Theme.Space.x12) {
                    ForEach(PatternParameter.allCases) { parameter in parameterControl(parameter) }
                }
            }
            .padding(.top, Theme.Space.x16)
            .overlay(alignment: .top) { LaneRule() }
            HStack {
                Button("Reset Draft") { draft = PatternEdit(pattern); search = "" }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Apply Part Edit") {
                    do { try apply(draft.pattern()); dismiss() }
                    catch { self.error = error.localizedDescription }
                }
                .buttonStyle(.filled).keyboardShortcut(.defaultAction)
            }
        }
        .padding(Theme.Space.x24)
        .frame(width: Theme.Layout.partPopover)
        .themeGround()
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
        return VStack(alignment: .leading, spacing: Theme.Space.x4) {
            HStack {
                Text(title).themeText(Theme.Text.bodyStrong)
                Spacer()
                Text("\(current)").themeText(Theme.Text.readout).monospacedDigit()
            }
            DotSlider(value: Binding(get: { Double(max(range.lowerBound, min(range.upperBound, draft.parameter(parameter, part: part)))) },
                                     set: { value in update { try $0.setParameter(parameter, part: part, value: Int(value.rounded())) } }),
                      range: Double(range.lowerBound)...Double(range.upperBound), step: 1,
                      origin: range.lowerBound < 0 ? 0 : nil, label: title, valueText: "\(current)")
        }
    }
}

struct PatternNameEditor: View {
    let pattern: VolcaPattern
    let apply: (String) throws -> Void
    @State private var name: String
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss

    init(pattern: VolcaPattern, apply: @escaping (String) throws -> Void) {
        self.pattern = pattern
        self.apply = apply
        _name = State(initialValue: pattern.name)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.x16) {
            Text(String(format: "Rename pattern %02d", pattern.id + 1)).themeText(Theme.Text.titleSmall)
            HStack {
                TextField("Pattern name", text: $name)
                Text("\(name.utf8.count)/32").themeText(Theme.Text.readout)
                    .foregroundStyle(name.utf8.count > 32 ? Theme.ink : Theme.muted)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Apply Name") {
                    do { try apply(name); dismiss() }
                    catch { self.error = error.localizedDescription }
                }.buttonStyle(.filled).keyboardShortcut(.defaultAction)
            }
        }
        .padding(Theme.Space.x24)
        .frame(width: 420)
        .themeGround()
        .alert("Pattern rename failed", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) { error = nil }
        } message: { Text(error ?? "") }
    }
}
