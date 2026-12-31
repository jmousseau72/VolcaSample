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
    @FocusState private var searchFocused: Bool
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
        VStack(alignment: .leading, spacing: 0) {
            Text(String(format: "Pattern %02d · %@", pattern.id + 1, pattern.displayName))
                .themeText(Theme.Text.readout).foregroundStyle(Theme.soft).lineLimit(1)
            Text("Edit part \(part + 1)").themeText(Theme.Text.titleSmall)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, Theme.Layout.titleGap)
            VStack(spacing: 0) {
                lane("Sample") {
                    LaneMenu(label: "Assigned sample", value: sampleName(draft.sampleSlot(part: part)),
                             selection: Binding(get: { draft.sampleSlot(part: part) }, set: { slot in update { try $0.setSample(part: part, slot: slot) } })) {
                        ForEach(matchingSamples) { sample in Text(sampleName(sample.id)).tag(sample.id) }
                    }
                    searchField
                }
                lane("Options") {
                    HStack(spacing: Theme.Space.x8) {
                        PillToggle(title: "Mute", isOn: Binding(get: { !draft.flag(.enabled, part: part) }, set: { muted in update { try $0.setFlag(.enabled, part: part, enabled: !muted) } }))
                        ForEach([PatternPartFlag.loop, .reverse, .motion, .reverb]) { flag in
                            PillToggle(title: flag.title, isOn: Binding(get: { draft.flag(flag, part: part) }, set: { on in update { try $0.setFlag(flag, part: part, enabled: on) } }))
                        }
                    }
                    Spacer(minLength: 0)
                }
                lane("Speed mode") {
                    PillChoice(label: "Speed mode", options: PatternSpeedMode.allCases.map { ($0, $0.rawValue) },
                               selection: Binding(get: { draft.speedMode(part: part) }, set: { mode in update { try $0.setSpeedMode(mode, part: part) } }))
                    Spacer(minLength: 0)
                }
            }
            .overlay(alignment: .bottom) { LaneRule() }
            .padding(.top, Theme.Space.x16)
            if draft.flag(.motion, part: part) {
                Text("Recorded motion can override the base values. Existing motion data is preserved.")
                    .themeText(Theme.Text.small).foregroundStyle(Theme.muted)
                    .padding(.top, Theme.Space.x8)
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: Theme.Space.x32), GridItem(.flexible())], spacing: Theme.Space.x8) {
                ForEach(PatternParameter.allCases) { parameter in parameterControl(parameter) }
            }
            .padding(.top, Theme.Space.x16)
            SheetFooter(action: "Apply edit", perform: applyEdit, cancel: { dismiss() }) {
                Button("Reset") { draft = PatternEdit(pattern); search = "" }.buttonStyle(TextButtonStyle())
            }
            .padding(.top, Theme.Space.x20)
        }
        .padding(Theme.Space.x24)
        .frame(width: Theme.Layout.partPopover)
        .themeGround()
        .focusEffectDisabled()
        // Return applies straight away, so the search does not start out active.
        .onAppear { Task { searchFocused = false } }
        .alert("Part edit failed", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) { error = nil }
        } message: { Text(error ?? "") }
    }

    private func applyEdit() {
        do { try apply(draft.pattern()); dismiss() }
        catch { self.error = error.localizedDescription }
    }

    private func update(_ change: (inout PatternEdit) throws -> Void) {
        do { try change(&draft) } catch { self.error = error.localizedDescription }
    }

    private func sampleName(_ slot: Int) -> String {
        String(format: "%03d · %@", slot, samples[slot].name)
    }

    /// Narrows the sample menu.
    private var searchField: some View {
        TextField("Find sample or slot", text: $search, prompt: Text(verbatim: ""))
            .placeholder("Find sample or slot", isShown: search.isEmpty)
            .accessibilityLabel("Find sample or slot")
            .textFieldStyle(.plain)
            .themeText(Theme.Text.small)
            .focused($searchFocused)
            // Return finishes the search; the next Return applies the edit.
            .onSubmit { searchFocused = false }
            .frame(width: Theme.Layout.partSearch, height: Theme.Layout.target)
            .overlay(alignment: .bottom) {
                Rectangle().fill(searchFocused ? Theme.ink : Theme.faint)
                    .frame(height: searchFocused ? Theme.Stroke.strong : Theme.Stroke.rule)
            }
            .help("Narrows the list in the sample menu")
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

    private func parameterControl(_ parameter: PatternParameter) -> some View {
        let range = draft.parameterRange(parameter, part: part)
        let current = draft.parameter(parameter, part: part)
        let title = parameter == .speed && draft.speedMode(part: part) == .chromatic ? "Pitch / semitones" : parameter.title
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(title).themeText(Theme.Text.body)
                Spacer()
                Text("\(current)").themeText(Theme.Text.readout).foregroundStyle(Theme.muted)
            }
            .accessibilityHidden(true)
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
    @FocusState private var nameFocused: Bool
    @Environment(\.dismiss) private var dismiss

    init(pattern: VolcaPattern, apply: @escaping (String) throws -> Void) {
        self.pattern = pattern
        self.apply = apply
        _name = State(initialValue: pattern.name)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.x32) {
            SheetTitleField(caption: String(format: "Pattern %02d · name", pattern.id + 1), label: "Pattern name", name: $name, limit: 32,
                            isFocused: $nameFocused, submit: applyName)
            SheetFooter(action: "Apply name", perform: applyName, cancel: { dismiss() }) { EmptyView() }
        }
        .padding(Theme.Space.x32)
        .frame(width: Theme.Layout.renameSheet)
        .themeGround()
        .focusEffectDisabled()
        .onAppear { nameFocused = true }
        .alert("Pattern rename failed", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) { error = nil }
        } message: { Text(error ?? "") }
    }

    private func applyName() {
        do { try apply(name); dismiss() }
        catch { self.error = error.localizedDescription }
    }
}
