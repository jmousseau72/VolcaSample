import SwiftUI
import VolcaCore

/// Patterns chained into a song: a numbered dot for each section, 16 to a row.
/// The 16 rows hold the longest song there can be, so the grid never scrolls.
struct SongView: View {
    @ObservedObject var connection: MIDIConnection
    @ObservedObject var player: AudioPreviewPlayer
    /// Used for the last redraw while the library is being closed.
    let shownLibrary: VolcaLibrary
    @ObservedObject var workspace: WorkspaceState
    @ObservedObject var document: SongDocument
    @State private var editingTempo = false
    @State private var dropTarget: VolcaSong.Section.ID?
    /// The first digit of a pattern number being typed.
    @State private var typedDigit = ""
    /// The pad under the pointer.
    @State private var hoveredPad: Int?
    @FocusState private var gridFocused: Bool

    private var library: VolcaLibrary { connection.library ?? shownLibrary }
    private var song: VolcaSong { document.song }
    private var isCurrent: Bool { player.playhead.target == .song && player.playhead.state != .stopped }
    private var isPlaying: Bool { isCurrent && player.playhead.state == .playing }
    private var playingSection: UUID? { isCurrent ? player.playhead.songPosition?.sectionID : nil }

    /// A section with its place in the song.
    private struct Placement: Identifiable {
        let index: Int
        let section: VolcaSong.Section
        let pattern: VolcaPattern
        /// In steps from the start of the song.
        let start: Int
        var id: UUID { section.id }
    }

    private var placements: [Placement] {
        var start = 0
        return song.sections.enumerated().map { index, section in
            let pattern = library.patterns[section.patternID]
            defer { start += VolcaSong.stepCount(of: pattern) * section.repeats }
            return Placement(index: index, section: section, pattern: pattern, start: start)
        }
    }

    var body: some View {
        let placements = placements
        let total = song.sections.reduce(0) { $0 + VolcaSong.stepCount(of: library.patterns[$1.patternID]) * $1.repeats }
        TwoColumnScreen { leftColumn(total) } right: { grid(placements, total: total) }
            .onAppear {
                if document.selectedIndex == nil { document.select(0) }
                Task { gridFocused = true }
            }
            .onChange(of: document.selection) { if !isPlaying { typedDigit = "" } }
            // The marker is where the song is.
            .onChange(of: playingSection) { _, id in
                document.isFollowingPlayback = id != nil
                if let id, song.sections.contains(where: { $0.id == id }) { document.selection = id }
            }
            .onChange(of: player.finishedSongs) { document.select(0) }
            .onDisappear { document.isFollowingPlayback = false }
            .onAppear(perform: matchPatterns)
            .onChange(of: selectedPatternID) { _, id in if let id { workspace.patternID = id } }
            .onChange(of: song) { _, song in player.updateSong(song, library: library) }
    }

    // MARK: Left column

    @ViewBuilder
    private func leftColumn(_ total: Int) -> some View {
        let count = song.sections.count
        let length = clock(VolcaSong.seconds(steps: total, tempo: song.tempo))
        SongHeader(document: document,
                   meta: "\(count) section\(count == 1 ? "" : "s") · " + (isCurrent ? "\(clock(player.playhead.elapsed)) / \(length)" : length),
                   editingTempo: $editingTempo) { gridFocused = true }
        HStack(spacing: Theme.Space.x8) {
            RoundPlayButton(isPlaying: isPlaying, label: "Play song") { player.toggleSong(song, library: library, from: document.selection) }
                .disabled(song.sections.isEmpty)
                .keyboardShortcut(editingTempo || document.nameDraft != nil ? nil : KeyboardShortcut(.space, modifiers: []))
                .popover(isPresented: $workspace.showsPreviewLevels, arrowEdge: .trailing) { PreviewLevels(player: player) }
            HStack(spacing: 0) {
                TransportButton(symbol: "stop.fill", label: isCurrent ? "Stop" : "Back to the first section", action: stop)
                TransportButton(symbol: "backward.fill", label: "Previous section") { step(-1) }
                TransportButton(symbol: "forward.fill", label: "Next section") { step(1) }
            }
            .disabled(song.sections.isEmpty)
            Spacer(minLength: 0)
            Button("Loop") { player.loopSong.toggle() }
                .buttonStyle(PillButtonStyle(kind: player.loopSong ? .outline : .off))
                .accessibilityValue(player.loopSong ? "On" : "Off")
                .accessibilityAddTraits(.isToggle)
        }
        .padding(.top, Theme.Space.x16)
        HStack(spacing: Theme.Space.x8) {
            Button("Duplicate", action: document.duplicateSelection)
                .disabled(document.selectedIndex == nil || !document.canAdd)
                .help("Repeat the selected section after itself")
            Button("Remove Pat", action: document.removeSelection)
                .disabled(document.selectedIndex == nil)
                .help("Remove the selected section from the song")
                .accessibilityLabel("Remove pattern")
            Button("Remove All", action: document.removeAll)
                .disabled(song.sections.isEmpty)
                .help("Remove every section from the song. Undo brings them back.")
        }
        .buttonStyle(TextButtonStyle())
        .padding(.top, Theme.Space.x12)
        selectionDetail
            .padding(.top, Theme.Space.x8)
        Spacer(minLength: Theme.Space.x8)
        Text(padCaption).themeText(Theme.Text.small).foregroundStyle(hoveredPad == nil || !typedDigit.isEmpty ? Theme.soft : Theme.ink)
            .lineLimit(1)
            .padding(.bottom, Theme.Space.x8)
        PatternPad(patterns: library.patterns, selection: document.selectedIndex.map { song.sections[$0].patternID }, tooltip: { padHelp($0) },
                   hint: document.assignedIndex == nil ? "Adds the pattern to the end of the song" : "Sets the pattern of the selected section",
                   marksUsed: true, hovered: $hoveredPad, select: document.choose, menu: { pattern in
                       Button("Insert After Selected Section") { document.add(pattern.id) }.disabled(!document.canAdd || document.selectedIndex == nil)
                       Button("Show in Patterns") { show(pattern) }
                   })
                   .disabled(document.assignedIndex == nil && !document.canAdd)
    }

    private func padHelp(_ pattern: VolcaPattern) -> String {
        document.assignedIndex.map { "Set section \($0 + 1) to \(pattern.displayName)" } ?? "Add \(pattern.displayName) to the end"
    }

    /// Above the pads: the number being typed, or the name of the pattern under the pointer.
    private var padCaption: String {
        let section = document.assignedIndex.map { "Set section \($0 + 1)" }
        if !typedDigit.isEmpty { return "\(section ?? "Add pattern")\(section == nil ? "" : " to") \(typedDigit)_" }
        guard let hoveredPad else { return section ?? "Add to the end" }
        return String(format: "%02d · %@", hoveredPad + 1, library.patterns[hoveredPad].displayName)
    }

    /// The selected section by name, with its repeats.
    private var selectionDetail: some View {
        HStack(spacing: 0) {
            if let index = document.selectedIndex {
                let section = song.sections[index]
                Text(String(format: "%02d", section.patternID + 1)).themeText(Theme.Text.readout).foregroundStyle(Theme.soft)
                    .frame(width: Theme.Layout.slotNumber, alignment: .leading)
                HoverText(library.patterns[section.patternID].displayName, role: Theme.Text.body, color: Theme.ink)
                Spacer(minLength: Theme.Space.x8)
                LaneStepper(label: "Repeats of section \(index + 1)",
                            value: Binding(get: { section.repeats }, set: { setRepeats(section, $0) }), range: VolcaSong.Section.repeatRange) {
                    Text("\(section.repeats)×").foregroundStyle(section.repeats == 1 ? Theme.soft : Theme.ink)
                        .frame(width: Theme.Layout.target)
                }
            } else {
                Text("Click a pad or type its number").themeText(Theme.Text.body).foregroundStyle(Theme.muted)
                Spacer(minLength: 0)
            }
        }
        .frame(height: Theme.Layout.songDetail)
        .overlay(alignment: .top) { LaneRule() }
        .overlay(alignment: .bottom) { LaneRule() }
    }

    // MARK: Grid

    private func grid(_ placements: [Placement], total: Int) -> some View {
        GeometryReader { geometry in
            let cell = CGSize(width: max(0, geometry.size.width - Theme.Layout.songRow) / CGFloat(Self.columns),
                              height: max(0, geometry.size.height - Theme.Layout.headerRow) / CGFloat(Self.rows))
            let dot = Theme.Layout.songDot
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 0) {
                    Color.clear.frame(width: Theme.Layout.songRow)
                    ForEach(0..<Self.columns, id: \.self) { column in
                        Text("\(column + 1)").frame(width: dot).frame(width: cell.width, alignment: .leading)
                    }
                }
                .themeText(Theme.Text.step).foregroundStyle(Theme.soft)
                .frame(height: Theme.Layout.headerRow)
                .overlay(alignment: .bottom) { LaneRule() }
                .accessibilityHidden(true)
                ForEach(0..<Self.rows, id: \.self) { row in
                    HStack(spacing: 0) {
                        Text("\(row * Self.columns + 1)").themeText(Theme.Text.step).foregroundStyle(Theme.soft)
                            .frame(width: Theme.Layout.songRow, alignment: .leading)
                            .accessibilityHidden(true)
                        ForEach(0..<Self.columns, id: \.self) { column in
                            let index = row * Self.columns + column
                            if index < placements.count { sectionCell(placements[index], size: cell, dot: dot, total: total) }
                            else {
                                EmptyCell(size: cell, dot: dot, isNext: index == placements.count, isActive: document.assignedIndex == nil) {
                                    document.isAppending = true
                                    typedDigit = ""
                                    gridFocused = true
                                }
                            }
                        }
                    }
                    .frame(height: cell.height)
                    .overlay(alignment: .bottom) { LaneRule() }
                }
            }
        }
        .background { gridKeys(count: placements.count) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Sections")
    }

    private static let columns = 16
    private static let rows = VolcaSong.maximumSections / columns

    /// Holds the keyboard focus behind the grid. Around it, everything inside would draw as focused.
    private func gridKeys(count: Int) -> some View {
        Color.clear
            .focusable()
            .focused($gridFocused)
            .focusEffectDisabled()
            .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
                let change = switch press.key {
                case .leftArrow: -1
                case .rightArrow: 1
                case .upArrow: -Self.columns
                default: Self.columns
                }
                guard let index = document.selectedIndex else { return .handled }
                if press.modifiers.contains(.option) { document.moveSelection(by: change); return .handled }
                // The place for the next section comes after the last one.
                if index == count - 1, change == 1 { document.isAppending = true; typedDigit = "" }
                else if index == count - 1, change == -1, document.isAppending { pick(index) }
                else if (0..<count).contains(index + change) { pick(index + change) }
                return .handled
            }
            .onKeyPress(characters: CharacterSet(charactersIn: "-+=")) { press in
                guard let index = document.selectedIndex else { return .ignored }
                let section = song.sections[index]
                setRepeats(section, section.repeats + (press.characters == "-" ? -1 : 1))
                return .handled
            }
            .onKeyPress(characters: .decimalDigits) { press in type(press.characters); return .handled }
            .onKeyPress(.return) {
                guard typedDigit == "1" else { return .ignored }
                addTyped(1)
                return .handled
            }
            .onKeyPress(.escape) {
                guard !typedDigit.isEmpty else { return .ignored }
                typedDigit = ""
                return .handled
            }
            .onKeyPress(.home) { pick(0); return .handled }
            .onKeyPress(.end) { pick(count - 1); return .handled }
            .onDeleteCommand(perform: document.removeSelection)
            .accessibilityHidden(true)
    }

    /// Chooses patterns by number, like dialling: 2 to 9 at once, 1 and 0 wait for a second digit.
    private func type(_ digit: String) {
        if typedDigit.isEmpty, digit == "0" || digit == "1" { typedDigit = digit; return }
        addTyped(Int(typedDigit + digit) ?? 0)
    }

    private func addTyped(_ number: Int) {
        typedDigit = ""
        guard library.patterns.indices.contains(number - 1), document.assignedIndex != nil || document.canAdd else { NSSound.beep(); return }
        document.choose(number - 1)
    }

    private func sectionCell(_ placement: Placement, size: CGSize, dot: CGFloat, total: Int) -> some View {
        let section = placement.section
        let isSelected = section.id == document.selection
        let isRunning = isSelected && section.id == playingSection
        let start = clock(VolcaSong.seconds(steps: placement.start, tempo: song.tempo))
        let times = "\(section.repeats) time\(section.repeats == 1 ? "" : "s")"
        return SectionCell(number: section.patternID + 1, repeats: section.repeats, size: size, dot: dot, isSelected: isSelected, isRunning: isRunning,
                           isRelated: !isPlaying && document.selectedIndex.map { song.sections[$0].patternID } == section.patternID,
                           isDropTarget: dropTarget == section.id)
            .equatable()
            .overlay(alignment: .leading) {
                if isRunning {
                    LapRing(isPlaying: isPlaying) { date in
                        (player.sequenceFraction(at: date) * Double(total) - Double(placement.start)) / Double(VolcaSong.stepCount(of: placement.pattern))
                    }
                    .frame(width: dot, height: dot)
                }
            }
            .contentShape(Rectangle())
            .help("\(placement.pattern.displayName), \(times), starts at \(start)")
            .onTapGesture(count: 2) { play(from: section) }
            .simultaneousGesture(TapGesture().onEnded { pick(placement.index); gridFocused = true })
            .draggable(section.id.uuidString)
            .dropDestination(for: String.self) { items, _ in
                guard let id = items.first.flatMap(UUID.init), song.sections.contains(where: { $0.id == id }) else { return false }
                document.move(id, to: placement.index)
                if !isCurrent { document.selection = id }
                return true
            } isTargeted: { targeted in
                if targeted { dropTarget = section.id } else if dropTarget == section.id { dropTarget = nil }
            }
            .contextMenu { menu(placement) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Section \(placement.index + 1), pattern \(section.patternID + 1), \(placement.pattern.displayName)")
            .accessibilityValue("\(times), starts at \(start)")
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { pick(placement.index) }
            .accessibilityAction(named: "Play from Here") { play(from: section) }
            .accessibilityAction(named: "Move Back") { document.move(section.id, to: placement.index - 1) }
            .accessibilityAction(named: "Move Forward") { document.move(section.id, to: placement.index + 1) }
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
        Button("Duplicate") { document.duplicate(section.id) }.disabled(!document.canAdd)
        Button("Move Back") { document.move(section.id, to: placement.index - 1) }.disabled(placement.index == 0)
        Button("Move Forward") { document.move(section.id, to: placement.index + 1) }.disabled(placement.index == song.sections.count - 1)
        Button("Remove") { document.remove(section.id) }
    }

    private func setRepeats(_ section: VolcaSong.Section, _ repeats: Int) {
        guard VolcaSong.Section.repeatRange.contains(repeats) else { return }
        document.update(section.id) { $0.repeats = repeats }
    }

    /// Picks a section in the grid, so that the next chosen pattern goes to it.
    private func pick(_ index: Int) {
        document.isAppending = false
        typedDigit = ""
        choose(index)
    }

    /// Selects a section and takes the playhead there.
    private func choose(_ index: Int) {
        document.select(index)
        if let id = document.selection { player.moveSong(song, library: library, to: id) }
    }

    /// Goes to the section before or after the marked one. The ends join up.
    private func step(_ change: Int) {
        guard let index = document.selectedIndex else { return }
        let count = song.sections.count
        choose((index + change + count) % count)
    }

    /// Stops where the song is. Once stopped, goes back to the first section.
    private func stop() {
        guard isCurrent else { choose(0); return }
        player.stop()
    }

    private func play(from section: VolcaSong.Section) {
        document.selection = section.id
        player.playSong(song, library: library, from: section.id)
    }

    private var selectedPatternID: Int? { document.selectedIndex.map { song.sections[$0].patternID } }

    /// Song and Patterns show the same pattern. Coming from Patterns, marks a section that uses the one shown there.
    /// If the song does not use it, or is playing, Patterns takes the pattern of the marked section instead.
    private func matchPatterns() {
        if !isCurrent, let shown = workspace.patternID, shown != selectedPatternID,
           let section = song.sections.first(where: { $0.patternID == shown }) {
            document.selection = section.id
        }
        if let selectedPatternID { workspace.patternID = selectedPatternID }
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

/// One section: its pattern number in a dot, then its repeats. The colored one
/// is where the song is.
private struct SectionCell: View, Equatable {
    let number: Int
    let repeats: Int
    let size: CGSize
    let dot: CGFloat
    let isSelected: Bool
    /// Makes room for the ring that runs around the dot.
    let isRunning: Bool
    /// Uses the same pattern as the selected section.
    let isRelated: Bool
    let isDropTarget: Bool

    var body: some View {
        ZStack(alignment: .leading) {
            Text("\(number)").themeText(Theme.Text.step)
                .foregroundStyle(isSelected ? Theme.bg : isRelated ? Theme.ink : Theme.muted)
                .frame(width: dot, height: dot)
                .background(isSelected ? Theme.accent : Theme.line, in: Circle().inset(by: isRunning ? Theme.Layout.lapInset : 0))
                .overlay {
                    if isDropTarget { Circle().strokeBorder(Theme.ink, lineWidth: Theme.Stroke.strong) }
                    else if isRelated, !isSelected { Circle().strokeBorder(Theme.faint, lineWidth: Theme.Stroke.rule) }
                }
            if repeats > 1 {
                Text("×\(repeats)").themeText(Theme.Text.step).foregroundStyle(Theme.soft)
                    .fixedSize()
                    .offset(x: dot + Theme.Stroke.strong)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .leading)
    }
}

/// Runs around the dot of the section that plays, once for each pass of its pattern.
/// It moves even with Reduce Motion on, because its movement is the timing it shows.
private struct LapRing: View {
    let isPlaying: Bool
    /// Passes of the pattern since the section began.
    let laps: (Date) -> Double

    var body: some View {
        // Each frame passes over the whole grid, so a faster display is not followed.
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !isPlaying)) { context in
            let laps = laps(context.date)
            ZStack {
                Circle().strokeBorder(Theme.line, lineWidth: Theme.Stroke.strong)
                Circle().inset(by: Theme.Stroke.strong / 2)
                    .trim(from: 0, to: Theme.Layout.lapLength)
                    .stroke(Theme.accent, style: StrokeStyle(lineWidth: Theme.Stroke.strong, lineCap: .round))
                    // The front of the arc is at the top when the pattern starts.
                    .rotationEffect(.degrees(360 * (laps - laps.rounded(.down) - Theme.Layout.lapLength) - 90))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A place in the grid with no section yet. Any of them picks the end of the song,
/// where a plus sign marks the place of the next section.
private struct EmptyCell: View {
    let size: CGSize
    let dot: CGFloat
    let isNext: Bool
    /// The next chosen pattern goes here.
    let isActive: Bool
    let pick: () -> Void

    var body: some View {
        Group {
            if isNext { Text("+").themeText(Theme.Text.readout).foregroundStyle(isActive ? Theme.ink : Theme.soft) }
            else { Circle().fill(Theme.dot).frame(width: Theme.Layout.offDot, height: Theme.Layout.offDot) }
        }
        .frame(width: dot)
        .frame(width: size.width, height: size.height, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture(perform: pick)
        .help(isNext ? "Add patterns here" : "")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Add at the end")
        .accessibilityAddTraits(isActive ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default, pick)
        .accessibilityHidden(!isNext)
    }
}

/// The song's name, which is typed in place, with its tempo and length.
private struct SongHeader: View {
    @ObservedObject var document: SongDocument
    let meta: String
    @Binding var editingTempo: Bool
    /// Returns the keyboard to the grid.
    let finished: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Song").themeText(Theme.Text.readout).foregroundStyle(Theme.soft)
                .overlay(alignment: .trailing) {
                    TransportButton(symbol: "dice.fill", label: "New random name", glyph: Theme.Layout.titleGlyph, action: document.randomizeName)
                        .offset(x: Theme.Layout.transportButton)
                }
            EditableTitle(label: "Song", title: document.song.displayName, name: document.song.name, draft: $document.nameDraft,
                          limit: VolcaSong.maximumNameLength, commit: document.commitName, finished: finished)
                .padding(.top, Theme.Layout.titleGap)
            TempoReadout(tempo: Binding(get: { document.song.tempo }, set: { tempo in document.edit { $0.tempo = tempo } }), isEditing: $editingTempo)
                .frame(height: Theme.Layout.target)
                .padding(.top, Theme.Space.x4)
            Text(meta).themeText(Theme.Text.body).foregroundStyle(Theme.soft)
                .lineLimit(2)
                .padding(.top, Theme.Space.x8)
        }
    }
}
