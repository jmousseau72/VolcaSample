import SwiftUI
import VolcaCore

/// Progress, results and unsent changes. One line fits in the gap under the
/// top row, so the screens below do not move; it is empty when nothing is going on.
struct StatusLane: View {
    @ObservedObject var connection: MIDIConnection
    @ObservedObject var player: AudioPreviewPlayer
    @ObservedObject var workspace: WorkspaceState
    @ObservedObject var song: SongDocument
    @State private var dismissedTransferMessage: String?
    @State private var confirmsDiscardingSamples = false
    @State private var confirmsDiscardingPatterns = false

    private var cannotDiscard: Bool {
        connection.isBusy || connection.isTransmittingSysEx || connection.fileOperation != nil || workspace.isConverting
    }

    var body: some View {
        VStack(spacing: 0) {
            operations
            results
            unsentChanges
        }
        .themeText(Theme.Text.small)
        .padding(.horizontal, Theme.Layout.side)
        .padding(.vertical, Theme.Space.x8)
        .frame(minHeight: Theme.Space.x48, alignment: .center)
        .focusEffectDisabled()
        .onChange(of: connection.transferMessage) { _, message in
            if message == nil { dismissedTransferMessage = nil }
        }
        .alert("Discard staged sample changes?", isPresented: $confirmsDiscardingSamples) {
            Button("Cancel", role: .cancel) {}
            Button("Discard Changes", role: .destructive) { player.stop(); connection.discardSampleChanges(connection.pendingSamples) }
        } message: { Text("Restore the last downloaded or verified versions in the local library. Any unverified device write will require another read.") }
        .alert("Discard staged pattern changes?", isPresented: $confirmsDiscardingPatterns) {
            Button("Cancel", role: .cancel) {}
            Button("Discard Pattern Changes", role: .destructive) { player.stop(); connection.discardPatternChanges(connection.pendingPatterns) }
        } message: { Text("Restore the last downloaded or verified patterns in the local library.") }
    }

    @ViewBuilder
    private var operations: some View {
        if let progress = connection.readProgress {
            lane(progress.detail, help: "\(progress.occupied) samples · \(formatBytes(progress.audioBytes)) audio received") {
                readout("\(progress.completed) / \(progress.total)")
                ProgressLine(fraction: progress.fraction, label: "Receiving")
                button("Cancel", action: connection.cancelRead)
            }
        }
        if let progress = connection.transferProgress {
            lane(progress.detail) {
                ProgressLine(fraction: progress.fraction, label: "Sending")
                button("Stop after current write", action: connection.stopTransfer)
            }
        } else if connection.isTransmittingSysEx {
            lane("Waiting for CoreMIDI to release the interrupted transmission…") {}
        }
        if let operation = connection.fileOperation {
            lane(operation, help: connection.batchExportProgress?.currentFile) {
                if let progress = connection.batchExportProgress {
                    readout("\(progress.completed) / \(progress.total)")
                    ProgressLine(fraction: progress.fraction, label: "Exporting")
                }
                if connection.isExportingFiles { button("Cancel export", action: connection.cancelFileExport) }
            }
        }
        if let status = workspace.conversionStatus {
            lane(status, help: "Audio is converted to 31,250 Hz, 16-bit mono") {}
        }
    }

    @ViewBuilder
    private var results: some View {
        if connection.fileOperation == nil, let result = connection.batchExportResult {
            lane(result.message, help: result.directory.path) {
                button("Show in Finder", action: connection.revealBatchExport)
                button("Dismiss", action: connection.dismissBatchExportResult)
            }
        }
        if workspace.conversionStatus == nil, let summary = workspace.importSummary {
            lane(summary) { button("Dismiss") { workspace.importSummary = nil } }
        }
        if workspace.section == .song, let notice = song.notice {
            lane(notice) { button("Dismiss") { song.notice = nil } }
        }
        if connection.transferProgress == nil, !connection.isTransmittingSysEx,
           let message = connection.transferMessage, message != dismissedTransferMessage {
            lane(message, isProblem: connection.transferFailed) { button("Dismiss") { dismissedTransferMessage = message } }
        }
        if connection.readProgress == nil {
            if let error = connection.readError {
                lane(error, isProblem: true) { if connection.canReadAudio { button("Retry audio", action: connection.retryMissingAudio) } }
            } else if let library = connection.library, library.downloadedAudioCount < library.occupiedCount {
                lane("\(library.downloadedAudioCount) of \(library.occupiedCount) samples have audio") {
                    if connection.canReadAudio { button("Retry audio", action: connection.retryMissingAudio) }
                }
            }
        }
        if let error = player.error { lane(error, isProblem: true) {} }
    }

    @ViewBuilder
    private var unsentChanges: some View {
        let samples = connection.pendingSamples.count
        let patterns = connection.pendingPatterns.count
        if connection.transferProgress == nil, samples + patterns > 0 {
            let counts = [samples > 0 ? "\(samples) sample\(samples == 1 ? "" : "s")" : nil,
                          patterns > 0 ? "\(patterns) pattern\(patterns == 1 ? "" : "s")" : nil].compactMap { $0 }
            lane("\(counts.joined(separator: " and ")) changed, not sent") {
                if samples > 0, let library = connection.library {
                    readout("\(formatBytes(library.audioBytes)) of \(formatBytes(VolcaLibrary.writableAudioBytes))")
                        .help("Sample memory this library needs on the Volca")
                    button(patterns > 0 ? "Discard samples…" : "Discard…") { confirmsDiscardingSamples = true }.disabled(cannotDiscard)
                }
                if patterns > 0 {
                    button(samples > 0 ? "Discard patterns…" : "Discard…") { confirmsDiscardingPatterns = true }.disabled(cannotDiscard)
                }
            }
        }
    }

    private func lane(_ message: String, help: String? = nil, isProblem: Bool = false, @ViewBuilder trailing: () -> some View) -> some View {
        HStack(spacing: Theme.Space.x16) {
            HStack(spacing: Theme.Space.x8) {
                if isProblem { Image(systemName: "exclamationmark.circle").accessibilityLabel("Problem") }
                Text(message).lineLimit(2).help(help ?? message)
            }
            .foregroundStyle(isProblem ? Theme.ink : Theme.muted)
            Spacer(minLength: Theme.Space.x16)
            trailing()
        }
        .frame(minHeight: Theme.Space.x28)
        .overlay(alignment: .bottom) { LaneRule() }
    }

    private func readout(_ value: String) -> some View {
        Text(value).themeText(Theme.Text.readout).foregroundStyle(Theme.muted).fixedSize()
    }

    private func button(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action).buttonStyle(TextButtonStyle(color: Theme.ink, role: Theme.Text.small))
    }
}

/// A slider-like progress track: 2 pt ink over a 1 pt rule.
private struct ProgressLine: View {
    let fraction: Double
    let label: String

    var body: some View {
        ZStack(alignment: .leading) {
            LaneRule()
            Rectangle().fill(Theme.ink)
                .frame(width: Theme.Layout.progress * max(0, min(1, fraction)), height: Theme.Stroke.strong)
        }
        .frame(width: Theme.Layout.progress)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue("\(Int((fraction * 100).rounded())) percent")
    }
}
