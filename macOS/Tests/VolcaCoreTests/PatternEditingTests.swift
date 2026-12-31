import XCTest
@testable import VolcaCore

final class PatternEditingTests: XCTestCase {
    private func pattern(_ id: Int, name: String = "Original") throws -> VolcaPattern {
        var raw = [UInt8](repeating: 0, count: 7936)
        raw.replaceSubrange(0..<4, with: "PTST".utf8)
        raw.replaceSubrange(7932..<7936, with: "PTED".utf8)
        raw.replaceSubrange(16..<16 + name.utf8.count, with: name.utf8)
        raw[4] = 0xb8
        raw[8] = 255
        raw[9] = 255
        raw[50] = 0x91 // reserved sequence metadata must survive edits
        for part in 0..<10 {
            let offset = 128 + part * 768
            raw[offset] = UInt8(part)
            raw[offset + 2] = 1
            raw[offset + 8] = 127
            raw[offset + 9] = 0b10110001 // upper/reserved bits and motion
            raw[offset + 10] = 0xD0
            raw[offset + 11] = 64
            raw[offset + 12] = 192
            raw[offset + 14] = 127
            raw[offset + 19] = 127
            raw[offset + 48] = 200
            raw[offset + 64] = 205
            raw[offset + 767] = 236
        }
        return try VolcaPattern(id: id, raw: raw)
    }

    func testStepMuteSampleAndParameterEditsOnlyChangeDocumentedBytes() throws {
        let original = try pattern(15)
        var edit = PatternEdit(original)
        let part = 3
        let offset = 128 + part * 768
        try edit.rename("Edited & <Test>")
        try edit.setActiveStep(9, enabled: false)
        try edit.setHit(part: part, step: 10, enabled: true)
        try edit.setSample(part: part, slot: 150)
        try edit.setFlag(.enabled, part: part, enabled: false)
        try edit.setFlag(.reverse, part: part, enabled: true)
        try edit.setParameter(.level, part: part, value: 88)
        try edit.setParameter(.pan, part: part, value: -12)
        try edit.setSpeedMode(.chromatic, part: part)
        try edit.setParameter(.speed, part: part, value: 7)
        let updated = try edit.pattern()
        XCTAssertEqual(updated.name, "Edited & <Test>")
        XCTAssertFalse(updated.isStepActive(9))
        XCTAssertTrue(updated.tracks[part].hasHit(at: 10))
        XCTAssertEqual(updated.tracks[part].sampleIndex, 150)
        XCTAssertFalse(updated.tracks[part].enabled)
        XCTAssertEqual(updated.raw[offset + 9], 0b10101001)
        XCTAssertEqual(updated.raw[offset + 10], 0x80 | 88)
        XCTAssertEqual(updated.raw[offset + 11], 52)
        XCTAssertEqual(updated.raw[offset + 12], 71)
        let allowed = Set(16..<48).union([9, offset, offset + 3, offset + 9, offset + 10, offset + 11, offset + 12])
        for index in original.raw.indices where !allowed.contains(index) {
            XCTAssertEqual(updated.raw[index], original.raw[index], "Unexpected byte change at \(index)")
        }
        XCTAssertThrowsError(try edit.setHit(part: 10, step: 0, enabled: true))
        XCTAssertThrowsError(try edit.setActiveStep(16, enabled: true))
        XCTAssertThrowsError(try edit.setSample(part: 0, slot: 200))
        XCTAssertThrowsError(try edit.setParameter(.speed, part: part, value: 25))
        XCTAssertThrowsError(try edit.rename(String(repeating: "a", count: 33)))
    }

    func testClearHitsPreservesSampleAssignmentsAndMotion() throws {
        let original = try pattern(0)
        var edit = PatternEdit(original)
        edit.clearHits()
        let updated = try edit.pattern()
        XCTAssertEqual(updated.hitCount, 0)
        XCTAssertEqual(updated.activeSteps, original.activeSteps)
        XCTAssertEqual(updated.tracks.map(\.sampleIndex), original.tracks.map(\.sampleIndex))
        for part in 0..<10 {
            let offset = 128 + part * 768
            XCTAssertEqual(updated.raw[(offset + 4)..<(offset + 768)], original.raw[(offset + 4)..<(offset + 768)])
        }
    }

    func testNewPatternResetsEverySoundAndStepWhilePreservingReservedBytes() throws {
        var raw = try pattern(7).raw
        raw[8] = 0
        raw[9] = 0
        for part in 0..<10 {
            let offset = 128 + part * 768
            raw[offset + 9] = 0xaf // muted, with loop, reverse, reverb and motion enabled
            raw[offset + 22] = 0x91
        }
        let original = try VolcaPattern(id: 7, raw: raw)
        let slots = [150, 19, 12, 10, 80, 99, 104, 90, 40, 30]
        let draft = try PatternEdit(blankIn: original, name: "Fresh", stepCount: 7, sampleSlots: slots)
        let result = try draft.pattern()
        XCTAssertEqual(result.id, original.id)
        XCTAssertEqual(result.name, "Fresh")
        XCTAssertEqual(result.hitCount, 0)
        XCTAssertEqual(result.activeSteps, 0x007f)
        XCTAssertEqual(result.tracks.map(\.sampleIndex), slots)
        XCTAssertTrue(result.tracks.allSatisfy(\.enabled))
        var preserved = Set(original.raw.indices).subtracting(8..<10).subtracting(16..<48)
        for part in 0..<10 {
            let offset = 128 + part * 768
            XCTAssertEqual(result.raw[offset + 9], 0xb0)
            XCTAssertEqual(draft.speedMode(part: part), .chromatic)
            XCTAssertEqual(PatternParameter.allCases.map { draft.parameter($0, part: part) },
                           [127, 0, 0, 0, 127, 0, 0, 127, 0, 127, 127, 0])
            XCTAssertTrue(result.raw[(offset + 48)..<(offset + 768)].allSatisfy { $0 == 0 })
            preserved.subtract([offset, offset + 2, offset + 3])
            preserved.subtract((offset + 9)..<(offset + 22))
            preserved.subtract((offset + 48)..<(offset + 768))
        }
        for index in preserved {
            XCTAssertEqual(result.raw[index], original.raw[index], "Unexpected reserved byte change at \(index)")
        }
        let request = try VolcaWriteRequest(channel: 0, pattern: result)
        let readback = try VolcaReadRequest(channel: 0, command: .pattern, index: result.id, byteCount: result.raw.count)
        XCTAssertEqual(try readback.decode(request.bytes), result.raw)
        XCTAssertThrowsError(try PatternEdit(blankIn: original, name: "Fresh", stepCount: 0, sampleSlots: slots))
        XCTAssertThrowsError(try PatternEdit(blankIn: original, name: "Fresh", stepCount: 17, sampleSlots: slots))
        XCTAssertThrowsError(try PatternEdit(blankIn: original, name: "Fresh", stepCount: 16, sampleSlots: [0]))
        XCTAssertThrowsError(try PatternEdit(blankIn: original, name: "Fresh", stepCount: 16, sampleSlots: Array(repeating: 200, count: 10)))
    }

    func testNewPatternInitialAssignmentsUseOnlyAvailableSlotsWhenPossible() {
        let factory = [0, 18, 31, 63, 72, 87, 102, 140, 38, 50]
        XCTAssertEqual(PatternEdit.initialSampleSlots(availableSlots: []), factory)
        XCTAssertEqual(PatternEdit.initialSampleSlots(availableSlots: Array(0..<200)), factory)
        let available = [0, 1, 2, 3, 4, 5, 6, 7, 8, 18]
        let assigned = PatternEdit.initialSampleSlots(availableSlots: available)
        XCTAssertEqual(assigned[0], 0)
        XCTAssertEqual(assigned[1], 18)
        XCTAssertEqual(Set(assigned), Set(available))
        XCTAssertEqual(PatternEdit.initialSampleSlots(availableSlots: [150]), Array(repeating: 150, count: 10))
    }

    func testPitchIntensityEditorUsesBipolarValuesAndPreservesHighBit() throws {
        var bytes = try pattern(0).raw
        bytes[128 + 15] = 192
        var edit = PatternEdit(try VolcaPattern(id: 0, raw: bytes))
        XCTAssertEqual(edit.parameterRange(.pitchEnvelope, part: 0), -64...63)
        XCTAssertEqual(edit.parameter(.pitchEnvelope, part: 0), 0)
        try edit.setParameter(.pitchEnvelope, part: 0, value: 16)
        XCTAssertEqual(try edit.pattern().raw[128 + 15], 208)
        try edit.setParameter(.pitchEnvelope, part: 0, value: -64)
        XCTAssertEqual(try edit.pattern().raw[128 + 15], 128)
        XCTAssertThrowsError(try edit.setParameter(.pitchEnvelope, part: 0, value: 64))
    }

    func testPatternDumpUsesCorrectKORGAddressAndPacking() throws {
        let original = try pattern(15)
        let write = try VolcaWriteRequest(channel: 3, pattern: original)
        XCTAssertEqual(write.command, .pattern)
        XCTAssertEqual(write.bytes.count, 9079)
        XCTAssertEqual(Array(write.bytes.prefix(8)), [0xF0, 0x42, 0x33, 0, 1, 0x2D, 0x4D, 15])
        let read = try VolcaReadRequest(channel: 3, command: .pattern, index: 15, byteCount: 7936)
        XCTAssertEqual(try read.decode(write.bytes), original.raw)
        XCTAssertNoThrow(try write.validate([0xF0, 0x42, 0x33, 0, 1, 0x2D, 0x23, 0xF7]))
        XCTAssertThrowsError(try write.validate([0xF0, 0x42, 0x33, 0, 1, 0x2D, 0x24, 0xF7]))
    }

    @MainActor
    func testPatternTransferVerifiesExactReadbackEvenWhenFinalACKIsLost() async throws {
        let original = try pattern(8)
        var draft = PatternEdit(original)
        try draft.setHit(part: 2, step: 5, enabled: true)
        let desired = try draft.pattern()
        var actual = original
        var sent = 0
        var verified: [VolcaPattern] = []
        try await VolcaPatternWriter.transfer(channel: 0, desired: [desired], originals: [8: original], query: { request in
            XCTAssertEqual(request.index, 8)
            XCTAssertEqual(request.command, .pattern)
            return try VolcaWriteRequest(channel: request.channel, pattern: actual).bytes
        }, send: { request in
            sent += 1
            XCTAssertEqual(request.command, .pattern)
            actual = desired
            throw VolcaWriteError.acknowledgementTimeout(slot: 8, command: .pattern)
        }, shouldStop: { false }, progress: { _ in }, starting: { XCTAssertEqual($0, 8) }, verified: { verified.append($0) })
        XCTAssertEqual(sent, 1)
        XCTAssertEqual(verified, [desired])
    }

    @MainActor
    func testPatternConflictPreflightPreventsAllWrites() async throws {
        let first = try pattern(0, name: "First")
        let second = try pattern(1, name: "Second")
        let external = try pattern(1, name: "Externally edited")
        let targets = [try pattern(0, name: "New first"), try pattern(1, name: "New second")]
        do {
            try await VolcaPatternWriter.transfer(channel: 0, desired: targets, originals: [0: first, 1: second], query: { request in
                try VolcaWriteRequest(channel: 0, pattern: request.index == 0 ? first : external).bytes
            }, send: { _ in XCTFail("Preflight must prevent every write"); return [] }, shouldStop: { false }, progress: { _ in }, starting: { _ in XCTFail() }, verified: { _ in XCTFail() })
            XCTFail("Expected pattern conflict")
        } catch PatternEditError.conflict(let index) { XCTAssertEqual(index, 1) }
    }

    @MainActor
    func testAlreadyMatchingPatternNeedsNoRewrite() async throws {
        let desired = try pattern(6, name: "Already stored")
        var verified = false
        try await VolcaPatternWriter.transfer(channel: 0, desired: [desired], originals: [:], query: { _ in
            try VolcaWriteRequest(channel: 0, pattern: desired).bytes
        }, send: { _ in XCTFail("Identical pattern must not be rewritten"); return [] }, shouldStop: { false }, progress: { _ in }, starting: { _ in XCTFail() }, verified: { result in
            XCTAssertEqual(result, desired)
            verified = true
        })
        XCTAssertTrue(verified)
    }

    func testClearingOneRowKeepsTheOthers() throws {
        var edit = PatternEdit(try VolcaLibrary.empty().patterns[0])
        for part in 0..<10 { try edit.setHit(part: part, step: part, enabled: true) }
        try edit.clearHits(part: 4)
        let pattern = try edit.pattern()
        XCTAssertEqual(pattern.tracks.map { $0.steps != 0 }, (0..<10).map { $0 != 4 })
        XCTAssertThrowsError(try edit.clearHits(part: 10))
    }

    func testHitLevelUsesTheStepThenThePart() throws {
        var edit = PatternEdit(try VolcaLibrary.empty().patterns[0])
        try edit.setParameter(.level, part: 2, value: 90)
        try edit.setStepMotion(.level, part: 2, step: 5, value: 33)
        let pattern = try edit.pattern()
        XCTAssertEqual(pattern.level(part: 2, step: 4), 90)
        XCTAssertEqual(pattern.level(part: 2, step: 5), 33)
        XCTAssertEqual(pattern.level(part: 3, step: 5), 127)
    }

    func testPastingReplacesThePatternButKeepsReservedBytes() throws {
        let blank = try VolcaLibrary.empty().patterns
        var edit = PatternEdit(blank[2])
        try edit.rename("Source")
        try edit.setActiveStep(15, enabled: false)
        for part in 0..<10 {
            try edit.setSample(part: part, slot: 100 + part)
            try edit.setHit(part: part, step: part, enabled: true)
            try edit.setParameter(.pan, part: part, value: part - 20)
            try edit.setFlag(.reverb, part: part, enabled: true)
            try edit.setStepMotion(.level, part: part, step: part, value: 40 + part)
        }
        let source = try edit.pattern()
        var raw = blank[9].raw
        let reserved = [50, 128 + 1, 128 + 4, 128 + 22, 128 + 47]
        for index in reserved { raw[index] = 0x5a }
        raw[128 + 9] |= 0xe0
        var target = PatternEdit(try VolcaPattern(id: 9, raw: raw))
        target.paste(source)
        let pasted = try target.pattern()
        XCTAssertEqual(pasted.id, 9)
        XCTAssertEqual(pasted.name, "Source")
        XCTAssertEqual(pasted.activeSteps, source.activeSteps)
        XCTAssertEqual(pasted.tracks, source.tracks)
        for part in 0..<10 {
            XCTAssertEqual(target.parameter(.pan, part: part), part - 20)
            XCTAssertTrue(target.flag(.reverb, part: part))
            XCTAssertEqual(pasted.level(part: part, step: part), 40 + part)
        }
        for index in reserved { XCTAssertEqual(pasted.raw[index], 0x5a) }
        XCTAssertEqual(pasted.raw[128 + 9] & 0xe0, 0xe0)
        // Nothing else differs from the source.
        let changed = pasted.raw.indices.filter { pasted.raw[$0] != source.raw[$0] }
        XCTAssertTrue(Set(changed).isSubset(of: Set(reserved + [128 + 9])))
    }

    func testClearingARowOrAllResetsEditsButKeepsSamples() throws {
        let blank = try VolcaLibrary.empty().patterns[0]
        var edit = PatternEdit(blank)
        for part in [2, 5] {
            try edit.setSample(part: part, slot: 100 + part)
            try edit.setHit(part: part, step: 3, enabled: true)
            try edit.setParameter(.level, part: part, value: 40)
            try edit.setSpeedMode(.continuous, part: part)
            try edit.setFlag(.reverb, part: part, enabled: true)
            try edit.setFlag(.enabled, part: part, enabled: false)
            try edit.setStepMotion(.pan, part: part, step: 3, value: 20)
        }
        try edit.setActiveStep(7, enabled: false)
        try edit.rename("Mine")
        let edited = edit

        var expected = PatternEdit(blank)
        try expected.rename("Mine")
        try expected.setSample(part: 2, slot: 102)
        try expected.setSample(part: 5, slot: 105)

        try edit.reset(part: 2)
        XCTAssertEqual(Array(edit.raw[(128 + 2 * 768)..<(128 + 3 * 768)]), Array(expected.raw[(128 + 2 * 768)..<(128 + 3 * 768)]))
        XCTAssertEqual(Array(edit.raw[(128 + 3 * 768)...]), Array(edited.raw[(128 + 3 * 768)...]))
        XCTAssertFalse(try edit.pattern().isStepActive(7))
        edit.reset()
        XCTAssertEqual(edit.raw, expected.raw)
        XCTAssertThrowsError(try edit.reset(part: 10))
    }
}
