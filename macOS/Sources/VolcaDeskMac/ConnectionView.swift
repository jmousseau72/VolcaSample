import SwiftUI
import VolcaCore

struct ConnectionView: View {
    @ObservedObject var connection: MIDIConnection
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    private var palette: FacettePalette {
        .of(contrast == .increased ? .contrast : scheme == .dark ? .dark : .light)
    }

    private var ink: Color { Color(nsColor: palette.ink) }
    private var muted: Color { Color(nsColor: palette.inkMuted) }
    private var ground: Color { Color(nsColor: palette.ground) }
    private var surface: Color { Color(nsColor: palette.surface) }
    private var rule: Color { Color(nsColor: palette.rule) }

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
        case .connected: Color(nsColor: palette.positive)
        case .checking: Color(nsColor: palette.signalText)
        case .failed, .incomplete, .ambiguous: Color(nsColor: palette.caution)
        default: muted
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Facette.Space.s5) {
                    header
                    connectionPanel
                    activityPanel
                }
                .frame(maxWidth: 820)
                .padding(Facette.Space.s5)
                .frame(maxWidth: .infinity)
            }
            statusBar
        }
        .background(ground)
        .foregroundStyle(ink)
        .tint(Color(nsColor: palette.signalText))

    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Facette.Space.s1) {
            Text("MIDI connection")
                .facetteType(Facette.Style.title)
            Text("KORG Volca Sample 2")
                .facetteType(Facette.Style.body)
                .foregroundStyle(muted)
        }
    }

    private var connectionPanel: some View {
        panel {
            HStack(alignment: .top, spacing: Facette.Space.s3) {
                Image(systemName: "cable.connector")
                    .font(.system(size: Facette.Size.iconXl, weight: .medium))
                    .frame(width: Facette.Size.targetMin, height: Facette.Size.targetMin)
                    .foregroundStyle(ink)
                    .background(Color(nsColor: palette.well), in: RoundedRectangle(cornerRadius: Facette.Radius.sm))
                VStack(alignment: .leading, spacing: Facette.Space.s1) {
                    Text("USB MIDI")
                        .facetteType(Facette.Style.heading)
                    Text(stateDetail)
                        .facetteType(Facette.Style.body)
                        .foregroundStyle(muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: Facette.Space.s2)
                HStack(spacing: Facette.Space.s1_5) {
                    if connection.state == .checking {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: stateIcon)
                    }
                    Text(stateLabel).facetteType(Facette.Style.label)
                }
                .foregroundStyle(statusColor)
                .padding(.top, Facette.Space.s1)
            }
            Rectangle().fill(rule).frame(height: Facette.Stroke.hairline)
            VStack(spacing: Facette.Space.s3) {
                readout("MIDI input", value: connection.ports?.input.name ?? "—", icon: "arrow.down.left")
                readout("MIDI output", value: connection.ports?.output.name ?? "—", icon: "arrow.up.right")
                readout("MIDI channel", value: channel, icon: "number")
            }
            Rectangle().fill(rule).frame(height: Facette.Stroke.hairline)
            HStack {
                Label("Verified sample transfers", systemImage: "checkmark.shield")
                    .facetteType(Facette.Style.caption)
                    .foregroundStyle(muted)
                Spacer()
                Button("Check Connection", action: connection.checkConnection)
                    .disabled(!connection.canCheck)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.return, modifiers: [])
            }
        }
    }

    private var channel: String {
        if case .connected(let channel) = connection.state { return String(Int(channel) + 1) }
        return "—"
    }

    private func readout(_ label: String, value: String, icon: String) -> some View {
        HStack(spacing: Facette.Space.s2) {
            Image(systemName: icon)
                .foregroundStyle(muted)
                .frame(width: Facette.Size.iconM)
            Text(label)
                .facetteType(Facette.Style.label)
                .foregroundStyle(muted)
            Spacer()
            Text(value)
                .facetteType(Facette.Style.readout)
                .lineLimit(1)
                .help(value)
        }
        .accessibilityElement(children: .combine)
    }

    private var activityPanel: some View {
        panel {
            HStack {
                Text("MIDI activity")
                    .facetteType(Facette.Style.heading)
                Spacer()
                Text("\(connection.endpoints.count) ports available")
                    .facetteType(Facette.Style.caption)
                    .foregroundStyle(muted)
            }
            VStack(alignment: .leading, spacing: Facette.Space.s2) {
                ForEach(connection.activity.suffix(6).reversed()) { entry in
                    HStack(alignment: .firstTextBaseline, spacing: Facette.Space.s3) {
                        Text(entry.date, format: .dateTime.hour().minute().second())
                            .facetteType(Facette.Style.readout)
                            .foregroundStyle(muted)
                        Text(entry.message)
                            .facetteType(Facette.Style.body)
                            .textSelection(.enabled)
                        Spacer(minLength: 0)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Facette.Space.s3)
            .background(Color(nsColor: palette.well), in: RoundedRectangle(cornerRadius: Facette.Radius.sm))

            if !connection.endpoints.isEmpty {
                DisclosureGroup("Available MIDI ports") {
                    VStack(spacing: Facette.Space.s2) {
                        ForEach(connection.endpoints) { port in
                            readout(port.direction.rawValue, value: port.name, icon: port.direction == .input ? "arrow.down.left" : "arrow.up.right")
                        }
                    }
                    .padding(.top, Facette.Space.s3)
                }
                .facetteType(Facette.Style.label)
            }
        }
    }

    private var statusBar: some View {
        VStack(spacing: 0) {
            Rectangle().fill(rule).frame(height: Facette.Stroke.hairline)
            HStack(spacing: Facette.Space.s2) {
                Image(systemName: stateIcon).foregroundStyle(statusColor)
                Text(stateLabel).facetteType(Facette.Style.caption)
                Spacer()
                Text("CoreMIDI  ·  SysEx")
                    .facetteType(Facette.Style.readout)
                    .foregroundStyle(muted)
            }
            .padding(.horizontal, Facette.Space.s4)
            .padding(.vertical, Facette.Space.s2)
        }
        .background(surface)
    }

    private func panel<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0) {
            Rectangle().fill(Color(nsColor: palette.edge)).frame(height: Facette.Stroke.rule)
            VStack(alignment: .leading, spacing: Facette.Space.s4, content: content)
                .padding(Facette.Space.s4)
        }
        .background(surface)
        .clipShape(RoundedRectangle(cornerRadius: Facette.Radius.md))
    }
}
