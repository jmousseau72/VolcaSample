import Foundation

public extension VolcaLibrary {
    /// 200 empty sample slots and 16 blank patterns, for starting without a Volca.
    /// Parts 1–10 use slots 0–9, which imported samples fill first. The factory slots would stay empty.
    static func empty() throws -> VolcaLibrary {
        return VolcaLibrary(samples: try (0..<200).map { try .empty(slot: $0) },
                            patterns: try (0..<16).map { id in
                                try PatternEdit(blankIn: VolcaPattern(id: id, raw: blankSequence), name: VolcaPattern.defaultName,
                                                stepCount: 16, sampleSlots: Array(0..<10)).pattern()
                            }, libraryID: newID())
    }

    /// The bytes that the Volca's own patterns have in common. `PatternEdit` fills in the rest.
    private static var blankSequence: [UInt8] {
        var raw = [UInt8](repeating: 0, count: 7936)
        raw.replaceSubrange(0..<4, with: "PTST".utf8)
        raw.replaceSubrange(4..<11, with: [0xB8, 0x33, 0xFF, 0x00, 0xFF, 0xFF, 0x7F])
        raw.replaceSubrange(7932..<7936, with: "PTED".utf8)
        return raw
    }
}
