import Foundation

/// Decode MIDI 1.0 SysEx7 Universal MIDI Packets to their original byte stream.
/// The UMP status restores the F0/F7 boundaries omitted from the payload.
public enum MIDIUniversalPacket {
    public static func sysExBytes(_ words: UnsafeBufferPointer<UInt32>) -> [UInt8] {
        // Universal message sizes, in 32-bit words, indexed by the type nibble.
        let lengths = [1, 1, 1, 2, 2, 4, 1, 1, 2, 2, 2, 3, 3, 4, 4, 4]
        var result: [UInt8] = []
        var index = 0
        while index < words.count {
            let first = words[index]
            let type = Int(first >> 28)
            let length = lengths[type]
            guard index + length <= words.count else { break }
            if type == 3 {
                let status = (first >> 20) & 15
                let count = Int((first >> 16) & 15)
                if status <= 3, count <= 6 {
                    if status == 0 || status == 1 { result.append(0xF0) }
                    let second = words[index + 1]
                    let bytes: [UInt8] = [UInt8(truncatingIfNeeded: first >> 8), UInt8(truncatingIfNeeded: first),
                                          UInt8(truncatingIfNeeded: second >> 24), UInt8(truncatingIfNeeded: second >> 16),
                                          UInt8(truncatingIfNeeded: second >> 8), UInt8(truncatingIfNeeded: second)]
                    result.append(contentsOf: bytes.prefix(count))
                    if status == 0 || status == 3 { result.append(0xF7) }
                }
            }
            index += length
        }
        return result
    }
}
