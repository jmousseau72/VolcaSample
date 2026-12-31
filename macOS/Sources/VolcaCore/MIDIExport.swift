import Foundation

public enum MIDIExportError: LocalizedError, Equatable {
    case incompletePatterns

    public var errorDescription: String? { "Read all 16 pattern slots before exporting the complete pattern library." }
}

/// Standard MIDI files for one sequencer cycle. The pattern is format 1
/// with a conductor track and ten named parts. Each part is also format 0.
public enum MIDIExport {
    public enum Mapping: String, CaseIterable, Sendable {
        case samplerTracks = "Sampler tracks · channels 1–10, root note 60"
        case drumRack = "Drum rack · channel 10, notes 36–45"
    }

    public struct Result: Equatable, Sendable {
        public let directory: URL
        public let patternCount: Int
        public let partCount: Int
    }

    public static let ticksPerQuarter = 960
    private static let ticksPerStep = ticksPerQuarter / 4

    public static func writePattern(_ pattern: VolcaPattern, samples: [VolcaSample], tempo: Int, mapping: Mapping,
                                    in parent: URL, progress: (WAVLibraryExport.Progress) async -> Void = { _ in }) async throws -> Result {
        let bpm = max(40, min(240, tempo))
        let name = patternName(pattern, tempo: bpm)
        let total = 1 + pattern.tracks.count
        let directory = try await ExportDirectory.write(in: parent, name: name + " MIDI") { staging in
            try await writeSet(pattern, samples: samples, tempo: bpm, mapping: mapping, directory: staging) { index, file in
                await progress(.init(completed: index, total: total, currentFile: file))
            }
            await progress(.init(completed: total, total: total, currentFile: "Finishing MIDI export"))
        }
        return Result(directory: directory, patternCount: 1, partCount: pattern.tracks.count)
    }

    public static func writeLibrary(_ library: VolcaLibrary, tempo: Int, mapping: Mapping, in parent: URL, name: String,
                                    progress: (WAVLibraryExport.Progress) async -> Void = { _ in }) async throws -> Result {
        guard library.patterns.map(\.id) == Array(0..<16) else { throw MIDIExportError.incompletePatterns }
        let bpm = max(40, min(240, tempo))
        let partCount = library.patterns.reduce(0) { $0 + $1.tracks.count }
        let total = library.patterns.count + partCount
        let directory = try await ExportDirectory.write(in: parent, name: WAVExport.fileNameComponent(name) + " MIDI") { staging in
            var completed = 0
            for pattern in library.patterns {
                try Task.checkCancellation()
                let folderName = patternName(pattern, tempo: bpm)
                let folder = staging.appendingPathComponent(folderName, isDirectory: true)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
                let start = completed
                try await writeSet(pattern, samples: library.samples, tempo: bpm, mapping: mapping, directory: folder) { index, file in
                    await progress(.init(completed: start + index, total: total, currentFile: "\(folderName)/\(file)"))
                }
                completed += 1 + pattern.tracks.count
            }
            await progress(.init(completed: completed, total: total, currentFile: "Finishing MIDI export"))
        }
        return Result(directory: directory, patternCount: library.patterns.count, partCount: partCount)
    }

    /// The whole song as one format 1 file: a conductor track with a marker for
    /// every section, then ten part tracks.
    public static func writeSong(_ song: VolcaSong, library: VolcaLibrary, mapping: Mapping, to url: URL) throws {
        let timeline = try SongTimeline(song, patterns: library.patterns)
        let duration = timeline.steps.count * ticksPerStep
        var conductor = TrackBuilder(name: song.displayName)
        conductor.addTempo(song.tempo)
        for (index, start) in timeline.sectionStarts.enumerated() {
            let pattern = timeline.steps[start].pattern
            let marker = String(format: "%d - Pattern %02d %@", index + 1, pattern.id + 1, pattern.displayName)
            conductor.meta(0x06, payload: Array(marker.utf8), at: start * ticksPerStep)
        }
        let parts = (0..<10).map { Part($0, timeline: timeline, samples: library.samples, tempo: song.tempo, mapping: mapping) }
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        try Task.checkCancellation()
        try fileData(format: 1, tracks: [conductor.finish(at: duration)] + parts.map { $0.trackData(tempo: nil, duration: duration) })
            .write(to: url, options: .atomic)
    }

    /// Ten format 0 files, one for each part, all as long as the song.
    public static func writeSongParts(_ song: VolcaSong, library: VolcaLibrary, mapping: Mapping, in parent: URL,
                                      progress: (WAVLibraryExport.Progress) async -> Void = { _ in }) async throws -> SongExport.FolderResult {
        let timeline = try SongTimeline(song, patterns: library.patterns)
        let duration = timeline.steps.count * ticksPerStep
        let directory = try await ExportDirectory.write(in: parent, name: SongExport.fileName(song) + " MIDI Parts") { staging in
            for index in 0..<10 {
                let part = Part(index, timeline: timeline, samples: library.samples, tempo: song.tempo, mapping: mapping)
                let file = part.name + ".mid"
                await progress(.init(completed: index, total: 10, currentFile: file))
                try Task.checkCancellation()
                try fileData(format: 0, tracks: [part.trackData(tempo: song.tempo, duration: duration)])
                    .write(to: staging.appendingPathComponent(file), options: .atomic)
            }
            await progress(.init(completed: 10, total: 10, currentFile: "Finishing MIDI export"))
        }
        return SongExport.FolderResult(directory: directory, fileCount: 10)
    }

    private static func patternName(_ pattern: VolcaPattern, tempo: Int) -> String {
        let slot = String(format: "%02d", pattern.id + 1)
        return "\(slot) - \(WAVExport.fileNameComponent(pattern.displayName)) - \(tempo) BPM"
    }

    private static func writeSet(_ pattern: VolcaPattern, samples: [VolcaSample], tempo: Int, mapping: Mapping,
                                 directory: URL, progress: (Int, String) async -> Void) async throws {
        let activeSteps = (0..<16).filter(pattern.isStepActive)
        // Match WAV's 16-step silent cycle for an entirely skipped sequence.
        let duration = (activeSteps.isEmpty ? 16 : activeSteps.count) * ticksPerStep
        let name = patternName(pattern, tempo: tempo)
        let parts = pattern.tracks.map { track in
            Part(pattern: pattern, track: track, samples: samples, activeSteps: activeSteps, tempo: tempo, mapping: mapping)
        }
        var conductor = TrackBuilder(name: name)
        conductor.addTempo(tempo)
        let meta = conductor.finish(at: duration)
        let mixTracks = [meta] + parts.map { $0.trackData(tempo: nil, duration: duration) }
        let mixName = name + ".mid"
        await progress(0, mixName)
        try Task.checkCancellation()
        try fileData(format: 1, tracks: mixTracks).write(to: directory.appendingPathComponent(mixName), options: .atomic)

        let partsDirectory = directory.appendingPathComponent("Parts", isDirectory: true)
        try FileManager.default.createDirectory(at: partsDirectory, withIntermediateDirectories: false)
        for (index, part) in parts.enumerated() {
            let filename = part.name + ".mid"
            await progress(index + 1, "Parts/\(filename)")
            try Task.checkCancellation()
            let track = part.trackData(tempo: tempo, duration: duration)
            try fileData(format: 0, tracks: [track]).write(to: partsDirectory.appendingPathComponent(filename), options: .atomic)
        }
    }

    private struct Note {
        let start: Int
        let end: Int
        let pitch: UInt8
        let velocity: UInt8
        let pan: UInt8?
    }

    private struct Part {
        let name: String
        let muted: Bool
        let channel: UInt8
        let notes: [Note]

        init(pattern: VolcaPattern, track: VolcaPattern.Track, samples: [VolcaSample],
             activeSteps: [Int], tempo: Int, mapping: Mapping) {
            let part = String(format: "%02d", track.id + 1)
            let slot = String(format: "%03d", track.sampleIndex)
            let sampleName = samples.first(where: { $0.id == track.sampleIndex })?.name ?? "Unknown"
            name = "Part \(part) - \(slot) \(WAVExport.fileNameComponent(sampleName))"
            muted = !track.enabled
            channel = mapping == .samplerTracks ? UInt8(track.id) : 9
            notes = Self.notes(part: track.id, steps: activeSteps.map { (pattern, $0) }, cuts: [], tempo: tempo, mapping: mapping)
        }

        /// One part of a whole song.
        init(_ part: Int, timeline: SongTimeline, samples: [VolcaSample], tempo: Int, mapping: Mapping) {
            name = timeline.partName(part, samples: samples)
            muted = timeline.sectionStarts.allSatisfy { !timeline.steps[$0].pattern.tracks[part].enabled }
            channel = mapping == .samplerTracks ? UInt8(part) : 9
            let cuts = timeline.sectionStarts.filter { timeline.cuts[$0] & (1 << UInt16(part)) != 0 }
            notes = Self.notes(part: part, steps: timeline.steps.map { ($0.pattern, $0.position.step) }, cuts: cuts, tempo: tempo, mapping: mapping)
        }

        /// `cuts` are the steps at which a sound still waiting on its trigger delay is dropped.
        private static func notes(part: Int, steps: [(pattern: VolcaPattern, step: Int)], cuts: [Int], tempo: Int, mapping: Mapping) -> [Note] {
            let hits = steps.indices.filter { steps[$0].pattern.tracks[part].enabled && steps[$0].pattern.tracks[part].hasHit(at: steps[$0].step) }
            var triggers: [Note] = []
            var nextCut = cuts[...]
            for (index, ordinal) in hits.enumerated() {
                let (pattern, step) = steps[ordinal]
                let values = PatternStepParameters(pattern: pattern, part: part, step: step)
                nextCut = nextCut.drop { $0 <= ordinal }
                let nextOrdinal = min(index + 1 < hits.count ? hits[index + 1] : steps.count, nextCut.first ?? steps.count)
                let startFrame = PreviewMixer.cycleFrameCount(activeSteps: ordinal, tempo: tempo)
                let delayFrames = Int(Double(values.value(.triggerDelay) & 127) / 127 * Double(PreviewMixer.stepUnits) / Double(tempo))
                let triggerFrame = startFrame + delayFrames
                let nextGridFrame = PreviewMixer.cycleFrameCount(activeSteps: nextOrdinal, tempo: tempo)
                // The preview replaces a delayed voice if the next trigger
                // arrives before it starts, and stops at the cycle boundary.
                guard triggerFrame < nextGridFrame else { continue }
                let nextGridTick = nextOrdinal * ticksPerStep
                let tick = min(nextGridTick - 1, Int((Double(triggerFrame) * Double(tempo * ticksPerQuarter) /
                                                     Double(60 * PreviewMixer.sampleRate)).rounded()))
                let end = min(tick + ticksPerStep, nextGridTick)
                let velocity = max(1, values.value(.level) & 127)
                let pitch: UInt8
                let pan: UInt8?
                switch mapping {
                case .samplerTracks:
                    let stepPosition = triggerFrame * tempo
                    let onsetOrdinal = min(steps.count - 1, stepPosition / PreviewMixer.stepUnits)
                    let phase = Double(stepPosition % PreviewMixer.stepUnits) / Double(PreviewMixer.stepUnits)
                    let effects = PreviewPartEffects(pattern: steps[onsetOrdinal].pattern, part: part, step: steps[onsetOrdinal].step)
                    let semitones = Int((effects.speed.value(at: phase) * 12).rounded())
                    pitch = UInt8(clamping: max(0, min(127, 60 + semitones)))
                    pan = values.value(.pan) & 127
                case .drumRack:
                    pitch = UInt8(36 + part)
                    pan = nil
                }
                triggers.append(Note(start: tick, end: end, pitch: pitch, velocity: velocity, pan: pan))
            }
            return triggers
        }

        func trackData(tempo: Int?, duration: Int) -> Data {
            var track = TrackBuilder(name: muted ? name + " (Muted)" : name)
            if let tempo { track.addTempo(tempo) }
            // Off events precede the next on event when two hits meet at a tick.
            var previousPan: UInt8?
            for note in notes {
                if let pan = note.pan, pan != previousPan {
                    track.event([0xB0 | channel, 10, pan], at: note.start)
                    previousPan = pan
                }
                track.event([0x90 | channel, note.pitch, note.velocity], at: note.start)
                track.event([0x80 | channel, note.pitch, 0], at: note.end)
            }
            return track.finish(at: duration)
        }
    }

    private struct TrackBuilder {
        private var data = Data()
        private var tick = 0

        init(name: String) { meta(0x03, payload: Array(name.utf8), at: 0) }

        mutating func event(_ bytes: [UInt8], at atTick: Int) {
            data.append(contentsOf: variableLength(atTick - tick))
            data.append(contentsOf: bytes)
            tick = atTick
        }

        mutating func meta(_ type: UInt8, payload: [UInt8], at atTick: Int) {
            event([0xFF, type] + variableLength(payload.count) + payload, at: atTick)
        }

        mutating func addTempo(_ bpm: Int) {
            let microseconds = Int((60_000_000.0 / Double(bpm)).rounded())
            meta(0x51, payload: [UInt8(truncatingIfNeeded: microseconds >> 16), UInt8(truncatingIfNeeded: microseconds >> 8),
                                UInt8(truncatingIfNeeded: microseconds)], at: 0)
            meta(0x58, payload: [4, 2, 24, 8], at: 0)
        }

        mutating func finish(at duration: Int) -> Data {
            meta(0x2F, payload: [], at: duration)
            return data
        }
    }

    private static func variableLength(_ value: Int) -> [UInt8] {
        var remaining = value
        var bytes = [UInt8(remaining & 127)]
        remaining >>= 7
        while remaining > 0 {
            bytes.append(UInt8(remaining & 127) | 128)
            remaining >>= 7
        }
        return Array(bytes.reversed())
    }

    private static func fileData(format: UInt16, tracks: [Data]) -> Data {
        var data = Data("MThd".utf8)
        func append<T: FixedWidthInteger>(_ value: T) {
            var bigEndian = value.bigEndian
            withUnsafeBytes(of: &bigEndian) { data.append(contentsOf: $0) }
        }
        append(UInt32(6))
        append(format)
        append(UInt16(tracks.count))
        append(UInt16(ticksPerQuarter))
        for track in tracks {
            data.append(contentsOf: "MTrk".utf8)
            append(UInt32(track.count))
            data.append(track)
        }
        return data
    }
}
