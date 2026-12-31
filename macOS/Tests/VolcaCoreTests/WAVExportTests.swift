import AVFoundation
import XCTest
@testable import VolcaCore

final class WAVExportTests: XCTestCase {
    private func sample(values: [Int16], level: UInt16 = .max, speed: UInt16 = 16384) throws -> VolcaSample {
        let header = try VolcaSampleHeader(name: "Diagnostic", frameCount: values.count, level: level, speed: speed)
        let pcm = values.flatMap { value -> [UInt8] in
            let bits = UInt16(bitPattern: value)
            return [UInt8(truncatingIfNeeded: bits), UInt8(bits >> 8)]
        }
        return try VolcaSample(id: 0, header: header, pcm: pcm)
    }

    private func temporaryFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return folder
    }

    private func checkWAV(_ url: URL, result: WAVExport.Result) throws -> Data {
        let file = try AVAudioFile(forReading: url)
        XCTAssertEqual(file.fileFormat.sampleRate, Double(result.sampleRate))
        XCTAssertEqual(file.fileFormat.channelCount, AVAudioChannelCount(result.channels))
        XCTAssertEqual(file.fileFormat.streamDescription.pointee.mBitsPerChannel, 16)
        XCTAssertEqual(file.length, AVAudioFramePosition(result.frameCount))
        let data = try Data(contentsOf: url)
        XCTAssertEqual(data.count, 44 + result.frameCount * result.channels * 2)
        XCTAssertEqual(String(decoding: data.prefix(4), as: UTF8.self), "RIFF")
        XCTAssertEqual(String(decoding: data[8..<12], as: UTF8.self), "WAVE")
        return Data(data.dropFirst(44))
    }

    private func renderPCM(_ mixer: inout PreviewMixer, stereo: Bool) -> Data {
        mixer.play()
        var bytes = Data()
        func append(_ value: Float) {
            var word = Int16(clamping: Int((Double(value) * 32768).rounded())).littleEndian
            withUnsafeBytes(of: &word) { bytes.append(contentsOf: $0) }
        }
        while mixer.playhead.state == .playing {
            let (left, right) = mixer.renderFrame()
            append(left)
            if stereo { append(right) }
        }
        return bytes
    }

    func testSourceWAVPreservesNativePCMAndCanBeImportedExactly() throws {
        let source = try sample(values: [.min, -23141, -1, 0, 1, 12345, .max], level: 23456, speed: 32768)
        let url = try temporaryFolder().appendingPathComponent("Source.wav")
        let result = try WAVExport.writeSample(source, mode: .source, to: url)
        XCTAssertEqual(result, .init(frameCount: 7, sampleRate: 31250, channels: 1))
        XCTAssertEqual(try checkWAV(url, result: result), Data(source.pcm))
        XCTAssertEqual(try AudioSampleImport.read(url, slot: 1).pcm, source.pcm)

        let replacement = try sample(values: [42])
        let replaced = try WAVExport.writeSample(replacement, mode: .source, to: url)
        XCTAssertEqual(try checkWAV(url, result: replaced), Data(replacement.pcm))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path), ["Source.wav"])
    }

    func testSamplePreviewMatchesAuditionWithLevelAndSpeed() throws {
        let source = try sample(values: [-32768, 16384, 32767, 8192, 0, -8192, 32767], level: 32768, speed: 32768)
        let url = try temporaryFolder().appendingPathComponent("Preview.wav")
        let result = try WAVExport.writeSample(source, mode: .preview, to: url)
        XCTAssertEqual(result, .init(frameCount: 6, sampleRate: 48000, channels: 1))
        var mixer = PreviewMixer()
        try mixer.selectSample(source)
        XCTAssertEqual(try checkWAV(url, result: result), renderPCM(&mixer, stereo: false))
    }

    func testPatternWAVMatchesOneShotPreviewWithEffectsAndTail() throws {
        let source = try sample(values: (0..<5000).map {
            Int16(16000 * sin(2 * .pi * Double($0) / 13))
        })
        var raw = [UInt8](repeating: 0, count: 7936)
        raw.replaceSubrange(0..<4, with: "PTST".utf8)
        raw.replaceSubrange(7932..<7936, with: "PTED".utf8)
        raw[8] = 0b1001 // two active steps, including one skipped-step gap
        let part = 128
        raw[part + 2] = 0b1001
        raw[part + 9] = 16 | 4 | 1
        raw[part + 10] = 127
        raw[part + 11] = 20
        raw[part + 12] = 64
        raw[part + 14] = 127
        raw[part + 15] = 95
        raw[part + 16] = 10
        raw[part + 17] = 45
        raw[part + 19] = 127
        raw[part + 20] = 80
        raw.replaceSubrange((part + 704)..<(part + 708), with: [128, 160, 220, 255])
        let pattern = try VolcaPattern(id: 0, raw: raw)
        let plan = try PatternPreviewPlan(pattern: pattern, samples: [source])
        let folder = try temporaryFolder()
        let wetURL = folder.appendingPathComponent("Wet.wav")
        let dryURL = folder.appendingPathComponent("Dry.wav")
        let wetMix = 0.6
        let bpm = 137
        let wet = try WAVExport.writePattern(plan, tempo: bpm, reverbMix: wetMix, to: wetURL)
        let dry = try WAVExport.writePattern(plan, tempo: bpm, reverbMix: 0, to: dryURL)
        let sequenceFrames = Int(ceil(2 * 15 * 48000.0 / Double(bpm)))
        XCTAssertEqual(dry, .init(frameCount: sequenceFrames, sampleRate: 48000, channels: 2))
        XCTAssertEqual(wet.frameCount, sequenceFrames + PreviewReverb.tailFrames)
        let wetPCM = try checkWAV(wetURL, result: wet)
        let dryPCM = try checkWAV(dryURL, result: dry)
        XCTAssertNotEqual(wetPCM.prefix(dryPCM.count), dryPCM)
        XCTAssertTrue(wetPCM.dropFirst(dryPCM.count).contains { $0 != 0 })
        var mixer = PreviewMixer()
        mixer.tempo = bpm
        mixer.reverbMix = wetMix
        mixer.loopPattern = false
        mixer.selectPattern(plan)
        XCTAssertEqual(wetPCM, renderPCM(&mixer, stereo: true))
    }

    func testOversizedMissingAndCancelledExportsLeaveExistingFileIntact() async throws {
        let folder = try temporaryFolder()
        let url = folder.appendingPathComponent("Existing.wav")
        let original = Data("existing file".utf8)
        try original.write(to: url)
        let source = try sample(values: [1, 2, 3])
        let missing = VolcaSample(id: 0, header: source.header)
        XCTAssertThrowsError(try WAVExport.writeSample(missing, mode: .source, to: url)) {
            XCTAssertEqual($0 as? PreviewError, .missingSample(0))
        }
        let oversized = try sample(values: [Int16](repeating: 1, count: 100000), speed: 1)
        XCTAssertThrowsError(try WAVExport.writeSample(oversized, mode: .preview, to: url)) {
            XCTAssertEqual($0 as? WAVExportError, .tooLarge)
        }
        let task = Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            return try WAVExport.writeSample(source, mode: .preview, to: url)
        }
        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch is CancellationError {}
        XCTAssertEqual(try Data(contentsOf: url), original)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), ["Existing.wav"])
    }
}
