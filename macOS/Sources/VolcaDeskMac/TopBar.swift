import SwiftUI
import VolcaCore

/// Navigation on the left, connection and transfers on the right.
struct TopBar: View {
    @ObservedObject var connection: MIDIConnection
    @ObservedObject var workspace: WorkspaceState

    private var connected: Bool { if case .connected = connection.state { return true }; return false }

    var body: some View {
        HStack(spacing: Theme.Space.x24) {
            ForEach(LibrarySection.allCases) { item in
                let isCurrent = workspace.section == item
                Button { workspace.section = item } label: {
                    HStack(spacing: Theme.Space.x8) {
                        Image(systemName: item.symbol)
                            .font(.system(size: Theme.Layout.sectionIcon, weight: isCurrent ? .semibold : .regular))
                            .accessibilityHidden(true)
                        Text(item.rawValue)
                    }
                }
                    .buttonStyle(TextButtonStyle(color: isCurrent ? Theme.ink : Theme.muted,
                                                 role: isCurrent ? Theme.Text.bodyStrong : Theme.Text.body))
                    .accessibilityLabel(item.rawValue)
                    .accessibilityAddTraits(isCurrent ? .isSelected : [])
            }
            Spacer(minLength: Theme.Space.x24)
            HStack(spacing: Theme.Space.x16) {
                HStack(spacing: Theme.Space.x8) {
                    Circle()
                        .strokeBorder(connected ? Theme.ink : Theme.soft, lineWidth: Theme.Stroke.rule)
                        .background { if connected { Circle().fill(Theme.ink) } }
                        .frame(width: Theme.Layout.statusRing, height: Theme.Layout.statusRing)
                        .accessibilityHidden(true)
                    Text(connected ? "Volca Sample 2 connected" : "Volca Sample 2 not connected")
                        .themeText(Theme.Text.small)
                        .foregroundStyle(connected ? Theme.ink : Theme.soft)
                        .lineLimit(1).fixedSize()
                }
                action("Compare", enabled: connection.canCompareLocalLibrary && !workspace.isConverting, help: compareHelp, action: connection.compareLocalLibrary)
                action("Receive", enabled: connection.canRead, help: receiveHelp, action: connection.readLibrary)
                action("Send", enabled: canSend, help: sendHelp) { workspace.confirmsSend = true }
            }
        }
        .frame(height: Theme.Layout.topRow)
        .padding(.leading, Theme.Layout.navigationLeading)
        .padding(.trailing, Theme.Layout.side)
        .padding(.top, Theme.Layout.topRowInset)
        .focusEffectDisabled()
    }

    private func action(_ title: String, enabled: Bool, help: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(TextButtonStyle(color: Theme.ink, role: Theme.Text.small))
            .disabled(!enabled)
            .help(help)
    }

    private var canSend: Bool {
        switch workspace.section {
        case .samples: connection.canTransfer && !workspace.isConverting
        case .patterns: connection.canTransferPatterns
        case .device: false
        }
    }

    private var hasStagedChanges: Bool { !connection.pendingSamples.isEmpty || !connection.pendingPatterns.isEmpty }

    private var receiveHelp: String {
        if connection.ports == nil { return "Connect the Volca to receive its library" }
        if hasStagedChanges { return "Send or discard your changes before receiving" }
        return "Download every sample and pattern from the Volca"
    }

    private var compareHelp: String {
        if connection.ports == nil { return "Connect the Volca to compare it with this library" }
        if !connection.requiresDeviceComparison { return "Only a library opened from a file needs comparing" }
        return "Read the Volca and stage what differs, without replacing this library"
    }

    private var sendHelp: String {
        if connection.ports == nil { return "Connect the Volca to send changes" }
        if workspace.section == .device { return "Open Samples or Patterns to send changes" }
        if connection.requiresDeviceComparison { return "Compare this library with the Volca before sending" }
        if !canSend { return workspace.section == .samples ? "There are no sample changes to send" : "There are no pattern changes to send" }
        return workspace.section == .samples ? "Send the changed samples to the Volca" : "Send the changed patterns to the Volca"
    }
}
