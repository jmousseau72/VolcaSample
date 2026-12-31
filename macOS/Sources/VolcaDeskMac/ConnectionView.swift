import SwiftUI
import VolcaCore

struct ConnectionView: View {
    @ObservedObject var connection: MIDIConnection

    private var stateLabel: String {
        switch connection.state {
        case .starting: "Starting CoreMIDI"
        case .waiting: "Waiting for device"
        case .incomplete: "MIDI ports incomplete"
        case .ambiguous: "Multiple matching ports"
        case .ready: "Device detected"
        case .checking: "Identifying device"
        case .connected: "Connected"
        case .failed: "Connection failed"
        }
    }

    private var stateDetail: String {
        switch connection.state {
        case .starting: "Preparing USB MIDI discovery."
        case .waiting: "Connect your Volca Sample 2 to the Mac using USB and turn it on."
        case .incomplete: "CoreMIDI found a Volca port. Both an input and output are required."
        case .ambiguous: "Connect one Volca Sample device so the correct pair can be identified."
        case .ready: "Both MIDI ports are available. Check the connection to identify the model."
        case .checking: "Waiting for the KORG model identification reply."
        case .connected: "The instrument confirmed its model and MIDI channel."
        case .failed(let message): message
        }
    }

    private var stateIcon: String {
        switch connection.state {
        case .connected: "checkmark.circle.fill"
        case .failed, .incomplete, .ambiguous: "exclamationmark.circle"
        default: "circle.dashed"
        }
    }

    private var statusColor: Color {
        switch connection.state {
        case .connected: Theme.ink
        case .checking: Theme.ink
        case .failed, .incomplete, .ambiguous: Theme.ink
        default: Theme.muted
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.x24) {
                    header
                    connectionPanel
                    activityPanel
                }
                .frame(maxWidth: 820)
                .padding(Theme.Space.x24)
                .frame(maxWidth: .infinity)
            }
            statusBar
        }
        .themeGround()
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Theme.Space.x4) {
            Text("MIDI connection")
                .themeText(Theme.Text.titleSmall)
            Text("KORG Volca Sample 2")
                .themeText(Theme.Text.body)
                .foregroundStyle(Theme.muted)
        }
    }

    private var connectionPanel: some View {
        panel {
            HStack(alignment: .top, spacing: Theme.Space.x12) {
                Image(systemName: "cable.connector")
                    .font(Theme.Text.titleSmall.font)
                    .frame(width: Theme.Size.target, height: Theme.Size.target)
                    .foregroundStyle(Theme.ink)
                    .background(Theme.bg, in: RoundedRectangle(cornerRadius: Theme.Radius.pad))
                VStack(alignment: .leading, spacing: Theme.Space.x4) {
                    Text("USB MIDI")
                        .themeText(Theme.Text.bodyStrong)
                    Text(stateDetail)
                        .themeText(Theme.Text.body)
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: Theme.Space.x8)
                HStack(spacing: Theme.Space.x8) {
                    if connection.state == .checking {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: stateIcon)
                    }
                    Text(stateLabel).themeText(Theme.Text.bodyStrong)
                }
                .foregroundStyle(statusColor)
                .padding(.top, Theme.Space.x4)
            }
            Rectangle().fill(Theme.line).frame(height: Theme.Stroke.rule)
            VStack(spacing: Theme.Space.x12) {
                readout("MIDI input", value: connection.ports?.input.name ?? "—", icon: "arrow.down.left")
                readout("MIDI output", value: connection.ports?.output.name ?? "—", icon: "arrow.up.right")
                readout("MIDI channel", value: channel, icon: "number")
            }
            Rectangle().fill(Theme.line).frame(height: Theme.Stroke.rule)
            HStack {
                Label("Verified sample transfers", systemImage: "checkmark.shield")
                    .themeText(Theme.Text.small)
                    .foregroundStyle(Theme.muted)
                Spacer()
                Button("Check Connection", action: connection.checkConnection)
                    .disabled(!connection.canCheck)
                    .buttonStyle(.filled)
                    .keyboardShortcut(.return, modifiers: [])
            }
        }
    }

    private var channel: String {
        if case .connected(let channel) = connection.state { return String(Int(channel) + 1) }
        return "—"
    }

    private func readout(_ label: String, value: String, icon: String) -> some View {
        HStack(spacing: Theme.Space.x8) {
            Image(systemName: icon)
                .foregroundStyle(Theme.muted)
                .frame(width: Theme.Size.icon)
            Text(label)
                .themeText(Theme.Text.bodyStrong)
                .foregroundStyle(Theme.muted)
            Spacer()
            Text(value)
                .themeText(Theme.Text.readout)
                .lineLimit(1)
                .help(value)
        }
        .accessibilityElement(children: .combine)
    }

    private var activityPanel: some View {
        panel {
            HStack {
                Text("MIDI activity")
                    .themeText(Theme.Text.bodyStrong)
                Spacer()
                Text("\(connection.endpoints.count) ports available")
                    .themeText(Theme.Text.small)
                    .foregroundStyle(Theme.muted)
            }
            VStack(alignment: .leading, spacing: Theme.Space.x8) {
                ForEach(connection.activity.suffix(6).reversed()) { entry in
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Space.x12) {
                        Text(entry.date, format: .dateTime.hour().minute().second())
                            .themeText(Theme.Text.readout)
                            .foregroundStyle(Theme.muted)
                        Text(entry.message)
                            .themeText(Theme.Text.body)
                            .textSelection(.enabled)
                        Spacer(minLength: 0)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Theme.Space.x12)
            .background(Theme.bg, in: RoundedRectangle(cornerRadius: Theme.Radius.pad))

            if !connection.endpoints.isEmpty {
                DisclosureGroup("Available MIDI ports") {
                    VStack(spacing: Theme.Space.x8) {
                        ForEach(connection.endpoints) { port in
                            readout(port.direction.rawValue, value: port.name, icon: port.direction == .input ? "arrow.down.left" : "arrow.up.right")
                        }
                    }
                    .padding(.top, Theme.Space.x12)
                }
                .themeText(Theme.Text.bodyStrong)
            }
        }
    }

    private var statusBar: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Theme.line).frame(height: Theme.Stroke.rule)
            HStack(spacing: Theme.Space.x8) {
                Image(systemName: stateIcon).foregroundStyle(statusColor)
                Text(stateLabel).themeText(Theme.Text.small)
                Spacer()
                Text("CoreMIDI  ·  SysEx")
                    .themeText(Theme.Text.readout)
                    .foregroundStyle(Theme.muted)
            }
            .padding(.horizontal, Theme.Space.x16)
            .padding(.vertical, Theme.Space.x8)
        }
        .background(Theme.fill)
    }

    private func panel<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0) {
            Rectangle().fill(Theme.line).frame(height: Theme.Stroke.rule)
            VStack(alignment: .leading, spacing: Theme.Space.x16, content: content)
                .padding(Theme.Space.x16)
        }
        .background(Theme.fill)
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.pad))
    }
}
