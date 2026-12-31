import SwiftUI
import VolcaCore

struct SampleEditorView: View {
    let sample: VolcaSample
    @ObservedObject var player: AudioPreviewPlayer
    let apply: (VolcaSample) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var edit: SampleEdit
    @State private var error: String?
    @State private var isEditingReadout = false
    @FocusState private var nameFocused: Bool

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

    private var isAuditioning: Bool { player.playhead.target == .sample(sample.id) && player.playhead.state != .stopped }
    /// Where the audition is within the whole sample. A reversed edit runs from the end handle back.
    private var playhead: Double? {
        guard isAuditioning else { return nil }
        let travelled = player.playhead.fraction * (trimRange.upperBound - trimRange.lowerBound)
        return edit.reverse ? trimRange.upperBound - travelled : trimRange.lowerBound + travelled
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            TrimWaveform(sample: sample, playhead: playhead, trimRange: trimRange,
                         setStart: { startFrame.wrappedValue = Int(($0 * sampleFrames).rounded()) },
                         setEnd: { endFrame.wrappedValue = Int(($0 * sampleFrames).rounded()) })
                .padding(.top, Theme.Space.x28)
            lanes.padding(.top, Theme.Space.x20)
            HStack(spacing: Theme.Space.x8) {
                toggle("Reverse", isOn: $edit.reverse)
                toggle("Normalize peak", isOn: $edit.normalize)
                Spacer()
                Text("\(formatBytes(max(0, edit.end - edit.start) * 2)) · \(String(format: "%.3f s", duration))")
                    .themeText(Theme.Text.readout).foregroundStyle(Theme.soft)
                    .accessibilityLabel("Result")
                    .accessibilityValue("\(formatBytes(max(0, edit.end - edit.start) * 2)), \(String(format: "%.3f seconds", duration))")
            }
            .padding(.top, Theme.Space.x16)
            Spacer(minLength: Theme.Space.x16)
            footer
        }
        .padding(Theme.Space.x32)
        .frame(width: Theme.Layout.editSheet.width, height: Theme.Layout.editSheet.height)
        .themeGround()
        .focusEffectDisabled()
        // Start with nothing focused, so Space auditions.
        .onAppear { Task { nameFocused = false } }
        .onChange(of: edit) { _, _ in player.stop() }
        .onDisappear { player.stop() }
        .alert("Cannot edit sample", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) { error = nil }
        } message: { Text(error ?? "") }
    }

    private func applyEdit() {
        do { apply(try edit.apply(to: sample)); dismiss() }
        catch { self.error = error.localizedDescription }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Theme.Layout.titleGap) {
            Text(String(format: "Slot %03d · name", sample.id)).themeText(Theme.Text.readout).foregroundStyle(Theme.soft)
            HStack(alignment: .bottom, spacing: Theme.Space.x16) {
                TextField("Name", text: $edit.name, prompt: Text("Name").foregroundStyle(Theme.soft))
                    .textFieldStyle(.plain)
                    .themeText(Theme.Text.titleSmall)
                    .focused($nameFocused)
                    .onSubmit(applyEdit)
                    .accessibilityLabel("Sample name")
                    .padding(.bottom, Theme.Space.x8)
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(nameFocused ? Theme.ink : Theme.faint)
                            .frame(height: nameFocused ? Theme.Stroke.strong : Theme.Stroke.rule)
                    }
                HStack(spacing: 0) {
                    let isOver = edit.name.utf8.count > 24
                    Text("\(edit.name.utf8.count)/24").themeText(isOver ? Theme.Text.readoutStrong : Theme.Text.readout)
                        .foregroundStyle(isOver ? Theme.ink : Theme.soft)
                        .accessibilityLabel("\(edit.name.utf8.count) of 24 characters")
                    Text(" · 31,250 Hz · 16-bit mono").themeText(Theme.Text.readout).foregroundStyle(Theme.soft)
                }
                .fixedSize()
                .padding(.bottom, Theme.Space.x8)
            }
        }
    }

    private var lanes: some View {
        VStack(spacing: 0) {
            lane("Trim start") {
                DotSlider(value: Binding(get: { Double(edit.start) }, set: { startFrame.wrappedValue = Int($0.rounded()) }),
                          range: 0...max(1, sampleFrames - 1), label: "Trim start", valueText: seconds(edit.start))
            } readout: {
                FrameReadout(label: "Trim start", frame: startFrame, isEditing: $isEditingReadout)
            }
            lane("Trim end") {
                DotSlider(value: Binding(get: { Double(edit.end) }, set: { endFrame.wrappedValue = Int($0.rounded()) }),
                          range: 1...max(2, sampleFrames), label: "Trim end", valueText: seconds(edit.end))
            } readout: {
                FrameReadout(label: "Trim end", frame: endFrame, isEditing: $isEditingReadout)
            }
            lane("Level") {
                DotSlider(value: levelPercent, range: 0...100, label: "Sample level",
                          valueText: String(format: "%.0f percent", levelPercent.wrappedValue))
            } readout: { Text(String(format: "%.0f%%", levelPercent.wrappedValue)) }
            lane("Speed") {
                DotSlider(value: speedRatio, range: (1.0 / 16384)...(65535.0 / 16384), origin: 1, label: "Sample speed",
                          valueText: String(format: "%.2f times", speedRatio.wrappedValue), reset: 1)
                    .help("Double-click to return to 1.00×")
            } readout: { Text(String(format: "%.2f×", speedRatio.wrappedValue)) }
        }
        .overlay(alignment: .bottom) { LaneRule() }
    }

    private func lane(_ label: String, @ViewBuilder slider: () -> some View, @ViewBuilder readout: () -> some View) -> some View {
        HStack(spacing: 0) {
            Text(label).themeText(Theme.Text.body).accessibilityHidden(true)
                .frame(width: Theme.Layout.editLabel, alignment: .leading)
            slider()
            readout().themeText(Theme.Text.readout).foregroundStyle(Theme.muted)
                .frame(width: Theme.Layout.editReadout, alignment: .trailing)
        }
        .frame(height: Theme.Layout.editLane)
        .overlay(alignment: .top) { LaneRule() }
    }

    private func seconds(_ frame: Int) -> String {
        String(format: "%.3f seconds", Double(frame) / VolcaSample.sampleRate)
    }

    private func toggle(_ title: String, isOn: Binding<Bool>) -> some View {
        Button(title) { isOn.wrappedValue.toggle() }
            .buttonStyle(PillButtonStyle(kind: isOn.wrappedValue ? .filled : .off))
            .accessibilityValue(isOn.wrappedValue ? "On" : "Off")
            .accessibilityAddTraits(.isToggle)
    }

    private var footer: some View {
        HStack(spacing: Theme.Space.x16) {
            Button {
                do { player.toggleSample(try edit.apply(to: sample)) }
                catch { self.error = error.localizedDescription }
            } label: {
                let isPlaying = isAuditioning && player.playhead.state == .playing
                HStack(spacing: Theme.Space.x16) {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .foregroundStyle(Theme.ink)
                        .offset(x: isPlaying ? 0 : Theme.Stroke.rule)
                        .frame(width: Theme.Layout.auditionButton, height: Theme.Layout.auditionButton)
                        .overlay { Circle().strokeBorder(Theme.faint, lineWidth: Theme.Stroke.rule) }
                    Text(isPlaying ? "Pause" : "Audition")
                }
            }
            .buttonStyle(TextButtonStyle())
            .keyboardShortcut(nameFocused || isEditingReadout ? nil : KeyboardShortcut(.space, modifiers: []))
            .help("Hear the edit without applying it")
            Button("Reset") { var reset = SampleEdit(sample); if reset.speed == 0 { reset.speed = 16384 }; edit = reset }
                .buttonStyle(TextButtonStyle())
            Spacer()
            // While a number is being typed, Return and Escape belong to it.
            Button("Cancel", role: .cancel) { dismiss() }
                .buttonStyle(TextButtonStyle())
                .keyboardShortcut(isEditingReadout ? nil : .cancelAction)
            Button("Apply edit", action: applyEdit)
            .buttonStyle(PillButtonStyle(kind: .filled, height: Theme.Layout.primaryPill, padding: Theme.Space.x16, role: Theme.Text.bodyStrong))
            .keyboardShortcut(isEditingReadout ? nil : .defaultAction)
        }
    }
}

/// The waveform with two draggable trim handles.
private struct TrimWaveform: View {
    let sample: VolcaSample
    let playhead: Double?
    let trimRange: ClosedRange<Double>
    let setStart: (Double) -> Void
    let setEnd: (Double) -> Void

    var body: some View {
        SampleWaveform(sample: sample, playhead: playhead, trimRange: trimRange)
            .overlay {
                GeometryReader { geometry in
                    let width = geometry.size.width
                    handle(at: trimRange.lowerBound, width: width, height: geometry.size.height, set: setStart)
                        // When the handles meet, keep the one that still has room to move on top.
                        .zIndex(trimRange.lowerBound > 0.5 ? 1 : 0)
                    handle(at: trimRange.upperBound, width: width, height: geometry.size.height, set: setEnd)
                }
                .coordinateSpace(name: "waveform")
                .accessibilityHidden(true)
            }
    }

    private func handle(at fraction: Double, width: CGFloat, height: CGFloat, set: @escaping (Double) -> Void) -> some View {
        Rectangle().fill(Theme.accent).frame(width: Theme.Stroke.rule, height: height)
            .overlay(alignment: .top) {
                Circle().fill(Theme.accent)
                    .frame(width: Theme.Layout.trimDot, height: Theme.Layout.trimDot)
                    .offset(y: -Theme.Layout.trimDot / 2)
            }
            .frame(width: Theme.Layout.target)
            .contentShape(Rectangle().inset(by: -Theme.Layout.trimDot / 2))
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("waveform")).onChanged { drag in
                set(Double(max(0, min(1, drag.location.x / max(1, width)))))
            })
            .position(x: width * fraction, y: height / 2)
    }
}

/// A trim position in samples and seconds. Click to type a sample number.
private struct FrameReadout: View {
    let label: String
    @Binding var frame: Int
    @Binding var isEditing: Bool
    @State private var isOpen = false
    @State private var text = ""
    @State private var original = 0
    @FocusState private var isFocused: Bool

    var body: some View {
        if isOpen {
            TextField(label, text: $text)
                .textFieldStyle(.plain)
                .multilineTextAlignment(.trailing)
                .focused($isFocused)
                .overlay(alignment: .bottom) { Rectangle().fill(Theme.ink).frame(height: Theme.Stroke.rule).offset(y: Theme.Stroke.strong) }
                .frame(width: Theme.Layout.editReadout / 2)
                // Follows the typing, so Apply never misses an unfinished edit.
                .onChange(of: text) { _, text in if let value = Self.number(text) { frame = value } }
                .onSubmit(close)
                .onExitCommand { frame = original; close() }
                .onChange(of: isFocused) { _, focused in if !focused { close() } }
                .onAppear { isFocused = true }
                .accessibilityLabel("\(label) in samples")
        } else {
            Button("\(frame.formatted(.number.locale(Locale(identifier: "en_US")))) · \(String(format: "%.3f s", Double(frame) / VolcaSample.sampleRate))") {
                original = frame
                text = "\(frame)"
                isOpen = true
                isEditing = true
            }
            .buttonStyle(TextButtonStyle(role: Theme.Text.readout))
            .help("Click to type a sample number")
            .accessibilityLabel("\(label) in samples")
            .accessibilityValue("\(frame)")
        }
    }

    private func close() {
        guard isOpen else { return }
        isOpen = false
        isEditing = false
    }

    private static func number(_ text: String) -> Int? {
        Int(text.filter { !$0.isWhitespace && $0 != "," && $0 != "." })
    }
}
