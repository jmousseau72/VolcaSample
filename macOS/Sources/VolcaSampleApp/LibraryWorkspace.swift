import SwiftUI
import VolcaCore

/// The window: one ground colour, a top row, and the current screen.
struct LibraryWorkspace: View {
    @ObservedObject var connection: MIDIConnection
    @ObservedObject var player: AudioPreviewPlayer
    @ObservedObject var workspace: WorkspaceState
    @ObservedObject var song: SongDocument

    var body: some View {
        VStack(spacing: 0) {
            TopBar(connection: connection, workspace: workspace)
            StatusLane(connection: connection, player: player, workspace: workspace, song: song)
            screen.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .themeGround()
        .ignoresSafeArea(.container, edges: .top)
        .frame(minWidth: Theme.Layout.windowMinimum.width, minHeight: Theme.Layout.windowMinimum.height - Theme.Layout.titleBar)
        .background(WindowSetup(title: windowTitle, isEdited: connection.hasUnsavedChanges))
        .onContinuousHover { phase in
            if case .active = phase, connection.library != nil, workspace.section != .device { player.prepare() }
        }
        .onChange(of: workspace.section) { _, _ in player.stop() }
        .onChange(of: player.tempo, initial: true) { _, tempo in connection.setClockTempo(tempo) }
        // Patterns and Song share one tempo.
        .onChange(of: player.tempo) { _, tempo in song.followTempo(tempo) }
        .onChange(of: song.song.tempo, initial: true) { _, tempo in if player.tempo != tempo { player.tempo = tempo } }
        .onChange(of: connection.readProgress != nil) { _, reading in
            if reading { player.stop() }
        }
        .onChange(of: connection.transferProgress != nil) { _, transferring in
            if transferring { player.stop() }
        }
        .onChange(of: connection.library?.readAt) { _, _ in
            player.stop()
            song.checkLibrary(connection.library)
            if connection.library == nil || (connection.requiresDeviceComparison && workspace.section != .song) { workspace.section = .samples }
        }
        .onChange(of: connection.libraryFileURL, initial: true) { _, url in
            song.libraryName = url?.deletingPathExtension().lastPathComponent
        }
        .onChange(of: connection.fileOperation != nil) { _, busy in
            if busy && !connection.isExportingFiles { player.stop() }
        }
        .alert("Library file", isPresented: Binding(get: { connection.fileError != nil }, set: { if !$0 { connection.clearFileError() } })) {
            Button("OK", role: .cancel, action: connection.clearFileError)
        } message: { Text(connection.fileError ?? "") }
        .alert("Song file", isPresented: Binding(get: { song.error != nil }, set: { if !$0 { song.error = nil } })) {
            Button("OK", role: .cancel) { song.error = nil }
        } message: { Text(song.error ?? "") }
        .alert("Send changes to Volca?", isPresented: $workspace.confirmsSend) {
            Button("Cancel", role: .cancel) {}
            Button("Send to Volca") { player.stop(); connection.sendChanges() }
        } message: { Text(sendMessage) }
    }

    @ViewBuilder
    private var screen: some View {
        switch workspace.section {
        case .device:
            DeviceView(connection: connection, tempo: player.tempo)
        case .samples:
            if let library = connection.library { SampleLibraryView(connection: connection, player: player, shownLibrary: library, workspace: workspace) }
            else { emptyLibrary }
        case .patterns:
            if let library = connection.library { PatternLibraryView(connection: connection, player: player, shownLibrary: library, workspace: workspace) }
            else { emptyLibrary }
        case .song:
            if let library = connection.library { SongView(connection: connection, player: player, shownLibrary: library, workspace: workspace, document: song) }
            else { emptyLibrary }
        }
    }

    private var windowTitle: String {
        if let url = connection.libraryFileURL { return url.lastPathComponent }
        return connection.library == nil ? "VolcaSample" : "Unsaved library"
    }

    private var emptyLibrary: some View {
        TwoColumnScreen {
            ColumnHeader(caption: workspace.section.rawValue, title: "No library",
                         meta: connection.readProgress != nil ? "Receiving the library from your Volca…" : "Start a new library, open a saved one or read the connected Volca.")
            HStack(spacing: Theme.Space.x16) {
                Button("New library", action: connection.newLibrary).disabled(!connection.canOpenLibrary)
                Button("Open library", action: connection.openLibrary).disabled(!connection.canOpenLibrary)
                Button("Read from Volca", action: connection.readLibrary).disabled(!connection.canRead)
            }
            .buttonStyle(TextButtonStyle(color: Theme.ink, role: Theme.Text.bodyStrong))
            .padding(.top, Theme.Space.x28)
            RecentLibraryList(isEnabled: connection.canOpenLibrary, open: connection.openLibrary(at:))
                .padding(.top, Theme.Space.x28)
        } right: { Color.clear }
    }

    private var sendMessage: String {
        var lines: [String] = []
        let samples = connection.pendingSamples.sorted().map { String(format: "%03d", $0) }
        if !samples.isEmpty { lines.append("Sample slots (\(samples.count)): \(samples.joined(separator: ", ")).") }
        let patterns = connection.pendingPatterns.sorted().map { String(format: "%02d", $0 + 1) }
        if !patterns.isEmpty { lines.append("Patterns (\(patterns.count)): \(patterns.joined(separator: ", ")).") }
        let cleared = connection.samplesClearedBySending
        lines.append("What the Volca has there now will be replaced."
            + (cleared > 0 ? " \(cleared) sample\(cleared == 1 ? "" : "s") on it will be erased, because the slot is empty in this library." : ""))
        lines.append("Stop the Volca sequencer and keep USB and power connected. Samples go first, then patterns, and each one is read back and checked. Songs stay on your Mac.")
        return lines.joined(separator: "\n\n")
    }
}

func formatBytes(_ bytes: Int) -> String {
    ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .decimal)
}
