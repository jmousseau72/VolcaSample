import Darwin
import Foundation

public enum WAVExportError: LocalizedError, Equatable {
    case tooLarge
    case invalidDestination
    case incompleteLibrary
    case stemLengthMismatch(expected: Int, received: Int)

    public var errorDescription: String? {
        switch self {
        case .tooLarge: "The rendered audio exceeds the 4 GB WAV size limit. Choose a faster sample speed or export the source PCM."
        case .invalidDestination: "Choose a writable local export location."
        case .incompleteLibrary: "Download the complete sample audio and all 16 patterns before exporting the library."
        case .stemLengthMismatch(let expected, let received): "Stem length mismatch (\(received) of \(expected) expected frames)."
        }
    }
}

/// Offline rendering at the preview mixer clock, with signed 16-bit PCM mixes
/// and 32-bit float stems. Source export preserves native sample PCM exactly.
public enum WAVExport {
    public enum SampleMode: Sendable {
        case preview, source
    }

    public struct Result: Equatable, Sendable {
        public let frameCount: Int
        public let sampleRate: Int
        public let channels: Int

        public var duration: Double { Double(frameCount) / Double(sampleRate) }
    }

    private static let chunkFrames = 8192

    private enum Encoding {
        case pcm16, float32

        var bytesPerSample: Int { self == .pcm16 ? 2 : 4 }
        var headerBytes: Int { self == .pcm16 ? 44 : 58 }
        var maximumDataBytes: Int { Int(UInt32.max) - (headerBytes - 8) }
    }

    /// Keep sample and pattern names recognizable in filesystem-safe filenames.
    public static func fileNameComponent(_ name: String) -> String {
        let forbidden = CharacterSet.controlCharacters.union(CharacterSet(charactersIn: "/:\\"))
        let cleaned = name.components(separatedBy: forbidden).joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let shortened = String(String.UnicodeScalarView(cleaned.unicodeScalars.prefix(48)))
        return shortened.isEmpty || shortened == "." || shortened == ".." ? "Untitled" : shortened
    }

    @discardableResult
    public static func writeSample(_ sample: VolcaSample, mode: SampleMode, to url: URL) throws -> Result {
        guard sample.hasAudio else { throw PreviewError.missingSample(sample.id) }
        if mode == .source {
            return try writeWAV(to: url, sampleRate: Int(VolcaSample.sampleRate), channels: 1) { file in
                try Task.checkCancellation()
                try file.write(contentsOf: Data(sample.pcm))
                return sample.pcm.count
            }
        }

        let frames = ceil(sample.duration * Double(PreviewMixer.sampleRate))
        guard frames <= Double(Encoding.pcm16.maximumDataBytes / 2) else { throw WAVExportError.tooLarge }
        var mixer = PreviewMixer()
        try mixer.selectSample(sample)
        return try writePreview(&mixer, channels: 1, to: url)
    }

    @discardableResult
    public static func writePattern(_ plan: PatternPreviewPlan, tempo: Int, reverbMix: Double, to url: URL) throws -> Result {
        var mixer = PreviewMixer()
        mixer.tempo = tempo
        mixer.reverbMix = reverbMix
        mixer.loopPattern = false
        mixer.selectPattern(plan)
        return try writePreview(&mixer, channels: 2, to: url)
    }

    /// A stereo 32-bit IEEE float stem, with the same mixer gain and a common
    /// frame count for every part, including the silent ones.
    static func writePatternStem(_ plan: PatternPreviewPlan, tempo: Int, reverbMix: Double,
                                 alignedFrames: Int, to url: URL) throws -> Result {
        if !plan.hasHits {
            return try writeWAV(to: url, sampleRate: PreviewMixer.sampleRate, channels: 2, encoding: .float32) { file in
                try Task.checkCancellation()
                let bytes = alignedFrames * 2 * Encoding.float32.bytesPerSample
                guard bytes <= Encoding.float32.maximumDataBytes else { throw WAVExportError.tooLarge }
                try writeSilence(bytes, to: file)
                return bytes
            }
        }
        var mixer = PreviewMixer()
        mixer.tempo = tempo
        mixer.reverbMix = reverbMix
        mixer.loopPattern = false
        mixer.selectPattern(plan)
        return try writePreview(&mixer, channels: 2, encoding: .float32, alignedFrames: alignedFrames, to: url)
    }

    /// A song's 16-bit stereo mix, padded to the length of its stems.
    static func writeSongMix(_ plan: PatternPreviewPlan, tempo: Int, reverbMix: Double, alignedFrames: Int, to url: URL) throws -> Result {
        guard alignedFrames * 4 <= Encoding.pcm16.maximumDataBytes else { throw WAVExportError.tooLarge }
        var mixer = PreviewMixer()
        mixer.tempo = tempo
        mixer.reverbMix = reverbMix
        mixer.loopPattern = false
        mixer.selectPattern(plan)
        return try writePreview(&mixer, channels: 2, alignedFrames: alignedFrames, to: url)
    }

    /// Even an entirely skipped pattern has a slot in a library export.
    /// Render a full, silent 16-step cycle for that slot without altering its data.
    public static func preparePattern(_ pattern: VolcaPattern, samples: [VolcaSample]) throws -> PatternPreviewPlan {
        try PatternPreviewPlan(pattern: playablePattern(pattern), samples: samples)
    }

    static func playablePattern(_ pattern: VolcaPattern) throws -> VolcaPattern {
        guard pattern.activeSteps == 0 else { return pattern }
        var silent = PatternEdit(pattern)
        silent.clearHits()
        for step in 0..<16 { try silent.setActiveStep(step, enabled: true) }
        return try silent.pattern()
    }

    /// In pieces, so a silent stem of a long song needs little memory.
    private static func writeSilence(_ bytes: Int, to file: FileHandle) throws {
        let block = Data(repeating: 0, count: min(bytes, 1 << 20))
        var remaining = bytes
        while remaining > 0 {
            try Task.checkCancellation()
            try file.write(contentsOf: block.prefix(remaining))
            remaining -= min(remaining, block.count)
        }
    }

    private static func writePreview(_ mixer: inout PreviewMixer, channels: Int, encoding: Encoding = .pcm16,
                                     alignedFrames: Int = 0, to url: URL) throws -> Result {
        mixer.play()
        let frameBytes = channels * encoding.bytesPerSample
        return try writeWAV(to: url, sampleRate: PreviewMixer.sampleRate, channels: channels, encoding: encoding) { file in
            var bytes: [UInt8] = []
            bytes.reserveCapacity(chunkFrames * frameBytes)
            var total = 0
            while mixer.playhead.state == .playing {
                try Task.checkCancellation()
                bytes.removeAll(keepingCapacity: true)
                for _ in 0..<chunkFrames {
                    guard mixer.playhead.state == .playing else { break }
                    switch encoding {
                    case .pcm16:
                        let (left, right) = mixer.renderFrame()
                        appendPCM(left, to: &bytes)
                        if channels == 2 { appendPCM(right, to: &bytes) }
                    case .float32:
                        let (left, right) = mixer.renderUnclippedFrame()
                        appendFloat(left, to: &bytes)
                        if channels == 2 { appendFloat(right, to: &bytes) }
                    }
                }
                guard total <= encoding.maximumDataBytes - bytes.count else { throw WAVExportError.tooLarge }
                try file.write(contentsOf: Data(bytes))
                total += bytes.count
            }
            let padding = max(0, alignedFrames * frameBytes - total)
            if padding > 0 {
                try writeSilence(padding, to: file)
                total += padding
            }
            return total
        }
    }

    private static func appendPCM(_ sample: Float, to bytes: inout [UInt8]) {
        let value = Int16(clamping: Int((Double(sample) * 32768).rounded()))
        let word = UInt16(bitPattern: value)
        bytes.append(UInt8(truncatingIfNeeded: word))
        bytes.append(UInt8(word >> 8))
    }

    private static func appendFloat(_ sample: Double, to bytes: inout [UInt8]) {
        var bits = Float(sample).bitPattern.littleEndian
        withUnsafeBytes(of: &bits) { bytes.append(contentsOf: $0) }
    }

    /// Stream into a sibling temporary file. Until the header is finalized and
    /// the entire write succeeds, an existing destination is left intact.
    private static func writeWAV(to url: URL, sampleRate: Int, channels: Int, encoding: Encoding = .pcm16,
                                 body: (FileHandle) throws -> Int) throws -> Result {
        guard url.isFileURL else { throw WAVExportError.invalidDestination }
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let temporary = url.deletingLastPathComponent().appendingPathComponent(".VolcaSample-\(UUID().uuidString).tmp")
        let manager = FileManager.default
        guard manager.createFile(atPath: temporary.path, contents: nil) else { throw WAVExportError.invalidDestination }
        defer { try? manager.removeItem(at: temporary) }
        let file = try FileHandle(forWritingTo: temporary)
        defer { try? file.close() }
        try file.write(contentsOf: header(pcmBytes: 0, sampleRate: sampleRate, channels: channels, encoding: encoding))
        let bytes = try body(file)
        try Task.checkCancellation()
        try file.seek(toOffset: 0)
        try file.write(contentsOf: header(pcmBytes: bytes, sampleRate: sampleRate, channels: channels, encoding: encoding))
        try file.close()
        try Task.checkCancellation()
        // A same-directory rename atomically publishes the completed file,
        // including when the user confirmed replacing an existing WAV.
        let status = temporary.withUnsafeFileSystemRepresentation { source in
            url.withUnsafeFileSystemRepresentation { destination in
                guard let source, let destination else { return Int32(-1) }
                return Darwin.rename(source, destination)
            }
        }
        guard status == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        return Result(frameCount: bytes / (channels * encoding.bytesPerSample), sampleRate: sampleRate, channels: channels)
    }

    private static func header(pcmBytes: Int, sampleRate: Int, channels: Int, encoding: Encoding) -> Data {
        var data = Data()
        func tag(_ value: String) { data.append(contentsOf: value.utf8) }
        func word(_ value: Int) {
            var littleEndian = UInt16(value).littleEndian
            withUnsafeBytes(of: &littleEndian) { data.append(contentsOf: $0) }
        }
        func dword(_ value: Int) {
            var littleEndian = UInt32(value).littleEndian
            withUnsafeBytes(of: &littleEndian) { data.append(contentsOf: $0) }
        }
        tag("RIFF")
        dword(encoding.headerBytes - 8 + pcmBytes)
        tag("WAVE")
        tag("fmt ")
        dword(encoding == .pcm16 ? 16 : 18)
        word(encoding == .pcm16 ? 1 : 3)
        word(channels)
        dword(sampleRate)
        let frameBytes = channels * encoding.bytesPerSample
        dword(sampleRate * frameBytes)
        word(frameBytes)
        word(encoding.bytesPerSample * 8)
        if encoding == .float32 {
            word(0) // cbSize: no extra format fields
            tag("fact")
            dword(4)
            dword(pcmBytes / frameBytes)
        }
        tag("data")
        dword(pcmBytes)
        return data
    }
}
