import SwiftUI
import AppKit

@MainActor
private final class VolcaDeskApplicationDelegate: NSObject, NSApplicationDelegate {
    weak var connection: MIDIConnection?

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let connection, !connection.canQuitImmediately else { return .terminateNow }
        Task { @MainActor in
            let confirmed = await connection.confirmQuit()
            sender.reply(toApplicationShouldTerminate: confirmed)
        }
        return .terminateLater
    }
}

private enum Appearance: String, CaseIterable, Identifiable {
    case system = "System"
    case light = "Light"
    case dark = "Dark"

    var id: Self { self }
    var scheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

@main
struct VolcaDeskApp: App {
    @NSApplicationDelegateAdaptor(VolcaDeskApplicationDelegate.self) private var applicationDelegate
    @AppStorage("appearance") private var appearance: Appearance = .system
    @StateObject private var connection = MIDIConnection()
    @StateObject private var player = AudioPreviewPlayer()

    var body: some Scene {
        Window("VolcaDesk", id: "connection") {
            LibraryWorkspace(connection: connection, player: player)
                .preferredColorScheme(appearance.scheme)
                .frame(minWidth: 880, minHeight: 680)
                .onAppear { applicationDelegate.connection = connection }
                .onOpenURL { connection.openLibrary(at: $0) }
        }
        .defaultSize(width: 1120, height: 760)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Open Library…", action: connection.openLibrary)
                    .keyboardShortcut("o", modifiers: .command)
                    .disabled(!connection.canOpenLibrary)
            }
            CommandGroup(replacing: .saveItem) {
                Button("Save Library") { connection.saveLibrary() }
                    .keyboardShortcut("s", modifiers: .command)
                    .disabled(!connection.canSaveLibrary)
                Button("Save Library As…") { connection.saveLibrary(asNew: true) }
                    .keyboardShortcut("s", modifiers: [.command, .shift])
                    .disabled(!connection.canSaveLibrary)
                Divider()
                Button("Batch WAV Export…") { connection.exportLibraryWAV(tempo: player.tempo, reverbMix: player.reverbMix) }
                    .disabled(!connection.canExportLibrary)
                Button("Batch MIDI Export…") { connection.exportLibraryMIDI(tempo: player.tempo) }
                    .disabled(!connection.canExportAllMIDI)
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
            }
            CommandMenu("Appearance") {
                Picker("Appearance", selection: $appearance) {
                    ForEach(Appearance.allCases) { Text($0.rawValue).tag($0) }
                }
            }
        }

        Settings {
            Form {
                Picker("Appearance", selection: $appearance) {
                    ForEach(Appearance.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            .padding(Facette.Space.s5)
            .frame(width: 400)
            .preferredColorScheme(appearance.scheme)
        }
    }
}
