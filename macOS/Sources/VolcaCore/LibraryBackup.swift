import Foundation

/// A folder with everything: the library and songs to open again in VolcaSample,
/// and WAV and MIDI copies for other apps. Nothing here goes to the Volca.
public enum LibraryBackup {
    public struct Song: Sendable {
        /// The name of its files, without an extension.
        public let fileName: String
        public let data: Data
        /// The song to render as WAV and MIDI. Nil when it was made with other patterns.
        public let rendered: VolcaSong?

        public init(fileName: String, data: Data, rendered: VolcaSong?) {
            self.fileName = fileName
            self.data = data
            self.rendered = rendered
        }

        /// A saved song file, copied as it is.
        public init(contentsOf url: URL, patterns: [VolcaPattern]) throws {
            let data = try Data(contentsOf: url)
            let contents = try VolcaSongFile.decode(data)
            let matches = contents.renamedPatterns(in: patterns).isEmpty && !contents.song.sections.isEmpty
            self.init(fileName: url.deletingPathExtension().lastPathComponent, data: data, rendered: matches ? contents.song : nil)
        }
    }

    public struct Result: Equatable, Sendable {
        public let directory: URL
        public let sampleCount: Int
        public let songCount: Int
    }

    public static func stepCount(_ library: VolcaLibrary, songs: [Song]) -> Int {
        1 + songs.count + library.occupiedCount + library.patterns.count + library.patterns.reduce(0) { $0 + 1 + $1.tracks.count }
    }

    public static func folderName(_ name: String, date: Date) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd"
        return "\(WAVExport.fileNameComponent(name)) Backup \(format.string(from: date))"
    }

    public static func write(_ library: VolcaLibrary, songs: [Song], tempo: Int, reverbMix: Double, mapping: MIDIExport.Mapping,
                             in parent: URL, name: String, date: Date = Date(),
                             progress: (WAVLibraryExport.Progress) async -> Void = { _ in }) async throws -> Result {
        guard library.isComplete else { throw WAVExportError.incompleteLibrary }
        let total = stepCount(library, songs: songs)
        let directory = try await ExportDirectory.write(in: parent, name: folderName(name, date: date)) { staging in
            var completed = 0
            func report(_ file: String) async { await progress(.init(completed: completed, total: total, currentFile: file)) }

            let libraryFile = WAVExport.fileNameComponent(name) + "." + VolcaLibraryArchive.fileExtension
            await report(libraryFile)
            try VolcaLibraryArchive.write(library, to: staging.appendingPathComponent(libraryFile))
            completed += 1

            if !songs.isEmpty {
                let folder = staging.appendingPathComponent("Songs", isDirectory: true)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
                var used: Set<String> = []
                for song in songs {
                    try Task.checkCancellation()
                    await report("Songs/\(song.fileName)")
                    let base = WAVExport.fileNameComponent(song.fileName)
                    var file = base
                    var suffix = 2
                    while !used.insert(file.lowercased()).inserted { file = "\(base) (\(suffix))"; suffix += 1 }
                    let url = folder.appendingPathComponent(file)
                    try song.data.write(to: url.appendingPathExtension(VolcaSongFile.fileExtension))
                    if let rendered = song.rendered {
                        do {
                            _ = try SongExport.writeMix(rendered, library: library, reverbMix: reverbMix, to: url.appendingPathExtension("wav"))
                            try MIDIExport.writeSong(rendered, library: library, mapping: mapping, to: url.appendingPathExtension("mid"))
                        } catch is CancellationError {
                            throw CancellationError()
                        } catch {
                            throw VolcaReadError.item("Song \(song.fileName)", error.localizedDescription)
                        }
                    }
                    completed += 1
                }
            }

            var start = completed
            let wav = try await WAVLibraryExport.write(library, sampleMode: .source, tempo: tempo, reverbMix: reverbMix, in: staging, name: name) {
                await progress(.init(completed: start + $0.completed, total: total, currentFile: $0.currentFile))
            }
            start += wav.sampleCount + wav.patternCount
            _ = try await MIDIExport.writeLibrary(library, tempo: tempo, mapping: mapping, in: staging, name: name) {
                await progress(.init(completed: start + $0.completed, total: total, currentFile: $0.currentFile))
            }
        }
        return Result(directory: directory, sampleCount: library.occupiedCount, songCount: songs.count)
    }
}
