import SwiftUI
import VolcaCore

struct PatternPartEditor: View {
    let pattern: VolcaPattern
    let part: Int
    let samples: [VolcaSample]
    @ObservedObject var player: AudioPreviewPlayer
    let apply: (VolcaPattern) throws -> Void
    /// The reverb amount changes as it is dragged, to be heard, so keep the old one for Cancel.
    @State private var savedReverb: Double?
    @State private var draft: PatternEdit
    @State private var search = ""
    @State private var error: String?
    @FocusState private var searchFocused: Bool
    @Environment(\.dismiss) private var dismiss

    init(pattern: VolcaPattern, part: Int, samples: [VolcaSample], player: AudioPreviewPlayer, apply: @escaping (VolcaPattern) throws -> Void) {
        self.pattern = pattern
        self.part = part
        self.samples = samples
        self.player = player
        self.apply = apply
        _draft = State(initialValue: PatternEdit(pattern))
    }

    private var matchingSamples: [VolcaSample] {
        samples.filter { sample in
            search.isEmpty || sample.id == draft.sampleSlot(part: part) || sample.name.localizedCaseInsensitiveContains(search) || String(format: "%03d", sample.id).contains(search)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.x8) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.x16) {
                Text("Edit part \(part + 1)").themeText(Theme.Text.bodyStrong)
                    .fixedSize()
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Text(String(format: "Pattern %02d · %@", pattern.id + 1, pattern.displayName))
                    .themeText(Theme.Text.readout).foregroundStyle(Theme.soft).lineLimit(1)
            }
            HStack(spacing: Theme.Space.x16) {
                LaneMenu(label: "Assigned sample", value: sampleName(draft.sampleSlot(part: part)),
                         selection: Binding(get: { draft.sampleSlot(part: part) }, set: { slot in update { try $0.setSample(part: part, slot: slot) } })) {
                    ForEach(matchingSamples) { sample in Text(sampleName(sample.id)).tag(sample.id) }
                }
                searchField
            }
            HStack(spacing: Theme.Space.x4) {
                flagPill(.reverb)
                PillToggle(title: "Mute", isOn: Binding(get: { !draft.flag(.enabled, part: part) }, set: { muted in update { try $0.setFlag(.enabled, part: part, enabled: !muted) } }))
                ForEach([PatternPartFlag.loop, .reverse, .motion]) { flag in flagPill(flag) }
            }
            reverbAmount
            HStack(spacing: Theme.Space.x16) {
                Text("Speed mode").themeText(Theme.Text.small).accessibilityHidden(true)
                PillChoice(label: "Speed mode", options: PatternSpeedMode.allCases.map { ($0, $0.rawValue) },
                           selection: Binding(get: { draft.speedMode(part: part) }, set: { mode in update { try $0.setSpeedMode(mode, part: part) } }))
            }
            if draft.flag(.motion, part: part) {
                Text("Recorded motion can override the base values. Existing motion data is preserved.")
                    .themeText(Theme.Text.small).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            LaneRule()
            LazyVGrid(columns: [GridItem(.flexible(), spacing: Theme.Space.x24), GridItem(.flexible())], spacing: Theme.Space.x4) {
                ForEach(PatternParameter.allCases) { parameter in parameterControl(parameter) }
            }
            SheetFooter(action: "Apply edit", perform: applyEdit, cancel: { dismiss() }) {
                Button("Reset") { draft = PatternEdit(pattern); search = ""; restoreReverb() }.buttonStyle(TextButtonStyle())
            }
        }
        .controlSize(.small)
        .padding(Theme.Space.x16)
        .frame(width: Theme.Layout.partPopover)
        .themeGround()
        .focusEffectDisabled()
        // Return applies straight away, so the search does not start out active.
        .onAppear {
            savedReverb = player.reverbMix
            Task { searchFocused = false }
        }
        .onDisappear(perform: restoreReverb)
        .alert("Part edit failed", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) { error = nil }
        } message: { Text(error ?? "") }
    }

    private func applyEdit() {
        do {
            try apply(draft.pattern())
            savedReverb = nil
            dismiss()
        }
        catch { self.error = error.localizedDescription }
    }

    private func flagPill(_ flag: PatternPartFlag) -> some View {
        PillToggle(title: flag.title, isOn: Binding(get: { draft.flag(flag, part: part) }, set: { on in update { try $0.setFlag(flag, part: part, enabled: on) } }))
    }

    private func restoreReverb() {
        if let savedReverb, player.reverbMix != savedReverb { player.reverbMix = savedReverb }
    }

    /// One level for every part with reverb. The Volca keeps its own, so it is not in the pattern.
    private var reverbAmount: some View {
        let percent = "\(Int((player.reverbMix * 100).rounded()))%"
        return HStack(spacing: Theme.Space.x16) {
            Text("Reverb amount").themeText(Theme.Text.small).fixedSize().accessibilityHidden(true)
            DotSlider(value: $player.reverbMix, range: 0...1, label: "Reverb amount for all parts", valueText: percent)
            Text(percent).themeText(Theme.Text.readout).foregroundStyle(Theme.muted)
                .frame(width: Theme.Layout.levelReadout, alignment: .trailing)
                .accessibilityHidden(true)
        }
        .disabled(!draft.flag(.reverb, part: part))
        .opacity(draft.flag(.reverb, part: part) ? 1 : Theme.Opacity.unused)
        .help("Shared by all parts with Reverb on. Used in playback and WAV exports. Set the amount on the Volca itself.")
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

    private func parameterControl(_ parameter: PatternParameter) -> some View {
        let range = draft.parameterRange(parameter, part: part)
        let current = draft.parameter(parameter, part: part)
        let title = parameter == .speed && draft.speedMode(part: part) == .chromatic ? "Pitch / semitones" : parameter.title
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(title).themeText(Theme.Text.small)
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
