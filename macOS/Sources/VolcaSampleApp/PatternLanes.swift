import AppKit
import SwiftUI
import VolcaCore

/// Ten part lanes of 16 steps. The lanes are one stop in the Tab order: arrow
/// keys move a cursor over the steps, the part names and the step numbers.
struct PatternLanes<PartEditor: View>: View {
    let pattern: VolcaPattern
    let samples: [VolcaSample]
    let editable: Bool
    /// True while the pattern plays or is paused.
    let showsPlayhead: Bool
    let isPlaying: Bool
    let loops: Bool
    /// How far the pattern has come at a moment in time, from 0 to 1.
    let fraction: (Date) -> Double
    /// The part whose sample is playing by itself.
    let auditionedPart: Int?
    @Binding var selectedPart: Int
    @Binding var editedPart: Int?
    var isFocused: FocusState<Bool>.Binding
    let toggleStep: (Int) -> Void
    let toggleHit: (Int, Int) -> Void
    let toggleMute: (Int) -> Void
    let audition: (Int) -> Void
    @ViewBuilder let partEditor: (Int) -> PartEditor
    @State private var cursor = StepCursor(part: 0, step: 0)
    @State private var showsCursor = false
    @State private var openedByKeyboard = false

    var body: some View {
        VStack(spacing: 0) {
            StepHeader(pattern: pattern, editable: editable, cursor: visibleCursor, toggle: { step in click(StepCursor(part: StepCursor.header, step: step)) { toggleStep(step) } })
                .equatable()
            ForEach(pattern.tracks) { track in
                let sample = samples[track.sampleIndex]
                PartLane(track: track, levels: (0..<16).map { pattern.level(part: track.id, step: $0) }, activeSteps: pattern.activeSteps, sampleName: sample.name, editable: editable,
                         isSelected: selectedPart == track.id, isAuditioning: auditionedPart == track.id, cursorStep: visibleCursor?.part == track.id ? visibleCursor?.step : nil,
                         audition: { click(StepCursor(part: track.id, step: StepCursor.name)) { audition(track.id) } },
                         open: { click(StepCursor(part: track.id, step: StepCursor.name)) { open(track.id) } },
                         toggleHit: { step in click(StepCursor(part: track.id, step: step)) { toggleHit(track.id, step) } },
                         toggleMute: { toggleMute(track.id) })
                    .equatable()
                    .overlay(alignment: .leading) {
                        // Lies over the lane's edit button, so that the editor points at it.
                        Color.clear
                            .frame(width: Theme.Layout.transportButton, height: Theme.Layout.transportButton)
                            .popover(isPresented: Binding(get: { editedPart == track.id }, set: { if !$0 { editedPart = nil } }), arrowEdge: .trailing) {
                                partEditor(track.id)
                            }
                            .padding(.leading, Theme.Layout.partName - Theme.Space.x8 - Theme.Layout.transportButton)
                            .allowsHitTesting(false)
                            .accessibilityHidden(editedPart != track.id)
                    }
            }
        }
        // Behind the lanes, so that the playhead never covers a dot.
        .background {
            ZStack {
                VStack(spacing: 0) {
                    Color.clear.frame(height: Theme.Layout.headerRow)
                    ForEach(pattern.tracks) { _ in
                        Color.clear.frame(maxHeight: .infinity).overlay(alignment: .top) { LaneRule() }
                    }
                }
                if showsPlayhead {
                    Playhead(steps: (0..<16).filter(pattern.isStepActive), isPlaying: isPlaying, loops: loops, fraction: fraction)
                }
            }
        }
        .focusable()
        .focused(isFocused)
        .focusEffectDisabled()
        .onMoveCommand(perform: move)
        .onKeyPress(.space) { activate(); return .handled }
        .onKeyPress(.return) {
            guard editable, cursor.part != StepCursor.header, cursor.step == StepCursor.name else { return .ignored }
            openedByKeyboard = true
            open(cursor.part)
            return .handled
        }
        // Focus also arrives with a new window, a click between the dots, a closed editor or a return from
        // another app. Only Tab keeps it, so that otherwise Space plays and no step looks chosen.
        .onAppear { Task { isFocused.wrappedValue = false } }
        .onChange(of: isFocused.wrappedValue) { _, focused in
            if !focused { showsCursor = false }
            else if openedByKeyboard || Self.isTabbing { showsCursor = true }
            else { Task { isFocused.wrappedValue = false } }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Steps")
    }

    private var visibleCursor: StepCursor? { showsCursor ? cursor : nil }

    private static var isTabbing: Bool {
        guard let event = NSApp.currentEvent, event.type == .keyDown || event.type == .keyUp else { return false }
        return event.keyCode == 48
    }

    /// A click leaves Space to the Play button.
    private func click(_ target: StepCursor, _ action: () -> Void) {
        cursor = target
        if target.part != StepCursor.header { selectedPart = target.part }
        openedByKeyboard = false
        action()
        isFocused.wrappedValue = false
    }

    private func open(_ part: Int) {
        selectedPart = part
        if editable { editedPart = part }
    }

    private func move(_ direction: MoveCommandDirection) {
        openedByKeyboard = false
        switch direction {
        case .left: cursor.step = max(cursor.part == StepCursor.header ? 0 : StepCursor.name, cursor.step - 1)
        case .right: cursor.step = min(15, cursor.step + 1)
        case .up: cursor.part = max(StepCursor.header, cursor.part - 1)
        case .down: cursor.part = min(pattern.tracks.count - 1, cursor.part + 1)
        @unknown default: break
        }
        if cursor.part == StepCursor.header { cursor.step = max(0, cursor.step) } else { selectedPart = cursor.part }
    }

    private func activate() {
        if cursor.part != StepCursor.header, cursor.step == StepCursor.name { audition(cursor.part); return }
        guard editable else { return }
        if cursor.part == StepCursor.header { toggleStep(cursor.step) }
        else { toggleHit(cursor.part, cursor.step) }
    }
}

private struct StepCursor: Equatable {
    static let header = -1
    static let name = -1
    var part: Int
    var step: Int
}

private struct StepHeader: View, Equatable {
    let pattern: VolcaPattern
    let editable: Bool
    let cursor: StepCursor?
    let toggle: (Int) -> Void

    nonisolated static func == (a: Self, b: Self) -> Bool { a.pattern == b.pattern && a.editable == b.editable && a.cursor == b.cursor }

    var body: some View {
        HStack(spacing: 0) {
            Text("Part").themeText(Theme.Text.small).foregroundStyle(Theme.soft)
                .frame(width: Theme.Layout.partName, alignment: .leading)
            ForEach(0..<16, id: \.self) { step in
                let isActive = pattern.isStepActive(step)
                Button { toggle(step) } label: {
                    Text("\(step + 1)").themeText(Theme.Text.step)
                        .strikethrough(!isActive)
                        .foregroundStyle(!isActive ? Theme.faint : step.isMultiple(of: 4) ? Theme.ink : Theme.soft)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focusable(false)
                .disabled(!editable)
                .cursorRing(cursor?.part == StepCursor.header && cursor?.step == step)
                .help(isActive ? "Skip step \(step + 1) in every part" : "Play step \(step + 1) again")
                .accessibilityLabel("Step \(step + 1)")
                .accessibilityValue(isActive ? "Plays" : "Skipped")
            }
        }
        .frame(height: Theme.Layout.headerRow)
    }
}

private struct PartLane: View, Equatable {
    let track: VolcaPattern.Track
    /// How loud a hit on each step plays, 0–127.
    let levels: [Int]
    let activeSteps: UInt16
    let sampleName: String
    let editable: Bool
    let isSelected: Bool
    let isAuditioning: Bool
    let cursorStep: Int?
    let audition: () -> Void
    let open: () -> Void
    let toggleHit: (Int) -> Void
    let toggleMute: () -> Void

    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.track == b.track && a.levels == b.levels && a.activeSteps == b.activeSteps && a.sampleName == b.sampleName && a.editable == b.editable
            && a.isSelected == b.isSelected && a.isAuditioning == b.isAuditioning && a.cursorStep == b.cursorStep
    }

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 0) {
                nameButton
                TransportButton(symbol: "slider.horizontal.3", label: "Edit part \(track.id + 1)", showsFocus: false, action: open)
                    .focusable(false)
                    .disabled(!editable)
                    .padding(.trailing, Theme.Space.x8)
            }
            .frame(width: Theme.Layout.partName)
            ForEach(0..<16, id: \.self) { step in cell(step) }
        }
        .frame(maxHeight: .infinity)
    }

    /// The keyboard cursor selects the part it is on, so a bright name marks it without a ring.
    private var nameColor: Theme.Token { !track.enabled ? Theme.faint : isSelected ? Theme.ink : Theme.muted }
    private var nameHelp: String { "\(sampleName) · slot \(String(format: "%03d", track.sampleIndex))\(track.enabled ? "" : " · Muted")\nClick to hear it" }

    private var nameButton: some View {
        Button(action: audition) {
            HStack(spacing: 0) {
                Text("\(track.id + 1)").themeText(Theme.Text.readout)
                    .foregroundStyle(track.enabled ? Theme.soft : Theme.faint)
                    .frame(width: Theme.Layout.partNumber, alignment: .leading)
                HoverText(sampleName, role: Theme.Text.body,
                          color: nameColor)
                if isAuditioning {
                    Image(systemName: "speaker.wave.2.fill")
                        .font(.system(size: Theme.Layout.speakerIcon))
                        .foregroundStyle(Theme.ink)
                        .fixedSize()
                        .padding(.leading, Theme.Space.x8)
                        .accessibilityHidden(true)
                }
                Spacer(minLength: Theme.Space.x8)
            }
            .frame(minHeight: Theme.Layout.stepCell)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .help(nameHelp)
        .contextMenu {
            Button("Audition Sample", action: audition)
            Button("Edit Part…", action: open).disabled(!editable)
            Button(track.enabled ? "Mute Part" : "Unmute Part", action: toggleMute).disabled(!editable)
        }
        .accessibilityLabel("Part \(track.id + 1), sample \(track.sampleIndex), \(sampleName)")
        .accessibilityValue(track.enabled ? "" : "Muted")
        .accessibilityHint("Plays the sample")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityAction(named: track.enabled ? "Mute" : "Unmute", toggleMute)
    }

    private func hitSize(_ level: Int) -> CGFloat {
        let quietest = Theme.Layout.quietestHitDot
        return quietest + (Theme.Layout.hitDot - quietest) * CGFloat(level) / 127
    }

    private func cell(_ step: Int) -> some View {
        let isHit = track.hasHit(at: step)
        let isActive = activeSteps & (1 << step) != 0
        let plays = isActive && track.enabled
        let isBeat = step.isMultiple(of: 4) && isActive
        let size = isHit ? hitSize(levels[step]) : isBeat ? Theme.Layout.beatDot : Theme.Layout.offDot
        let color = isHit ? (plays ? Theme.accent : Theme.faint) : (isBeat ? Theme.faint : Theme.dot)
        let state = !isHit ? "Off" : plays ? "Hit" : isActive ? "Hit, part muted" : "Hit, step skipped"
        return Button { toggleHit(step) } label: {
            Circle()
                .fill(color)
                .frame(width: size, height: size)
                .frame(maxWidth: .infinity)
                .frame(height: Theme.Layout.stepCell)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .disabled(!editable)
        .cursorRing(cursorStep == step)
        .accessibilityLabel("Part \(track.id + 1), step \(step + 1)")
        .help(isHit ? "Level \(levels[step])" : "")
        .accessibilityValue(isHit ? "\(state), level \(levels[step])" : state)
        .accessibilityAddTraits(.isToggle)
    }
}

/// Text that turns to ink under the pointer.
struct HoverText: View {
    let text: String
    let role: Theme.TypeRole
    let color: Theme.Token
    @State private var isHovered = false

    init(_ text: String, role: Theme.TypeRole, color: Theme.Token) {
        self.text = text
        self.role = role
        self.color = color
    }

    var body: some View {
        Text(text).themeText(role).lineLimit(1).truncationMode(.tail)
            .foregroundStyle(isHovered ? Theme.ink : color)
            .onHover { isHovered = $0 }
    }
}

/// It glides even with Reduce Motion on, because its movement is the timing it shows.
private struct Playhead: View {
    /// The steps that play, in order.
    let steps: [Int]
    let isPlaying: Bool
    let loops: Bool
    let fraction: (Date) -> Double

    var body: some View {
        GeometryReader { geometry in
            let column = (geometry.size.width - Theme.Layout.partName) / 16
            TimelineView(.animation(paused: !isPlaying)) { context in
                let position = position(at: context.date)
                Rectangle().fill(Theme.ink)
                    .frame(width: Theme.Stroke.rule, height: geometry.size.height - Theme.Layout.headerRow)
                    .offset(x: Theme.Layout.partName + column * (position + 0.5) - Theme.Stroke.rule / 2, y: Theme.Layout.headerRow)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// The line is on a dot when its step sounds. Halfway to a step that is not next to
    /// it, as at the end of the pattern or before a skipped step, it crosses over.
    private func position(at date: Date) -> Double {
        guard !steps.isEmpty else { return 0 }
        let progress = fraction(date) * Double(steps.count)
        let index = min(steps.count - 1, Int(progress))
        let phase = min(1, progress - Double(index))
        if phase < 0.5 { return Double(steps[index]) + phase }
        if index == steps.count - 1, !loops { return Double(steps[index]) + 0.5 }
        return Double(steps[(index + 1) % steps.count]) - (1 - phase)
    }
}

private extension View {
    func cursorRing(_ isOn: Bool) -> some View {
        overlay {
            if isOn {
                Circle().strokeBorder(Theme.ink, lineWidth: Theme.Stroke.strong)
                    .frame(width: Theme.Layout.cursorRing, height: Theme.Layout.cursorRing)
            }
        }
    }
}
