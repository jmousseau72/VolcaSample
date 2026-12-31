import SwiftUI
import VolcaCore

/// The same local transport controls for samples and patterns.
struct PreviewControls: View {
    @ObservedObject var player: AudioPreviewPlayer
    let target: PreviewTarget?
    let title: String
    let enabled: Bool
    let action: () -> Void

    private var isCurrent: Bool { target != nil && player.playhead.target == target }
    private var isPlaying: Bool { isCurrent && player.playhead.state == .playing }
    private var isPaused: Bool { isCurrent && player.playhead.state == .paused }

    var body: some View {
        HStack(spacing: Facette.Space.s2) {
            Button(action: action) {
                Label(isPlaying ? "Pause" : isPaused ? "Resume" : title,
                      systemImage: isPlaying ? "pause.fill" : "play.fill")
                    .facetteType(Facette.Style.label)
                    .lineLimit(1)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!enabled)
            .keyboardShortcut(.space, modifiers: [])
            Button(action: player.stop) {
                Image(systemName: "stop.fill").frame(width: Facette.Size.iconS)
            }
            .buttonStyle(.bordered)
            .disabled(!isCurrent || player.playhead.state == .stopped)
            .help("Stop playback")
            .accessibilityLabel("Stop playback")
        }
        .controlSize(.regular)
    }
}

struct PreviewVolume: View {
    @ObservedObject var player: AudioPreviewPlayer
    let palette: FacettePalette
    var body: some View {
        HStack(spacing: Facette.Space.s1_5) {
            Image(systemName: player.volume == 0 ? "speaker.slash" : "speaker.wave.2")
                .foregroundStyle(Color(nsColor: palette.inkMuted))
                .accessibilityHidden(true)
            Slider(value: $player.volume, in: 0...1) { Text("Preview volume") }
                .labelsHidden()
                .frame(width: 96)
                .accessibilityLabel("Preview volume")
                .accessibilityValue("\(Int(player.volume * 100)) percent")
        }
    }
}

struct PreviewReverbMix: View {
    @ObservedObject var player: AudioPreviewPlayer
    let palette: FacettePalette

    var body: some View {
        HStack(spacing: Facette.Space.s1_5) {
            Text("Reverb").facetteType(Facette.Style.caption).foregroundStyle(Color(nsColor: palette.inkMuted))
            Slider(value: $player.reverbMix, in: 0...1) { Text("Preview reverb mix") }
                .labelsHidden()
                .frame(width: 76)
                .accessibilityLabel("Preview reverb mix")
                .accessibilityValue("\(Int((player.reverbMix * 100).rounded())) percent wet")
            Text("\(Int((player.reverbMix * 100).rounded()))%").facetteType(Facette.Style.readout)
                .monospacedDigit().frame(width: 38, alignment: .trailing)
        }
        .fixedSize()
        .help("Local wet/dry balance for parts with reverb enabled")
    }
}
