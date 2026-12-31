import SwiftUI
import VolcaCore

struct DeviceView: View {
    @ObservedObject var connection: MIDIConnection
    let tempo: Int
    @AppStorage("showActivity") private var showActivity = true

    private var isConnected: Bool { if case .connected = connection.state { return true }; return false }

    /// What to do next, or what is wrong. Nothing when connected.
    private var advice: String? {
        switch connection.state {
        case .starting, .waiting: "Plug it into your Mac with a USB cable and turn it on. The app finds it on its own."
        case .incomplete: "Only one Volca MIDI port was found. Both an input and an output are needed."
        case .ambiguous: "More than one Volca was found. Connect only one so the right ports can be used."
        case .ready: "The Volca's MIDI ports are available, but it has not been identified yet."
        case .checking: "Identifying the device…"
        case .connected: nil
        case .failed(let message): message
        }
    }

    var body: some View {
        TwoColumnScreen {
            ColumnHeader(caption: "USB MIDI", title: "Volca Sample 2", meta: isConnected ? "Connected" : "Not connected",
                         titleRole: Theme.Text.titleSmall)
            if let advice {
                Text(advice).themeText(Theme.Text.body).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .padding(.top, Theme.Space.x28)
            }
            Button("Look again", action: connection.refresh)
                .buttonStyle(PillButtonStyle(height: Theme.Layout.primaryPill, padding: Theme.Space.x16, role: Theme.Text.bodyStrong))
                .keyboardShortcut(.return, modifiers: [])
                .help("Look for the Volca's MIDI ports and identify it again")
                .padding(.top, advice == nil ? Theme.Space.x28 : Theme.Space.x20)
            PillToggle(title: "Sync tempo", isOn: $connection.syncsTempo)
                .help("Make the Volca follow the tempo set in Patterns and Song")
                .padding(.top, Theme.Space.x12)
        } right: {
            header("MIDI ports") {
                Text("\(count(.input, "input")) · \(count(.output, "output"))").help(portList)
            }
            lane("Input", value: connection.ports?.input.name ?? names(.input))
            lane("Output", value: connection.ports?.output.name ?? names(.output))
            lane("Channel", value: channel)
            lane("Tempo sync", value: clock)
            Button { showActivity.toggle() } label: { ActivityHeader(isExpanded: showActivity) }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .help(showActivity ? "Hide the activity list" : "Show the activity list")
                .accessibilityLabel("Activity")
                .accessibilityValue(showActivity ? "Expanded" : "Collapsed")
                .accessibilityAddTraits(.isHeader)
                .padding(.top, Theme.Space.x36)
            LaneRule()
            if showActivity {
                LaneScroll {
                    ForEach(connection.activity.reversed()) { entry in
                        row {
                            Text(entry.date, format: .dateTime.hour().minute().second())
                                .themeText(Theme.Text.readout)
                        } value: {
                            Text(entry.message).textSelection(.enabled).help(entry.message)
                        }
                        .overlay(alignment: .bottom) { LaneRule() }
                    }
                }
            } else {
                Spacer(minLength: 0)
            }
        }
    }

    private var channel: String {
        if case .connected(let channel) = connection.state { return String(Int(channel) + 1) }
        return "Not set"
    }

    private var clock: String {
        guard connection.syncsTempo else { return "Off" }
        if connection.isSendingClock { return "\(tempo) BPM" }
        return isConnected ? "Paused during the transfer" : "Waiting for the Volca"
    }

    private func ports(_ direction: MIDIEndpoint.Direction) -> [MIDIEndpoint] {
        connection.endpoints.filter { $0.direction == direction }
    }

    private func names(_ direction: MIDIEndpoint.Direction) -> String {
        let names = ports(direction).map(\.name)
        return names.isEmpty ? "None found" : names.joined(separator: ", ")
    }

    private func count(_ direction: MIDIEndpoint.Direction, _ noun: String) -> String {
        let count = ports(direction).count
        return "\(count) \(noun)\(count == 1 ? "" : "s")"
    }

    private var portList: String {
        "Inputs: \(names(.input))\nOutputs: \(names(.output))"
    }

    private func header(_ title: String, @ViewBuilder trailing: () -> some View) -> some View {
        HStack(spacing: Theme.Space.x16) {
            Text(title).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            trailing()
        }
        .themeText(Theme.Text.small)
        .foregroundStyle(Theme.soft)
        .frame(height: Theme.Layout.headerRow)
    }

    private func lane(_ label: String, value: String) -> some View {
        row { Text(label).themeText(Theme.Text.body) } value: { Text(value).help(value) }
            .overlay(alignment: .top) { LaneRule() }
            .accessibilityElement(children: .combine)
    }

    private func row(@ViewBuilder label: () -> some View, @ViewBuilder value: () -> some View) -> some View {
        HStack(spacing: 0) {
            label().foregroundStyle(Theme.muted)
                .frame(width: Theme.Layout.partName, alignment: .leading)
            value().themeText(Theme.Text.body).foregroundStyle(Theme.ink)
                .lineLimit(2)
            Spacer(minLength: 0)
        }
        .frame(height: Theme.Layout.deviceLane)
    }
}

/// The whole row opens and closes the list.
private struct ActivityHeader: View {
    let isExpanded: Bool
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: Theme.Space.x8) {
            Text("Activity").themeText(Theme.Text.small)
            Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                .font(Theme.Text.step.font)
                .frame(width: Theme.Space.x12)
            Spacer(minLength: 0)
        }
        .foregroundStyle(isHovered ? Theme.ink : Theme.soft)
        .frame(height: Theme.Layout.headerRow)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .focusRing(RoundedRectangle(cornerRadius: Theme.Radius.pad))
    }
}
