import AVFoundation
import XCTest
@testable import VolcaCore

final class AudioSampleImportTests: XCTestCase {
    func testCompatiblePCMIsPreservedExactly() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        defer { try? FileManager.default.removeItem(at: url) }
        let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: VolcaSample.sampleRate, channels: 1, interleaved: true)!
        let signal: [Int16] = [.min, -23141, -1, 0, 1, 12345, .max]
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(signal.count))!
        buffer.frameLength = AVAudioFrameCount(signal.count)
        buffer.int16ChannelData![0].update(from: signal, count: signal.count)
        do {
            let file = try AVAudioFile(forWriting: url, settings: format.settings, commonFormat: .pcmFormatInt16, interleaved: true)
            try file.write(from: buffer)
        }
        let imported = try AudioSampleImport.read(url, slot: 150)
        let expected = signal.flatMap { value -> [UInt8] in
            let bits = UInt16(bitPattern: value)
            return [UInt8(truncatingIfNeeded: bits), UInt8(bits >> 8)]
        }
        XCTAssertEqual(imported.pcm, expected)
        XCTAssertEqual(imported.header.frameCount, signal.count)
        XCTAssertThrowsError(try AudioSampleImport.read(url, slot: 150, maximumBytes: expected.count - 2))
    }

    func testStereoDownmixIncludesBothChannels() throws {
        let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
        let left = try importDiagnostic(format: format, extension: "wav", settings: format.settings, left: 0.4, right: 0)
        let right = try importDiagnostic(format: format, extension: "wav", settings: format.settings, left: 0, right: 0.4)
        let leftPeak = left.waveformEnvelope(count: 16).map(\.maximum).max()!
        let rightPeak = right.waveformEnvelope(count: 16).map(\.maximum).max()!
        XCTAssertGreaterThan(leftPeak, 0.1)
        XCTAssertGreaterThan(rightPeak, 0.1)
        XCTAssertEqual(leftPeak, rightPeak, accuracy: 0.01)
    }

    func testImportAIFF24Bit() throws {
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!
        let aiff = try importDiagnostic(format: format, extension: "aiff", settings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 2,
            AVLinearPCMBitDepthKey: 24, AVLinearPCMIsBigEndianKey: true, AVLinearPCMIsFloatKey: false
        ], left: 0.4, right: 0.2)
        XCTAssertEqual(aiff.header.frameCount, 15625, accuracy: 2)
        XCTAssertGreaterThan(aiff.waveformEnvelope(count: 16).map(\.maximum).max()!, 0.1)
    }

    func testImportAAC() throws {
        try requireEncoder(kAudioFormatMPEG4AAC)
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!
        let aac = try importDiagnostic(format: format, extension: "m4a", settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 2,
            AVEncoderBitRateKey: 128_000
        ], left: 0.4, right: 0.2)
        XCTAssertEqual(aac.header.frameCount, 15625, accuracy: 1500)
        XCTAssertGreaterThan(aac.waveformEnvelope(count: 16).map(\.maximum).max()!, 0.1)
    }

    func testImportFLAC() throws {
        try requireEncoder(kAudioFormatFLAC)
        let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
        let flac = try importDiagnostic(format: format, extension: "flac", settings: [
            AVFormatIDKey: kAudioFormatFLAC, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 2,
            AVEncoderBitDepthHintKey: 16
        ], left: 0.4, right: 0.2)
        XCTAssertEqual(flac.header.frameCount, 15625, accuracy: 2)
        XCTAssertGreaterThan(flac.waveformEnvelope(count: 16).map(\.maximum).max()!, 0.1)
    }

    private func requireEncoder(_ id: AudioFormatID) throws {
        var formatID = id
        var size: UInt32 = 0
        let status = AudioFormatGetPropertyInfo(kAudioFormatProperty_Encoders, UInt32(MemoryLayout<AudioFormatID>.size), &formatID, &size)
        // Restricted processes can lack the system codec services used to construct the fixture.
        if status != noErr || size == 0 { throw XCTSkip("The system audio encoder is unavailable in this test environment.") }
    }

    private func importDiagnostic(format: AVAudioFormat, extension ext: String, settings: [String: Any], left: Float, right: Float) throws -> VolcaSample {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "." + ext)
        defer { try? FileManager.default.removeItem(at: url) }
        let frames = AVAudioFrameCount(format.sampleRate / 2)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        for index in 0..<Int(frames) {
            // A short, nonmusical diagnostic signal verifies channel handling and decoding.
            let signal = Float(sin(2 * Double.pi * 440 * Double(index) / format.sampleRate))
            buffer.floatChannelData![0][index] = left * signal
            buffer.floatChannelData![1][index] = right * signal
        }
        do {
            let file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
            try file.write(from: buffer)
        }
        return try AudioSampleImport.read(url, slot: 151)
    }
}
