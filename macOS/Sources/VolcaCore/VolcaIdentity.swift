import Foundation

/// The KORG identification request from VolcaDesk's Protocol.Channel.
public enum VolcaIdentity {
    public static func request(echo: UInt8) -> [UInt8] {
        precondition((1...126).contains(echo))
        return [0xF0, 0x42, 0x50, 0x00, echo, 0xF7]
    }

    public enum Reply: Equatable {
        case unrelated
        case wrongModel
        case identified(channel: UInt8)
    }

    public static func parse(_ bytes: [UInt8], echo: UInt8) -> Reply {
        guard bytes.count >= 6, bytes.starts(with: [0xF0, 0x42, 0x50]),
              bytes[5] == echo else { return .unrelated }
        guard bytes.count == 15, bytes[3] == 1, bytes[4] < 16,
              bytes[6...9].elementsEqual([0x2D, 0x01, 0x08, 0x00]),
              bytes[14] == 0xF7, bytes[1..<14].allSatisfy({ $0 < 128 }) else {
            return .wrongModel
        }
        return .identified(channel: bytes[4])
    }
}

/// Assembles MIDI 1.0 SysEx messages even if CoreMIDI delivers them in fragments.
/// Real-time bytes can appear between any two SysEx bytes.
public struct SysExAccumulator {
    private var pending: [UInt8] = []
    private let maximumLength: Int
    private let expectedPrefix: [UInt8]?
    private let expectedLength: Int?
    public private(set) var prematureEndCount = 0
    public var pendingByteCount: Int { pending.count }

    public init(maximumLength: Int = 128, expectedReply: VolcaReadRequest? = nil) {
        precondition(maximumLength >= 2)
        self.maximumLength = maximumLength
        expectedPrefix = expectedReply?.replyPrefix
        expectedLength = expectedReply?.expectedReplyLength
    }

    public mutating func append(_ bytes: [UInt8]) -> [[UInt8]] {
        var messages: [[UInt8]] = []
        for byte in bytes {
            if byte >= 0xF8 { continue }
            if byte == 0xF0 {
                // A new start always begins a different message. Never join independent dumps.
                pending = [byte]
            } else if !pending.isEmpty {
                if byte == 0xF7, pending.count < maximumLength {
                    // On the Volca USB path, CoreMIDI may supply premature EOX markers,
                    // followed by the rest of the original 7-bit stream without another F0.
                    // Recover only a data reply with the exact expected KORG address and command.
                    // ACK/NAK, model inquiry, and other short messages keep normal MIDI framing.
                    if let expectedLength, let expectedPrefix,
                       pending.count < expectedLength - 1, pending.starts(with: expectedPrefix) {
                        prematureEndCount += 1
                        continue
                    }
                    pending.append(byte)
                    messages.append(pending)
                    pending.removeAll(keepingCapacity: true)
                } else if byte < 0x80, pending.count < maximumLength - 1 {
                    pending.append(byte)
                } else {
                    pending.removeAll(keepingCapacity: true)
                }
            }
        }
        return messages
    }
}
