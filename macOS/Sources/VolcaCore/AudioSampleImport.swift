import AVFoundation
import Foundation

/// Converts local audio files to the Volca's native mono, 16-bit little-endian PCM.
public enum AudioSampleImport {
    public static func read(_ url: URL, slot: Int, maximumBytes: Int = VolcaLibrary.writableAudioBytes) throws -> VolcaSample {
        guard url.isFileURL else { throw SampleEditError.emptyAudio }
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let file = try AVAudioFile(forReading: url)
        let inputFormat = file.processingFormat
        guard file.length > 0, inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else { throw SampleEditError.emptyAudio }
        let limit = min(maximumBytes, VolcaLibrary.writableAudioBytes)
        let estimatedFrames = Double(file.length) * VolcaSample.sampleRate / inputFormat.sampleRate
        guard estimatedFrames <= Double(limit / 2) else { throw SampleEditError.tooLarge }

        let source = file.fileFormat.streamDescription.pointee
        let nativePCM = source.mFormatID == kAudioFormatLinearPCM && source.mSampleRate == VolcaSample.sampleRate &&
                        source.mChannelsPerFrame == 1 && source.mBitsPerChannel == 16 &&
                        source.mFormatFlags & kAudioFormatFlagIsSignedInteger != 0
        let pcm: [UInt8]
        if nativePCM {
            // Keep already-compatible signed 16-bit files bit-exact. AVAudioFile handles
            // container parsing and byte order without a float or sample-rate conversion.
            let nativeFile = try AVAudioFile(forReading: url, commonFormat: .pcmFormatInt16, interleaved: false)
            pcm = try readNativePCM(nativeFile, limit: limit)
        } else {
            pcm = try convert(file, estimatedFrames: Int(estimatedFrames), limit: limit)
        }
        guard !pcm.isEmpty else { throw SampleEditError.emptyAudio }
        let name = SampleEdit.fileName(url.deletingPathExtension().lastPathComponent)
        let header = try VolcaSampleHeader(name: name, frameCount: pcm.count / 2)
        return try VolcaSample(id: slot, header: header, pcm: pcm)
    }

    private static func readNativePCM(_ file: AVAudioFile, limit: Int) throws -> [UInt8] {
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 16384) else { throw SampleEditError.emptyAudio }
        var pcm: [UInt8] = []
        pcm.reserveCapacity(Int(file.length) * 2)
        while file.framePosition < file.length {
            try Task.checkCancellation()
            let remaining = file.length - file.framePosition
            try file.read(into: buffer, frameCount: min(buffer.frameCapacity, AVAudioFrameCount(clamping: remaining)))
            guard buffer.frameLength > 0 else { throw SampleEditError.emptyAudio }
            try appendPCM(buffer, to: &pcm, limit: limit)
        }
        return pcm
    }

    private static func convert(_ file: AVAudioFile, estimatedFrames: Int, limit: Int) throws -> [UInt8] {
        let inputFormat = file.processingFormat
        let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: VolcaSample.sampleRate, channels: 1, interleaved: false)!
        guard let converter = AVAudioConverter(from: inputFormat, to: format),
              let input = AVAudioPCMBuffer(pcmFormat: inputFormat, frameCapacity: 8192),
              let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 16384) else { throw SampleEditError.emptyAudio }
        converter.downmix = true
        converter.sampleRateConverterQuality = AVAudioQuality.high.rawValue
        var pcm = [UInt8]()
        pcm.reserveCapacity(estimatedFrames * 2)
        var readError: Error?
        var finished = false
        while !finished {
            try Task.checkCancellation()
            output.frameLength = 0
            var conversionError: NSError?
            let status = converter.convert(to: output, error: &conversionError) { requested, inputStatus in
                do {
                    let remaining = file.length - file.framePosition
                    guard remaining > 0 else { inputStatus.pointee = .endOfStream; return nil }
                    input.frameLength = 0
                    try file.read(into: input, frameCount: min(requested, input.frameCapacity, AVAudioFrameCount(clamping: remaining)))
                    if input.frameLength == 0 {
                        inputStatus.pointee = .endOfStream
                        return nil
                    }
                    inputStatus.pointee = .haveData
                    return input
                } catch {
                    readError = error
                    inputStatus.pointee = .endOfStream
                    return nil
                }
            }
            if let readError { throw readError }
            if let conversionError { throw conversionError }
            guard status != .error else { throw SampleEditError.emptyAudio }
            let count = Int(output.frameLength)
            try appendPCM(output, to: &pcm, limit: limit)
            finished = status == .endOfStream
            // The input block always provides data or signals end-of-stream; a stalled
            // converter cannot make progress and should fail instead of spinning.
            if !finished && count == 0 && status == .inputRanDry { throw SampleEditError.emptyAudio }
        }
        return pcm
    }

    private static func appendPCM(_ buffer: AVAudioPCMBuffer, to pcm: inout [UInt8], limit: Int) throws {
        let count = Int(buffer.frameLength)
        guard pcm.count + count * 2 <= limit else { throw SampleEditError.tooLarge }
        guard let samples = buffer.int16ChannelData?[0] else { throw SampleEditError.emptyAudio }
        for index in 0..<count {
            let word = UInt16(bitPattern: samples[index])
            pcm.append(UInt8(truncatingIfNeeded: word))
            pcm.append(UInt8(word >> 8))
        }
    }
}
