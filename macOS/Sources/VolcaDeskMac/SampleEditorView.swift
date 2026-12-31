import SwiftUI
import VolcaCore

struct SampleEditorView: View {
    let sample: VolcaSample
    @ObservedObject var player: AudioPreviewPlayer
    let apply: (VolcaSample) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var edit: SampleEdit
    @State private var error: String?

    init(sample: VolcaSample, player: AudioPreviewPlayer, apply: @escaping (VolcaSample) -> Void) {
        self.sample = sample
        self.player = player
        self.apply = apply
        var initial = SampleEdit(sample)
        if initial.speed == 0 { initial.speed = 16384 }
        if initial.name.isEmpty { initial.name = "Untitled" }
        _edit = State(initialValue: initial)
    }

    private var sampleFrames: Double { Double(sample.header.frameCount) }
    private var trimRange: ClosedRange<Double> { Double(edit.start) / sampleFrames...Double(edit.end) / sampleFrames }
    private var startFrame: Binding<Int> { Binding(get: { edit.start }, set: { edit.start = min(edit.end - 1, max(0, $0)) }) }
    private var endFrame: Binding<Int> { Binding(get: { edit.end }, set: { edit.end = max(edit.start + 1, min(sample.header.frameCount, $0)) }) }
    private var duration: Double { Double(edit.end - edit.start) / VolcaSample.sampleRate / (Double(edit.speed) / 16384) }
    private var speedRatio: Binding<Double> { Binding(get: { Double(edit.speed) / 16384 }, set: { edit.speed = UInt16(clamping: Int(($0 * 16384).rounded())) }) }
    private var levelPercent: Binding<Double> { Binding(get: { Double(edit.level) / 65535 * 100 }, set: { edit.level = UInt16(clamping: Int(($0 / 100 * 65535).rounded())) }) }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.x16) {
            HStack {
                Text("Edit sample \(String(format: "%03d", sample.id))").themeText(Theme.Text.titleSmall)
                Spacer()
                Text("31,250 Hz · 16-bit mono").themeText(Theme.Text.readout).foregroundStyle(Theme.muted)
            }
            VStack(alignment: .leading, spacing: Theme.Space.x12) {
                HStack {
                    Text("Name").themeText(Theme.Text.bodyStrong).frame(width: 82, alignment: .leading)
                    TextField("Sample name", text: $edit.name)
                    Text("\(edit.name.utf8.count)/24").themeText(Theme.Text.readout)
                        .foregroundStyle(edit.name.utf8.count > 24 ? Theme.ink : Theme.muted)
                }
                SampleWaveform(sample: sample, playhead: nil, trimRange: trimRange)
                HStack {
                    Text("Trim start").themeText(Theme.Text.bodyStrong).frame(width: 82, alignment: .leading)
                    Slider(value: Binding(get: { Double(edit.start) }, set: { edit.start = min(edit.end - 1, max(0, Int($0.rounded()))) }), in: 0...max(1, sampleFrames - 1))
                        .accessibilityLabel("Trim start")
                    TextField("Start frame", value: startFrame, format: .number.grouping(.never)).frame(width: 72).monospacedDigit()
                    Text(String(format: "%.3f s", Double(edit.start) / VolcaSample.sampleRate)).themeText(Theme.Text.readout).frame(width: 76, alignment: .trailing)
                }
                HStack {
                    Text("Trim end").themeText(Theme.Text.bodyStrong).frame(width: 82, alignment: .leading)
                    Slider(value: Binding(get: { Double(edit.end) }, set: { edit.end = max(edit.start + 1, min(sample.header.frameCount, Int($0.rounded()))) }), in: 1...max(2, sampleFrames))
                        .accessibilityLabel("Trim end")
                    TextField("End frame", value: endFrame, format: .number.grouping(.never)).frame(width: 72).monospacedDigit()
                    Text(String(format: "%.3f s", Double(edit.end) / VolcaSample.sampleRate)).themeText(Theme.Text.readout).frame(width: 76, alignment: .trailing)
                }
                HStack {
                    Text("Level").themeText(Theme.Text.bodyStrong).frame(width: 82, alignment: .leading)
                    Slider(value: levelPercent, in: 0...100).accessibilityLabel("Sample level")
                    Text(String(format: "%.0f%%", levelPercent.wrappedValue)).themeText(Theme.Text.readout).frame(width: 76, alignment: .trailing)
                }
                HStack {
                    Text("Speed").themeText(Theme.Text.bodyStrong).frame(width: 82, alignment: .leading)
                    Slider(value: speedRatio, in: (1.0 / 16384)...(65535.0 / 16384)).accessibilityLabel("Sample speed")
                    Text(String(format: "%.2f×", speedRatio.wrappedValue)).themeText(Theme.Text.readout).frame(width: 76, alignment: .trailing)
                    Button("1×") { edit.speed = 16384 }
                }
                HStack(spacing: Theme.Space.x16) {
                    Toggle("Reverse audio", isOn: $edit.reverse).toggleStyle(.checkbox)
                    Toggle("Normalize peak", isOn: $edit.normalize).toggleStyle(.checkbox)
                    Spacer()
                    Text("\(formatBytes(max(0, edit.end - edit.start) * 2)) · \(String(format: "%.3f s", duration))")
                        .themeText(Theme.Text.readout)
                }
            }
            .padding(Theme.Space.x16)
            .background(Theme.fill, in: RoundedRectangle(cornerRadius: Theme.Radius.pad))
            .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: Theme.Stroke.rule) }
            HStack {
                PreviewControls(player: player, target: .sample(sample.id), title: "Audition edit", enabled: true) {
                    do { player.toggleSample(try edit.apply(to: sample)) }
                    catch { self.error = error.localizedDescription }
                }
                Spacer()
                Button("Reset") { var reset = SampleEdit(sample); if reset.speed == 0 { reset.speed = 16384 }; edit = reset }
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Apply Edit") {
                    do { apply(try edit.apply(to: sample)); dismiss() }
                    catch { self.error = error.localizedDescription }
                }.buttonStyle(.filled).keyboardShortcut(.defaultAction)
            }
        }
        .padding(Theme.Space.x24)
        .frame(width: 680)
        .themeGround()
        .onChange(of: edit) { _, _ in player.stop() }
        .onDisappear { player.stop() }
        .alert("Cannot edit sample", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) { error = nil }
        } message: { Text(error ?? "") }
    }
}
