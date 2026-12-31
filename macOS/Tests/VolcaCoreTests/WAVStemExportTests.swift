import AVFoundation
import XCTest
@testable import VolcaCore

final class WAVStemExportTests: XCTestCase {
    private func temporaryFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return folder
    }

    private func sample() throws -> VolcaSample {
        let values = (0..<4000).map { frame in Int16(20000 * sin(2 * .pi * Double(frame) / 23)) }
        let pcm = values.flatMap { value -> [UInt8] in
            let bits = UInt16(bitPattern: value)
            return [UInt8(truncatingIfNeeded: bits), UInt8(bits >> 8)]
        }
        return try VolcaSample(id: 0, header: .init(name: "Test/Signal", frameCount: values.count), pcm: pcm)
    }

    private func pattern() throws -> VolcaPattern {
        var raw = [UInt8](repeating: 0, count: 7936)
        raw.replaceSubrange(0..<4, with: "PTST".utf8)
        raw.replaceSubrange(7932..<7936, with: "PTED".utf8)
        raw.replaceSubrange(16..<25, with: "Test/Beat".utf8)
        raw[8] = 0b101
        for part in 0..<10 {
            let offset = 128 + part * 768
            raw[offset + 9] = 16
            raw[offset + 10] = 127
            raw[offset + 11] = 64
            raw[offset + 12] = 64
            raw[offset + 14] = 127
            raw[offset + 15] = 64
            raw[offset + 17] = 127
            raw[offset + 19] = 127
            raw[offset + 20] = 127
        }
        raw[128 + 2] = 1 // dry left, step 1
        raw[128 + 11] = 0
        raw[896 + 2] = 4 // wet right, step 3
        raw[896 + 9] = 16 | 4 | 1
        raw[896 + 11] = 127
        raw[896 + 15] = 95
        raw[896 + 16] = 10
        raw[896 + 17] = 30
        raw[896 + 20] = 70
        raw.replaceSubrange((896 + 704 + 8)..<(896 + 708 + 8), with: [128, 160, 220, 255])
        raw[1664 + 2] = 1 // another reverb contribution
        raw[1664 + 9] = 16 | 4 | 8
        raw[2432 + 2] = 1 // muted part
        raw[2432 + 9] = 0
        raw[3200 + 2] = 2 // skipped step
        raw[3968] = 1 // empty sample slot
        raw[3968 + 2] = 1
        return try VolcaPattern(id: 2, raw: raw)
    }

    private func readStem(_ url: URL, frames: Int) throws -> ([Float], [Float]) {
        let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
        XCTAssertEqual(file.fileFormat.sampleRate, 48000)
        XCTAssertEqual(file.fileFormat.channelCount, 2)
        XCTAssertEqual(file.fileFormat.streamDescription.pointee.mBitsPerChannel, 32)
        XCTAssertNotEqual(file.fileFormat.streamDescription.pointee.mFormatFlags & kAudioFormatFlagIsFloat, 0)
        XCTAssertEqual(file.length, AVAudioFramePosition(frames))
        let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(frames))!
        try file.read(into: buffer)
        XCTAssertEqual(buffer.frameLength, AVAudioFrameCount(frames))
        return (Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: frames)),
                Array(UnsafeBufferPointer(start: buffer.floatChannelData![1], count: frames)))
    }

    func testStemsAlignPreserveEffectsAndSumToTheUnclippedMix() async throws {
        let source = try sample()
        let samples = [source, try VolcaSample.empty(slot: 1)]
        let pattern = try pattern()
        let parent = try temporaryFolder()
        let bpm = 137
        let wetMix = 0.6
        var progress: [Int] = []
        let result = try await WAVStemExport.write(pattern, samples: samples, tempo: bpm, reverbMix: wetMix, in: parent) {
            progress.append($0.completed)
        }
        XCTAssertEqual(result.stemCount, 10)
        XCTAssertEqual(progress, Array(0...10))
        XCTAssertEqual(result.directory.lastPathComponent, "03 - Test-Beat - 137 BPM Stems")
        let files = try FileManager.default.contentsOfDirectory(at: result.directory, includingPropertiesForKeys: nil).sorted { $0.lastPathComponent < $1.lastPathComponent }
        XCTAssertEqual(files.count, 10)
        XCTAssertEqual(files[0].lastPathComponent, "Part 01 - 000 Test-Signal.wav")
        XCTAssertEqual(files[5].lastPathComponent, "Part 06 - 001 Empty.wav")
        let cycle = Int(ceil(2 * 15 * 48000.0 / Double(bpm)))
        let frames = cycle + PreviewReverb.tailFrames
        var mixLeft = [Double](repeating: 0, count: frames)
        var mixRight = mixLeft
        for (index, file) in files.enumerated() {
            let (left, right) = try readStem(file, frames: frames)
            if index == 0 {
                XCTAssertTrue(left.contains { $0 != 0 })
                XCTAssertTrue(right.allSatisfy { $0 == 0 })
                XCTAssertTrue(left.dropFirst(cycle).allSatisfy { $0 == 0 })
            } else if index < 3 {
                XCTAssertTrue(left.dropFirst(cycle).contains { $0 != 0 } || right.dropFirst(cycle).contains { $0 != 0 })
                if index == 1 {
                    let secondStep = Int(ceil(15 * 48000.0 / Double(bpm)))
                    XCTAssertTrue(left.prefix(secondStep).allSatisfy { $0 == 0 })
                    XCTAssertTrue(right.prefix(secondStep).allSatisfy { $0 == 0 })
                }
            } else {
                XCTAssertTrue(left.allSatisfy { $0 == 0 } && right.allSatisfy { $0 == 0 }, "Part \(index + 1) should be silent")
            }
            for frame in 0..<frames {
                mixLeft[frame] += Double(left[frame])
                mixRight[frame] += Double(right[frame])
            }
        }
        var mixer = PreviewMixer()
        mixer.tempo = bpm
        mixer.reverbMix = wetMix
        mixer.loopPattern = false
        mixer.selectPattern(try PatternPreviewPlan(pattern: pattern, samples: samples))
        mixer.play()
        var maximumError = 0.0
        for frame in 0..<frames {
            let (left, right) = mixer.renderUnclippedFrame()
            maximumError = max(maximumError, abs(left - mixLeft[frame]), abs(right - mixRight[frame]))
        }
        XCTAssertLessThan(maximumError, 0.000001)
        XCTAssertEqual(mixer.playhead.state, .stopped)
    }

    func testDryAndCancelledStemExports() async throws {
        let source = try sample()
        let samples = [source, try VolcaSample.empty(slot: 1)]
        let pattern = try pattern()
        let parent = try temporaryFolder()
        let dry = try await WAVStemExport.write(pattern, samples: samples, tempo: 240, reverbMix: 0, in: parent)
        let files = try FileManager.default.contentsOfDirectory(at: dry.directory, includingPropertiesForKeys: nil)
        XCTAssertEqual(files.count, 10)
        for file in files { _ = try readStem(file, frames: 6000) }
        let task = Task.detached {
            try await WAVStemExport.write(pattern, samples: samples, tempo: 240, reverbMix: 0, in: parent) {
                if $0.completed == 2 { withUnsafeCurrentTask { $0?.cancel() } }
            }
        }
        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch is CancellationError {}
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: parent.path), [dry.directory.lastPathComponent])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dry.directory.path).count, 10)
    }
}
