import Foundation

public enum MIDIImportError: LocalizedError, Equatable {
    case invalidFile, unsupportedFormat, tooLarge, empty, invalidSelection, missingSample(Int), duplicateLane

    public var errorDescription: String? {
        switch self {
        case .invalidFile: "The MIDI file is invalid or incomplete."
        case .unsupportedFormat: "Export a Standard MIDI File (.mid or .midi), type 0 or 1, with ticks per quarter note."
        case .tooLarge: "The MIDI file is too large or too long. Export a shorter section from your DAW."
        case .empty: "The MIDI file contains no sequence duration."
        case .invalidSelection: "Choose a valid MIDI section and destination pattern."
        case .missingSample(let part): String(format: "Select an occupied sample slot for part %02d.", part + 1)
        case .duplicateLane: "Assign each MIDI lane to just one Volca part."
        }
    }
}

/// Read Standard MIDI Files without sending any embedded MIDI or SysEx.
/// Bounds checking is limited to the current chunk, including running status.
public struct MIDIImportSequence: Sendable {
    public struct Note: Equatable, Sendable {
        public let track: Int
        public let channel: UInt8
        public let pitch: UInt8
        public let velocity: UInt8
        public let pan: UInt8?
        public let tick: Int
    }

    public let name: String
    public let ticksPerQuarter: Int
    public let endTick: Int
    public let notes: [Note]
    public let trackNames: [String]
    public let initialTempo: Int?
    public let hasTempoChanges: Bool

    private static let maxFileBytes = 8_000_000
    private static let maxSteps = 65_536

    public static func read(from url: URL) throws -> MIDIImportSequence {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= maxFileBytes else { throw MIDIImportError.tooLarge }
        return try parse(Data(contentsOf: url), name: url.deletingPathExtension().lastPathComponent)
    }

    public static func parse(_ data: Data, name: String = "MIDI Import") throws -> MIDIImportSequence {
        guard data.count <= maxFileBytes else { throw MIDIImportError.tooLarge }
        var input = Reader(Array(data))
        guard try input.take(4).elementsEqual("MThd".utf8) else { throw MIDIImportError.unsupportedFormat }
        var header = try input.chunk()
        let format = try header.integer(2)
        let trackCount = try header.integer(2)
        let ppq = try header.integer(2)
        guard format <= 1, ppq > 0, ppq < 32768 else { throw MIDIImportError.unsupportedFormat }
        guard trackCount > 0, format != 0 || trackCount == 1 else { throw MIDIImportError.invalidFile }
        guard trackCount <= 512 else { throw MIDIImportError.tooLarge }
        let tickLimit = maxSteps * ppq / 4
        var notes: [Note] = []
        var names = [String](repeating: "", count: trackCount)
        var tempos: [(tick: Int, microseconds: Int)] = []
        var endTick = 0
        for track in 0..<trackCount {
            try Task.checkCancellation()
            guard try input.take(4).elementsEqual("MTrk".utf8) else { throw MIDIImportError.invalidFile }
            var stream = try input.chunk()
            var tick = 0
            var running: UInt8 = 0
            var pan = [UInt8?](repeating: nil, count: 16)
            var ended = false
            while !stream.isEmpty {
                try Task.checkCancellation()
                tick += try stream.variableLength()
                guard tick <= tickLimit else { throw MIDIImportError.tooLarge }
                let first = try stream.byte()
                switch first {
                case 0xff:
                    running = 0
                    let type = try stream.byte()
                    let length = try stream.variableLength()
                    let payload = try stream.take(length)
                    if type == 0x2f {
                        guard payload.isEmpty, stream.isEmpty else { throw MIDIImportError.invalidFile }
                        ended = true
                        endTick = max(endTick, tick)
                    } else if type == 3 {
                        names[track] = String(decoding: payload.prefix(128), as: UTF8.self)
                            .components(separatedBy: .controlCharacters).joined().trimmingCharacters(in: .whitespaces)
                    } else if type == 0x51 {
                        guard payload.count == 3 else { throw MIDIImportError.invalidFile }
                        let microseconds = payload.reduce(0) { ($0 << 8) | Int($1) }
                        guard microseconds > 0 else { throw MIDIImportError.invalidFile }
                        tempos.append((tick, microseconds))
                    }
                case 0xf0, 0xf7:
                    running = 0
                    let length = try stream.variableLength()
                    _ = try stream.take(length)
                default:
                    let value: UInt8
                    if first & 0x80 != 0 {
                        running = first
                        value = try stream.byte()
                    } else {
                        value = first
                    }
                    guard (0x80..<0xf0).contains(running), value < 128 else { throw MIDIImportError.invalidFile }
                    let kind = running & 0xf0
                    let channel = running & 15
                    if kind == 0xc0 || kind == 0xd0 { continue }
                    let value2 = try stream.byte()
                    guard value2 < 128 else { throw MIDIImportError.invalidFile }
                    if kind == 0xb0, value == 10 { pan[Int(channel)] = value2 }
                    if kind == 0x90, value2 > 0 {
                        guard notes.count < 100_000 else { throw MIDIImportError.tooLarge }
                        notes.append(Note(track: track, channel: channel, pitch: value, velocity: value2,
                                          pan: pan[Int(channel)], tick: tick))
                    }
                }
            }
            guard ended else { throw MIDIImportError.invalidFile }
        }
        guard input.isEmpty else { throw MIDIImportError.invalidFile }
        guard endTick > 0 || !notes.isEmpty else { throw MIDIImportError.empty }
        let firstEvent = tempos.min { $0.tick < $1.tick }
        let firstTempo = firstEvent.map { $0.tick == 0 ? $0.microseconds : 500_000 }
        let bpm = firstTempo.map { Int((60_000_000.0 / Double($0)).rounded()) }
        let changed = tempos.contains { $0.microseconds != firstTempo }
        return MIDIImportSequence(name: name, ticksPerQuarter: ppq, endTick: endTick,
                                  notes: notes, trackNames: names, initialTempo: bpm, hasTempoChanges: changed)
    }

    private struct Reader {
        let bytes: [UInt8]
        var index: Int
        let end: Int

        init(_ bytes: [UInt8], range: Range<Int>? = nil) {
            self.bytes = bytes
            index = range?.lowerBound ?? 0
            end = range?.upperBound ?? bytes.count
        }

        var isEmpty: Bool { index == end }

        mutating func take(_ count: Int) throws -> ArraySlice<UInt8> {
            guard count >= 0, count <= end - index else { throw MIDIImportError.invalidFile }
            let start = index
            index += count
            return bytes[start..<index]
        }

        mutating func byte() throws -> UInt8 { try take(1).first! }
        mutating func integer(_ count: Int) throws -> Int { try take(count).reduce(0) { ($0 << 8) | Int($1) } }

        mutating func variableLength() throws -> Int {
            var value = 0
            for _ in 0..<4 {
                let byte = try byte()
                value = (value << 7) | Int(byte & 127)
                if byte < 128 { return value }
            }
            throw MIDIImportError.invalidFile
        }

        mutating func chunk() throws -> Reader {
            let count = try integer(4)
            let start = index
            _ = try take(count)
            return Reader(bytes, range: start..<index)
        }
    }
}
