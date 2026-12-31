import AudioToolbox
import XCTest
@testable import VolcaCore

final class MIDIExportTests: XCTestCase {
    private struct Event: Equatable {
        let tick: Int
        let status: UInt8
        let bytes: [UInt8]
    }

    private struct MIDIFile {
        let format: Int
        let division: Int
        let tracks: [[Event]]
    }

    private func readMIDI(_ url: URL) throws -> MIDIFile {
        let bytes = Array(try Data(contentsOf: url))
        var index = 0
        func take(_ count: Int) -> [UInt8] {
            defer { index += count }
            return Array(bytes[index..<index + count])
        }
        func integer(_ count: Int) -> Int { take(count).reduce(0) { $0 * 256 + Int($1) } }
        func variableLength() -> Int {
            var value = 0
            while true {
                let byte = take(1)[0]
                value = (value << 7) | Int(byte & 127)
                if byte & 128 == 0 { return value }
            }
        }
        XCTAssertEqual(take(4), Array("MThd".utf8))
        XCTAssertEqual(integer(4), 6)
        let format = integer(2), count = integer(2), division = integer(2)
        var tracks: [[Event]] = []
        for _ in 0..<count {
            XCTAssertEqual(take(4), Array("MTrk".utf8))
            let length = integer(4)
            let end = index + length
            var events: [Event] = []
            var tick = 0
            while index < end {
                tick += variableLength()
                let status = take(1)[0]
                if status == 0xFF {
                    let type = take(1)[0]
                    let count = variableLength()
                    events.append(Event(tick: tick, status: status, bytes: [type] + take(count)))
                } else {
                    XCTAssertTrue([0x80, 0x90, 0xB0].contains(status & 0xF0))
                    events.append(Event(tick: tick, status: status, bytes: take(2)))
                }
            }
            XCTAssertEqual(index, end)
            tracks.append(events)
        }
        XCTAssertEqual(index, bytes.count)
        return MIDIFile(format: format, division: division, tracks: tracks)
    }

    private func nativeLoad(_ url: URL) throws {
        var sequence: MusicSequence?
        XCTAssertEqual(NewMusicSequence(&sequence), noErr)
        let value = try XCTUnwrap(sequence)
        defer { DisposeMusicSequence(value) }
        XCTAssertEqual(MusicSequenceFileLoad(value, url as CFURL, .midiType, []), noErr)
    }

    private func pattern(id: Int = 0, skipped: Bool = false) throws -> VolcaPattern {
        var raw = [UInt8](repeating: 0, count: 7936)
        raw.replaceSubrange(0..<4, with: "PTST".utf8)
        raw.replaceSubrange(7932..<7936, with: "PTED".utf8)
        raw.replaceSubrange(16..<25, with: "Test/Beat".utf8)
        raw[8] = skipped ? 0 : 0b1011
        for part in 0..<10 {
            let offset = 128 + part * 768
            raw[offset] = UInt8(part)
            raw[offset + 9] = 16
            raw[offset + 10] = 127
            raw[offset + 11] = 64
            raw[offset + 12] = 64
        }
        raw[128 + 9] = 16 | 1
        raw[128 + 2] = 0b1001
        raw[128 + 10] = 90
        raw[128 + 11] = 20
        raw[128 + 12] = 67
        raw[128 + 64 + 12] = 168 // motion level = 40, step four
        raw[128 + 128 + 12] = 224 // pan = 96
        raw[128 + 48 + 3] = 32 // trigger delay
        raw.replaceSubrange((128 + 192 + 12)..<(128 + 192 + 16), with: [224, 224, 224, 224])
        raw[896 + 9] = 16 | 1
        raw[896 + 2] = 0b1010
        raw[896 + 48 + 1] = 127 // first hit superseded by the next trigger
        raw[1664 + 9] = 0
        raw[1664 + 2] = 1 // muted
        raw[2432 + 2] = 4 // skipped step
        raw[3200 + 2] = 8
        raw[3200 + 21] = 127 // beyond the end of the cycle
        raw[3968 + 2] = 2 // a hit even when the audio is unavailable
        return try VolcaPattern(id: id, raw: raw)
    }

    private func temporaryFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return folder
    }

    private func noteEvents(_ track: [Event]) -> [Event] {
        track.filter { [0x80, 0x90].contains($0.status & 0xF0) }
    }

    func testSamplerMIDITracksIncludeTempoPitchVelocityDelayAndSequenceLength() async throws {
        let pattern = try pattern()
        let sample = VolcaSample(id: 0, header: try .init(name: "Test/Kick", frameCount: 10))
        let result = try await MIDIExport.writePattern(pattern, samples: [sample], tempo: 120, mapping: .samplerTracks,
                                                       in: try temporaryFolder())
        XCTAssertEqual(result.patternCount, 1)
        XCTAssertEqual(result.partCount, 10)
        let fullURL = result.directory.appendingPathComponent("01 - Test-Beat - 120 BPM.mid")
        let full = try readMIDI(fullURL)
        XCTAssertEqual(full.format, 1)
        XCTAssertEqual(full.division, 960)
        XCTAssertEqual(full.tracks.count, 11)
        XCTAssertTrue(full.tracks[0].contains(Event(tick: 0, status: 0xFF, bytes: [0x51, 0x07, 0xA1, 0x20])))
        XCTAssertTrue(full.tracks[0].contains(Event(tick: 0, status: 0xFF, bytes: [0x58, 4, 2, 24, 8])))
        for track in full.tracks { XCTAssertEqual(track.last, Event(tick: 720, status: 0xFF, bytes: [0x2F])) }
        XCTAssertEqual(noteEvents(full.tracks[1]), [
            Event(tick: 0, status: 0x90, bytes: [63, 90]),
            Event(tick: 240, status: 0x80, bytes: [63, 0]),
            Event(tick: 540, status: 0x90, bytes: [72, 40]),
            Event(tick: 720, status: 0x80, bytes: [72, 0])
        ])
        XCTAssertTrue(full.tracks[1].contains(Event(tick: 0, status: 0xB0, bytes: [10, 20])))
        XCTAssertTrue(full.tracks[1].contains(Event(tick: 540, status: 0xB0, bytes: [10, 96])))
        XCTAssertEqual(noteEvents(full.tracks[2]), [
            Event(tick: 480, status: 0x91, bytes: [60, 127]),
            Event(tick: 720, status: 0x81, bytes: [60, 0])
        ])
        for index in [3, 4, 5, 7, 8, 9, 10] { XCTAssertTrue(noteEvents(full.tracks[index]).isEmpty) }
        XCTAssertEqual(noteEvents(full.tracks[6]), [
            Event(tick: 240, status: 0x95, bytes: [60, 127]),
            Event(tick: 480, status: 0x85, bytes: [60, 0])
        ])
        let parts = try FileManager.default.contentsOfDirectory(at: result.directory.appendingPathComponent("Parts"), includingPropertiesForKeys: nil).sorted { $0.lastPathComponent < $1.lastPathComponent }
        XCTAssertEqual(parts.count, 10)
        XCTAssertEqual(parts[0].lastPathComponent, "Part 01 - 000 Test-Kick.mid")
        for (index, url) in parts.enumerated() {
            let individual = try readMIDI(url)
            XCTAssertEqual(individual.format, 0)
            XCTAssertEqual(individual.tracks.count, 1)
            XCTAssertTrue(individual.tracks[0].contains(Event(tick: 0, status: 0xFF, bytes: [0x51, 0x07, 0xA1, 0x20])))
            XCTAssertEqual(noteEvents(individual.tracks[0]), noteEvents(full.tracks[index + 1]))
            XCTAssertEqual(individual.tracks[0].last?.tick, 720)
        }
        try nativeLoad(fullURL)
        try nativeLoad(parts[0])
    }

    func testDrumRackKeepsRhythmAndUsesFixedPadsOnOneChannel() async throws {
        let result = try await MIDIExport.writePattern(try pattern(), samples: [], tempo: 120, mapping: .drumRack,
                                                       in: try temporaryFolder())
        let full = try readMIDI(result.directory.appendingPathComponent("01 - Test-Beat - 120 BPM.mid"))
        XCTAssertEqual(noteEvents(full.tracks[1]), [
            Event(tick: 0, status: 0x99, bytes: [36, 90]),
            Event(tick: 240, status: 0x89, bytes: [36, 0]),
            Event(tick: 540, status: 0x99, bytes: [36, 40]),
            Event(tick: 720, status: 0x89, bytes: [36, 0])
        ])
        XCTAssertEqual(noteEvents(full.tracks[2]).first?.bytes, [37, 127])
        XCTAssertEqual(noteEvents(full.tracks[6]).first?.bytes, [41, 127])
        XCTAssertTrue(full.tracks.flatMap { $0 }.allSatisfy { $0.status & 0xF0 != 0xB0 })
    }

    func testBatchWritesAll176FilesWithoutRequiringAudioAndCancelsAtomically() async throws {
        let patterns = try (0..<16).map { try pattern(id: $0, skipped: $0 == 15) }
        let library = VolcaLibrary(samples: [], patterns: patterns)
        let folder = try temporaryFolder()
        var updates: [Int] = []
        let result = try await MIDIExport.writeLibrary(library, tempo: 137, mapping: .samplerTracks,
                                                      in: folder, name: "Test Library") { updates.append($0.completed) }
        XCTAssertEqual(result.patternCount, 16)
        XCTAssertEqual(result.partCount, 160)
        XCTAssertEqual(updates, Array(0...176))
        let paths = try FileManager.default.contentsOfDirectory(at: result.directory, includingPropertiesForKeys: nil)
        XCTAssertEqual(paths.count, 16)
        for path in paths {
            XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: path.appendingPathComponent("Parts").path).count, 10)
        }
        let silent = try readMIDI(result.directory.appendingPathComponent("16 - Test-Beat - 137 BPM/16 - Test-Beat - 137 BPM.mid"))
        XCTAssertTrue(silent.tracks.allSatisfy { noteEvents($0).isEmpty })
        XCTAssertTrue(silent.tracks.allSatisfy { $0.last?.tick == 3840 })
        let task = Task.detached {
            try await MIDIExport.writeLibrary(library, tempo: 137, mapping: .drumRack, in: folder, name: "Test Library") {
                if $0.completed == 12 { withUnsafeCurrentTask { $0?.cancel() } }
            }
        }
        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch is CancellationError {}
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), [result.directory.lastPathComponent])
        let second = try await MIDIExport.writeLibrary(library, tempo: 137, mapping: .drumRack, in: folder, name: "Test Library")
        XCTAssertEqual(second.directory.lastPathComponent, "Test Library MIDI (2)")
    }
}
