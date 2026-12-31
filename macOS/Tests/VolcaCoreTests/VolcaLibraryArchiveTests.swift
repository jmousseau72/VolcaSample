import Foundation
import XCTest
@testable import VolcaCore

final class VolcaLibraryArchiveTests: XCTestCase {
    private func library() throws -> VolcaLibrary {
        var slots = try (0..<200).map { try VolcaSample.empty(slot: $0) }
        let firstHeader = try VolcaSampleHeader(name: "Kick & <Test>", frameCount: 4, level: 32768, speed: 8192)
        slots[0] = try VolcaSample(id: 0, header: firstHeader, pcm: [0, 128, 255, 127, 1, 2, 250, 255])
        slots[199] = try VolcaSample(id: 199, header: .init(name: "Last slot", frameCount: 2), pcm: [1, 0, 255, 255])
        let patterns = try (0..<16).map { index in
            var raw = [UInt8](repeating: 0, count: 7936)
            raw.replaceSubrange(0..<4, with: "PTST".utf8)
            raw.replaceSubrange(7932..<7936, with: "PTED".utf8)
            raw.replaceSubrange(16..<16 + "Pattern \(index + 1)".utf8.count, with: "Pattern \(index + 1)".utf8)
            raw[8] = 255
            raw[128] = 199
            raw[130] = UInt8(index)
            raw[137] = 16
            return try VolcaPattern(id: index, raw: raw)
        }
        return VolcaLibrary(samples: slots, patterns: patterns,
                            sampleNotes: [0: .init(author: "Author & example", comment: "Preserve this note — café")],
                            patternComments: [15: "Pattern comment"])
    }

    func testFileRoundTripPreservesCompleteDeviceLibraryAndNotes() throws {
        let original = try library()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".vlcspllib")
        defer { try? FileManager.default.removeItem(at: url) }
        try VolcaLibraryArchive.write(original, to: url)
        let loaded = try VolcaLibraryArchive.read(from: url)
        XCTAssertTrue(loaded.isComplete)
        XCTAssertTrue(original.sameContents(as: loaded))
        XCTAssertEqual(loaded.pcmSHA256, original.pcmSHA256)
        XCTAssertEqual(loaded.occupiedCount, 2)
        XCTAssertEqual(loaded.samples[0].header.name, "Kick & <Test>")
        XCTAssertEqual(loaded.samples[0].header.level, 32768)
        XCTAssertEqual(loaded.samples[0].header.speed, 8192)
        XCTAssertEqual(loaded.patterns[15].raw, original.patterns[15].raw)
        // A subsequent save replaces the selected file atomically.
        var patternEdit = PatternEdit(original.patterns[15])
        try patternEdit.setHit(part: 1, step: 4, enabled: true)
        try patternEdit.rename("Edited pattern")
        let edited = original.replacingSample(try VolcaSample.empty(slot: 199)).replacingPattern(try patternEdit.pattern())
        try VolcaLibraryArchive.write(edited, to: url)
        XCTAssertTrue(try VolcaLibraryArchive.read(from: url).sameContents(as: edited))
    }

    func testLibraryIDSurvivesEditsAndLeavesCommentsAlone() throws {
        let first = try library()
        // A file without an ID always gets the same one.
        XCTAssertEqual(first.libraryID, try library().libraryID)
        XCTAssertNotEqual(try VolcaLibrary.empty().libraryID, try VolcaLibrary.empty().libraryID)
        var edit = PatternEdit(first.patterns[0])
        try edit.rename("Changed")
        let edited = first.replacingPattern(try edit.pattern()).replacingSample(try .empty(slot: 199))
        XCTAssertEqual(edited.libraryID, first.libraryID)
        for comment in [nil, "Mine", "Two words "] {
            let commented = VolcaLibrary(samples: edited.samples, patterns: edited.patterns, sampleNotes: edited.sampleNotes,
                                         patternComments: comment.map { [0: $0] } ?? [:], libraryID: edited.libraryID)
            let loaded = try VolcaLibraryArchive.decode(VolcaLibraryArchive.encode(commented))
            XCTAssertEqual(loaded.libraryID, first.libraryID)
            XCTAssertEqual(loaded.patternComments[0], comment)
        }
    }

    func testRejectsIncompleteLibraryAndDamagedArchive() throws {
        let source = try library()
        let missing = VolcaSample(id: 0, header: source.samples[0].header, audioError: "Missing")
        XCTAssertThrowsError(try VolcaLibraryArchive.encode(source.replacingSample(missing))) { error in
            XCTAssertEqual(error as? VolcaLibraryArchiveError, .incomplete)
        }
        var data = try VolcaLibraryArchive.encode(source)
        // Corrupt the first pattern's stored payload, leaving its ZIP CRC unchanged.
        let nameLength = Int(data[26]) | Int(data[27]) << 8
        data[30 + nameLength + 100] ^= 0x80
        XCTAssertThrowsError(try VolcaLibraryArchive.decode(data))
        XCTAssertThrowsError(try VolcaLibraryArchive.decode(Data(data.dropLast())))
    }

    func testReadsDeflatedKORGStyleZipAndRejectsIncorrectMD5() throws {
        let original = try library()
        let keys = (0..<200).map { String(format: "Smpl_%03d.smpl", $0) } + (0..<16).map { String(format: "Prog_%03d.prog", $0) }
        let allowed = Set(["FileInformation.xml"] + keys.flatMap { [$0 + "_info", $0 + "_bin"] })
        var entries = try LibraryZIP.decode(VolcaLibraryArchive.encode(original), allowed: allowed)
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        for (name, data) in entries { try data.write(to: temp.appendingPathComponent(name)) }
        let zip = Process()
        zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        zip.currentDirectoryURL = temp
        let archive = temp.appendingPathComponent("fixture.vlcspllib")
        zip.arguments = ["-q", "-9", archive.path] + entries.keys.sorted()
        try zip.run()
        zip.waitUntilExit()
        XCTAssertEqual(zip.terminationStatus, 0)
        XCTAssertTrue(try VolcaLibraryArchive.read(from: archive).sameContents(as: original))
        // A valid ZIP CRC is insufficient if a PCM entry disagrees with the librarian's MD5.
        entries["Smpl_000.smpl_bin"]![0] ^= 1
        let corrupted = try LibraryZIP.encode(entries.sorted(by: { $0.key < $1.key }).map { .init(name: $0.key, data: $0.value) })
        XCTAssertThrowsError(try VolcaLibraryArchive.decode(corrupted))
    }
}
