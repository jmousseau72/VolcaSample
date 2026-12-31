import Darwin
import Foundation

/// Exports a snapshot of a complete library as numbered samples and stereo patterns.
/// The output directory is published only after all of its WAV files have been written.
public enum WAVLibraryExport {
    public struct Progress: Equatable, Sendable {
        public let completed: Int
        public let total: Int
        public let currentFile: String

        public init(completed: Int, total: Int, currentFile: String) {
            self.completed = completed
            self.total = total
            self.currentFile = currentFile
        }

        public var fraction: Double { Double(completed) / Double(total) }
    }

    public struct Result: Equatable, Sendable {
        public let directory: URL
        public let sampleCount: Int
        public let patternCount: Int
        public let stemCount: Int
    }

    public static func write(_ library: VolcaLibrary, sampleMode: WAVExport.SampleMode, tempo: Int, reverbMix: Double,
                             includeStems: Bool = false,
                             in parent: URL, name: String,
                             progress: (Progress) async -> Void = { _ in }) async throws -> Result {
        guard library.isComplete else { throw WAVExportError.incompleteLibrary }
        let samples = library.samples.filter { !$0.isEmpty }
        let stemCount = includeStems ? library.patterns.reduce(0) { $0 + $1.tracks.count } : 0
        let total = samples.count + library.patterns.count + stemCount
        let directory = try await ExportDirectory.write(in: parent, name: WAVExport.fileNameComponent(name) + " WAV") { staging in
            let manager = FileManager.default
            let samplesDirectory = staging.appendingPathComponent("Samples", isDirectory: true)
            let patternsDirectory = staging.appendingPathComponent("Patterns", isDirectory: true)
            let stemsDirectory = staging.appendingPathComponent("Stems", isDirectory: true)
            try manager.createDirectory(at: samplesDirectory, withIntermediateDirectories: false)
            try manager.createDirectory(at: patternsDirectory, withIntermediateDirectories: false)
            if includeStems { try manager.createDirectory(at: stemsDirectory, withIntermediateDirectories: false) }

            var completed = 0
            for sample in samples {
                let slot = String(format: "%03d", sample.id)
                let fileName = "\(slot) - \(WAVExport.fileNameComponent(sample.name)).wav"
                await progress(Progress(completed: completed, total: total, currentFile: "Samples/\(fileName)"))
                try Task.checkCancellation()
                do {
                    try WAVExport.writeSample(sample, mode: sampleMode, to: samplesDirectory.appendingPathComponent(fileName))
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    throw VolcaReadError.item("Sample \(slot) · \(sample.name)", error.localizedDescription)
                }
                completed += 1
            }

            let bpm = max(40, min(240, tempo))
            for pattern in library.patterns {
                let slot = String(format: "%02d", pattern.id + 1)
                let folderName = WAVStemExport.folderName(pattern, tempo: bpm)
                let fileName = folderName + ".wav"
                await progress(Progress(completed: completed, total: total, currentFile: "Patterns/\(fileName)"))
                try Task.checkCancellation()
                do {
                    let plan = try WAVExport.preparePattern(pattern, samples: library.samples)
                    try WAVExport.writePattern(plan, tempo: bpm, reverbMix: reverbMix, to: patternsDirectory.appendingPathComponent(fileName))
                    completed += 1
                    if includeStems {
                        let folder = stemsDirectory.appendingPathComponent(folderName, isDirectory: true)
                        try manager.createDirectory(at: folder, withIntermediateDirectories: false)
                        let stemStart = completed
                        try await WAVStemExport.writeParts(plan, samples: library.samples, tempo: bpm, reverbMix: reverbMix, in: folder) { index, name in
                            await progress(Progress(completed: stemStart + index, total: total, currentFile: "Stems/\(folderName)/\(name)"))
                        }
                        completed += pattern.tracks.count
                    }
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    throw VolcaReadError.item("Pattern \(slot) · \(pattern.displayName)", error.localizedDescription)
                }
            }
            await progress(Progress(completed: completed, total: total, currentFile: "Finishing WAV export"))
        }
        return Result(directory: directory, sampleCount: samples.count, patternCount: library.patterns.count, stemCount: stemCount)
    }
}

/// Both library exports and individually exported stem sets are prepared in a
/// hidden sibling directory and published only when every file is complete.
enum ExportDirectory {
    static func write(in parent: URL, name: String, populate: (URL) async throws -> Void) async throws -> URL {
        guard parent.isFileURL else { throw WAVExportError.invalidDestination }
        let accessed = parent.startAccessingSecurityScopedResource()
        defer { if accessed { parent.stopAccessingSecurityScopedResource() } }
        try Task.checkCancellation()
        let manager = FileManager.default
        let staging = parent.appendingPathComponent(".VolcaSample-Export-\(UUID().uuidString).tmp", isDirectory: true)
        try manager.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: staging) }
        try await populate(staging)
        try Task.checkCancellation()
        return try publish(staging, in: parent, name: name)
    }

    /// Use exclusive rename so an existing folder, even an empty one, cannot be
    /// replaced by this export. Repeated runs get successive numbered suffixes.
    private static func publish(_ staging: URL, in parent: URL, name: String) throws -> URL {
        var suffix = 1
        while true {
            try Task.checkCancellation()
            let folder = suffix == 1 ? name : "\(name) (\(suffix))"
            let destination = parent.appendingPathComponent(folder, isDirectory: true)
            let status = staging.withUnsafeFileSystemRepresentation { source in
                destination.withUnsafeFileSystemRepresentation { target in
                    guard let source, let target else { return Int32(-1) }
                    return Darwin.renamex_np(source, target, UInt32(RENAME_EXCL))
                }
            }
            if status == 0 { return destination }
            let failure = errno
            guard failure == EEXIST else { throw POSIXError(POSIXErrorCode(rawValue: failure) ?? .EIO) }
            suffix += 1
        }
    }
}
