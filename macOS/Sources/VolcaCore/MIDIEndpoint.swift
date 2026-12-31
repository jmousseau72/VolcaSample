import Foundation

public struct MIDIEndpoint: Identifiable, Equatable, Sendable {
    public enum Direction: String, Sendable {
        case input = "Input"
        case output = "Output"
    }

    public let id: UInt32
    public let name: String
    public let deviceName: String
    public let deviceID: UInt32?
    public let direction: Direction

    public init(id: UInt32, name: String, deviceName: String, deviceID: UInt32?, direction: Direction) {
        self.id = id
        self.name = name
        self.deviceName = deviceName
        self.deviceID = deviceID
        self.direction = direction
    }

    public var isVolcaSample: Bool {
        let identity = (name + " " + deviceName).lowercased()
        return identity.contains("volca") && identity.contains("sample")
    }
}

public struct VolcaPorts: Equatable, Sendable {
    public let input: MIDIEndpoint
    public let output: MIDIEndpoint

    public enum Discovery: Equatable {
        case missing
        case incomplete
        case ambiguous
        case available(VolcaPorts)
    }

    public static func discover(in endpoints: [MIDIEndpoint]) -> Discovery {
        let matches = endpoints.filter(\.isVolcaSample)
        let inputs = matches.filter { $0.direction == .input }
        let outputs = matches.filter { $0.direction == .output }
        guard !matches.isEmpty else { return .missing }
        guard inputs.count <= 1 && outputs.count <= 1 else { return .ambiguous }
        guard let input = inputs.first, let output = outputs.first else { return .incomplete }
        if let inputDevice = input.deviceID, let outputDevice = output.deviceID,
           inputDevice != outputDevice { return .ambiguous }
        return .available(VolcaPorts(input: input, output: output))
    }
}
