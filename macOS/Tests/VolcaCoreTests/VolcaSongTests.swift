import AVFoundation
import XCTest
@testable import VolcaCore

final class VolcaSongTests: XCTestCase {
    private let bpm = 137

    private func temporaryFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return folder
    }

    private func tone(_ slot: Int, frames: Int = 9000) throws -> VolcaSample {
        let pcm = (0..<frames).flatMap { frame -> [UInt8] in
            let bits = UInt16(bitPattern: Int16(12000 * sin(2 * .pi * Double(frame) / Double(23 + slot * 7))))
            return [UInt8(truncatingIfNeeded: bits), UInt8(bits >> 8)]
        }
        return try VolcaSample(id: slot, header: .init(name: "Tone \(slot)", frameCount: frames), pcm: pcm)
    }

    /// Hits are part: steps; samples are part: slot, slot 0 unless given.
    private func pattern(_ id: Int, steps: Int, hits: [Int: [Int]] = [:], samples: [Int: Int] = [:], reverb: Set<Int> = [],
                         muted: Set<Int> = [], delay: [Int: UInt8] = [:]) throws -> VolcaPattern {
        var raw = [UInt8](repeating: 0, count: 7936)
        raw.replaceSubrange(0..<4, with: "PTST".utf8)
        raw.replaceSubrange(7932..<7936, with: "PTED".utf8)
        let blank = try VolcaPattern(id: id, raw: raw)
        guard steps > 0 else { return blank }
        var edit = try PatternEdit(blankIn: blank, name: "Pattern \(id + 1)", stepCount: steps, sampleSlots: (0..<10).map { samples[$0] ?? 0 })
        for (part, list) in hits { for step in list { try edit.setHit(part: part, step: step, enabled: true) } }
        for part in reverb { try edit.setFlag(.reverb, part: part, enabled: true) }
        for part in muted { try edit.setFlag(.enabled, part: part, enabled: false) }
        for (part, value) in delay { try edit.setParameter(.triggerDelay, part: part, value: Int(value)) }
        return try edit.pattern()
    }

    private func library(_ patterns: [VolcaPattern]) throws -> VolcaLibrary {
        var all = try (0..<16).map { try pattern($0, steps: 16) }
        for pattern in patterns { all[pattern.id] = pattern }
        let samples = try (0..<200).map { $0 < 3 ? try tone($0) : try VolcaSample.empty(slot: $0) }
        return VolcaLibrary(samples: samples, patterns: all)
    }

    /// 0: rings past its end on parts 1 and 2. 1: part 1 keeps its sample, now with
    /// reverb; part 2 has another. 2: every step skipped.
    private func arrangement() throws -> (VolcaSong, VolcaLibrary) {
        let library = try library([
            pattern(0, steps: 3, hits: [0: [2], 1: [2], 2: [0]], samples: [2: 2]),
            pattern(1, steps: 5, hits: [2: [0, 4]], samples: [1: 1, 2: 2], reverb: [0]),
            pattern(2, steps: 0),
        ])
        let song = VolcaSong(name: "My/Song", tempo: bpm, sections: [
            .init(patternID: 0, repeats: 2), .init(patternID: 1), .init(patternID: 2), .init(patternID: 0),
        ])
        return (song, library)
    }

    private func mixer(_ song: VolcaSong, _ library: VolcaLibrary, from section: UUID? = nil, loops: Bool = false) throws -> PreviewMixer {
        var mixer = PreviewMixer()
        mixer.tempo = song.tempo
        mixer.reverbMix = 0.5
        mixer.loopPattern = loops
        mixer.selectPattern(try PatternPreviewPlan(song: song, patterns: library.patterns, samples: library.samples, startingAt: section))
        mixer.play()
        return mixer
    }

    private func frame(ofStep step: Int) -> Int { PreviewMixer.cycleFrameCount(activeSteps: step, tempo: bpm) }

    /// How the app moves a paused song when another section is selected.
    func testPausedSongMovesToASectionAndContinuesFromThere() throws {
        let library = try library([pattern(0, steps: 4, hits: [0: [0]], samples: [:], reverb: []),
                                   pattern(1, steps: 4, hits: [1: [0]], samples: [1: 1], reverb: [])])
        let song = VolcaSong(tempo: bpm, sections: [.init(patternID: 0, repeats: 2), .init(patternID: 1)])
        let target = song.sections[1].id
        var moved = try mixer(song, library)
        for _ in 0..<1000 { _ = moved.renderFrame() }
        moved.pause()
        moved.selectPattern(try PatternPreviewPlan(song: song, patterns: library.patterns, samples: library.samples, startingAt: target))
        moved.play()
        moved.pause()
        XCTAssertEqual(moved.playhead.state, .paused)
        XCTAssertEqual(moved.playhead.songPosition?.sectionID, target)
        moved.play()
        var direct = try mixer(song, library, from: target)
        for _ in 0..<5000 { XCTAssertTrue(moved.renderFrame() == direct.renderFrame()) }
    }

    func testSingleSectionSongRendersExactlyLikeItsPattern() throws {
        let library = try library([pattern(0, steps: 4, hits: [0: [0, 3], 1: [1]], samples: [1: 1], reverb: [1])])
        var song = try mixer(VolcaSong(tempo: bpm, sections: [.init(patternID: 0)]), library)
        var single = PreviewMixer()
        single.tempo = bpm
        single.reverbMix = 0.5
        single.loopPattern = false
        single.selectPattern(try PatternPreviewPlan(pattern: library.patterns[0], samples: library.samples))
        single.play()
        while single.playhead.state == .playing {
            let (a, b) = (song.renderUnclippedFrame(), single.renderUnclippedFrame())
            XCTAssertEqual(a.0, b.0)
            XCTAssertEqual(a.1, b.1)
        }
        XCTAssertEqual(song.playhead.state, .stopped)
    }

    func testTimelineFollowsSectionsRepeatsAndSkippedPatterns() throws {
        let (song, library) = try arrangement()
        let timeline = try SongTimeline(song, patterns: library.patterns)
        XCTAssertEqual(timeline.steps.count, 3 * 2 + 5 + 16 + 3)
        XCTAssertEqual(timeline.sectionStarts, [0, 6, 11, 27])
        XCTAssertEqual(timeline.steps[4].position, SongPosition(sectionID: song.sections[0].id, pass: 1, step: 1))
        XCTAssertEqual(timeline.cuts[3], 0, "A repeat never cuts")
        XCTAssertEqual(timeline.cuts[6], 1 << 1, "Only part 2 changes its sample")
        XCTAssertEqual(timeline.partName(2, samples: library.samples), "Part 03 - 002 Tone 2")
        XCTAssertThrowsError(try SongTimeline(VolcaSong(), patterns: library.patterns)) { XCTAssertEqual($0 as? VolcaSongError, .empty) }
    }

    func testSoundsRingAcrossSectionsUntilTheirSampleChanges() throws {
        for (part, rings) in [(0, true), (1, false)] {
            let (song, library) = try arrangement()
            let plan = try PatternPreviewPlan(song: song, patterns: library.patterns, samples: library.samples).isolatingPart(part)
            var mixer = PreviewMixer()
            mixer.tempo = bpm
            mixer.reverbMix = 0
            mixer.loopPattern = false
            mixer.selectPattern(plan)
            mixer.play()
            var peak = 0.0
            for index in 0..<frame(ofStep: 7) {
                let value = abs(mixer.renderUnclippedFrame().0)
                if index >= frame(ofStep: 6) { peak = max(peak, value) }
            }
            XCTAssertEqual(peak > 0.01, rings, "Part \(part + 1)")
        }
    }

    func testPlaybackStartsAtASectionAndLoopsFromTheTop() throws {
        let (song, library) = try arrangement()
        var mixer = try mixer(song, library, from: song.sections[3].id, loops: true)
        XCTAssertEqual(mixer.playhead.target, .song)
        XCTAssertEqual(mixer.playhead.songPosition?.sectionID, song.sections[3].id)
        for _ in 0..<(frame(ofStep: 30) - frame(ofStep: 27) + 2) { _ = mixer.renderFrame() }
        XCTAssertEqual(mixer.playhead.songPosition, SongPosition(sectionID: song.sections[0].id, pass: 0, step: 0))
    }

    func testEditingWhilePlayingKeepsThePosition() throws {
        let (song, library) = try arrangement()
        var mixer = try mixer(song, library)
        for _ in 0..<(frame(ofStep: 7) + 100) { _ = mixer.renderFrame() }
        let position = mixer.playhead.songPosition
        XCTAssertEqual(position, SongPosition(sectionID: song.sections[1].id, pass: 0, step: 1))
        var edited = song
        edited.sections[0].repeats = 1
        mixer.updateSong(try PatternPreviewPlan(song: edited, patterns: library.patterns, samples: library.samples))
        XCTAssertEqual(mixer.playhead.songPosition, position)
        edited.sections.remove(at: 1)
        mixer.updateSong(try PatternPreviewPlan(song: edited, patterns: library.patterns, samples: library.samples))
        XCTAssertEqual(mixer.playhead.songPosition, SongPosition(sectionID: song.sections[2].id, pass: 0, step: 0))
        XCTAssertEqual(mixer.playhead.state, .playing)
    }

    private func read(_ url: URL) throws -> [[Float]] {
        let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
        XCTAssertEqual(file.fileFormat.sampleRate, 48000)
        let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
        try file.read(into: buffer)
        return (0..<2).map { Array(UnsafeBufferPointer(start: buffer.floatChannelData![$0], count: Int(buffer.frameLength))) }
    }

    /// Part 1 is dry where it is hit and only meets the reverb by ringing into the next section.
    func testStemsAreAlignedAndSumToTheMix() async throws {
        let (song, library) = try arrangement()
        let folder = try temporaryFolder()
        let mixURL = folder.appendingPathComponent("mix.wav")
        let result = try SongExport.writeMix(song, library: library, reverbMix: 0.5, to: mixURL)
        XCTAssertEqual(result.frameCount, frame(ofStep: 30) + PreviewReverb.tailFrames)
        let mix = try read(mixURL)
        var progress: [Int] = []
        let stems = try await SongExport.writeStems(song, library: library, reverbMix: 0.5, in: folder) { progress.append($0.completed) }
        XCTAssertEqual(progress, Array(0...10))
        XCTAssertEqual(stems.directory.lastPathComponent, "My-Song - 137 BPM Stems")
        let files = try FileManager.default.contentsOfDirectory(at: stems.directory, includingPropertiesForKeys: nil)
        XCTAssertEqual(files.count, 10)
        var sums = [[Float]](repeating: [Float](repeating: 0, count: result.frameCount), count: 2)
        for file in files {
            let stem = try read(file)
            XCTAssertEqual(stem[0].count, result.frameCount)
            for channel in 0..<2 { for index in stem[channel].indices { sums[channel][index] += stem[channel][index] } }
        }
        for channel in 0..<2 {
            let error = zip(sums[channel], mix[channel]).map { abs(min(1, max(-1, $0)) - $1) }.max()!
            XCTAssertLessThan(error, 0.0001)
        }
        XCTAssertGreaterThan(mix[0].map(abs).max()!, 0.05)
    }

    func testCancelledStemsLeaveNothingBehind() async throws {
        let (song, library) = try arrangement()
        let folder = try temporaryFolder()
        let task = Task.detached {
            try await SongExport.writeStems(song, library: library, reverbMix: 0, in: folder) {
                if $0.completed == 2 { withUnsafeCurrentTask { $0?.cancel() } }
            }
        }
        do { _ = try await task.value; XCTFail("Expected cancellation") } catch is CancellationError {}
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), [])
    }

    /// Notes land on the song's own grid, and re-read with the app's MIDI importer.
    func testMIDISongAndPartsShareOneTimeline() async throws {
        let (song, library) = try arrangement()
        let folder = try temporaryFolder()
        let url = folder.appendingPathComponent("song.mid")
        try MIDIExport.writeSong(song, library: library, mapping: .drumRack, to: url)
        let data = try Data(contentsOf: url)
        for marker in ["1 - Pattern 01 Pattern 1", "2 - Pattern 02 Pattern 2", "4 - Pattern 01 Pattern 1"] {
            XCTAssertNotNil(data.range(of: Data(marker.utf8)), marker)
        }
        // Step ordinals: pattern 1 at 0 and 3 and 27, pattern 2 at 6.
        let expected: [(part: Int, steps: [Int])] = [(0, [2, 5, 29]), (1, [2, 5, 29]), (2, [0, 3, 6, 10, 27])]
        XCTAssertEqual(try starts(url), expected.flatMap { item in item.steps.map { [36 + item.part, $0 * 240] } }.sorted { ($0[1], $0[0]) < ($1[1], $1[0]) })
        let parts = try await MIDIExport.writeSongParts(song, library: library, mapping: .drumRack, in: folder)
        let files = try FileManager.default.contentsOfDirectory(at: parts.directory, includingPropertiesForKeys: nil).sorted { $0.lastPathComponent < $1.lastPathComponent }
        XCTAssertEqual(files.count, 10)
        XCTAssertEqual(files[2].lastPathComponent, "Part 03 - 002 Tone 2.mid")
        XCTAssertEqual(try starts(files[2]), expected[2].steps.map { [38, $0 * 240] })
        for file in files { XCTAssertEqual(try length(file), 30 * 0.25, accuracy: 0.001) }
    }

    /// A hit delayed by a whole step sounds at the start of the next section only when that section keeps its sample.
    func testMIDIDropsADelayedHitThatTheNextSectionCuts() throws {
        let library = try library([
            pattern(0, steps: 1, hits: [0: [0], 1: [0]], delay: [0: 127, 1: 127]),
            pattern(1, steps: 2, samples: [1: 1]),
        ])
        let url = try temporaryFolder().appendingPathComponent("song.mid")
        try MIDIExport.writeSong(VolcaSong(tempo: 120, sections: [.init(patternID: 0), .init(patternID: 1)]), library: library, mapping: .drumRack, to: url)
        XCTAssertEqual(try starts(url), [[36, 240]])
    }

    /// [note, tick at 960 per quarter] for every note on, read back by the system's own MIDI parser.
    private func starts(_ url: URL) throws -> [[Int]] {
        var found: [[Int]] = []
        try eachTrack(url) { track in
            var iterator: MusicEventIterator?
            NewMusicEventIterator(track, &iterator)
            defer { DisposeMusicEventIterator(iterator!) }
            var has: DarwinBoolean = false
            MusicEventIteratorHasCurrentEvent(iterator!, &has)
            while has.boolValue {
                var time = MusicTimeStamp(0), type = MusicEventType(0), size = UInt32(0)
                var data: UnsafeRawPointer?
                MusicEventIteratorGetEventInfo(iterator!, &time, &type, &data, &size)
                if type == kMusicEventType_MIDINoteMessage, let data {
                    found.append([Int(data.assumingMemoryBound(to: MIDINoteMessage.self).pointee.note), Int((time * 960).rounded())])
                }
                MusicEventIteratorNextEvent(iterator!)
                MusicEventIteratorHasCurrentEvent(iterator!, &has)
            }
        }
        return found.sorted { ($0[1], $0[0]) < ($1[1], $1[0]) }
    }

    /// The end-of-track position in quarter notes, from the last delta times in the file.
    private func length(_ url: URL) throws -> Double {
        let bytes = [UInt8](try Data(contentsOf: url))
        var index = 22, tick = 0
        func variable() -> Int {
            var value = 0
            while true { let byte = bytes[index]; index += 1; value = value << 7 | Int(byte & 127); if byte < 128 { return value } }
        }
        while index < bytes.count {
            tick += variable()
            let status = bytes[index]; index += 1
            if status == 0xFF { let type = bytes[index]; index += 1; index += variable(); if type == 0x2F { break } } else { index += 2 }
        }
        return Double(tick) / 960
    }

    private func eachTrack(_ url: URL, _ body: (MusicTrack) -> Void) throws {
        var sequence: MusicSequence?
        NewMusicSequence(&sequence)
        let value = try XCTUnwrap(sequence)
        defer { DisposeMusicSequence(value) }
        XCTAssertEqual(MusicSequenceFileLoad(value, url as CFURL, .midiType, []), noErr)
        var count: UInt32 = 0
        MusicSequenceGetTrackCount(value, &count)
        for index in 0..<count {
            var track: MusicTrack?
            MusicSequenceGetIndTrack(value, index, &track)
            if let track { body(track) }
        }
    }

    func testSongFilesRoundTripAndNoticeAnotherLibrary() throws {
        let (song, library) = try arrangement()
        let url = try temporaryFolder().appendingPathComponent("song.volcasong")
        try VolcaSongFile.write(song, library: library, libraryName: "Set", to: url)
        let contents = try VolcaSongFile.read(from: url)
        XCTAssertEqual(contents.song.name, song.name)
        XCTAssertEqual(contents.song.tempo, song.tempo)
        XCTAssertEqual(contents.song.sections.map { [$0.patternID, $0.repeats] }, song.sections.map { [$0.patternID, $0.repeats] })
        XCTAssertEqual(contents.renamedPatterns(in: library.patterns), [])
        var renamed = PatternEdit(library.patterns[1])
        try renamed.rename("Other")
        XCTAssertEqual(contents.renamedPatterns(in: try library.replacingPattern(renamed.pattern()).patterns), [1])

        // A rename keeps the library. Another one is named, even if all its patterns match.
        XCTAssertNil(contents.warning(for: try library.replacingPattern(renamed.pattern())))
        let twin = VolcaLibrary(samples: library.samples, patterns: library.patterns, libraryID: "0123456789AB")
        XCTAssertTrue(try XCTUnwrap(contents.warning(for: twin)).contains("“Set”"))

        let text = String(decoding: try Data(contentsOf: url), as: UTF8.self)
        for (from, to) in [("\"tempo\" : 137", "\"tempo\" : 20"), ("\"repeats\" : 2", "\"repeats\" : 0"),
                           ("\"version\" : 1", "\"version\" : 2"), ("volcasample-song", "other")] {
            XCTAssertTrue(text.contains(from))
            XCTAssertThrowsError(try VolcaSongFile.decode(Data(text.replacingOccurrences(of: from, with: to).utf8)))
        }
    }

    func testRandomSongNamesFitAndChangeBothWords() {
        XCTAssertEqual(Set(SongName.modifiers).count, SongName.modifiers.count)
        XCTAssertEqual(Set(SongName.nouns).count, SongName.nouns.count)
        var name = ""
        for _ in 0..<200 {
            let next = SongName.random(replacing: name)
            XCTAssertLessThanOrEqual(next.utf8.count, VolcaSong.maximumNameLength)
            XCTAssertEqual(next.split(separator: " ").count, 2)
            XCTAssertTrue(Set(next.split(separator: " ")).isDisjoint(with: name.split(separator: " ")))
            name = next
        }
    }

    func testSongsSavedUnderTheOldNameStillOpen() throws {
        let old = #"{"format":"volcadesk-song","version":1,"name":"Night","tempo":120,"sections":[{"pattern":2,"patternName":"A","repeats":3}]}"#
        let contents = try VolcaSongFile.decode(Data(old.utf8))
        XCTAssertEqual(contents.song.sections.map(\.patternID), [1])
        XCTAssertEqual(contents.song.sections.map(\.repeats), [3])
        XCTAssertTrue(try XCTUnwrap(contents.warning(for: .empty())).contains("pattern 02"))
        XCTAssertTrue(VolcaSongFile.isSong(URL(fileURLWithPath: "/a/Night.vdsong")))
        XCTAssertTrue(VolcaSongFile.isSong(URL(fileURLWithPath: "/a/Night.volcasong")))
        XCTAssertFalse(VolcaSongFile.isSong(URL(fileURLWithPath: "/a/Night.vlcspllib")))
    }
}
