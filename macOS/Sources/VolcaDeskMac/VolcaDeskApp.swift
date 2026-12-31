import SwiftUI
import AppKit
import VolcaCore

@MainActor
private final class VolcaDeskApplicationDelegate: NSObject, NSApplicationDelegate {
    weak var connection: MIDIConnection?

    /// Before the first window, so it never flashes in the wrong appearance.
    func applicationWillFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.string(forKey: "appearance").flatMap(Appearance.init)?.apply()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let connection, !connection.canQuitImmediately else { return .terminateNow }
        Task { @MainActor in
            let confirmed = await connection.confirmQuit()
            sender.reply(toApplicationShouldTerminate: confirmed)
        }
        return .terminateLater
    }
}

@main
struct VolcaDeskApp: App {
    @NSApplicationDelegateAdaptor(VolcaDeskApplicationDelegate.self) private var applicationDelegate
    @AppStorage("appearance") private var appearance: Appearance = .system
    @AppStorage("dotColor") private var dotColor: DotColor = .amber
    @StateObject private var connection = MIDIConnection()
    @StateObject private var player = AudioPreviewPlayer()
    @StateObject private var workspace = WorkspaceState()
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

    var body: some Scene {
        Window("VolcaDesk", id: "connection") {
            LibraryWorkspace(connection: connection, player: player, workspace: workspace)
                .themeAppearance(appearance, dotColor: dotColor)
                .onAppear { applicationDelegate.connection = connection }
                .onOpenURL { connection.openLibrary(at: $0) }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(Theme.Layout.windowDefault)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Open Library…", action: connection.openLibrary)
                    .keyboardShortcut("o", modifiers: .command)
                    .disabled(!connection.canOpenLibrary)
                Divider()
                Button("New Pattern…") { workspace.ask(.newPattern) }
                    .disabled(!connection.canEditPatterns)
                Button("Import MIDI…") { workspace.ask(.importMIDI) }
                    .disabled(!connection.canEditPatterns)
            }
            CommandGroup(replacing: .saveItem) {
                Button("Save Library") { connection.saveLibrary() }
                    .keyboardShortcut("s", modifiers: .command)
                    .disabled(!connection.canSaveLibrary)
                Button("Save Library As…") { connection.saveLibrary(asNew: true) }
                    .keyboardShortcut("s", modifiers: [.command, .shift])
                    .disabled(!connection.canSaveLibrary)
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
                Button("Batch WAV Export…") { connection.exportLibraryWAV(tempo: player.tempo, reverbMix: player.reverbMix) }
                    .disabled(!connection.canExportLibrary)
                Button("Batch MIDI Export…") { connection.exportLibraryMIDI(tempo: player.tempo) }
                    .disabled(!connection.canExportAllMIDI)
            }
            CommandGroup(replacing: .undoRedo) {
                Button(pattern == nil ? "Undo" : "Undo Pattern Edit") { workspace.undo(redo: false, connection: connection) }
                    .keyboardShortcut("z", modifiers: .command)
                    .disabled(pattern.map { !connection.canUndoPattern($0.id) } ?? false)
                Button(pattern == nil ? "Redo" : "Redo Pattern Edit") { workspace.undo(redo: true, connection: connection) }
                    .keyboardShortcut("z", modifiers: [.command, .shift])
                    .disabled(pattern.map { !connection.canRedoPattern($0.id) } ?? false)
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
    private func settingsRow(_ label: String, @ViewBuilder control: () -> some View) -> some View {
        HStack(spacing: 0) {
            Text(label).themeText(Theme.Text.body).accessibilityHidden(true)
                .frame(width: Theme.Layout.editLabel, alignment: .leading)
            control()
            Spacer(minLength: 0)
        }
    }
}
