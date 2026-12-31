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
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    private var palette: FacettePalette { .of(contrast == .increased ? .contrast : scheme == .dark ? .dark : .light) }

    var body: some View {
        NavigationSplitView {
            VStack(spacing: Facette.Space.s4) {
                VStack(alignment: .leading, spacing: Facette.Space.s2) {
                    Text("LIBRARY").facetteType(Facette.Style.legend).foregroundStyle(Color(nsColor: palette.inkMuted))
                    sidebarRow(.samples, count: connection.library?.occupiedCount)
                    sidebarRow(.patterns, count: connection.library?.patterns.count)
                    Text("DEVICE").facetteType(Facette.Style.legend).foregroundStyle(Color(nsColor: palette.inkMuted))
                        .padding(.top, Facette.Space.s3)
                    sidebarRow(.connection, count: nil)
                }
                Spacer()
                VStack(alignment: .leading, spacing: Facette.Space.s1_5) {
                    Label("Volca Sample 2", systemImage: "cable.connector").facetteType(Facette.Style.label)
                    Label(deviceStatus, systemImage: connected ? "checkmark.circle.fill" : "circle.dashed")
                        .facetteType(Facette.Style.caption)
                        .foregroundStyle(Color(nsColor: connected ? palette.positive : palette.inkMuted))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Facette.Space.s3)
                .background(Color(nsColor: palette.surface), in: RoundedRectangle(cornerRadius: Facette.Radius.md))
            }
            .padding(Facette.Space.s3)
            .navigationSplitViewColumnWidth(min: 180, ideal: 210, max: 260)
        } detail: {
            VStack(spacing: 0) {
                if let operation = connection.fileOperation {
                    VStack(alignment: .leading, spacing: Facette.Space.s1) {
                        HStack {
                            if connection.batchExportProgress == nil { ProgressView().controlSize(.small) }
                            Text(operation).facetteType(Facette.Style.bodyStrong)
                            Spacer()
                            if connection.isExportingFiles {
                                Button("Cancel Export", action: connection.cancelFileExport).buttonStyle(.bordered)
                            }
                        }
                        if let progress = connection.batchExportProgress {
                            HStack {
                                Text(progress.currentFile).facetteType(Facette.Style.caption).lineLimit(1)
                                Spacer()
                                Text("\(progress.completed)/\(progress.total)").facetteType(Facette.Style.readout)
                            }
                            ProgressView(value: progress.fraction).tint(Color(nsColor: palette.signal))
                        }
                    }
                    .padding(Facette.Space.s3)
                    .background(Color(nsColor: palette.surface))
                } else if let result = connection.batchExportResult {
                    HStack {
                        Label(result.message, systemImage: "checkmark.circle")
                            .facetteType(Facette.Style.body)
                            .foregroundStyle(Color(nsColor: palette.positive))
                        Spacer()
                        Button("Show in Finder", action: connection.revealBatchExport).help(result.directory.path)
                        Button(action: connection.dismissBatchExportResult) { Image(systemName: "xmark") }
                            .buttonStyle(.borderless).accessibilityLabel("Dismiss export status")
                    }
                    .padding(Facette.Space.s3)
                    .background(Color(nsColor: palette.surface))
                }
                if let progress = connection.readProgress { progressBar(progress) }
                if let progress = connection.transferProgress {
                    VStack(alignment: .leading, spacing: Facette.Space.s2) {
                        HStack {
                            Text(progress.detail).facetteType(Facette.Style.bodyStrong)
                            Spacer()
                            Button("Stop after current write", action: connection.stopTransfer).buttonStyle(.bordered)
                        }
                        ProgressView(value: progress.fraction).tint(Color(nsColor: palette.signal))
                    }
                    .padding(Facette.Space.s4)
                    .background(Color(nsColor: palette.surface))
                } else if connection.isTransmittingSysEx {
                    Label("Waiting for CoreMIDI to release the interrupted transmission…", systemImage: "clock")
                        .facetteType(Facette.Style.body)
                        .foregroundStyle(Color(nsColor: palette.caution))
                        .padding(Facette.Space.s3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(nsColor: palette.surface))
                } else if let message = connection.transferMessage {
                    Label(message, systemImage: connection.transferFailed ? "exclamationmark.circle" : "checkmark.circle")
                        .facetteType(Facette.Style.body)
                        .foregroundStyle(Color(nsColor: connection.transferFailed ? palette.caution : palette.positive))
                        .padding(Facette.Space.s3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(nsColor: palette.surface))
                }
                if let error = connection.readError, connection.readProgress == nil {
                    HStack(alignment: .top) {
                        Label(error, systemImage: "exclamationmark.circle").facetteType(Facette.Style.body)
                        Spacer()
                        if connection.canReadAudio {
                            Button("Retry audio", action: connection.retryMissingAudio).buttonStyle(.bordered)
                        }
                    }
                    .foregroundStyle(Color(nsColor: palette.caution))
                    .padding(Facette.Space.s3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(nsColor: palette.surface))
                }
                if let error = player.error {
                    HStack {
                        Label(error, systemImage: "speaker.slash.circle").facetteType(Facette.Style.body)
                        Spacer()
                    }
                    .foregroundStyle(Color(nsColor: palette.caution))
                    .padding(Facette.Space.s3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(nsColor: palette.surface))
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
            .background(Color(nsColor: palette.ground))
            .foregroundStyle(Color(nsColor: palette.ink))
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
        .tint(Color(nsColor: palette.signalText))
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
            HStack(spacing: Facette.Space.s2) {
                Image(systemName: item.icon).frame(width: Facette.Size.iconM)
                Text(item.rawValue).facetteType(Facette.Style.bodyStrong)
                Spacer()
                if let count { Text("\(count)").facetteType(Facette.Style.readout) }
            }
            .padding(.horizontal, Facette.Space.s3)
            .frame(height: Facette.Size.controlM)
            .background(section == item ? Color(nsColor: palette.stone100) : .clear, in: RoundedRectangle(cornerRadius: Facette.Radius.sm))
            .overlay(alignment: .leading) {
                if section == item { RoundedRectangle(cornerRadius: Facette.Radius.xxs).fill(Color(nsColor: palette.signal)).frame(width: Facette.Stroke.rule, height: Facette.Size.iconM) }
            }
            .foregroundStyle(Color(nsColor: palette.ink))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(section == item ? .isSelected : [])
    }

    private func progressBar(_ progress: LibraryReadProgress) -> some View {
        VStack(alignment: .leading, spacing: Facette.Space.s2) {
            HStack {
                Text(progress.detail).facetteType(Facette.Style.bodyStrong).lineLimit(1)
                Spacer()
                Text("\(progress.completed) / \(progress.total)").facetteType(Facette.Style.readout)
                Button("Cancel", action: connection.cancelRead).buttonStyle(.bordered)
            }
            ProgressView(value: progress.fraction).tint(Color(nsColor: palette.signal))
            Text("\(progress.occupied) samples · \(formatBytes(progress.audioBytes)) audio received")
                .facetteType(Facette.Style.caption).foregroundStyle(Color(nsColor: palette.inkMuted))
        }
        .padding(Facette.Space.s4)
        .background(Color(nsColor: palette.surface))
    }

    private var emptyLibrary: some View {
        VStack(spacing: Facette.Space.s3) {
            Image(systemName: section.icon).font(.system(size: Facette.Size.iconXl)).foregroundStyle(Color(nsColor: palette.inkMuted))
            Text(section == .samples ? "Sample library" : "Stored patterns").facetteType(Facette.Style.title)
            Text(connection.readProgress != nil ? "Receiving the library from your Volca…" : "Open a saved library or read the connected Volca.")
                .facetteType(Facette.Style.body).foregroundStyle(Color(nsColor: palette.inkMuted))
            HStack {
                Button("Open Library…", action: connection.openLibrary).buttonStyle(.bordered).disabled(!connection.canOpenLibrary)
                Button("Read from Volca", action: connection.readLibrary).buttonStyle(.borderedProminent).disabled(!connection.canRead)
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
                .foregroundStyle(Color(nsColor: connected ? palette.positive : palette.inkMuted))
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
        .facetteType(Facette.Style.caption)
        .foregroundStyle(Color(nsColor: palette.inkMuted))
        .padding(Facette.Space.s3)
        .background(Color(nsColor: palette.surface))
        .overlay(alignment: .top) { Rectangle().fill(Color(nsColor: palette.rule)).frame(height: Facette.Stroke.hairline) }
    }
}

func formatBytes(_ bytes: Int) -> String {
    ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .decimal)
}
