import Foundation
import XCTest
@testable import VolcaCore

final class LibraryBackupTests: XCTestCase {
    private func sample(_ slot: Int, _ name: String) throws -> VolcaSample {
        try VolcaSample(id: slot, header: .init(name: name, frameCount: 4), pcm: [0, 16, 0, 32, 0, 16, 0, 0])
    }

    func testEmptyLibraryIsCompleteAndCanBeSavedAndEdited() throws {
        let library = try VolcaLibrary.empty()
        XCTAssertTrue(library.isComplete)
        XCTAssertEqual(library.occupiedCount, 0)
        XCTAssertEqual(library.audioBytes, 0)
        XCTAssertTrue(library.patterns.allSatisfy { $0.name == "New Pattern" && $0.isUnused && $0.activeSteps == .max })
        XCTAssertTrue(library.patterns.allSatisfy { $0.tracks.allSatisfy(\.enabled) })
        XCTAssertTrue(library.patterns.allSatisfy { $0.tracks.map(\.sampleIndex) == Array(0..<10) })
        // Header bytes seen in every pattern read from a Volca Sample 2.
        XCTAssertEqual(Array(library.patterns[0].raw[4..<6]), [0xB8, 0x33])
        XCTAssertTrue(try VolcaLibraryArchive.decode(VolcaLibraryArchive.encode(library)).sameContents(as: library))
        var edit = PatternEdit(library.patterns[3])
        try edit.setHit(part: 0, step: 0, enabled: true)
        XCTAssertEqual(try edit.pattern().hitCount, 1)
    }

    func testBackupHoldsLibrarySongsAndCopies() async throws {
        let parent = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: parent) }
        var library = try VolcaLibrary.empty().replacingSample(sample(0, "Kick"))
        var edit = PatternEdit(library.patterns[0])
        try edit.setHit(part: 0, step: 0, enabled: true)
        library = library.replacingPattern(try edit.pattern())
        let song = VolcaSong(name: "Night", tempo: 118, sections: [.init(patternID: 0, repeats: 2)])
        let data = try VolcaSongFile.encode(song, patterns: library.patterns)
        let songs = [LibraryBackup.Song(fileName: "Night", data: data, rendered: song),
                     LibraryBackup.Song(fileName: "Night", data: data, rendered: nil)]
        let date = Date(timeIntervalSince1970: 1_790_000_000)
        var last: WAVLibraryExport.Progress?
        let result = try await LibraryBackup.write(library, songs: songs, tempo: 120, reverbMix: 0.2, mapping: .drumRack,
                                                   in: parent, name: "Set", date: date) { last = $0 }
        let folder = result.directory
        XCTAssertEqual(folder.lastPathComponent, LibraryBackup.folderName("Set", date: date))
        XCTAssertEqual(last?.completed, last?.total)
        XCTAssertTrue(try VolcaLibraryArchive.read(from: folder.appendingPathComponent("Set.vlcspllib")).sameContents(as: library))
        XCTAssertEqual(try VolcaSongFile.read(from: folder.appendingPathComponent("Songs/Night.volcasong")).song.sections.map(\.repeats), [2])
        let files = try FileManager.default.contentsOfDirectory(atPath: folder.appendingPathComponent("Songs").path).sorted()
        XCTAssertEqual(files, ["Night (2).volcasong", "Night.mid", "Night.volcasong", "Night.wav"])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted(), ["Set MIDI", "Set WAV", "Set.vlcspllib", "Songs"])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: parent.path).count, 1)
    }

    /// A simulated Volca that stores what it is sent.
    @MainActor
    private final class Device {
        var samples: [VolcaSample]
        var patterns: [VolcaPattern]
        var writes: [String] = []
        /// Contents to store for the next writes, since a request only holds packed bytes.
        var incoming: VolcaLibrary
        var losesSamples = false

        init(_ library: VolcaLibrary, incoming: VolcaLibrary) {
            samples = library.samples
            patterns = library.patterns
            self.incoming = incoming
        }

        func query(_ request: VolcaReadRequest) throws -> [UInt8] {
            switch request.command {
            case .pattern: try VolcaWriteRequest(channel: 0, pattern: patterns[request.index]).bytes
            case .sampleHeader: try VolcaWriteRequest(channel: 0, command: .sampleHeader, sample: samples[request.index]).bytes
            default: try VolcaWriteRequest(channel: 0, command: .sampleAudio, sample: samples[request.index]).bytes
            }
        }

        func send(_ request: VolcaWriteRequest) -> [UInt8] {
            writes.append("\(request.payloadLabel) \(request.index)")
            if request.command == .pattern { patterns[request.index] = incoming.patterns[request.index] }
            else if !losesSamples { samples[request.index] = incoming.samples[request.index] }
            return [0xF0, 0x42, 0x30, 0, 1, 0x2D, 0x23, 0xF7]
        }
    }

    @MainActor
    private func transfer(_ device: Device, from original: VolcaLibrary, stopAfterFirstSample: Bool = false) async throws -> [String] {
        var verified: [String] = []
        var fractions: [Double] = []
        let desired = device.incoming
        let samples = desired.samples.filter { !$0.matchesDevice(original.samples[$0.id]) }
        let patterns = desired.patterns.filter { $0 != original.patterns[$0.id] }
        try await VolcaLibraryWriter.transfer(channel: 0, samples: samples,
            sampleOriginals: Dictionary(uniqueKeysWithValues: samples.map { ($0.id, original.samples[$0.id]) }), patterns: patterns,
            patternOriginals: Dictionary(uniqueKeysWithValues: patterns.map { ($0.id, original.patterns[$0.id]) }),
            query: { try device.query($0) }, send: { device.send($0) }, shouldStop: { stopAfterFirstSample && !verified.isEmpty },
            progress: { fractions.append($0.fraction) }, startingSample: { _ in }, verifiedSample: { verified.append("sample \($0.id)") },
            startingPattern: { _ in }, verifiedPattern: { verified.append("pattern \($0.id)") })
        XCTAssertEqual(fractions, fractions.sorted())
        XCTAssertTrue(fractions.allSatisfy { $0 <= 1 })
        return verified
    }

    private func edited(_ library: VolcaLibrary) throws -> VolcaLibrary {
        var edit = PatternEdit(library.patterns[2])
        try edit.setHit(part: 0, step: 0, enabled: true)
        return library.replacingSample(try sample(5, "New")).replacingPattern(try edit.pattern())
    }

    @MainActor
    func testSendWritesSamplesBeforePatterns() async throws {
        let original = try VolcaLibrary.empty()
        let device = Device(original, incoming: try edited(original))
        let verified = try await transfer(device, from: original)
        XCTAssertEqual(verified, ["sample 5", "pattern 2"])
        XCTAssertEqual(device.writes, ["header 5", "audio 5", "pattern 2"])
    }

    @MainActor
    func testPatternConflictStopsBeforeAnySampleIsWritten() async throws {
        let original = try VolcaLibrary.empty()
        let device = Device(original, incoming: try edited(original))
        var other = PatternEdit(original.patterns[2])
        try other.rename("Changed on Volca")
        device.patterns[2] = try other.pattern()
        do {
            _ = try await transfer(device, from: original)
            XCTFail("Expected a conflict")
        } catch PatternEditError.conflict(let index) { XCTAssertEqual(index, 2) }
        XCTAssertTrue(device.writes.isEmpty)
    }

    @MainActor
    func testFailedOrStoppedSamplesKeepPatternsUnsent() async throws {
        let original = try VolcaLibrary.empty()
        let failing = Device(original, incoming: try edited(original))
        failing.losesSamples = true
        do {
            _ = try await transfer(failing, from: original)
            XCTFail("Expected a failed readback")
        } catch SampleEditError.verification(let slot) { XCTAssertEqual(slot, 5) }
        XCTAssertFalse(failing.writes.contains("pattern 2"))

        let stopped = Device(original, incoming: try edited(original))
        let verified = try await transfer(stopped, from: original, stopAfterFirstSample: true)
        XCTAssertEqual(verified, ["sample 5"])
        XCTAssertFalse(stopped.writes.contains("pattern 2"))
    }
}
