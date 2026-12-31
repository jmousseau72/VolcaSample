import XCTest
@testable import VolcaCore

final class MIDIImportTests: XCTestCase {
    private func smf(format: UInt16 = 1, ppq: UInt16 = 96, tracks: [[UInt8]]) -> Data {
        var data = Data("MThd".utf8)
        func word(_ value: UInt16) { var word = value.bigEndian; withUnsafeBytes(of: &word) { data.append(contentsOf: $0) } }
        func dword(_ value: UInt32) { var word = value.bigEndian; withUnsafeBytes(of: &word) { data.append(contentsOf: $0) } }
        dword(6); word(format); word(UInt16(tracks.count)); word(ppq)
        for track in tracks {
            data.append(contentsOf: "MTrk".utf8)
            dword(UInt32(track.count))
            data.append(contentsOf: track)
        }
        return data
    }

    private func fixture() -> Data {
        // Nonmusical test triggers across two 16-step sections, including
        // a same-step collision, forward delay, pan, and an out-of-range pitch.
        let conductor: [UInt8] = [0, 0xff, 0x51, 3, 0x07, 0xa1, 0x20, 0x86, 0, 0xff, 0x2f, 0]
        let name = Array("Part 01 - 006 Test Kick".utf8)
        var first: [UInt8] = [0, 0xff, 3, UInt8(name.count)] + name
        first += [0, 0xb0, 10, 20, 0, 0x90, 60, 110, 12, 67, 80, 12, 67, 0, 3, 63, 90]
        // Tick 420: 393 delta (VLQ), then end at tick 768.
        first += [0x83, 0x09, 90, 100, 0x82, 0x5c, 0xff, 0x2f, 0]
        let secondName = Array("Part 02 - 027 Test Snare".utf8)
        let second: [UInt8] = [0, 0xff, 3, UInt8(secondName.count)] + secondName +
            [24, 0x91, 48, 100, 24, 0x81, 48, 0, 0x85, 0x50, 0xff, 0x2f, 0]
        return smf(tracks: [conductor, first, second])
    }

    private func pattern(id: Int, filter: UInt8 = 87) throws -> VolcaPattern {
        var raw = [UInt8](repeating: 0, count: 7936)
        raw.replaceSubrange(0..<4, with: "PTST".utf8)
        raw.replaceSubrange(4..<8, with: [0xb8, 0x33, 0xff, 0])
        raw.replaceSubrange(7932..<7936, with: "PTED".utf8)
        raw[8] = 255
        raw[9] = 255
        raw[50] = 0x91
        raw[7900] = 0x21
        for index in 0..<10 {
            let part = 128 + index * 768
            raw[part] = 6
            raw[part + 1] = 0x42
            raw[part + 2] = 16
            raw[part + 8] = 127
            raw[part + 9] = 0xa0 | 16 | 4 | 1
            raw[part + 10] = 127
            raw[part + 11] = 64
            raw[part + 12] = 192
            raw[part + 14] = 127
            raw[part + 15] = 64
            raw[part + 19] = 127
            raw[part + 20] = filter
            raw[part + 22] = 0x34
            raw[part + 48] = 200
            raw[part + 704] = 240
        }
        return try VolcaPattern(id: id, raw: raw)
    }

    private func samples() throws -> [VolcaSample] {
        try [(6, "Test Kick"), (27, "Test Snare")].map { slot, name in
            try VolcaSample(id: slot, header: .init(name: name, frameCount: 2), pcm: [1, 1, 2, 2])
        }
    }

    func testParsesRunningStatusTempoAndRejectsMalformedOrUnsupportedFiles() throws {
        let sequence = try MIDIImportSequence.parse(fixture(), name: "DAW Clip")
        XCTAssertEqual(sequence.ticksPerQuarter, 96)
        XCTAssertEqual(sequence.endTick, 768)
        XCTAssertEqual(sequence.initialTempo, 120)
        XCTAssertFalse(sequence.hasTempoChanges)
        XCTAssertEqual(sequence.notes.count, 5)
        XCTAssertEqual(sequence.notes[1].tick, 12)
        XCTAssertEqual(sequence.notes[2].pan, 20)
        XCTAssertEqual(sequence.notes[3].tick, 420)
        XCTAssertEqual(sequence.trackNames[1], "Part 01 - 006 Test Kick")
        let oneTrack = smf(format: 0, tracks: [[0, 0xf0, 2, 1, 0xf7, 0, 0x99, 36, 80, 96, 0xff, 0x2f, 0]])
        XCTAssertEqual(try MIDIImportSequence.parse(oneTrack).notes.count, 1)
        XCTAssertThrowsError(try MIDIImportSequence.parse(smf(format: 2, tracks: [[0, 0xff, 0x2f, 0]])))
        XCTAssertThrowsError(try MIDIImportSequence.parse(smf(format: 0, ppq: 0xe728, tracks: [[0, 0xff, 0x2f, 0]])))
        XCTAssertThrowsError(try MIDIImportSequence.parse(smf(format: 0, tracks: [[0x80, 0x80, 0x80, 0x80, 0, 0xff, 0x2f, 0]])))
        for count in 0..<fixture().count {
            XCTAssertThrowsError(try MIDIImportSequence.parse(Data(fixture().prefix(count))), "Accepted truncated MIDI at \(count) bytes")
        }
    }

    func testMultiSectionImportEncodesMotionAndPreservesReservedBytes() throws {
        let sequence = try MIDIImportSequence.parse(fixture(), name: "DAW Clip")
        let grid = MIDIPatternImport(sequence: sequence, mapping: .samplerTracks, timing: .preserve)
        XCTAssertEqual(grid.sectionCount, 2)
        let original = try pattern(id: 14)
        let nextOriginal = try pattern(id: 15, filter: 12)
        let samples = try samples()
        let assignments = grid.defaultAssignments(template: original, samples: samples, sections: 0..<2)
        XCTAssertEqual(assignments[0].sampleSlot, 6)
        XCTAssertEqual(assignments[1].sampleSlot, 27)
        let converted = try grid.convert(sections: 0..<2, targets: [original, nextOriginal], assignments: assignments, samples: samples)
        XCTAssertEqual(converted.summary.hits, 4)
        XCTAssertEqual(converted.summary.merged, 1)
        XCTAssertEqual(converted.summary.delayed, 2)
        XCTAssertEqual(converted.summary.pitchClamped, 1)
        XCTAssertEqual(converted.summary.unmapped, 0)
        XCTAssertEqual(converted.patterns.map(\.name), ["DAW Clip 1", "DAW Clip 2"])
        let first = converted.patterns[0], second = converted.patterns[1]
        XCTAssertEqual(first.tracks[0].steps, 3)
        XCTAssertEqual(first.tracks[1].steps, 2)
        XCTAssertEqual(second.tracks[0].steps, 2)
        XCTAssertEqual(first.activeSteps, 0xffff)
        XCTAssertEqual(second.activeSteps, 0xffff)
        XCTAssertEqual(Array(first.raw[(128 + 64)..<(128 + 68)]), [238, 238, 238, 238])
        XCTAssertEqual(Array(first.raw[(128 + 68)..<(128 + 72)]), [218, 218, 218, 218])
        XCTAssertEqual(Array(first.raw[(128 + 196)..<(128 + 200)]), [67, 67, 67, 67])
        XCTAssertEqual(Array(second.raw[(128 + 196)..<(128 + 200)]), [88, 88, 88, 88])
        XCTAssertEqual(first.raw[128 + 48], 128)
        XCTAssertEqual(first.raw[128 + 49], 144)
        XCTAssertEqual(second.raw[128 + 49], 192)
        XCTAssertEqual(first.raw[128 + 128], 148)
        XCTAssertEqual(first.raw[128 + 704], 0)
        XCTAssertEqual(second.raw[128 + 20], 87)
        XCTAssertEqual(first.raw[128 + 9], original.raw[128 + 9])
        for (target, result) in zip([original, nextOriginal], converted.patterns) {
            XCTAssertEqual(result.raw[0..<8], target.raw[0..<8])
            XCTAssertEqual(result.raw[10..<16], target.raw[10..<16])
            XCTAssertEqual(result.raw[48..<128], target.raw[48..<128])
            XCTAssertEqual(result.raw[7808..<7936], target.raw[7808..<7936])
            for part in 0..<10 {
                let offset = 128 + part * 768
                XCTAssertEqual(result.raw[offset + 1], target.raw[offset + 1])
                XCTAssertEqual(result.raw[(offset + 4)..<(offset + 9)], target.raw[(offset + 4)..<(offset + 9)])
                XCTAssertEqual(result.raw[(offset + 22)..<(offset + 48)], target.raw[(offset + 22)..<(offset + 48)])
            }
        }
        XCTAssertEqual(original.raw[128 + 704], 240)
        XCTAssertEqual(try PatternPreviewPlan(pattern: first, samples: samples).activeSteps.count, 16)
    }

    func testDrumMappingQuantizationAndExplicitMappingErrors() throws {
        let midi = smf(format: 0, tracks: [[0, 0x99, 36, 80, 13, 38, 90, 83, 0xff, 0x2f, 0]])
        let sequence = try MIDIImportSequence.parse(midi)
        XCTAssertEqual(MIDIPatternImport.suggestedMapping(for: sequence), .drumNotes)
        let grid = MIDIPatternImport(sequence: sequence, mapping: .drumNotes, timing: .quantize)
        let target = try pattern(id: 0)
        let samples = try samples()
        var assignments = grid.defaultAssignments(template: target, samples: samples, sections: 0..<1)
        XCTAssertEqual(assignments[0].lane?.note, 36)
        XCTAssertEqual(assignments[2].lane?.note, 38)
        assignments[2].sampleSlot = 27
        let result = try grid.convert(sections: 0..<1, targets: [target], assignments: assignments, samples: samples)
        XCTAssertEqual(result.patterns[0].activeSteps, 15)
        XCTAssertEqual(result.patterns[0].tracks[2].steps, 2)
        XCTAssertEqual(result.summary.timingAdjusted, 1)
        XCTAssertEqual(result.summary.delayed, 0)
        XCTAssertEqual(result.patterns[0].raw[128 + 12], 192)
        assignments[2].sampleSlot = nil
        XCTAssertThrowsError(try grid.convert(sections: 0..<1, targets: [target], assignments: assignments, samples: samples)) {
            XCTAssertEqual($0 as? MIDIImportError, .missingSample(2))
        }
        assignments[2].lane = assignments[0].lane
        XCTAssertThrowsError(try grid.convert(sections: 0..<1, targets: [target], assignments: assignments, samples: samples)) {
            XCTAssertEqual($0 as? MIDIImportError, .duplicateLane)
        }
    }

    @MainActor
    func testImportedPatternsTransferThroughVerifiedSysExWriter() async throws {
        let first = try pattern(id: 14), second = try pattern(id: 15)
        let samples = try samples()
        let grid = MIDIPatternImport(sequence: try MIDIImportSequence.parse(fixture()), mapping: .samplerTracks, timing: .preserve)
        let mapped = grid.defaultAssignments(template: first, samples: samples, sections: 0..<2)
        let desired = try grid.convert(sections: 0..<2, targets: [first, second], assignments: mapped, samples: samples).patterns
        let originals = [first.id: first, second.id: second]
        var device = originals
        var written: [Int] = [], verified: [VolcaPattern] = []
        try await VolcaPatternWriter.transfer(channel: 0, desired: desired, originals: originals, query: { request in
            try VolcaWriteRequest(channel: 0, pattern: XCTUnwrap(device[request.index])).bytes
        }, send: { request in
            let target = try XCTUnwrap(desired.first { $0.id == request.index })
            let read = try VolcaReadRequest(channel: 0, command: .pattern, index: request.index, byteCount: 7936)
            let data = try read.decode(request.bytes)
            XCTAssertEqual(data, target.raw)
            device[request.index] = try VolcaPattern(id: request.index, raw: data)
            written.append(request.index)
            return [0xf0, 0x42, 0x30, 0, 1, 0x2d, 0x23, 0xf7]
        }, shouldStop: { false }, progress: { _ in }, starting: { _ in }, verified: { verified.append($0) })
        XCTAssertEqual(written, [14, 15])
        XCTAssertEqual(verified, desired)
        XCTAssertEqual(device[14], desired[0])
        XCTAssertEqual(device[15], desired[1])
    }
}
