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
        .onChange(of: workspace.section) { _, _ in player.stop() }
        .onChange(of: connection.readProgress != nil) { _, reading in
            if reading { player.stop() }
        }
        .onChange(of: connection.transferProgress != nil) { _, transferring in
            if transferring { player.stop() }
        }
        .onChange(of: connection.library?.readAt) { _, _ in
            player.stop()
            song.checkPatternNames(in: connection.library)
            if connection.requiresDeviceComparison, workspace.section != .song { workspace.section = .samples }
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
        .alert(workspace.section == .patterns ? "Send staged patterns to Volca?" : "Send staged samples to Volca?", isPresented: $workspace.confirmsSend) {
            Button("Cancel", role: .cancel) {}
            if workspace.section == .patterns {
                Button("Send Patterns") { player.stop(); connection.transferPatterns() }
            } else {
                Button("Send to Volca") { player.stop(); connection.transferSamples() }
            }
        } message: { Text(workspace.section == .patterns ? sendPatternsMessage : sendSamplesMessage) }
    }

    @ViewBuilder
    private var screen: some View {
        switch workspace.section {
        case .device:
            DeviceView(connection: connection)
        case .samples:
            if connection.library != nil { SampleLibraryView(connection: connection, player: player, workspace: workspace) }
            else { emptyLibrary }
        case .patterns:
            if connection.library != nil { PatternLibraryView(connection: connection, player: player, workspace: workspace) }
            else { emptyLibrary }
        case .song:
            if connection.library != nil { SongView(connection: connection, player: player, workspace: workspace, document: song) }
            else { emptyLibrary }
        }
    }

    private var windowTitle: String {
        if let url = connection.libraryFileURL { return url.lastPathComponent }
        return connection.library == nil ? "VolcaDesk" : "Unsaved library"
    }

    private var emptyLibrary: some View {
        TwoColumnScreen {
            ColumnHeader(caption: workspace.section.rawValue, title: "No library",
                         meta: connection.readProgress != nil ? "Receiving the library from your Volca…" : "Open a saved library or read the connected Volca.")
            HStack(spacing: Theme.Space.x16) {
                Button("Open library", action: connection.openLibrary).disabled(!connection.canOpenLibrary)
                Button("Read from Volca", action: connection.readLibrary).disabled(!connection.canRead)
            }
            .buttonStyle(TextButtonStyle(color: Theme.ink, role: Theme.Text.bodyStrong))
            .padding(.top, Theme.Space.x28)
        } right: { Color.clear }
    }

    private var sendSamplesMessage: String {
        "The following \(connection.pendingSamples.count) slots will be written to device memory: \(connection.pendingSamples.sorted().map { String(format: "%03d", $0) }.joined(separator: ", ")). Existing samples in those slots will be replaced or cleared. Stop the Volca sequencer and keep USB and power connected. Each write is read back for verification."
    }

    private var sendPatternsMessage: String {
        "The following stored patterns will be replaced: \(connection.pendingPatterns.sorted().map { String(format: "%02d", $0 + 1) }.joined(separator: ", ")). Stop the Volca sequencer and keep USB and power connected. Each pattern is read back in full for verification." + (connection.pendingSamples.isEmpty ? "" : " You also have \(connection.pendingSamples.count) staged sample changes. Patterns use sample slot numbers. Send any required samples separately.")
    }
}

func formatBytes(_ bytes: Int) -> String {
    ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .decimal)
}
