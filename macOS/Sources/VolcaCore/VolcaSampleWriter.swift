import Foundation

public struct VolcaWriteRequest: Equatable, Sendable {
    public enum Command: UInt8, Sendable { case pattern = 0x4D, sampleHeader = 0x4E, sampleAudio = 0x4F }
    public let bytes: [UInt8]
    public let command: Command
    public let index: Int
    public var channel: UInt8 { bytes[2] - 0x30 }
    public var itemLabel: String { Self.itemLabel(index: index, command: command) }
    public var payloadLabel: String {
        switch command {
        case .pattern: "pattern"
        case .sampleHeader: "header"
        case .sampleAudio: "audio"
        }
    }
    public static let acknowledgementTimeoutMilliseconds = 10_000
    public static let defaultSysExBytesPerSecond = 3_125

    /// CoreMIDI may pace a long SysEx message at the MIDI 1.0 wire rate, even over USB.
    /// This is a watchdog for transport completion. The ACK gets its own timer afterward.
    public func transmissionTimeoutMilliseconds(maximumBytesPerSecond: Int) -> Int {
        let rate = maximumBytesPerSecond > 0 ? min(maximumBytesPerSecond, Self.defaultSysExBytesPerSecond) : Self.defaultSysExBytesPerSecond
        return 10_000 + Int((Double(bytes.count) * 1_500 / Double(rate)).rounded(.up))
    }

    public init(channel: UInt8, command: Command, sample: VolcaSample) throws {
        guard channel < 16, command != .pattern, sample.isEmpty || sample.hasAudio,
              sample.audioByteCount <= VolcaLibrary.writableAudioBytes,
              command != .sampleAudio || sample.hasAudio else { throw VolcaReadError.invalidSample }
        let raw = command == .sampleHeader ? sample.header.bytes : sample.pcm
        self.init(channel: channel, command: command, index: sample.id, raw: raw)
    }

    public init(channel: UInt8, pattern: VolcaPattern) throws {
        guard channel < 16, (0..<16).contains(pattern.id), pattern.raw.count == 7936 else { throw VolcaReadError.invalidPattern }
        self.init(channel: channel, command: .pattern, index: pattern.id, raw: pattern.raw)
    }

    private init(channel: UInt8, command: Command, index: Int, raw: [UInt8]) {
        self.command = command
        self.index = index
        var packet: [UInt8] = [0xF0, 0x42, 0x30 + channel, 0, 1, 0x2D, command.rawValue, UInt8(index & 127)]
        if command != .pattern { packet.append(UInt8(index >> 7)) }
        packet.reserveCapacity(10 + raw.count + (raw.count + 6) / 7)
        for start in stride(from: 0, to: raw.count, by: 7) {
            let group = raw[start..<min(start + 7, raw.count)]
            var mask: UInt8 = 0
            for (bit, byte) in group.enumerated() { mask |= (byte >> 7) << bit }
            packet.append(mask)
            for byte in group { packet.append(byte & 127) }
        }
        packet.append(0xF7)
        bytes = packet
    }

    public func accepts(_ message: [UInt8]) -> Bool {
        message.count == 8 && message.last == 0xF7 && message.prefix(6).elementsEqual(bytes.prefix(6)) && (0x23...0x26).contains(message[6])
    }

    public func validate(_ message: [UInt8]) throws {
        guard accepts(message) else { throw VolcaReadError.invalidReply("Invalid write acknowledgement.") }
        guard message[6] == 0x23 else { throw SampleEditError.writeRejected(message[6]) }
    }

    public static func itemLabel(index: Int, command: Command) -> String {
        command == .pattern ? String(format: "pattern %02d", index + 1) : String(format: "slot %03d", index)
    }

    /// A lost final ACK can be recovered by a subsequent exact readback.
    @MainActor
    func sendFinal(using send: VolcaSampleWriter.Send) async throws -> Bool {
        do {
            try validate(await send(self))
            return true
        } catch VolcaWriteError.acknowledgementTimeout(let slot, let sentCommand) where slot == index && sentCommand == command {
            return false
        }
    }
}

public enum VolcaWriteError: LocalizedError, Equatable {
    case transmissionTimeout(slot: Int, command: VolcaWriteRequest.Command)
    case transmissionIncomplete(slot: Int, command: VolcaWriteRequest.Command, remainingBytes: Int)
    case acknowledgementTimeout(slot: Int, command: VolcaWriteRequest.Command)

    public var errorDescription: String? {
        switch self {
        case .transmissionTimeout(let slot, let command):
            String(format: "MIDI transmission stalled for %@ (SysEx %02X).", VolcaWriteRequest.itemLabel(index: slot, command: command), command.rawValue)
        case .transmissionIncomplete(let slot, let command, let remaining):
            String(format: "MIDI transmission ended before %@ (SysEx %02X) was fully sent. %d bytes remained.", VolcaWriteRequest.itemLabel(index: slot, command: command), command.rawValue, remaining)
        case .acknowledgementTimeout(let slot, let command):
            String(format: "The Volca did not acknowledge %@ (SysEx %02X) after transmission completed.", VolcaWriteRequest.itemLabel(index: slot, command: command), command.rawValue)
        }
    }
}

public struct SampleTransferProgress: Equatable, Sendable {
    public let completed: Int
    public let total: Int
    public let detail: String
    public var fraction: Double { Double(completed) / Double(max(total, 1)) }

    public init(completed: Int, total: Int, detail: String) {
        self.completed = completed
        self.total = total
        self.detail = detail
    }
}

public enum VolcaSampleWriter {
    public typealias Send = (VolcaWriteRequest) async throws -> [UInt8]

    /// Check every slot's storage footprint and every changed slot's original contents before sending anything.
    /// Acknowledgement and complete PCM readback are required before a slot is marked transferred.
    @MainActor
    public static func transfer(channel: UInt8, desired: [VolcaSample], originals: [Int: VolcaSample],
                                query: VolcaLibraryReader.Query, send: Send,
                                shouldStop: () -> Bool, progress: (SampleTransferProgress) -> Void,
                                starting: (Int) -> Void, verified: (VolcaSample) -> Void) async throws {
        let targets = Dictionary(uniqueKeysWithValues: desired.map { ($0.id, $0) })
        var toWrite: [(sample: VolcaSample, delta: Int)] = []
        var alreadyVerified: [VolcaSample] = []
        var projected = 0
        func report(_ completed: Int, _ detail: String) {
            progress(SampleTransferProgress(completed: completed, total: 200 + desired.count, detail: detail))
        }
        for index in 0..<200 {
            try Task.checkCancellation()
            if shouldStop() { return }
            report(index, String(format: "Checking device slot %03d", index))
            let header = try await readHeader(channel: channel, index: index, query: query)
            let size = header.frameCount * 2
            if let target = targets[index] {
                let actual = try await readSample(channel: channel, index: index, header: header, query: query)
                if actual.matchesDevice(target) {
                    alreadyVerified.append(target)
                } else {
                    guard let original = originals[index], actual.matchesDevice(original) else { throw SampleEditError.conflict(index) }
                    _ = try VolcaWriteRequest(channel: channel, command: .sampleHeader, sample: target)
                    toWrite.append((target, target.audioByteCount - size))
                }
                projected += target.audioByteCount
            } else { projected += size }
        }
        guard projected <= VolcaLibrary.writableAudioBytes else { throw SampleEditError.tooLarge }
        for sample in alreadyVerified { verified(sample) }
        var done = alreadyVerified.count
        for (sample, _) in toWrite.sorted(by: { ($0.delta, $0.sample.id) < ($1.delta, $1.sample.id) }) {
            try Task.checkCancellation()
            if shouldStop() { return }
            let slot = String(format: "%03d", sample.id)
            report(200 + done, "Sending slot \(slot) · \(sample.name)")
            starting(sample.id)
            let header = try VolcaWriteRequest(channel: channel, command: .sampleHeader, sample: sample)
            let acknowledged: Bool
            if !sample.isEmpty {
                // A nonempty header must be acknowledged before PCM can be sent.
                try header.validate(await send(header))
                let audio = try VolcaWriteRequest(channel: channel, command: .sampleAudio, sample: sample)
                acknowledged = try await audio.sendFinal(using: send)
            } else {
                acknowledged = try await header.sendFinal(using: send)
            }
            // Allow the instrument to finish storing its sample before asking for it back.
            try await Task.sleep(for: .milliseconds(150))
            report(200 + done, acknowledged ? "Verifying slot \(slot) · reading PCM back" : "Verifying slot \(slot) after missing acknowledgement")
            let readback = try await readSample(channel: channel, index: sample.id,
                                                header: readHeader(channel: channel, index: sample.id, query: query), query: query)
            guard sample.matchesDevice(readback) else { throw SampleEditError.verification(sample.id) }
            verified(sample)
            done += 1
        }
        report(200 + done, "Verified \(done) sample slots")
    }

    @MainActor
    private static func readHeader(channel: UInt8, index: Int, query: VolcaLibraryReader.Query) async throws -> VolcaSampleHeader {
        let request = try VolcaReadRequest(channel: channel, command: .sampleHeader, index: index, byteCount: 32)
        return try VolcaSampleHeader(bytes: await VolcaLibraryReader.read(request, query: query))
    }

    @MainActor
    private static func readSample(channel: UInt8, index: Int, header: VolcaSampleHeader, query: VolcaLibraryReader.Query) async throws -> VolcaSample {
        guard header.frameCount > 0 else { return try .empty(slot: index) }
        let request = try VolcaReadRequest(channel: channel, command: .sampleAudio, index: index, byteCount: header.frameCount * 2)
        return try VolcaSample(id: index, header: header, pcm: await VolcaLibraryReader.read(request, query: query))
    }
}
