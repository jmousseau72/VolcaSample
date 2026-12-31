import SwiftUI
import VolcaCore

/// Ten part lanes of 16 steps. The lanes are one stop in the Tab order: arrow
/// keys move a cursor over the steps, the part names and the step numbers.
struct PatternLanes<PartEditor: View>: View {
    let pattern: VolcaPattern
    let samples: [VolcaSample]
    let editable: Bool
    let currentStep: Int?
    @Binding var selectedPart: Int
    @Binding var editedPart: Int?
    var isFocused: FocusState<Bool>.Binding
    let toggleStep: (Int) -> Void
    let toggleHit: (Int, Int) -> Void
    let toggleMute: (Int) -> Void
    @ViewBuilder let partEditor: (Int) -> PartEditor
    @State private var cursor = StepCursor(part: 0, step: 0)
    @State private var openedByKeyboard = false

    var body: some View {
        VStack(spacing: 0) {
            StepHeader(pattern: pattern, editable: editable, cursor: visibleCursor, toggle: { step in click(StepCursor(part: StepCursor.header, step: step)) { toggleStep(step) } })
                .equatable()
            ForEach(pattern.tracks) { track in
                let sample = samples[track.sampleIndex]
                PartLane(track: track, activeSteps: pattern.activeSteps, sampleName: sample.name, editable: editable,
                         isSelected: selectedPart == track.id, cursorStep: visibleCursor?.part == track.id ? visibleCursor?.step : nil,
                         open: { click(StepCursor(part: track.id, step: StepCursor.name)) { open(track.id) } },
                         toggleHit: { step in click(StepCursor(part: track.id, step: step)) { toggleHit(track.id, step) } },
                         toggleMute: { toggleMute(track.id) })
                    .equatable()
                    .popover(isPresented: Binding(get: { editedPart == track.id }, set: { if !$0 { editedPart = nil } }),
                             attachmentAnchor: .rect(.rect(CGRect(x: 0, y: 0, width: Theme.Layout.partName, height: Theme.Layout.stepCell))), arrowEdge: .trailing) {
                        partEditor(track.id)
                    }
            }
        }
        .overlay { Playhead(step: currentStep) }
        .focusable()
        .focused(isFocused)
        .focusEffectDisabled()
        .onMoveCommand(perform: move)
        .onKeyPress(.space) { activate(); return .handled }
        // The window focuses the lanes when they appear; Space should play until the user moves there.
        .onAppear { Task { isFocused.wrappedValue = false } }
        .onChange(of: editedPart) { _, part in
            // Closing the editor hands focus back here. Keep it only for the keyboard.
            if part == nil, !openedByKeyboard { Task { isFocused.wrappedValue = false } }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Steps")
    }

    private var visibleCursor: StepCursor? { isFocused.wrappedValue ? cursor : nil }

    /// A click leaves Space to the Play button.
    private func click(_ target: StepCursor, _ action: () -> Void) {
        cursor = target
        openedByKeyboard = false
        action()
        isFocused.wrappedValue = false
    }

    private func open(_ part: Int) {
        selectedPart = part
        if editable { editedPart = part }
    }

    private func move(_ direction: MoveCommandDirection) {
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
        guard editable else { return }
        if cursor.part == StepCursor.header { toggleStep(cursor.step) }
        else if cursor.step == StepCursor.name { openedByKeyboard = true; open(cursor.part) }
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
    let activeSteps: UInt16
    let sampleName: String
    let editable: Bool
    let isSelected: Bool
    let cursorStep: Int?
    let open: () -> Void
    let toggleHit: (Int) -> Void
    let toggleMute: () -> Void

    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.track == b.track && a.activeSteps == b.activeSteps && a.sampleName == b.sampleName && a.editable == b.editable
            && a.isSelected == b.isSelected && a.cursorStep == b.cursorStep
    }

    var body: some View {
        HStack(spacing: 0) {
            nameButton
            ForEach(0..<16, id: \.self) { step in cell(step) }
        }
        .frame(maxHeight: .infinity)
        .overlay(alignment: .top) { LaneRule() }
    }

    private var slot: String { String(format: "%03d", track.sampleIndex) }
    private var nameColor: Theme.Token { !track.enabled ? Theme.faint : isSelected ? Theme.ink : Theme.muted }
    private var nameHelp: String { "\(sampleName)\(track.enabled ? "" : " · Muted"). Click to edit part \(track.id + 1)" }

    private var nameButton: some View {
        Button(action: open) {
            HStack(spacing: 0) {
                Text(slot).themeText(Theme.Text.readout)
                    .foregroundStyle(track.enabled ? Theme.soft : Theme.faint)
                    .frame(width: Theme.Layout.slotNumber, alignment: .leading)
                HoverText(sampleName, role: isSelected ? Theme.Text.bodyStrong : Theme.Text.body,
                          color: nameColor)
                Spacer(minLength: Theme.Space.x8)
            }
            .frame(minHeight: Theme.Layout.stepCell)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .frame(width: Theme.Layout.partName)
        .cursorRing(cursorStep == StepCursor.name)
        .help(nameHelp)
        .contextMenu {
            Button("Edit Part…", action: open).disabled(!editable)
            Button(track.enabled ? "Mute Part" : "Unmute Part", action: toggleMute).disabled(!editable)
        }
        .accessibilityLabel("Part \(track.id + 1), sample \(track.sampleIndex), \(sampleName)")
        .accessibilityValue(track.enabled ? "" : "Muted")
        .accessibilityHint("Edits the part's sound")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityAction(named: track.enabled ? "Mute" : "Unmute", toggleMute)
    }

    private func cell(_ step: Int) -> some View {
        let isHit = track.hasHit(at: step)
        let isActive = activeSteps & (1 << step) != 0
        let plays = isActive && track.enabled
        let isBeat = step.isMultiple(of: 4) && isActive
        let size = isHit ? Theme.Layout.hitDot : isBeat ? Theme.Layout.beatDot : Theme.Layout.offDot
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
        .accessibilityValue(state)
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

private struct Playhead: View {
    let step: Int?

    var body: some View {
        GeometryReader { geometry in
            if let step {
                let column = (geometry.size.width - Theme.Layout.partName) / 16
                Rectangle().fill(Theme.ink)
                    .frame(width: Theme.Stroke.rule, height: geometry.size.height - Theme.Layout.headerRow)
                    .offset(x: Theme.Layout.partName + column * (CGFloat(step) + 0.5) - Theme.Stroke.rule / 2, y: Theme.Layout.headerRow)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private extension View {
    func cursorRing(_ isOn: Bool) -> some View {
        overlay {
            if isOn { RoundedRectangle(cornerRadius: Theme.Radius.pad).strokeBorder(Theme.ink, lineWidth: Theme.Stroke.strong) }
        }
    }
}
