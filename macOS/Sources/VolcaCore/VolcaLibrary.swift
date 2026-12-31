import Foundation
import CryptoKit

public enum VolcaReadError: LocalizedError, Equatable {
    case invalidReply(String)
    case busy
    case lengthMismatch(expected: Int, received: Int)
    case incompleteReply(received: Int)
    case invalidSample
    case sampleChanged
    case invalidPattern
    case capacityExceeded
    case item(String, String)

    public var errorDescription: String? {
        switch self {
        case .invalidReply(let message): message
        case .busy: "The Volca is busy. Stop the sequencer and try again."
        case .lengthMismatch(let expected, let received): "SysEx reply length mismatch (\(received) of \(expected) bytes)."
        case .incompleteReply(let received): "Incomplete SysEx reply (\(received) bytes before timeout)."
        case .invalidSample: "The sample header or audio length is invalid."
        case .sampleChanged: "Sample metadata changed since the catalog was read. Read the library again."
        case .invalidPattern: "The stored pattern has an invalid format or sample assignment."
        case .capacityExceeded: "The library exceeds the device's supported audio capacity."
        case .item(let name, let message): "\(name): \(message)"
        }
    }
}

/// Read-only request types from the existing VolcaDesk protocol implementation.
public struct VolcaReadRequest: Equatable, Sendable {
    public enum Command: UInt8, Sendable {
        case pattern = 0x1D
        case sampleHeader = 0x1E
        case sampleAudio = 0x1F
    }

    public let channel: UInt8
    public let command: Command
    public let index: Int
    public let byteCount: Int

    public init(channel: UInt8, command: Command, index: Int, byteCount: Int) throws {
        guard channel < 16, index >= 0 else { throw VolcaReadError.invalidReply("Invalid read request.") }
        switch command {
        case .pattern:
            guard index < 16, byteCount == 7936 else { throw VolcaReadError.invalidPattern }
        case .sampleHeader:
            guard index < 200, byteCount == 32 else { throw VolcaReadError.invalidSample }
        case .sampleAudio:
            guard index < 200, byteCount > 0, byteCount <= VolcaLibrary.maximumAudioBytes,
                  byteCount.isMultiple(of: 2) else { throw VolcaReadError.invalidSample }
        }
        self.channel = channel
        self.command = command
        self.index = index
        self.byteCount = byteCount
    }

    public var bytes: [UInt8] {
        var result: [UInt8] = [0xF0, 0x42, 0x30 + channel, 0, 1, 0x2D, command.rawValue, UInt8(index & 127)]
        if command != .pattern { result.append(UInt8(index >> 7)) }
        result.append(0xF7)
        return result
    }

    public var replyPrefix: [UInt8] {
        var prefix = Array(bytes.dropLast())
        prefix[6] = command.rawValue + 0x30
        return prefix
    }

    public var expectedReplyLength: Int {
        bytes.count + byteCount + (byteCount + 6) / 7
    }

    public var timeoutMilliseconds: Int { 4500 + byteCount / 12 }

    /// Validate the full reply, then unpack groups of seven 8-bit bytes from the KORG 7-bit format.
    public func decode(_ reply: [UInt8]) throws -> [UInt8] {
        let request = bytes
        guard reply.count >= 8, reply.last == 0xF7, reply.prefix(6).elementsEqual(request.prefix(6)) else {
            throw VolcaReadError.invalidReply("Unexpected device response.")
        }
        if reply[6] == 0x24 { throw VolcaReadError.busy }
        guard reply[6] == command.rawValue + 0x30 else {
            throw VolcaReadError.invalidReply(String(format: "Unexpected reply command %02X.", Int(reply[6])))
        }
        let offset = request.count - 1
        guard reply.count > offset, reply[7..<offset].elementsEqual(request[7..<offset]) else {
            throw VolcaReadError.invalidReply("The reply identifies a different slot or pattern.")
        }
        guard reply.count == expectedReplyLength else {
            throw VolcaReadError.lengthMismatch(expected: expectedReplyLength, received: reply.count)
        }
        var raw = [UInt8]()
        raw.reserveCapacity(byteCount)
        var cursor = offset
        while raw.count < byteCount {
            let mask = reply[cursor]
            guard mask < 128 else { throw VolcaReadError.invalidReply("Invalid SysEx mask.") }
            cursor += 1
            for bit in 0..<min(7, byteCount - raw.count) {
                let value = reply[cursor]
                guard value < 128 else { throw VolcaReadError.invalidReply("Invalid SysEx data byte.") }
                raw.append(value | (((mask >> bit) & 1) << 7))
                cursor += 1
            }
        }
        return raw
    }
}

public struct VolcaSampleHeader: Equatable, Sendable {
    public let name: String
    public let frameCount: Int
    public let level: UInt16
    public let speed: UInt16

    public init(bytes: [UInt8]) throws {
        guard bytes.count == 32 else { throw VolcaReadError.invalidSample }
        let frames = UInt32(bytes[24]) | UInt32(bytes[25]) << 8 | UInt32(bytes[26]) << 16 | UInt32(bytes[27]) << 24
        guard frames <= UInt32(VolcaLibrary.maximumAudioBytes / 2) else { throw VolcaReadError.invalidSample }
        name = volcaName(bytes.prefix(24))
        frameCount = Int(frames)
        level = word(bytes, at: 28)
        speed = word(bytes, at: 30)
    }

    public init(name: String, frameCount: Int, level: UInt16 = .max, speed: UInt16 = 16384) throws {
        guard frameCount >= 0, frameCount <= VolcaLibrary.maximumAudioBytes / 2,
              name.utf8.count <= 24, name.utf8.allSatisfy({ (32...126).contains($0) }) else {
            throw VolcaReadError.invalidSample
        }
        self.name = frameCount == 0 ? "" : name.trimmingCharacters(in: .whitespaces)
        self.frameCount = frameCount
        self.level = frameCount == 0 ? 0 : level
        self.speed = frameCount == 0 ? 0 : speed
    }

    public var bytes: [UInt8] {
        guard frameCount > 0 else { return [UInt8](repeating: 0, count: 32) }
        var raw = Array(name.utf8)
        raw += [UInt8](repeating: 0, count: 24 - raw.count)
        for shift in stride(from: 0, to: 32, by: 8) { raw.append(UInt8(truncatingIfNeeded: frameCount >> shift)) }
        for value in [level, speed] { raw += [UInt8(truncatingIfNeeded: value), UInt8(value >> 8)] }
        return raw
    }
}

public struct VolcaSample: Identifiable, Equatable, Sendable {
    public static let sampleRate = 31_250.0
    public let id: Int
    public let header: VolcaSampleHeader
    /// Original signed 16-bit little-endian, mono PCM, before any playback or editing.
    public let pcm: [UInt8]
    public let audioError: String?
    public var name: String { isEmpty ? "Empty" : header.name.isEmpty ? "Untitled" : header.name }
    public var isEmpty: Bool { header.frameCount == 0 }
    public var audioByteCount: Int { header.frameCount * 2 }
    public var hasAudio: Bool { !isEmpty && pcm.count == audioByteCount }
    public var speedRatio: Double { header.speed == 0 ? 1 : Double(header.speed) / 16384 }
    public var duration: Double { Double(header.frameCount) / Self.sampleRate / speedRatio }
    public var levelPercent: Double { Double(header.level) / 65535 * 100 }

    public init(id: Int, header: VolcaSampleHeader, pcm: [UInt8]) throws {
        guard (0..<200).contains(id), pcm.count == header.frameCount * 2 else { throw VolcaReadError.invalidSample }
        self.id = id
        self.header = header
        self.pcm = pcm
        self.audioError = nil
    }

    init(id: Int, header: VolcaSampleHeader, audioError: String? = nil) {
        self.id = id
        self.header = header
        self.pcm = []
        self.audioError = audioError
    }

    public struct WaveformRange: Equatable, Sendable {
        public let minimum: Double
        public let maximum: Double
    }

    /// Signed PCM extrema in each time slice, retaining the waveform's original asymmetry.
    public func waveformEnvelope(count: Int) -> [WaveformRange] {
        guard count > 0, hasAudio else { return [] }
        let frames = header.frameCount
        let buckets = min(frames, count)
        return (0..<buckets).map { bucket in
            let start = bucket * frames / buckets
            let end = (bucket + 1) * frames / buckets
            var minimum = Int16.max
            var maximum = Int16.min
            for frame in start..<end {
                let value = Int16(bitPattern: word(pcm, at: frame * 2))
                minimum = min(minimum, value)
                maximum = max(maximum, value)
            }
            return WaveformRange(minimum: Double(minimum) / 32768, maximum: Double(maximum) / 32768)
        }
    }

}

public struct VolcaPattern: Identifiable, Equatable, Sendable {
    public struct Track: Identifiable, Equatable, Sendable {
        public let id: Int
        public let sampleIndex: Int
        public let steps: UInt16
        public let enabled: Bool
        public func hasHit(at step: Int) -> Bool { steps & (1 << step) != 0 }
    }

    public let id: Int
    public let raw: [UInt8]
    public let name: String
    public let activeSteps: UInt16
    public let tracks: [Track]
    public var displayName: String { name.isEmpty ? "Untitled" : name }
    public static let defaultName = "New Pattern"
    /// No hits and still a default name: ours, or the Volca's own.
    public var isUnused: Bool { hitCount == 0 && [Self.defaultName, "Init Pattern"].contains(name) }
    public var hitCount: Int { tracks.reduce(0) { $0 + $1.steps.nonzeroBitCount } }
    public func isStepActive(_ step: Int) -> Bool { activeSteps & (1 << step) != 0 }

    public init(id: Int, raw: [UInt8]) throws {
        guard (0..<16).contains(id), raw.count == 7936,
              raw.prefix(4).elementsEqual("PTST".utf8), raw.suffix(4).elementsEqual("PTED".utf8) else {
            throw VolcaReadError.invalidPattern
        }
        var tracks: [Track] = []
        for index in 0..<10 {
            let offset = 128 + 768 * index
            guard raw[offset] < 200 else { throw VolcaReadError.invalidPattern }
            tracks.append(Track(id: index, sampleIndex: Int(raw[offset]), steps: word(raw, at: offset + 2), enabled: raw[offset + 9] & 16 != 0))
        }
        self.id = id
        self.raw = raw
        self.tracks = tracks
        name = volcaName(raw[16..<48])
        activeSteps = word(raw, at: 8)
    }
}

public struct VolcaLibrary: Equatable, Sendable {
    public struct SampleNotes: Equatable, Sendable {
        public let author: String
        public let comment: String
        public init(author: String, comment: String) { self.author = author; self.comment = comment }
    }
    public static let maximumAudioBytes = 8_388_608
    /// The original librarian's sample storage budget (130 seconds of mono 16-bit PCM).
    public static let writableAudioBytes = 130 * 31_250 * 2
    public let samples: [VolcaSample]
    public let patterns: [VolcaPattern]
    public let readAt: Date
    public let audioBytes: Int
    public let occupiedCount: Int
    public let downloadedAudioBytes: Int
    public let downloadedAudioCount: Int
    /// Optional metadata stored in .vlcspllib files, beyond the device's sample/pattern settings.
    public let sampleNotes: [Int: SampleNotes]
    public let patternComments: [Int: String]
    /// Stays the same while a library is edited, saved and copied, so that songs know their library.
    public let libraryID: String

    init(samples: [VolcaSample], patterns: [VolcaPattern], readAt: Date = Date(),
         sampleNotes: [Int: SampleNotes] = [:], patternComments: [Int: String] = [:], libraryID: String? = nil) {
        self.samples = samples
        self.patterns = patterns
        self.readAt = readAt
        self.sampleNotes = sampleNotes
        self.patternComments = patternComments
        self.libraryID = libraryID ?? Self.derivedID(samples: samples, patterns: patterns)
        audioBytes = samples.reduce(0) { $0 + $1.audioByteCount }
        occupiedCount = samples.filter { !$0.isEmpty }.count
        downloadedAudioBytes = samples.reduce(0) { $0 + $1.pcm.count }
        downloadedAudioCount = samples.filter(\.hasAudio).count
    }

    static func newID() -> String { String(UUID().uuidString.filter(\.isHexDigit).prefix(12)) }

    /// The ID of a library that has none yet. The same contents always give the same one.
    private static func derivedID(samples: [VolcaSample], patterns: [VolcaPattern]) -> String {
        var hash = SHA256()
        for pattern in patterns { hash.update(data: pattern.raw) }
        for sample in samples where !sample.isEmpty { hash.update(data: Data("\(sample.id) \(sample.header.frameCount) \(sample.header.name)\n".utf8)) }
        return hash.finalize().prefix(6).map { String(format: "%02X", $0) }.joined()
    }

    public var isComplete: Bool {
        samples.count == 200 && patterns.count == 16 && downloadedAudioCount == occupiedCount &&
        samples.enumerated().allSatisfy { $0.offset == $0.element.id && ($0.element.hasAudio || $0.element.isEmpty) } &&
        patterns.enumerated().allSatisfy { $0.offset == $0.element.id }
    }

    public func sameContents(as other: VolcaLibrary) -> Bool {
        samples.count == other.samples.count && patterns == other.patterns &&
        sampleNotes == other.sampleNotes && patternComments == other.patternComments &&
        zip(samples, other.samples).allSatisfy { $0.0 == $0.1 || $0.0.matchesDevice($0.1) }
    }

    /// A deterministic integrity fingerprint of the occupied sample slots in device order.
    /// Incomplete libraries cannot claim a full PCM fingerprint.
    public var pcmSHA256: String? {
        guard downloadedAudioCount == occupiedCount else { return nil }
        var hash = SHA256()
        for sample in samples where !sample.isEmpty {
            var slot = UInt16(sample.id).littleEndian
            var length = UInt32(sample.pcm.count).littleEndian
            withUnsafeBytes(of: &slot) { hash.update(bufferPointer: $0) }
            withUnsafeBytes(of: &length) { hash.update(bufferPointer: $0) }
            sample.pcm.withUnsafeBytes { hash.update(bufferPointer: $0) }
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }

    public func replacingSample(_ sample: VolcaSample) -> VolcaLibrary {
        var updated = samples
        updated[sample.id] = sample
        var notes = sampleNotes
        let prior = samples[sample.id]
        if sample.isEmpty && !prior.isEmpty || (sample.header.name != prior.header.name && sample.pcm != prior.pcm) {
            notes.removeValue(forKey: sample.id)
        }
        return VolcaLibrary(samples: updated, patterns: patterns, readAt: readAt, sampleNotes: notes, patternComments: patternComments, libraryID: libraryID)
    }

    public func replacingPattern(_ pattern: VolcaPattern) -> VolcaLibrary {
        var updated = patterns
        updated[pattern.id] = pattern
        return VolcaLibrary(samples: samples, patterns: updated, readAt: readAt, sampleNotes: sampleNotes, patternComments: patternComments, libraryID: libraryID)
    }
}

private func word(_ bytes: [UInt8], at offset: Int) -> UInt16 {
    UInt16(bytes[offset]) | UInt16(bytes[offset + 1]) << 8
}

private func volcaName(_ bytes: ArraySlice<UInt8>) -> String {
    String(decoding: bytes.prefix { $0 != 0 }.map { (32...126).contains($0) ? $0 : 63 }, as: UTF8.self)
        .trimmingCharacters(in: .whitespaces)
}
