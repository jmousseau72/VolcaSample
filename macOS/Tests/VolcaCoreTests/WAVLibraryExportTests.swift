import AVFoundation
import XCTest
@testable import VolcaCore

final class WAVLibraryExportTests: XCTestCase {
    private func library() throws -> VolcaLibrary {
        var samples = try (0..<200).map { try VolcaSample.empty(slot: $0) }
        for slot in [0, 57, 199] {
            let header = try VolcaSampleHeader(name: "Test/Tone:1", frameCount: 4, level: 32768, speed: 8192)
            samples[slot] = try VolcaSample(id: slot, header: header, pcm: [255, 127, 0, 0, 0, 0, 0, 0])
        }
        let patterns = try (0..<16).map { index in
            var bytes = [UInt8](repeating: 0, count: 7936)
            bytes.replaceSubrange(0..<4, with: "PTST".utf8)
            bytes.replaceSubrange(7932..<7936, with: "PTED".utf8)
            bytes.replaceSubrange(16..<25, with: "Test/Beat".utf8)
            if index != 15 { bytes[8] = 1 }
            if index == 0 || index == 15 {
                let part = 128
                bytes[part + 2] = 1
                bytes[part + 9] = 16 | 4
                bytes[part + 10] = 127
                bytes[part + 11] = 64
                bytes[part + 12] = 64
                bytes[part + 14] = 127
                bytes[part + 15] = 64
                bytes[part + 17] = 127
                bytes[part + 19] = 127
                bytes[part + 20] = 127
            }
            return try VolcaPattern(id: index, raw: bytes)
        }
        return VolcaLibrary(samples: samples, patterns: patterns)
    }

    private func temporaryFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return folder
    }

    private func filenames(in folder: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
    }

    func testBatchWritesEveryOccupiedSampleAndEveryPatternWithEffects() async throws {
        let source = try library()
        let folder = try temporaryFolder()
        var updates: [WAVLibraryExport.Progress] = []
        let result = try await WAVLibraryExport.write(source, sampleMode: .source, tempo: 240, reverbMix: 0.6,
                                                      in: folder, name: "Test/Library") { updates.append($0) }
        XCTAssertEqual(result.sampleCount, 3)
        XCTAssertEqual(result.patternCount, 16)
        XCTAssertEqual(result.directory.lastPathComponent, "Test-Library WAV")
        XCTAssertEqual(updates.map(\.completed), Array(0...19))
        XCTAssertTrue(updates.allSatisfy { $0.total == 19 })
        XCTAssertEqual(updates.last?.fraction, 1)
        let samples = result.directory.appendingPathComponent("Samples")
        let patterns = result.directory.appendingPathComponent("Patterns")
        XCTAssertEqual(try filenames(in: samples), ["000 - Test-Tone-1.wav", "057 - Test-Tone-1.wav", "199 - Test-Tone-1.wav"])
        XCTAssertEqual(try filenames(in: patterns), (1...16).map { String(format: "%02d - Test-Beat - 240 BPM.wav", $0) })
        for slot in [0, 57, 199] {
            let url = samples.appendingPathComponent(String(format: "%03d - Test-Tone-1.wav", slot))
            XCTAssertEqual(try AudioSampleImport.read(url, slot: slot).pcm, source.samples[slot].pcm)
        }
        let expected = folder.appendingPathComponent("Expected.wav")
        let plan = try WAVExport.preparePattern(source.patterns[0], samples: source.samples)
        let wet = try WAVExport.writePattern(plan, tempo: 240, reverbMix: 0.6, to: expected)
        let patternURL = patterns.appendingPathComponent("01 - Test-Beat - 240 BPM.wav")
        XCTAssertEqual(try Data(contentsOf: patternURL), try Data(contentsOf: expected))
        XCTAssertEqual(wet.frameCount, 3000 + PreviewReverb.tailFrames)
        let blank = patterns.appendingPathComponent("16 - Test-Beat - 240 BPM.wav")
        let file = try AVAudioFile(forReading: blank)
        XCTAssertEqual(file.length, 48000)
        XCTAssertEqual(file.fileFormat.channelCount, 2)
        XCTAssertTrue(try Data(contentsOf: blank).dropFirst(44).allSatisfy { $0 == 0 })
        XCTAssertEqual(source.patterns[15].activeSteps, 0)
    }

    func testBatchPreviewAndRepeatedExportNeverReplaceExistingFolder() async throws {
        let source = try library()
        let folder = try temporaryFolder()
        let existing = folder.appendingPathComponent("Library WAV")
        try FileManager.default.createDirectory(at: existing, withIntermediateDirectories: false)
        let sentinel = existing.appendingPathComponent("keep.txt")
        try Data("existing".utf8).write(to: sentinel)
        let result = try await WAVLibraryExport.write(source, sampleMode: .preview, tempo: 240, reverbMix: 0,
                                                      in: folder, name: "Library")
        XCTAssertEqual(result.directory.lastPathComponent, "Library WAV (2)")
        XCTAssertEqual(try Data(contentsOf: sentinel), Data("existing".utf8))
        let rendered = result.directory.appendingPathComponent("Samples/000 - Test-Tone-1.wav")
        let expected = folder.appendingPathComponent("Sample.wav")
        try WAVExport.writeSample(source.samples[0], mode: .preview, to: expected)
        XCTAssertEqual(try Data(contentsOf: rendered), try Data(contentsOf: expected))
        let file = try AVAudioFile(forReading: rendered)
        XCTAssertEqual(file.fileFormat.sampleRate, 48000)
        XCTAssertEqual(file.fileFormat.channelCount, 1)
        XCTAssertEqual(file.length, 13)
        let next = try await WAVLibraryExport.write(source, sampleMode: .source, tempo: 240, reverbMix: 0,
                                                    in: folder, name: "Library")
        XCTAssertEqual(next.directory.lastPathComponent, "Library WAV (3)")
        XCTAssertEqual(try filenames(in: folder), ["Library WAV", "Library WAV (2)", "Library WAV (3)", "Sample.wav"])
    }

    func testBatchCanIncludeAll160StemsAlongsideExistingWAVs() async throws {
        let source = try library()
        let folder = try temporaryFolder()
        var updates: [WAVLibraryExport.Progress] = []
        let result = try await WAVLibraryExport.write(source, sampleMode: .source, tempo: 240, reverbMix: 0.35,
                                                      includeStems: true, in: folder, name: "Library") { updates.append($0) }
        XCTAssertEqual(result.sampleCount, 3)
        XCTAssertEqual(result.patternCount, 16)
        XCTAssertEqual(result.stemCount, 160)
        XCTAssertEqual(updates.map(\.completed), Array(0...179))
        let stems = result.directory.appendingPathComponent("Stems")
        let folders = try filenames(in: stems)
        XCTAssertEqual(folders.count, 16)
        for name in folders {
            let folder = stems.appendingPathComponent(name)
            XCTAssertEqual(try filenames(in: folder).count, 10)
        }
        let blank = stems.appendingPathComponent("16 - Test-Beat - 240 BPM/Part 01 - 000 Test-Tone-1.wav")
        let file = try AVAudioFile(forReading: blank)
        XCTAssertEqual(file.length, 48000)
        XCTAssertEqual(file.fileFormat.streamDescription.pointee.mBitsPerChannel, 32)
        XCTAssertTrue(try Data(contentsOf: blank).dropFirst(58).allSatisfy { $0 == 0 })
        XCTAssertEqual(try filenames(in: result.directory.appendingPathComponent("Samples")).count, 3)
        XCTAssertEqual(try filenames(in: result.directory.appendingPathComponent("Patterns")).count, 16)
    }

    func testIncompleteFailedAndCancelledBatchLeaveNoPartialDirectory() async throws {
        let source = try library()
        let folder = try temporaryFolder()
        let missing = VolcaSample(id: 0, header: source.samples[0].header, audioError: "Unavailable")
        do {
            _ = try await WAVLibraryExport.write(source.replacingSample(missing), sampleMode: .source, tempo: 240,
                                                 reverbMix: 0, in: folder, name: "Library")
            XCTFail("Expected incomplete library error")
        } catch { XCTAssertEqual(error as? WAVExportError, .incompleteLibrary) }
        let header = try VolcaSampleHeader(name: "Slow sample", frameCount: 100000, speed: 1)
        let oversized = try VolcaSample(id: 199, header: header, pcm: [UInt8](repeating: 0, count: 200000))
        do {
            _ = try await WAVLibraryExport.write(source.replacingSample(oversized), sampleMode: .preview, tempo: 240,
                                                 reverbMix: 0, in: folder, name: "Library")
            XCTFail("Expected oversized sample error")
        } catch { XCTAssertTrue(error.localizedDescription.contains("Sample 199")) }
        let task = Task.detached {
            try await WAVLibraryExport.write(source, sampleMode: .source, tempo: 240, reverbMix: 0,
                                             in: folder, name: "Library") { progress in
                if progress.completed == 1 { withUnsafeCurrentTask { $0?.cancel() } }
            }
        }
        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch is CancellationError {}
        XCTAssertEqual(try filenames(in: folder), [])
    }
}
