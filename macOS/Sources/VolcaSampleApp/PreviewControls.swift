import SwiftUI
import VolcaCore

/// Local preview volume and reverb, opened from the Playback menu.
struct PreviewLevels: View {
    @ObservedObject var player: AudioPreviewPlayer

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.x12) {
            Text("Preview levels").themeText(Theme.Text.bodyStrong)
            level("Volume", value: $player.volume)
            level("Reverb", value: $player.reverbMix)
                .help("Local wet/dry balance for parts with reverb enabled")
            Text("Only what you hear on this Mac. Reverb is also used in WAV exports.")
                .themeText(Theme.Text.small).foregroundStyle(Theme.soft)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Theme.Space.x20)
        .frame(width: Theme.Layout.levelsPopover)
        .themeGround()
    }

    private func level(_ title: String, value: Binding<Double>) -> some View {
        let percent = "\(Int((value.wrappedValue * 100).rounded()))%"
        return HStack(spacing: Theme.Space.x12) {
            Text(title).themeText(Theme.Text.body).frame(width: Theme.Layout.levelLabel, alignment: .leading)
            DotSlider(value: value, range: 0...1, label: "Preview \(title.lowercased())", valueText: percent)
            Text(percent).themeText(Theme.Text.readout).foregroundStyle(Theme.muted)
                .frame(width: Theme.Layout.levelReadout, alignment: .trailing)
        }
    }
}

/// The tempo. Click to type a new one; the up and down arrows nudge it.
struct TempoReadout: View {
    @Binding var tempo: Int
    @Binding var isEditing: Bool
    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        if isEditing {
            HStack(spacing: Theme.Space.x8) {
                TextField("Tempo", text: $text)
                    .accessibilityLabel("Tempo")
                    .textFieldStyle(.plain)
                    .themeText(Theme.Text.readout)
                    .frame(width: Theme.Space.x28)
                    .overlay(alignment: .bottom) { Rectangle().fill(Theme.faint).frame(height: Theme.Stroke.rule) }
                    .focused($isFocused)
                    .onSubmit(commit)
                    .onExitCommand { isEditing = false }
                    .onKeyPress(.upArrow) { nudge(1) }
                    .onKeyPress(.downArrow) { nudge(-1) }
                    .onChange(of: isFocused) { _, focused in if !focused && isEditing { commit() } }
                    .accessibilityLabel("Preview tempo")
                Text("BPM").themeText(Theme.Text.readout).foregroundStyle(Theme.muted)
            }
            .onAppear { text = "\(tempo)"; isFocused = true }
        } else {
            Button("\(tempo) BPM") { isEditing = true }
                .buttonStyle(TextButtonStyle(role: Theme.Text.readout))
                .help("Click to change the preview tempo, 40 to 240")
                .accessibilityLabel("Preview tempo")
                .accessibilityValue("\(tempo) beats per minute")
        }
    }

    private func commit() {
        if let value = Int(text.trimmingCharacters(in: .whitespaces)) { tempo = min(240, max(40, value)) }
        isEditing = false
    }

    private func nudge(_ change: Int) -> KeyPress.Result {
        tempo = min(240, max(40, (Int(text) ?? tempo) + change))
        text = "\(tempo)"
        return .handled
    }
}
