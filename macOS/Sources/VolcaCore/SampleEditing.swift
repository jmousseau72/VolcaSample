import Foundation

public enum SampleEditError: LocalizedError {
    case emptyAudio, invalidRange, invalidName, tooLarge, conflict(Int), unavailable(Int), writeRejected(UInt8), verification(Int)

    public var errorDescription: String? {
        switch self {
        case .emptyAudio: "The file contains no readable audio."
        case .invalidRange: "Choose a valid trim range and playback settings."
        case .invalidName: "Use up to 24 printable ASCII characters for the sample name."
        case .tooLarge: "The samples exceed the Volca's 130-second audio storage budget."
        case .conflict(let slot): String(format: "Slot %03d changed on the Volca. Resolve the local changes and read the device again.", slot)
        case .unavailable(let slot): String(format: "Read the complete audio for slot %03d before replacing it.", slot)
        case .writeRejected(0x24): "The Volca is busy. Stop the sequencer and try again."
        case .writeRejected(0x25): "The Volca reported insufficient sample memory."
        case .writeRejected(0x26): "The Volca rejected the sample data format."
        case .writeRejected(let status): String(format: "Unexpected write status %02X.", Int(status))
        case .verification(let slot): String(format: "Readback of slot %03d did not match the sample sent.", slot)
        }
    }
}

public struct SampleEdit: Equatable, Sendable {
    public var name: String
    public var start: Int
    public var end: Int
    public var level: UInt16
    public var speed: UInt16
    public var reverse = false
    public var normalize = false

    public init(_ sample: VolcaSample) {
        name = sample.header.name
        start = 0
        end = sample.header.frameCount
        level = sample.header.level
        speed = sample.header.speed
    }

    public func apply(to source: VolcaSample) throws -> VolcaSample {
        guard source.hasAudio, start >= 0, start < end, end <= source.header.frameCount, speed > 0 else {
            throw SampleEditError.invalidRange
        }
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty, name.utf8.count <= 24,
              name.utf8.allSatisfy({ (32...126).contains($0) }) else { throw SampleEditError.invalidName }
        var pcm = Array(source.pcm[(start * 2)..<(end * 2)])
        if reverse {
            let frames = pcm.count / 2
            for index in 0..<(frames / 2) {
                let other = frames - index - 1
                pcm.swapAt(index * 2, other * 2)
                pcm.swapAt(index * 2 + 1, other * 2 + 1)
            }
        }
        if normalize {
            func value(_ index: Int) -> Int {
                Int(Int16(bitPattern: UInt16(pcm[index]) | UInt16(pcm[index + 1]) << 8))
            }
            let peak = stride(from: 0, to: pcm.count, by: 2).reduce(0) { max($0, abs(value($1))) }
            if peak > 0 {
                for index in stride(from: 0, to: pcm.count, by: 2) {
                    let scaled = Int16(clamping: Int((Double(value(index)) * 32767 / Double(peak)).rounded()))
                    let bits = UInt16(bitPattern: scaled)
                    pcm[index] = UInt8(truncatingIfNeeded: bits)
                    pcm[index + 1] = UInt8(bits >> 8)
                }
            }
        }
        let header = try VolcaSampleHeader(name: name, frameCount: pcm.count / 2, level: level, speed: speed)
        return try VolcaSample(id: source.id, header: header, pcm: pcm)
    }

    public static func fileName(_ name: String) -> String {
        let ascii = name.decomposedStringWithCanonicalMapping.unicodeScalars.filter { (32...126).contains($0.value) }
        let result = String(String.UnicodeScalarView(ascii.prefix(24))).trimmingCharacters(in: .whitespaces)
        return result.isEmpty ? "Sample" : result
    }
}

public extension VolcaSample {
    static func empty(slot: Int) throws -> VolcaSample {
        try VolcaSample(id: slot, header: VolcaSampleHeader(name: "", frameCount: 0), pcm: [])
    }

    /// Empty slots have no meaningful header metadata on the instrument.
    func matchesDevice(_ other: VolcaSample) -> Bool {
        id == other.id && ((isEmpty && other.isEmpty) || (hasAudio && other.hasAudio && header == other.header && pcm == other.pcm))
    }
}
