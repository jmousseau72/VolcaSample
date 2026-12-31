import SwiftUI
import VolcaCore

/// Patterns chained into a song: one lane per section, each drawn where it falls in the song.
struct SongView: View {
    @ObservedObject var connection: MIDIConnection
    @ObservedObject var player: AudioPreviewPlayer
    @ObservedObject var workspace: WorkspaceState
    @ObservedObject var document: SongDocument
    @State private var editingTempo = false
    @State private var isRenaming = false
    @State private var dropTarget: VolcaSong.Section.ID?
    @FocusState private var lanesFocused: Bool

    private var library: VolcaLibrary { connection.library! }
    private var song: VolcaSong { document.song }
    private var isCurrent: Bool { player.playhead.target == .song && player.playhead.state != .stopped }
    private var isPlaying: Bool { isCurrent && player.playhead.state == .playing }
    private var playingSection: UUID? { isCurrent ? player.playhead.songPosition?.sectionID : nil }

    /// A section with its place in the song, in steps.
    private struct Placement: Identifiable {
        let index: Int
        let section: VolcaSong.Section
        let pattern: VolcaPattern
        let start: Int
        let length: Int
        var id: UUID { section.id }
    }

    private var placements: [Placement] {
        var start = 0
        return song.sections.enumerated().map { index, section in
            let pattern = library.patterns[section.patternID]
            let length = VolcaSong.stepCount(of: pattern) * section.repeats
            defer { start += length }
            return Placement(index: index, section: section, pattern: pattern, start: start, length: length)
        }
    }

    var body: some View {
        let placements = placements
        let total = placements.last.map { $0.start + $0.length } ?? 0
        TwoColumnScreen { leftColumn(total) } right: { rightColumn(placements, total: total) }
            .onAppear {
                if document.selectedIndex == nil { document.select(0) }
                Task { lanesFocused = true }
            }
            .onChange(of: song) { _, song in player.updateSong(song, library: library) }
            .sheet(isPresented: $isRenaming) {
                SongNameEditor(name: song.name) { name in document.edit { $0.name = name } }
            }
    }

    // MARK: Left column

    @ViewBuilder
    private func leftColumn(_ total: Int) -> some View {
        let count = song.sections.count
        let length = clock(VolcaSong.seconds(steps: total, tempo: song.tempo))
        ColumnHeader(caption: "Song", title: song.displayName,
                     meta: "\(count) section\(count == 1 ? "" : "s") · " + (isCurrent ? "\(clock(player.playhead.elapsed)) / \(length)" : length))
        HStack(spacing: Theme.Space.x12) {
            RoundPlayButton(isPlaying: isPlaying, label: "Play song") { player.toggleSong(song, library: library) }
                .disabled(song.sections.isEmpty)
                .keyboardShortcut(editingTempo ? nil : KeyboardShortcut(.space, modifiers: []))
                .popover(isPresented: $workspace.showsPreviewLevels, arrowEdge: .trailing) { PreviewLevels(player: player) }
            TempoReadout(tempo: Binding(get: { song.tempo }, set: { tempo in document.edit { $0.tempo = tempo } }), isEditing: $editingTempo)
            Spacer(minLength: 0)
            Button("Loop") { player.loopSong.toggle() }
                .buttonStyle(PillButtonStyle(kind: player.loopSong ? .outline : .off))
                .accessibilityValue(player.loopSong ? "On" : "Off")
                .accessibilityAddTraits(.isToggle)
        }
        .padding(.top, Theme.Space.x28)
        HStack(spacing: Theme.Space.x16) {
            Button("Rename") { isRenaming = true }
            Button("Duplicate", action: document.duplicateSelection)
                .disabled(document.selectedIndex == nil || !document.canAdd)
                .help("Repeat the selected section after itself")
            Button("Remove", action: document.removeSelection)
                .disabled(document.selectedIndex == nil)
                .help("Remove the selected section from the song")
        }
        .buttonStyle(TextButtonStyle())
        .padding(.top, Theme.Space.x16)
        Spacer(minLength: Theme.Space.x24)
        Text("Add a pattern").themeText(Theme.Text.small).foregroundStyle(Theme.soft)
            .padding(.bottom, Theme.Space.x8)
        PatternPad(patterns: library.patterns, selection: nil, tooltip: { "Add \($0.displayName) after the selected section" },
                   hint: "Adds the pattern to the song", select: document.add, menu: { pattern in
                       Button("Add to Song") { document.add(pattern.id) }.disabled(!document.canAdd)
                       Button("Show in Patterns") { show(pattern) }
                   })
                   .disabled(!document.canAdd)
    }

    // MARK: Right column

    private func rightColumn(_ placements: [Placement], total: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Text("Section").accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Text("Repeats").frame(width: Theme.Layout.songRepeats)
                Text("Starts").frame(width: Theme.Layout.songTime, alignment: .trailing)
            }
            .themeText(Theme.Text.small).foregroundStyle(Theme.soft)
            .frame(height: Theme.Layout.headerRow)
            LaneRule()
            if placements.isEmpty {
                Text("Choose a pattern on the left to start the song. Each one you add becomes a section here.")
                    .themeText(Theme.Text.body).foregroundStyle(Theme.muted)
                    .padding(.top, Theme.Space.x16)
            } else {
                lanes(placements, total: total)
            }
        }
    }

    private func lanes(_ placements: [Placement], total: Int) -> some View {
        ScrollViewReader { proxy in
            LaneScroll {
                ForEach(placements) { placement in lane(placement, total: total).id(placement.id) }
            }
            .overlay(alignment: .topLeading) {
                SongPlayhead(fraction: isCurrent ? player.playhead.fraction : nil, height: Theme.Layout.songLane * CGFloat(placements.count))
            }
            .background { laneKeys(count: placements.count) }
            .onChange(of: document.selection) { _, id in if let id { proxy.scrollTo(id) } }
            .onChange(of: playingSection) { _, id in if let id { proxy.scrollTo(id) } }
            .accessibilityLabel("Sections")
        }
    }

    /// Holds the keyboard focus behind the lanes. Around them, every button inside would draw as focused.
    private func laneKeys(count: Int) -> some View {
        Color.clear
            .focusable()
            .focused($lanesFocused)
            .focusEffectDisabled()
            .onKeyPress(keys: [.upArrow, .downArrow]) { press in
                let change = press.key == .upArrow ? -1 : 1
                if press.modifiers.contains(.option) { document.moveSelection(by: change) }
                else { document.select((document.selectedIndex ?? 0) + change) }
                return .handled
            }
            .onKeyPress(keys: [.leftArrow, .rightArrow]) { press in
                guard let index = document.selectedIndex else { return .ignored }
                let section = song.sections[index]
                setRepeats(section, section.repeats + (press.key == .leftArrow ? -1 : 1))
                return .handled
            }
            .onKeyPress(.home) { document.select(0); return .handled }
            .onKeyPress(.end) { document.select(count - 1); return .handled }
            .onDeleteCommand(perform: document.removeSelection)
            .accessibilityHidden(true)
    }

    private func lane(_ placement: Placement, total: Int) -> some View {
        let section = placement.section
        let isSelected = section.id == document.selection
        let start = clock(VolcaSong.seconds(steps: placement.start, tempo: song.tempo))
        return HStack(spacing: 0) {
            HStack(spacing: 0) {
                HStack(spacing: 0) {
                    Text(String(format: "%02d", section.patternID + 1)).themeText(Theme.Text.readout).foregroundStyle(Theme.soft)
                        .frame(width: Theme.Layout.slotNumber, alignment: .leading)
                    HoverText(placement.pattern.displayName, role: Theme.Text.body, color: isSelected ? Theme.ink : Theme.muted)
                    if playingSection == section.id {
                        Image(systemName: "speaker.wave.2.fill").font(.system(size: Theme.Layout.speakerIcon))
                            .foregroundStyle(Theme.ink).padding(.leading, Theme.Space.x8)
                            .accessibilityHidden(true)
                    }
                    Spacer(minLength: Theme.Space.x8)
                }
                .frame(width: Theme.Layout.songName)
                SectionSpan(start: placement.start, length: placement.length, total: total, isSelected: isSelected)
            }
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { play(from: section) }
            .simultaneousGesture(TapGesture().onEnded { document.selection = section.id; lanesFocused = true })
            .draggable(section.id.uuidString)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Section \(placement.index + 1), pattern \(section.patternID + 1), \(placement.pattern.displayName)")
            .accessibilityValue("\(section.repeats) time\(section.repeats == 1 ? "" : "s"), starts at \(start)")
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { document.selection = section.id }
            .accessibilityAction(named: "Play from Here") { play(from: section) }
            .accessibilityAction(named: "Move Up") { document.move(section.id, to: placement.index - 1) }
            .accessibilityAction(named: "Move Down") { document.move(section.id, to: placement.index + 1) }
            LaneStepper(label: "Repeats of section \(placement.index + 1)",
                        value: Binding(get: { section.repeats }, set: { setRepeats(section, $0) }), range: VolcaSong.Section.repeatRange) {
                Text("\(section.repeats)×").foregroundStyle(section.repeats == 1 ? Theme.soft : Theme.ink)
                    .frame(width: Theme.Layout.target)
            }
            .frame(width: Theme.Layout.songRepeats)
            Text(start).themeText(Theme.Text.readout).foregroundStyle(isSelected ? Theme.ink : Theme.muted)
                .frame(width: Theme.Layout.songTime, alignment: .trailing)
                .accessibilityHidden(true)
        }
        .frame(height: Theme.Layout.songLane)
        .overlay(alignment: .bottom) { LaneRule() }
        .overlay {
            if dropTarget == section.id { Rectangle().strokeBorder(Theme.ink, lineWidth: Theme.Stroke.rule).allowsHitTesting(false) }
        }
        .dropDestination(for: String.self) { items, _ in
            guard let id = items.first.flatMap(UUID.init), song.sections.contains(where: { $0.id == id }) else { return false }
            document.move(id, to: placement.index)
            document.selection = id
            return true
        } isTargeted: { targeted in
            if targeted { dropTarget = section.id } else if dropTarget == section.id { dropTarget = nil }
        }
        .contextMenu { menu(placement) }
    }

    @ViewBuilder
    private func menu(_ placement: Placement) -> some View {
        let section = placement.section
        Button("Play from Here") { play(from: section) }
        Menu("Change Pattern") {
            ForEach(library.patterns) { pattern in
                Button(String(format: "%02d · %@", pattern.id + 1, pattern.displayName)) { document.update(section.id) { $0.patternID = pattern.id } }
            }
        }
        Button("Show in Patterns") { show(placement.pattern) }
        Divider()
        Button("Duplicate") { document.selection = section.id; document.duplicateSelection() }.disabled(!document.canAdd)
        Button("Move Up") { document.move(section.id, to: placement.index - 1) }.disabled(placement.index == 0)
        Button("Move Down") { document.move(section.id, to: placement.index + 1) }.disabled(placement.index == song.sections.count - 1)
        Button("Remove") { document.selection = section.id; document.removeSelection() }
    }

    private func setRepeats(_ section: VolcaSong.Section, _ repeats: Int) {
        guard VolcaSong.Section.repeatRange.contains(repeats) else { return }
        document.update(section.id) { $0.repeats = repeats }
    }

    private func play(from section: VolcaSong.Section) {
        document.selection = section.id
        player.playSong(song, library: library, from: section.id)
    }

    private func show(_ pattern: VolcaPattern) {
        workspace.patternID = pattern.id
        workspace.section = .patterns
    }

    private func clock(_ seconds: Double) -> String {
        let whole = Int(seconds)
        return String(format: "%d:%02d", whole / 60, whole % 60)
    }
}

/// A section's stretch of the song: a line as long as it lasts, ending in a dot.
private struct SectionSpan: View {
    let start: Int
    let length: Int
    let total: Int
    let isSelected: Bool

    var body: some View {
        GeometryReader { geometry in
            let dot = isSelected ? Theme.Layout.selectedDurationDot : Theme.Layout.durationDot
            let scale = geometry.size.width / CGFloat(max(1, total))
            let width = max(dot, CGFloat(length) * scale)
            let color = isSelected ? Theme.accent : Theme.faint
            ZStack(alignment: .trailing) {
                Rectangle().fill(color).frame(height: isSelected ? Theme.Stroke.strong : Theme.Stroke.rule)
                Circle().fill(color).frame(width: dot, height: dot)
            }
            .frame(width: width)
            .offset(x: min(CGFloat(start) * scale, geometry.size.width - width))
            .frame(maxHeight: .infinity)
        }
    }
}

private struct SongPlayhead: View {
    let fraction: Double?
    let height: CGFloat

    var body: some View {
        GeometryReader { geometry in
            if let fraction {
                let width = geometry.size.width - Theme.Layout.songName - Theme.Layout.songRepeats - Theme.Layout.songTime
                Rectangle().fill(Theme.ink)
                    .frame(width: Theme.Stroke.rule, height: min(height, geometry.size.height))
                    .offset(x: Theme.Layout.songName + width * fraction)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct SongNameEditor: View {
    let apply: (String) -> Void
    @State private var name: String
    @FocusState private var nameFocused: Bool
    @Environment(\.dismiss) private var dismiss

    init(name: String, apply: @escaping (String) -> Void) {
        self.apply = apply
        _name = State(initialValue: name)
    }

    private var isValid: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty && name.utf8.count <= VolcaSong.maximumNameLength
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.x32) {
            SheetTitleField(caption: "Song · name", label: "Song name", name: $name, limit: VolcaSong.maximumNameLength,
                            isFocused: $nameFocused, submit: applyName)
            SheetFooter(action: "Apply name", isEnabled: isValid, perform: applyName, cancel: { dismiss() }) { EmptyView() }
        }
        .padding(Theme.Space.x32)
        .frame(width: Theme.Layout.renameSheet)
        .themeGround()
        .focusEffectDisabled()
        .onAppear { nameFocused = true }
    }

    private func applyName() {
        guard isValid else { return }
        apply(name)
        dismiss()
    }
}
