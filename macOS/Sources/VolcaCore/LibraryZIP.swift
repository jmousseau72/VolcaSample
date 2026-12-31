import Foundation
import zlib

/// The small ZIP subset used by .vlcspllib. Entries are read in memory, without extracting paths.
/// Writing stored entries is compatible with KORG, Windows and the web librarian; reading also supports deflate.
enum LibraryZIP {
    static let maximumEntryCount = 433
    static let maximumArchiveBytes = VolcaLibraryArchive.maximumLocalAudioBytes + 32 * 1024 * 1024
    static let metadataLimit = 128 * 1024

    struct Entry {
        let name: String
        let data: Data
    }

    static func encode(_ entries: [Entry]) throws -> Data {
        guard (233...maximumEntryCount).contains(entries.count), Set(entries.map(\.name)).count == entries.count else {
            throw VolcaLibraryArchiveError.invalid("Invalid archive entry count.")
        }
        var data = Data()
        var directory = Data()
        for entry in entries {
            let filename = Data(entry.name.utf8)
            let count = UInt32(entry.data.count)
            let checksum = crc(entry.data)
            let offset = UInt32(data.count)
            data.appendLE(UInt32(0x04034b50))
            data.appendLE(UInt16(20)) // version needed
            data.appendLE(UInt16(0)) // flags
            data.appendLE(UInt16(0)) // stored
            data.appendLE(UInt16(0)) // time
            data.appendLE(UInt16(0x21)) // 1980-01-01
            data.appendLE(checksum)
            data.appendLE(count)
            data.appendLE(count)
            data.appendLE(UInt16(filename.count))
            data.appendLE(UInt16(0)) // extra
            data.append(filename)
            data.append(entry.data)

            directory.appendLE(UInt32(0x02014b50))
            directory.appendLE(UInt16(20)) // version made by
            directory.appendLE(UInt16(20))
            directory.appendLE(UInt16(0))
            directory.appendLE(UInt16(0))
            directory.appendLE(UInt16(0))
            directory.appendLE(UInt16(0x21))
            directory.appendLE(checksum)
            directory.appendLE(count)
            directory.appendLE(count)
            directory.appendLE(UInt16(filename.count))
            directory.appendLE(UInt16(0)) // extra
            directory.appendLE(UInt16(0)) // comment
            directory.appendLE(UInt16(0)) // disk
            directory.appendLE(UInt16(0)) // internal attrs
            directory.appendLE(UInt32(0)) // external attrs
            directory.appendLE(offset)
            directory.append(filename)
        }
        let directoryOffset = UInt32(data.count)
        data.append(directory)
        data.appendLE(UInt32(0x06054b50))
        data.appendLE(UInt16(0))
        data.appendLE(UInt16(0))
        data.appendLE(UInt16(entries.count))
        data.appendLE(UInt16(entries.count))
        data.appendLE(UInt32(directory.count))
        data.appendLE(directoryOffset)
        data.appendLE(UInt16(0))
        return data
    }

    static func decode(_ data: Data, allowed: Set<String>) throws -> [String: Data] {
        guard (22...maximumArchiveBytes).contains(data.count) else { throw VolcaLibraryArchiveError.invalid("Invalid library archive size.") }
        // Locate EOCD, allowing the maximum ZIP comment length.
        var end = data.count - 22
        let first = max(0, data.count - 65_557)
        while end >= first {
            if data.u32(end) == 0x06054b50, end + 22 + Int(data.u16(end + 20)) == data.count { break }
            end -= 1
        }
        guard end >= first else { throw VolcaLibraryArchiveError.invalid("Missing ZIP directory.") }
        let count = Int(data.u16(end + 10))
        let directoryOffset = Int(data.u32(end + 16))
        let directorySize = Int(data.u32(end + 12))
        guard data.u16(end + 4) == 0, data.u16(end + 6) == 0, data.u16(end + 8) == data.u16(end + 10),
              (233...maximumEntryCount).contains(count), directoryOffset + directorySize == end else {
            throw VolcaLibraryArchiveError.invalid("Invalid ZIP directory.")
        }
        var entries: [String: Data] = [:]
        var offset = directoryOffset
        var expanded = 0
        var regions: [Range<Int>] = []
        for _ in 0..<count {
            guard offset + 46 <= end, data.u32(offset) == 0x02014b50 else { throw VolcaLibraryArchiveError.invalid("Truncated ZIP directory.") }
            let flags = data.u16(offset + 8)
            let method = data.u16(offset + 10)
            let checksum = data.u32(offset + 16)
            let packed = Int(data.u32(offset + 20))
            let size = Int(data.u32(offset + 24))
            let nameLength = Int(data.u16(offset + 28))
            let extraLength = Int(data.u16(offset + 30))
            let commentLength = Int(data.u16(offset + 32))
            let disk = data.u16(offset + 34)
            let local = Int(data.u32(offset + 42))
            let next = offset + 46 + nameLength + extraLength + commentLength
            guard next <= end, disk == 0, flags & ~UInt16(0x080E) == 0, method == 0 || method == 8,
                  local + 30 <= directoryOffset, data.u32(local) == 0x04034b50,
                  data.u16(local + 6) == flags, data.u16(local + 8) == method else {
                throw VolcaLibraryArchiveError.invalid("Unsupported or corrupt ZIP entry.")
            }
            let nameData = data.subdata(in: (offset + 46)..<(offset + 46 + nameLength))
            guard let name = String(data: nameData, encoding: .utf8), allowed.contains(name), entries[name] == nil else {
                throw VolcaLibraryArchiveError.invalid("Unexpected or duplicate library entry.")
            }
            let localNameLength = Int(data.u16(local + 26))
            let localExtraLength = Int(data.u16(local + 28))
            let start = local + 30 + localNameLength + localExtraLength
            let limit = name.hasSuffix("_bin") ? (name.hasPrefix("Prog_") ? 7936 : VolcaLibrary.maximumAudioBytes) : metadataLimit
            guard start <= directoryOffset, start + packed <= directoryOffset, size <= limit,
                  data.subdata(in: (local + 30)..<(local + 30 + localNameLength)) == nameData else {
                throw VolcaLibraryArchiveError.invalid("Invalid size for \(name).")
            }
            if flags & 8 == 0 {
                guard data.u32(local + 14) == checksum, Int(data.u32(local + 18)) == packed, Int(data.u32(local + 22)) == size else {
                    throw VolcaLibraryArchiveError.invalid("Conflicting ZIP metadata for \(name).")
                }
            }
            let region = local..<(start + packed)
            guard !regions.contains(where: { $0.overlaps(region) }) else { throw VolcaLibraryArchiveError.invalid("Overlapping ZIP entries.") }
            regions.append(region)
            expanded += size
            guard expanded <= maximumArchiveBytes else { throw VolcaLibraryArchiveError.invalid("The expanded library is too large.") }
            let payload = data.subdata(in: start..<(start + packed))
            let uncompressed = method == 0 ? payload : try inflateRaw(payload, size: size)
            guard uncompressed.count == size, crc(uncompressed) == checksum else {
                throw VolcaLibraryArchiveError.invalid("ZIP checksum or length mismatch for \(name).")
            }
            entries[name] = uncompressed
            offset = next
        }
        guard offset == end else { throw VolcaLibraryArchiveError.invalid("Invalid ZIP directory length.") }
        return entries
    }

    private static func inflateRaw(_ input: Data, size: Int) throws -> Data {
        var stream = z_stream()
        guard inflateInit2_(&stream, -MAX_WBITS, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else {
            throw VolcaLibraryArchiveError.invalid("Could not initialize ZIP decompression.")
        }
        defer { inflateEnd(&stream) }
        var result = Data(count: max(1, size))
        let capacity = result.count
        let status = input.withUnsafeBytes { source in
            result.withUnsafeMutableBytes { destination in
                stream.next_in = UnsafeMutablePointer(mutating: source.bindMemory(to: UInt8.self).baseAddress)
                stream.avail_in = UInt32(input.count)
                stream.next_out = destination.bindMemory(to: UInt8.self).baseAddress
                stream.avail_out = UInt32(capacity)
                return inflate(&stream, Z_FINISH)
            }
        }
        guard status == Z_STREAM_END, stream.total_in == input.count, stream.total_out == size else {
            throw VolcaLibraryArchiveError.invalid("Corrupt or oversized deflated ZIP entry.")
        }
        return result.prefix(size)
    }

    private static func crc(_ data: Data) -> UInt32 {
        data.withUnsafeBytes { bytes in
            UInt32(truncatingIfNeeded: crc32(0, bytes.bindMemory(to: UInt8.self).baseAddress, UInt32(data.count)))
        }
    }
}

private extension Data {
    func u16(_ offset: Int) -> UInt16 {
        UInt16(self[offset]) | UInt16(self[offset + 1]) << 8
    }
    func u32(_ offset: Int) -> UInt32 {
        UInt32(self[offset]) | UInt32(self[offset + 1]) << 8 | UInt32(self[offset + 2]) << 16 | UInt32(self[offset + 3]) << 24
    }
    mutating func appendLE<T: FixedWidthInteger>(_ value: T) {
        var littleEndian = value.littleEndian
        Swift.withUnsafeBytes(of: &littleEndian) { append(contentsOf: $0) }
    }
}
