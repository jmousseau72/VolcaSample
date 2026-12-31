import Foundation

public enum VolcaSongError: LocalizedError, Equatable {
    case empty
    case missingPattern(Int)
    case invalidFile(String)

    public var errorDescription: String? {
        switch self {
        case .empty: "Add at least one pattern to the song first."
        case .missingPattern(let index): String(format: "Pattern %02d is not in this library.", index + 1)
        case .invalidFile(let reason): "Invalid VolcaSample song. \(reason)"
        }
    }
}

/// A chain of stored patterns. Sections refer to pattern slots in the working
/// library, so an edited pattern changes everywhere the song uses it.
public struct VolcaSong: Equatable, Sendable {
    public struct Section: Identifiable, Equatable, Sendable {
        public static let repeatRange = 1...64
        public let id: UUID
        /// Zero-based pattern slot.
        public var patternID: Int
        public var repeats: Int

        public init(id: UUID = UUID(), patternID: Int, repeats: Int = 1) {
            self.id = id
            self.patternID = patternID
            self.repeats = max(Self.repeatRange.lowerBound, min(Self.repeatRange.upperBound, repeats))
        }
    }

    public static let maximumSections = 256
    public static let tempoRange = 40...240
    public static let maximumNameLength = 48

    public var name: String
    public var tempo: Int
    public var sections: [Section]

    public init(name: String = "New Song", tempo: Int = 120, sections: [Section] = []) {
        self.name = name
        self.tempo = max(Self.tempoRange.lowerBound, min(Self.tempoRange.upperBound, tempo))
        self.sections = sections
    }

    public var displayName: String { name.trimmingCharacters(in: .whitespaces).isEmpty ? "Untitled" : name }

    /// Steps in one pass of a pattern. A fully skipped pattern is a silent bar, as in the exports.
    public static func stepCount(of pattern: VolcaPattern) -> Int {
        pattern.activeSteps == 0 ? 16 : pattern.activeSteps.nonzeroBitCount
    }

    public static func seconds(steps: Int, tempo: Int) -> Double { Double(steps * 15) / Double(tempo) }
}

/// The .volcasong file: readable JSON, separate from the library because KORG's
/// .vlcspllib format has no place for songs.
public enum VolcaSongFile {
    public static let fileExtension = "volcasong"
    private static let format = "volcasample-song"
    /// Songs saved while the app was called VolcaDesk still open.
    private static let oldFileExtension = "vdsong"
    private static let oldFormat = "volcadesk-song"
    private static let maximumBytes = 1_048_576

    private struct Document: Codable {
        struct Section: Codable {
            /// One-based, as shown on the Volca and in the app.
            let pattern: Int
            /// Used to notice another library when the song has no library ID.
            let patternName: String
            let repeats: Int
        }
        let format: String
        let version: Int
        let name: String
        let tempo: Int
        let sections: [Section]
        /// Missing in songs saved before libraries had an ID.
        let libraryID: String?
        let libraryName: String?
    }

    public struct Contents: Equatable, Sendable {
        public let song: VolcaSong
        /// Pattern names when the song was saved, by zero-based slot.
        public let patternNames: [Int: String]
        /// The library the song was saved with.
        public let libraryID: String?
        public let libraryName: String?

        /// Why the song may not sound as it was made with this library. Nil when it belongs to it.
        public func warning(for library: VolcaLibrary) -> String? {
            if let libraryID {
                guard libraryID != library.libraryID else { return nil }
                let name = libraryName.map { ", “\($0)”" } ?? ""
                return "This song was made with another library\(name). It plays the patterns in the open library instead."
            }
            let slots = renamedPatterns(in: library.patterns).map { String(format: "%02d", $0 + 1) }
            return slots.isEmpty ? nil
                : "This library has other names for pattern\(slots.count == 1 ? "" : "s") \(slots.joined(separator: ", ")). The song may have been made with another library."
        }

        /// Slots whose pattern has another name in this library.
        public func renamedPatterns(in patterns: [VolcaPattern]) -> [Int] {
            patternNames.filter { slot, name in patterns.first { $0.id == slot }?.name != name }.keys.sorted()
        }
    }

    public static func isSong(_ url: URL) -> Bool { [fileExtension, oldFileExtension].contains(url.pathExtension.lowercased()) }

    public static func encode(_ song: VolcaSong, library: VolcaLibrary, libraryName: String? = nil) throws -> Data {
        let sections = try song.sections.map { section in
            guard let pattern = library.patterns.first(where: { $0.id == section.patternID }) else { throw VolcaSongError.missingPattern(section.patternID) }
            return Document.Section(pattern: section.patternID + 1, patternName: pattern.name, repeats: section.repeats)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(Document(format: format, version: 1, name: song.name, tempo: song.tempo, sections: sections,
                                           libraryID: library.libraryID, libraryName: libraryName))
    }

    public static func decode(_ data: Data) throws -> Contents {
        guard data.count <= maximumBytes, let document = try? JSONDecoder().decode(Document.self, from: data), [format, oldFormat].contains(document.format) else {
            throw VolcaSongError.invalidFile("The file is not a song saved by VolcaSample.")
        }
        guard document.version == 1 else { throw VolcaSongError.invalidFile("It was saved by a newer version of VolcaSample.") }
        guard document.name.count <= VolcaSong.maximumNameLength, VolcaSong.tempoRange.contains(document.tempo),
              document.sections.count <= VolcaSong.maximumSections,
              document.sections.allSatisfy({ (1...16).contains($0.pattern) && VolcaSong.Section.repeatRange.contains($0.repeats) }) else {
            throw VolcaSongError.invalidFile("Its name, tempo or sections are out of range.")
        }
        let song = VolcaSong(name: document.name, tempo: document.tempo,
                             sections: document.sections.map { .init(patternID: $0.pattern - 1, repeats: $0.repeats) })
        let names = Dictionary(document.sections.map { ($0.pattern - 1, $0.patternName) }, uniquingKeysWith: { first, _ in first })
        return Contents(song: song, patternNames: names, libraryID: document.libraryID, libraryName: document.libraryName)
    }

    public static func read(from url: URL) throws -> Contents {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        guard try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0 <= maximumBytes else {
            throw VolcaSongError.invalidFile("The file is too large.")
        }
        return try decode(Data(contentsOf: url))
    }

    public static func write(_ song: VolcaSong, library: VolcaLibrary, libraryName: String? = nil, to url: URL) throws {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        try encode(song, library: library, libraryName: libraryName).write(to: url, options: .atomic)
    }
}

/// Where a song is: the section, the pass through its pattern, and the pattern step.
public struct SongPosition: Equatable, Sendable {
    public let sectionID: UUID
    public let pass: Int
    public let step: Int
}

/// The song laid out one active step at a time. Playback, WAV and MIDI all
/// follow this one timeline.
struct SongTimeline: Sendable {
    struct Step: Sendable {
        let pattern: VolcaPattern
        let position: SongPosition
    }

    let steps: [Step]
    /// The first step of each section.
    let sectionStarts: [Int]
    /// Parts, as bits, whose ringing sound ends at a step: the pattern changed
    /// there and the part has another sample or is muted. Other sounds ring on.
    /// The first entry is for a song that loops.
    let cuts: [UInt16]

    init(_ song: VolcaSong, patterns: [VolcaPattern]) throws {
        guard !song.sections.isEmpty else { throw VolcaSongError.empty }
        var steps: [Step] = []
        var starts: [Int] = []
        var playable: [Int: VolcaPattern] = [:]
        for section in song.sections {
            if playable[section.patternID] == nil {
                guard let stored = patterns.first(where: { $0.id == section.patternID }) else { throw VolcaSongError.missingPattern(section.patternID) }
                playable[section.patternID] = try WAVExport.playablePattern(stored)
            }
            let pattern = playable[section.patternID]!
            let active = (0..<16).filter(pattern.isStepActive)
            starts.append(steps.count)
            for pass in 0..<section.repeats {
                for step in active { steps.append(Step(pattern: pattern, position: SongPosition(sectionID: section.id, pass: pass, step: step))) }
            }
        }
        var cuts = [UInt16](repeating: 0, count: steps.count)
        for start in starts {
            let previous = steps[start == 0 ? steps.count - 1 : start - 1].pattern
            for (old, new) in zip(previous.tracks, steps[start].pattern.tracks) where !new.enabled || old.sampleIndex != new.sampleIndex {
                cuts[start] |= 1 << UInt16(new.id)
            }
        }
        self.steps = steps
        self.sectionStarts = starts
        self.cuts = cuts
    }

    /// "Part 01 - 018 Snare", or the first sample and a count when the song changes it.
    func partName(_ part: Int, samples: [VolcaSample]) -> String {
        var slots: [Int] = []
        for start in sectionStarts {
            let pattern = steps[start].pattern
            let track = pattern.tracks[part]
            if track.enabled, track.steps & pattern.activeSteps != 0, !slots.contains(track.sampleIndex) { slots.append(track.sampleIndex) }
        }
        let slot = slots.first ?? steps[0].pattern.tracks[part].sampleIndex
        let name = samples.first(where: { $0.id == slot })?.name ?? "Unavailable"
        return String(format: "Part %02d - %03d ", part + 1, slot) + WAVExport.fileNameComponent(name)
            + (slots.count > 1 ? " + \(slots.count - 1) more" : "")
    }
}

/// Song exports. The mix is one file; stems and MIDI parts are ten aligned files in a new folder.
public enum SongExport {
    public struct FolderResult: Equatable, Sendable {
        public let directory: URL
        public let fileCount: Int
    }

    public static func fileName(_ song: VolcaSong) -> String { "\(WAVExport.fileNameComponent(song.displayName)) - \(song.tempo) BPM" }

    /// Every WAV of a song has this length: all its steps, and room for the
    /// reverb to fade when any part that plays uses it.
    static func alignedFrames(_ plan: PatternPreviewPlan, tempo: Int, reverbMix: Double) -> Int {
        let tail = plan.canFeedReverb && reverbMix.isFinite && reverbMix > 0 ? PreviewReverb.tailFrames : 0
        return PreviewMixer.cycleFrameCount(activeSteps: plan.activeSteps.count, tempo: tempo) + tail
    }

    @discardableResult
    public static func writeMix(_ song: VolcaSong, library: VolcaLibrary, reverbMix: Double, to url: URL) throws -> WAVExport.Result {
        let plan = try PatternPreviewPlan(song: song, patterns: library.patterns, samples: library.samples)
        return try WAVExport.writeSongMix(plan, tempo: song.tempo, reverbMix: reverbMix,
                                          alignedFrames: alignedFrames(plan, tempo: song.tempo, reverbMix: reverbMix), to: url)
    }

    public static func writeStems(_ song: VolcaSong, library: VolcaLibrary, reverbMix: Double, in parent: URL,
                                  progress: (WAVLibraryExport.Progress) async -> Void = { _ in }) async throws -> FolderResult {
        let timeline = try SongTimeline(song, patterns: library.patterns)
        let plan = try PatternPreviewPlan(song: song, patterns: library.patterns, samples: library.samples)
        let frames = alignedFrames(plan, tempo: song.tempo, reverbMix: reverbMix)
        let directory = try await ExportDirectory.write(in: parent, name: fileName(song) + " Stems") { staging in
            for part in 0..<10 {
                let file = timeline.partName(part, samples: library.samples) + ".wav"
                await progress(.init(completed: part, total: 10, currentFile: file))
                try Task.checkCancellation()
                let result = try WAVExport.writePatternStem(plan.isolatingPart(part), tempo: song.tempo, reverbMix: reverbMix,
                                                            alignedFrames: frames, to: staging.appendingPathComponent(file))
                guard result.frameCount == frames else { throw WAVExportError.stemLengthMismatch(expected: frames, received: result.frameCount) }
            }
            await progress(.init(completed: 10, total: 10, currentFile: "Finishing stem export"))
        }
        return FolderResult(directory: directory, fileCount: 10)
    }
}
