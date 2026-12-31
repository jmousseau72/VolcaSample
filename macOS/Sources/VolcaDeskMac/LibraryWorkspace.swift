import SwiftUI
import VolcaCore

enum LibrarySection: String, CaseIterable, Identifiable {
    case samples = "Samples"
    case patterns = "Patterns"
    case connection = "Connection"
    var id: Self { self }
    var icon: String {
        switch self {
        case .samples: "waveform"
        case .patterns: "square.grid.3x3"
        case .connection: "cable.connector"
        }
    }
}

struct LibraryWorkspace: View {
    @ObservedObject var connection: MIDIConnection
    @ObservedObject var player: AudioPreviewPlayer
    @State private var section: LibrarySection = .samples

    var body: some View {
        NavigationSplitView {
            VStack(spacing: Theme.Space.x16) {
                VStack(alignment: .leading, spacing: Theme.Space.x8) {
                    Text("Library").themeText(Theme.Text.small).foregroundStyle(Theme.muted)
                    sidebarRow(.samples, count: connection.library?.occupiedCount)
                    sidebarRow(.patterns, count: connection.library?.patterns.count)
                    Text("Device").themeText(Theme.Text.small).foregroundStyle(Theme.muted)
                        .padding(.top, Theme.Space.x12)
                    sidebarRow(.connection, count: nil)
                }
                Spacer()
                VStack(alignment: .leading, spacing: Theme.Space.x8) {
                    Label("Volca Sample 2", systemImage: "cable.connector").themeText(Theme.Text.bodyStrong)
                    Label(deviceStatus, systemImage: connected ? "checkmark.circle.fill" : "circle.dashed")
                        .themeText(Theme.Text.small)
                        .foregroundStyle(connected ? Theme.ink : Theme.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Theme.Space.x12)
                .background(Theme.fill, in: RoundedRectangle(cornerRadius: Theme.Radius.pad))
            }
            .padding(Theme.Space.x12)
            .navigationSplitViewColumnWidth(min: 180, ideal: 210, max: 260)
        } detail: {
            VStack(spacing: 0) {
                if let operation = connection.fileOperation {
                    VStack(alignment: .leading, spacing: Theme.Space.x4) {
                        HStack {
                            if connection.batchExportProgress == nil { ProgressView().controlSize(.small) }
                            Text(operation).themeText(Theme.Text.bodyStrong)
                            Spacer()
                            if connection.isExportingFiles {
                                Button("Cancel Export", action: connection.cancelFileExport).buttonStyle(.bordered)
                            }
                        }
                        if let progress = connection.batchExportProgress {
                            HStack {
                                Text(progress.currentFile).themeText(Theme.Text.small).lineLimit(1)
                                Spacer()
                                Text("\(progress.completed)/\(progress.total)").themeText(Theme.Text.readout)
                            }
                            ProgressView(value: progress.fraction).tint(Theme.ink)
                        }
                    }
                    .padding(Theme.Space.x12)
                    .background(Theme.fill)
                } else if let result = connection.batchExportResult {
                    HStack {
                        Label(result.message, systemImage: "checkmark.circle")
                            .themeText(Theme.Text.body)
                            .foregroundStyle(Theme.ink)
                        Spacer()
                        Button("Show in Finder", action: connection.revealBatchExport).help(result.directory.path)
                        Button(action: connection.dismissBatchExportResult) { Image(systemName: "xmark") }
                            .buttonStyle(.borderless).accessibilityLabel("Dismiss export status")
                    }
                    .padding(Theme.Space.x12)
                    .background(Theme.fill)
                }
                if let progress = connection.readProgress { progressBar(progress) }
                if let progress = connection.transferProgress {
                    VStack(alignment: .leading, spacing: Theme.Space.x8) {
                        HStack {
                            Text(progress.detail).themeText(Theme.Text.bodyStrong)
                            Spacer()
                            Button("Stop after current write", action: connection.stopTransfer).buttonStyle(.bordered)
                        }
                        ProgressView(value: progress.fraction).tint(Theme.ink)
                    }
                    .padding(Theme.Space.x16)
                    .background(Theme.fill)
                } else if connection.isTransmittingSysEx {
                    Label("Waiting for CoreMIDI to release the interrupted transmission…", systemImage: "clock")
                        .themeText(Theme.Text.body)
                        .foregroundStyle(Theme.ink)
                        .padding(Theme.Space.x12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.fill)
                } else if let message = connection.transferMessage {
                    Label(message, systemImage: connection.transferFailed ? "exclamationmark.circle" : "checkmark.circle")
                        .themeText(Theme.Text.body)
                        .foregroundStyle(Theme.ink)
                        .padding(Theme.Space.x12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.fill)
                }
                if let error = connection.readError, connection.readProgress == nil {
                    HStack(alignment: .top) {
                        Label(error, systemImage: "exclamationmark.circle").themeText(Theme.Text.body)
                        Spacer()
                        if connection.canReadAudio {
                            Button("Retry audio", action: connection.retryMissingAudio).buttonStyle(.bordered)
                        }
                    }
                    .foregroundStyle(Theme.ink)
                    .padding(Theme.Space.x12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.fill)
                }
                if let error = player.error {
                    HStack {
                        Label(error, systemImage: "speaker.slash.circle").themeText(Theme.Text.body)
                        Spacer()
                    }
                    .foregroundStyle(Theme.ink)
                    .padding(Theme.Space.x12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.fill)
                }
                switch section {
                case .connection:
                    ConnectionView(connection: connection)
                case .samples:
                    if connection.library != nil { SampleLibraryView(connection: connection, player: player) }
                    else { emptyLibrary }
                case .patterns:
                    if connection.library != nil { PatternLibraryView(connection: connection, player: player) }
                    else { emptyLibrary }
                }
                if section != .connection { footer }
            }
            .background(Theme.bg)
            .foregroundStyle(Theme.ink)
        }
        .navigationSplitViewStyle(.balanced)
        .onChange(of: section) { _, _ in player.stop() }
        .onChange(of: connection.readProgress != nil) { _, reading in
            if reading { player.stop() }
        }
        .onChange(of: connection.transferProgress != nil) { _, transferring in
            if transferring { player.stop() }
        }
        .onChange(of: connection.library?.readAt) { _, _ in
            player.stop()
            if connection.requiresDeviceComparison { section = .samples }
        }
        .onChange(of: connection.fileOperation != nil) { _, busy in
            if busy && !connection.isExportingFiles { player.stop() }
        }
        .alert("Library file", isPresented: Binding(get: { connection.fileError != nil }, set: { if !$0 { connection.clearFileError() } })) {
            Button("OK", role: .cancel, action: connection.clearFileError)
        } message: { Text(connection.fileError ?? "") }
        .font(Theme.Text.body.font)
        .tint(Theme.ink)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(action: connection.openLibrary) { Label("Open Library", systemImage: "folder") }
                    .disabled(!connection.canOpenLibrary)
                    .help("Open a local Volca Sample 2 library")
            }
            ToolbarItem(placement: .primaryAction) {
                Button { connection.saveLibrary() } label: { Label("Save Library", systemImage: "square.and.arrow.down") }
                    .disabled(!connection.canSaveLibrary)
                    .help(connection.canSaveLibrary ? "Save the complete working library to disk" : "Complete the sample audio download before saving")
            }
            ToolbarItem(placement: .primaryAction) {
                Button { connection.exportLibraryWAV(tempo: player.tempo, reverbMix: player.reverbMix) } label: {
                    Label("Batch WAV Export", systemImage: "tray.and.arrow.up")
                }
                .disabled(!connection.canExportLibrary)
                .help(connection.canExportLibrary ? "Export every occupied sample and all 16 patterns as WAV files" : "Download or open a complete library to export every sample and pattern")
            }
            ToolbarItem(placement: .primaryAction) {
                Button(action: connection.readLibrary) { Label("Read from Volca", systemImage: "arrow.down.to.line") }
                    .disabled(!connection.canRead)
                    .help("Download every sample and pattern from the Volca")
            }
            ToolbarItem(placement: .primaryAction) {
                Button(action: connection.refresh) { Label("Refresh MIDI Ports", systemImage: "arrow.clockwise") }
                    .help("Refresh MIDI ports and identify the device")
            }
        }
    }

    private var connected: Bool { if case .connected = connection.state { return true }; return false }
    private var deviceStatus: String {
        if connection.transferProgress != nil { return "Transferring to Volca" }
        if connection.readProgress != nil { return "Reading device" }
        if case .connected(let channel) = connection.state { return "Connected · Ch \(Int(channel) + 1)" }
        if connection.state == .checking { return "Identifying device" }
        return "Connection required"
    }

    private func sidebarRow(_ item: LibrarySection, count: Int?) -> some View {
        Button { section = item } label: {
            HStack(spacing: Theme.Space.x8) {
                Image(systemName: item.icon).frame(width: Theme.Size.icon)
                Text(item.rawValue).themeText(Theme.Text.bodyStrong)
                Spacer()
                if let count { Text("\(count)").themeText(Theme.Text.readout) }
            }
            .padding(.horizontal, Theme.Space.x12)
            .frame(height: Theme.Size.control)
            .background(section == item ? Theme.fill : .clear, in: RoundedRectangle(cornerRadius: Theme.Radius.pad))
            .overlay(alignment: .leading) {
                if section == item { Rectangle().fill(Theme.ink).frame(width: Theme.Stroke.strong, height: Theme.Size.icon) }
            }
            .foregroundStyle(Theme.ink)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(section == item ? .isSelected : [])
    }

    private func progressBar(_ progress: LibraryReadProgress) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.x8) {
            HStack {
                Text(progress.detail).themeText(Theme.Text.bodyStrong).lineLimit(1)
                Spacer()
                Text("\(progress.completed) / \(progress.total)").themeText(Theme.Text.readout)
                Button("Cancel", action: connection.cancelRead).buttonStyle(.bordered)
            }
            ProgressView(value: progress.fraction).tint(Theme.ink)
            Text("\(progress.occupied) samples · \(formatBytes(progress.audioBytes)) audio received")
                .themeText(Theme.Text.small).foregroundStyle(Theme.muted)
        }
        .padding(Theme.Space.x16)
        .background(Theme.fill)
    }

    private var emptyLibrary: some View {
        VStack(spacing: Theme.Space.x12) {
            Image(systemName: section.icon).font(Theme.Text.titleSmall.font).foregroundStyle(Theme.muted)
            Text(section == .samples ? "Sample library" : "Stored patterns").themeText(Theme.Text.titleSmall)
            Text(connection.readProgress != nil ? "Receiving the library from your Volca…" : "Open a saved library or read the connected Volca.")
                .themeText(Theme.Text.body).foregroundStyle(Theme.muted)
            HStack {
                Button("Open Library…", action: connection.openLibrary).buttonStyle(.bordered).disabled(!connection.canOpenLibrary)
                Button("Read from Volca", action: connection.readLibrary).buttonStyle(.filled).disabled(!connection.canRead)
            }
            if !connected && connection.readProgress == nil {
                Button("Connection details") { section = .connection }.buttonStyle(.link)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var footer: some View {
        HStack {
            Label(deviceStatus, systemImage: connected ? "checkmark.circle.fill" : "circle.dashed")
                .foregroundStyle(connected ? Theme.ink : Theme.muted)
            Spacer()
            if let library = connection.library {
                if let url = connection.libraryFileURL {
                    Label(url.lastPathComponent + (connection.hasUnsavedChanges ? " • Edited" : ""), systemImage: "doc")
                        .lineLimit(1).help(url.path)
                } else {
                    Text("Unsaved library · Last read \(library.readAt.formatted(date: .omitted, time: .shortened))")
                }
                Text("·")
                Text("\(library.occupiedCount)/200 slots · \(library.downloadedAudioCount)/\(library.occupiedCount) audio")
            }
        }
        .themeText(Theme.Text.small)
        .foregroundStyle(Theme.muted)
        .padding(Theme.Space.x12)
        .background(Theme.fill)
        .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: Theme.Stroke.rule) }
    }
}

func formatBytes(_ bytes: Int) -> String {
    ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .decimal)
}
