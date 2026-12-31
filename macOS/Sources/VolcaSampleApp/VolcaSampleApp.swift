import SwiftUI
import AppKit
import VolcaCore

@MainActor
private final class VolcaSampleApplicationDelegate: NSObject, NSApplicationDelegate {
    weak var connection: MIDIConnection?
    weak var song: SongDocument?

    /// Before the first window, so it never flashes in the wrong appearance.
    func applicationWillFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.string(forKey: "appearance").flatMap(Appearance.init)?.apply()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        connection?.commitPatternName()
        song?.commitName()
        guard let connection, !connection.canQuitImmediately || song?.hasUnsavedChanges == true else { return .terminateNow }
        Task { @MainActor in
            var confirmed = connection.canQuitImmediately
            if !confirmed { confirmed = await connection.confirmQuit() }
            if confirmed, let song { confirmed = await song.confirmReplacement(action: "Quit", library: connection.library) }
            sender.reply(toApplicationShouldTerminate: confirmed)
        }
        return .terminateLater
    }
}

@main
struct VolcaSampleApp: App {
    @NSApplicationDelegateAdaptor(VolcaSampleApplicationDelegate.self) private var applicationDelegate
    @AppStorage("appearance") private var appearance: Appearance = .system
    @AppStorage("dotColor") private var dotColor: DotColor = .amber
    @StateObject private var connection = MIDIConnection()
    @StateObject private var player = AudioPreviewPlayer()
    @StateObject private var workspace = WorkspaceState()
    @StateObject private var song = SongDocument()
    @AppStorage("auditionOnSelection") private var auditionOnSelection = true
    @AppStorage("showEmptySlots") private var showEmptySlots = false

    private var sample: VolcaSample? {
        guard workspace.section == .samples, let id = workspace.sampleID else { return nil }
        return connection.library?.samples.first { $0.id == id }
    }
    private var pattern: VolcaPattern? {
        guard workspace.section == .patterns, let id = workspace.patternID else { return nil }
        return connection.library?.patterns.first { $0.id == id }
    }

    private func backUp() {
        guard let library = connection.library else { return }
        do {
            connection.backUp(songs: try song.backups(library: library, libraryURL: connection.libraryFileURL),
                              tempo: player.tempo, reverbMix: player.reverbMix)
        } catch { song.error = error.localizedDescription }
    }

    var body: some Scene {
        Window("VolcaSample", id: "connection") {
            LibraryWorkspace(connection: connection, player: player, workspace: workspace, song: song)
                .themeAppearance(appearance, dotColor: dotColor)
                .onAppear {
                    applicationDelegate.connection = connection
                    applicationDelegate.song = song
                }
                .onOpenURL { url in
                    if VolcaSongFile.isSong(url) { song.open(url, library: connection.library, opened: showSong) }
                    else { connection.openLibrary(at: url) }
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(Theme.Layout.windowDefault)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Library", action: connection.newLibrary)
                    .disabled(!connection.canOpenLibrary)
                Button("Open Library…", action: connection.openLibrary)
                    .keyboardShortcut("o", modifiers: .command)
                    .disabled(!connection.canOpenLibrary)
                Button("Close Library", action: connection.closeLibrary)
                    .disabled(!connection.canCloseLibrary)
                Divider()
                Button("New Pattern…") { workspace.ask(.newPattern) }
                    .disabled(!connection.canEditPatterns)
                Button("Import MIDI…") { workspace.ask(.importMIDI) }
                    .disabled(!connection.canEditPatterns)
                Divider()
                Button("New Song") { song.new(library: connection.library); showSong() }
                Button("Open Song…") { song.open(library: connection.library, opened: showSong) }
            }
            CommandGroup(replacing: .saveItem) {
                Button("Save Library") { connection.saveLibrary() }
                    .keyboardShortcut("s", modifiers: .command)
                    .disabled(!connection.canSaveLibrary)
                Button("Save Library As…") { connection.saveLibrary(asNew: true) }
                    .keyboardShortcut("s", modifiers: [.command, .shift])
                    .disabled(!connection.canSaveLibrary)
                Divider()
                Button("Save Song") { song.save(library: connection.library) }
                    .keyboardShortcut("s", modifiers: [.command, .option])
                    .disabled(connection.library == nil)
                Button("Save Song As…") { song.save(asNew: true, library: connection.library) }
                    .disabled(connection.library == nil)
                Divider()
                Menu("Export Sample") {
                    Button("Preview (level and speed)…") { if let sample { connection.exportSample(sample, mode: .preview) } }
                    Button("Source PCM…") { if let sample { connection.exportSample(sample, mode: .source) } }
                }
                .disabled(sample?.hasAudio != true || !connection.canExportAudio || workspace.isConverting)
                Menu("Export Pattern") {
                    Button("Mix WAV…") { if let pattern { connection.exportPattern(pattern, tempo: player.tempo, reverbMix: player.reverbMix) } }
                        .disabled(!connection.canExportAudio)
                    Button("Part Stems…") { if let pattern { connection.exportPatternStems(pattern, tempo: player.tempo, reverbMix: player.reverbMix) } }
                        .disabled(!connection.canExportAudio)
                    Button("MIDI Pattern & Parts…") { if let pattern { connection.exportPatternMIDI(pattern, tempo: player.tempo) } }
                        .disabled(!connection.canExportMIDI)
                }
                .disabled(pattern == nil)
                Menu("Export Song") {
                    Button("Mix WAV…") { connection.exportSongMix(song.current(), reverbMix: player.reverbMix) }
                        .disabled(!connection.canExportAudio)
                    Button("Part Stems…") { connection.exportSongStems(song.current(), reverbMix: player.reverbMix) }
                        .disabled(!connection.canExportAudio)
                    Button("MIDI Song…") { connection.exportSongMIDI(song.current()) }
                        .disabled(!connection.canExportMIDI)
                    Button("MIDI Parts…") { connection.exportSongMIDIParts(song.current()) }
                        .disabled(!connection.canExportMIDI)
                }
                .disabled(song.song.sections.isEmpty)
                Button("Batch WAV Export…") { connection.exportLibraryWAV(tempo: player.tempo, reverbMix: player.reverbMix) }
                    .disabled(!connection.canExportLibrary)
                Button("Batch MIDI Export…") { connection.exportLibraryMIDI(tempo: player.tempo) }
                    .disabled(!connection.canExportAllMIDI)
                Divider()
                Button("Full Backup…", action: backUp)
                    .disabled(!connection.canExportLibrary)
            }
            CommandGroup(replacing: .undoRedo) {
                Button(undoTitle("Undo")) { workspace.undo(redo: false, connection: connection, song: song) }
                    .keyboardShortcut("z", modifiers: .command)
                    .disabled(pattern.map { !connection.canUndoPattern($0.id) } ?? false)
                Button(undoTitle("Redo")) { workspace.undo(redo: true, connection: connection, song: song) }
                    .keyboardShortcut("z", modifiers: [.command, .shift])
                    .disabled(pattern.map { !connection.canRedoPattern($0.id) } ?? false)
            }
            CommandGroup(replacing: .pasteboard) {
                Button("Cut") { WorkspaceState.send("cut:") }
                    .keyboardShortcut("x", modifiers: .command)
                Button(pattern == nil ? "Copy" : "Copy Pattern") { workspace.copy(connection: connection) }
                    .keyboardShortcut("c", modifiers: .command)
                Button(pattern == nil ? "Paste" : "Paste Pattern") { workspace.paste() }
                    .keyboardShortcut("v", modifiers: .command)
                Button("Delete") { WorkspaceState.send("delete:") }
                Button("Select All") { WorkspaceState.send("selectAll:") }
                    .keyboardShortcut("a", modifiers: .command)
            }
            CommandGroup(before: .toolbar) {
                Toggle("Audition on Select", isOn: $auditionOnSelection)
                Toggle("Show Empty Slots", isOn: $showEmptySlots)
                Divider()
            }
            CommandMenu("Device") {
                Button("Read from Volca") { connection.readLibrary() }
                    .keyboardShortcut("d", modifiers: .command)
                    .disabled(!connection.canRead)
                Button("Retry Missing Audio") { connection.retryMissingAudio() }
                    .disabled(!connection.canReadAudio)
                Button("Cancel Library Read") { connection.cancelRead() }
                    .disabled(connection.readProgress == nil)
                Divider()
                Toggle("Sync Tempo to Volca", isOn: $connection.syncsTempo)
                Divider()
                Button("Refresh MIDI Ports") { connection.refresh() }
                    .keyboardShortcut("r", modifiers: .command)
                Button("Check Connection") { connection.checkConnection() }
                    .disabled(!connection.canCheck)
            }
            CommandMenu("Playback") {
                Button("Stop Preview") { player.stop() }
                    .keyboardShortcut(".", modifiers: .command)
                    .disabled(player.playhead.state == .stopped)
                Button("Preview Levels…") { workspace.openPreviewLevels() }
                    .disabled(connection.library == nil || workspace.section == .device)
            }
            HelpCommands()
            CommandMenu("Appearance") {
                Picker("Appearance", selection: $appearance) {
                    ForEach(Appearance.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.inline)
                Picker("Dot Color", selection: $dotColor) {
                    ForEach(DotColor.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.menu)
            }
        }

        Window("VolcaSample Help", id: HelpView.windowID) {
            HelpView().themeAppearance(appearance, dotColor: dotColor)
        }
        .defaultSize(Theme.Layout.helpWindow)
        .commandsRemoved()

        Settings {
            VStack(alignment: .leading, spacing: Theme.Space.x16) {
                settingsRow("Appearance") {
                    PillChoice(label: "Appearance", options: Appearance.allCases.map { ($0, $0.rawValue) }, selection: $appearance)
                }
                settingsRow("Dot color") { DotColorChoice(selection: $dotColor) }
            }
            .padding(Theme.Space.x24)
            .frame(width: Theme.Layout.settings)
            .themeGround()
            .focusEffectDisabled()
            .themeAppearance(appearance, dotColor: dotColor)
        }
    }

    private func showSong() { workspace.section = .song }

    private func undoTitle(_ verb: String) -> String {
        workspace.section == .song ? "\(verb) Song Edit" : pattern == nil ? verb : "\(verb) Pattern Edit"
    }

    private func settingsRow(_ label: String, @ViewBuilder control: () -> some View) -> some View {
        HStack(spacing: 0) {
            Text(label).themeText(Theme.Text.body).accessibilityHidden(true)
                .frame(width: Theme.Layout.editLabel, alignment: .leading)
            control()
            Spacer(minLength: 0)
        }
    }
}
