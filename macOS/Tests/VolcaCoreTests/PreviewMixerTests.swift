import XCTest
@testable import VolcaCore

final class PreviewMixerTests: XCTestCase {
    private func sample(id: Int = 0, values: [Int16], level: UInt16 = 65535, speed: UInt16 = 16384) throws -> VolcaSample {
        var header = [UInt8](repeating: 0, count: 32)
        let frames = UInt32(values.count)
        for offset in 0..<4 { header[24 + offset] = UInt8(truncatingIfNeeded: frames >> (offset * 8)) }
        header[28] = UInt8(truncatingIfNeeded: level)
        header[29] = UInt8(level >> 8)
        header[30] = UInt8(truncatingIfNeeded: speed)
        header[31] = UInt8(speed >> 8)
        let pcm = values.flatMap { value -> [UInt8] in
            let word = UInt16(bitPattern: value)
            return [UInt8(truncatingIfNeeded: word), UInt8(word >> 8)]
        }
        return try VolcaSample(id: id, header: VolcaSampleHeader(bytes: header), pcm: pcm)
    }

    private func pattern(active: UInt16 = 0xffff, configure: (inout [UInt8]) -> Void) throws -> VolcaPattern {
        var raw = [UInt8](repeating: 0, count: 7936)
        raw.replaceSubrange(0..<4, with: "PTST".utf8)
        raw.replaceSubrange(7932..<7936, with: "PTED".utf8)
        raw[8] = UInt8(truncatingIfNeeded: active)
        raw[9] = UInt8(active >> 8)
        for part in 0..<10 {
            let offset = 128 + part * 768
            raw[offset + 9] = 16
            raw[offset + 10] = 127
            raw[offset + 11] = 64
            raw[offset + 12] = 64
            raw[offset + 14] = 127
            raw[offset + 15] = 64 // neutral pitch envelope
            raw[offset + 17] = 127
            raw[offset + 19] = 127
            raw[offset + 20] = 127 // fully open hi-cut
        }
        configure(&raw)
        return try VolcaPattern(id: 0, raw: raw)
    }

    func testSampleAuditionSpeedLevelPauseAndEnd() throws {
        let sample = try sample(values: [0, 16384, 16384, 16384], level: 32768, speed: 32768)
        var mixer = PreviewMixer()
        try mixer.selectSample(sample)
        XCTAssertTrue(mixer.play())
        XCTAssertEqual(mixer.renderFrame().0, 0)
        XCTAssertEqual(mixer.renderFrame().0, Float(0.5 * 32768 / 65535), accuracy: 0.0001)
        mixer.pause()
        let paused = mixer.playhead
        XCTAssertEqual(paused.state, .paused)
        XCTAssertEqual(mixer.renderFrame().0, 0)
        XCTAssertEqual(mixer.playhead, paused)
        XCTAssertTrue(mixer.play())
        _ = mixer.renderFrame()
        _ = mixer.renderFrame()
        XCTAssertEqual(mixer.playhead.state, .stopped)
        XCTAssertEqual(mixer.playhead.fraction, 1)
        XCTAssertTrue(mixer.play())
        XCTAssertEqual(mixer.renderFrame().0, 0)
        mixer.stop()
        XCTAssertEqual(mixer.playhead.fraction, 0)
    }

    func testPatternSkipsDisabledStepsAndHasIndependentPanAndMute() throws {
        let sample = try sample(values: [16384, 16384, 16384])
        // Only steps 1 and 4 are active. Part 1 hits step 2 (skipped) and step 4.
        // Part 2 has an inaudible muted hit at step 1.
        let pattern = try pattern(active: 0b1001) { raw in
            raw[128 + 2] = 0b1010
            raw[128 + 11] = 0
            raw[896 + 2] = 1
            raw[896 + 9] = 0
        }
        var mixer = PreviewMixer()
        mixer.selectPattern(try PatternPreviewPlan(pattern: pattern, samples: [sample]))
        mixer.loopPattern = false
        mixer.play()
        XCTAssertEqual(mixer.playhead.duration, 0.25, accuracy: 0.0001)
        for _ in 0..<6000 { XCTAssertEqual(mixer.renderFrame().0, 0) }
        XCTAssertEqual(mixer.playhead.step, 3)
        let hit = mixer.renderFrame()
        XCTAssertEqual(hit.0, 0.24, accuracy: 0.0001)
        XCTAssertEqual(hit.1, 0, accuracy: 0.0001)
        for _ in 1..<6000 { _ = mixer.renderFrame() }
        XCTAssertEqual(mixer.playhead.state, .stopped)
        XCTAssertEqual(mixer.playhead.step, nil)
    }

    func testPatternLoopReverseMotionAndDelay() throws {
        let sample = try sample(values: [16384, -32768])
        let pattern = try pattern(active: 1) { raw in
            raw[128 + 2] = 1
            raw[128 + 9] = 16 | 8 | 2 | 1 // enabled, reverse, loop and motion
            raw[128 + 10] = 0
            raw[128 + 64] = 127 // motion level for step 1 overrides zero
            raw[128 + 48] = 1 // trigger delay = 47 audio frames at 120 BPM
        }
        var mixer = PreviewMixer()
        mixer.selectPattern(try PatternPreviewPlan(pattern: pattern, samples: [sample]))
        mixer.play()
        for _ in 0..<47 { XCTAssertEqual(mixer.renderFrame().0, 0) }
        XCTAssertEqual(mixer.renderFrame().0, -0.48, accuracy: 0.0001)
        for _ in 48..<6000 { _ = mixer.renderFrame() }
        XCTAssertEqual(mixer.playhead.state, .playing)
        XCTAssertEqual(mixer.playhead.step, 0)
        XCTAssertEqual(mixer.playhead.fraction, 0, accuracy: 0.0001)
        // Retrigger restarts delay at the cycle boundary, rather than accumulating voices.
        XCTAssertEqual(mixer.renderFrame().0, 0)
    }

    func testPatternPreviewChecksRequiredSamplesAndActiveSteps() throws {
        let sample = try sample(values: [16384])
        let unavailable = VolcaSample(id: 0, header: sample.header)
        let pattern = try pattern(active: 1) { $0[128 + 2] = 1 }
        XCTAssertThrowsError(try PatternPreviewPlan(pattern: pattern, samples: [unavailable])) { error in
            XCTAssertEqual(error as? PreviewError, .missingSample(0))
        }
        let empty = try self.pattern(active: 0) { _ in }
        XCTAssertThrowsError(try PatternPreviewPlan(pattern: empty, samples: [sample])) { error in
            XCTAssertEqual(error as? PreviewError, .noActiveSteps)
        }
    }

    func testUnclippedStemContributionsRetainHeadroom() throws {
        let source = try sample(values: [32767])
        let sequence = try pattern(active: 1) { raw in
            for part in 0..<3 { raw[128 + part * 768 + 2] = 1 }
        }
        let plan = try PatternPreviewPlan(pattern: sequence, samples: [source])
        var full = PreviewMixer()
        full.selectPattern(plan)
        full.play()
        let expected = full.renderUnclippedFrame().0
        XCTAssertGreaterThan(expected, 1)
        full.stop()
        full.play()
        XCTAssertEqual(full.renderFrame().0, 1)
        var summed = 0.0
        for part in 0..<10 {
            var isolated = PreviewMixer()
            isolated.selectPattern(plan.isolatingPart(part))
            isolated.play()
            summed += isolated.renderUnclippedFrame().0
        }
        XCTAssertEqual(summed, expected, accuracy: 0.0000001)
    }

    func testQueuedPatternStartsWhenThePlayingOneEnds() throws {
        let samples = [try sample(id: 0, values: [16384, 16384]), try sample(id: 1, values: [-16384, -16384])]
        // Parts 1 and 2 loop, so they ring until something stops them. One step lasts 6,000 frames.
        let first = try pattern(active: 0b11) { raw in
            for part in 0..<2 { raw[128 + part * 768 + 2] = 1; raw[128 + part * 768 + 9] = 16 | 2 }
        }
        let raw = try pattern(active: 0b10) { raw in
            raw[128] = 1 // part 1 changes to the other sample, and has no hit here
            raw[128 + 768 * 2] = 1
            raw[128 + 768 * 2 + 2] = 0b10
            raw[128 + 768 * 2 + 9] = 16 | 2
        }.raw
        let second = try PatternPreviewPlan(pattern: VolcaPattern(id: 1, raw: raw), samples: samples)
        let firstPlan = try PatternPreviewPlan(pattern: first, samples: samples)
        var mixer = PreviewMixer()
        mixer.queuePattern(second)
        XCTAssertNil(mixer.queuedPatternID, "nothing is playing")
        mixer.selectPattern(firstPlan)
        mixer.play()
        for _ in 0..<5000 { _ = mixer.renderFrame() }
        mixer.queuePattern(second)
        XCTAssertEqual(mixer.queuedPatternID, 1)
        for _ in 5000..<11_999 { _ = mixer.renderFrame() }
        XCTAssertEqual(mixer.playhead.target, .pattern(0))
        let both = mixer.renderFrame().0
        XCTAssertEqual(mixer.playhead.target, .pattern(1))
        XCTAssertNil(mixer.queuedPatternID)
        XCTAssertEqual(mixer.playhead.state, .playing)
        XCTAssertEqual(mixer.playhead.step, 1)
        XCTAssertEqual(mixer.playhead.elapsed, 0, accuracy: 0.0001)
        // Part 1 stopped with its sample change, part 2 rings on and part 3 begins, so the last two cancel out.
        XCTAssertGreaterThan(both, 0)
        XCTAssertEqual(mixer.renderFrame().0, 0, accuracy: 0.001)

        // Going back to the playing pattern, or stopping, cancels the change.
        mixer.queuePattern(firstPlan)
        XCTAssertEqual(mixer.queuedPatternID, 0)
        mixer.queuePattern(second)
        XCTAssertNil(mixer.queuedPatternID)
        mixer.queuePattern(firstPlan)
        mixer.pause()
        XCTAssertEqual(mixer.queuedPatternID, 0)
        mixer.stop()
        XCTAssertNil(mixer.queuedPatternID)
    }

    func testLivePatternEditPreservesStepPhaseAndSilencesMutedPart() throws {
        let source = try sample(values: [16384, 16384, 16384])
        let original = try pattern(active: 0b111) { raw in
            raw[128 + 2] = 0b111
            raw[128 + 9] = 16 | 2 // keep the diagnostic voice looping
        }
        var mixer = PreviewMixer()
        mixer.selectPattern(try PatternPreviewPlan(pattern: original, samples: [source]))
        XCTAssertTrue(mixer.play())
        for _ in 0..<7000 { _ = mixer.renderFrame() }
        XCTAssertEqual(mixer.playhead.step, 1)
        XCTAssertGreaterThan(mixer.renderFrame().0, 0)
        var edit = PatternEdit(original)
        try edit.setActiveStep(1, enabled: false)
        try edit.setFlag(.enabled, part: 0, enabled: false)
        mixer.updatePattern(try PatternPreviewPlan(pattern: edit.pattern(), samples: [source]))
        XCTAssertEqual(mixer.playhead.state, .playing)
        XCTAssertEqual(mixer.playhead.step, 2)
        XCTAssertEqual(mixer.playhead.elapsed, Double(7001) / Double(PreviewMixer.sampleRate), accuracy: 0.0001)
        XCTAssertEqual(mixer.renderFrame().0, 0)
    }

    func testBipolarPitchEnvelopeChangesSamplePosition() throws {
        let source = try sample(values: (0..<16000).map(Int16.init))
        for (intensity, multiplier): (UInt8, Double) in [(0, 0.25), (64, 1), (127, 4)] {
            let sequence = try pattern(active: 1) { raw in
                raw[128 + 2] = 1
                raw[128 + 15] = intensity
            }
            var mixer = PreviewMixer()
            mixer.selectPattern(try PatternPreviewPlan(pattern: sequence, samples: [source]))
            mixer.play()
            for _ in 0..<256 { _ = mixer.renderFrame() }
            let expected = Float(0.48 * 256 * VolcaSample.sampleRate / 48000 * multiplier / 32768)
            XCTAssertEqual(mixer.renderFrame().0, expected, accuracy: 0.0001)
        }
        var envelope = PreviewPitchEnvelope()
        envelope.trigger(attack: 127, decay: 0)
        XCTAssertEqual(envelope.amount(at: 0), 0)
        XCTAssertEqual(envelope.amount(at: 24000), 0.5)
        XCTAssertEqual(envelope.amount(at: 48096), 0.5)
        XCTAssertEqual(envelope.amount(at: 48192), 0)
        envelope.trigger(attack: 0, decay: 127)
        XCTAssertEqual(envelope.amount(at: 0), 1)
        XCTAssertEqual(envelope.amount(at: 96000), 1)
    }

    func testEffectMotionInterpolatesAndUsesBaseWhenUnset() throws {
        let sequence = try pattern(active: 1) { raw in
            raw[128 + 9] = 16 | 1
            raw.replaceSubrange((128 + 384)..<(128 + 388), with: [192, 255, 0, 128])
            raw.replaceSubrange((128 + 704)..<(128 + 708), with: [128, 170, 212, 255])
        }
        let effects = PreviewPartEffects(pattern: sequence, part: 0, step: 0)
        XCTAssertEqual(effects.pitchDepth.value(at: 0), 0)
        XCTAssertEqual(effects.pitchDepth.value(at: 1.0 / 6), 1, accuracy: 0.0001)
        XCTAssertEqual(effects.pitchDepth.value(at: 1.0 / 3), 2, accuracy: 0.0001)
        XCTAssertEqual(effects.pitchDepth.value(at: 2.0 / 3), 0, accuracy: 0.0001)
        XCTAssertEqual(effects.pitchDepth.value(at: 1), -2)
        XCTAssertEqual(effects.highCut.value(at: 0.5), 63, accuracy: 0.0001)
        XCTAssertEqual(effects.highCut.value(at: 1), 127)
    }

    func testHiCutAttenuatesHighFrequenciesAndHasAnOpenBypass() throws {
        func rms(frequency: Double, cutoff: UInt8) throws -> Double {
            let source = try sample(values: (0..<5000).map {
                Int16(12000 * sin(2 * .pi * frequency * Double($0) / VolcaSample.sampleRate))
            })
            let sequence = try pattern(active: 1) { raw in
                raw[128 + 2] = 1
                raw[128 + 20] = cutoff
            }
            var mixer = PreviewMixer()
            mixer.selectPattern(try PatternPreviewPlan(pattern: sequence, samples: [source]))
            mixer.play()
            var sum = 0.0
            for frame in 0..<5000 {
                let value = Double(mixer.renderFrame().0)
                if frame >= 1000 { sum += value * value }
            }
            return sqrt(sum / 4000)
        }
        let openHigh = try rms(frequency: 8000, cutoff: 127)
        let closedHigh = try rms(frequency: 8000, cutoff: 0)
        let middleHigh = try rms(frequency: 8000, cutoff: 64)
        let openLow = try rms(frequency: 150, cutoff: 127)
        let middleLow = try rms(frequency: 150, cutoff: 64)
        XCTAssertGreaterThan(openHigh, 0.08)
        XCTAssertLessThan(closedHigh, openHigh * 0.02)
        XCTAssertLessThan(middleHigh, openHigh * 0.2)
        XCTAssertGreaterThan(middleLow, openLow * 0.9)
        var filter = PreviewHiCut()
        XCTAssertEqual(filter.process(0.25, control: 127), 0.25)
        filter.reset()
        XCTAssertEqual(filter.process(0, control: 0), 0)
    }

    func testReverbRoutingTailPauseAndStop() throws {
        let source = try sample(values: [32767, 0, 0])
        let sequence = try pattern(active: 1) { raw in
            raw[128 + 2] = 1
            raw[128 + 9] = 16 | 4
            raw[896 + 2] = 1 // no reverb on part two
        }
        let plan = try PatternPreviewPlan(pattern: sequence, samples: [source])
        var mixer = PreviewMixer()
        mixer.selectPattern(plan)
        mixer.loopPattern = false
        mixer.reverbMix = 0
        mixer.play()
        XCTAssertEqual(mixer.renderFrame().0, 0.96, accuracy: 0.0001)
        for _ in 1..<6000 { _ = mixer.renderFrame() }
        XCTAssertEqual(mixer.playhead.state, .stopped)
        mixer.reverbMix = 1
        mixer.play()
        XCTAssertEqual(mixer.renderFrame().0, 0.48, accuracy: 0.0001)
        var wetEnergy = 0.0
        var stereoDifference = 0.0
        for frame in 1..<6000 {
            let (left, right) = mixer.renderFrame()
            if frame > 100 {
                wetEnergy += Double(left * left + right * right)
                stereoDifference += abs(Double(left - right))
            }
        }
        XCTAssertGreaterThan(wetEnergy, 0.001)
        XCTAssertGreaterThan(stereoDifference, 0.01)
        XCTAssertEqual(mixer.playhead.state, .playing)
        XCTAssertNil(mixer.playhead.step)
        XCTAssertEqual(mixer.playhead.elapsed, mixer.playhead.duration)
        mixer.pause()
        XCTAssertEqual(mixer.renderFrame().0, 0)
        XCTAssertEqual(mixer.playhead.state, .paused)
        mixer.play()
        var firstSecond = 0.0
        var lastSecond = 0.0
        var finite = true
        for frame in 0..<PreviewReverb.tailFrames {
            let (left, right) = mixer.renderFrame()
            finite = finite && left.isFinite && right.isFinite
            let energy = Double(left * left + right * right)
            if frame < PreviewMixer.sampleRate { firstSecond += energy }
            if frame >= PreviewMixer.sampleRate * 2 { lastSecond += energy }
        }
        XCTAssertTrue(finite)
        XCTAssertGreaterThan(firstSecond, 0.00001)
        XCTAssertLessThan(lastSecond, firstSecond * 0.001)
        XCTAssertEqual(mixer.playhead.state, .stopped)
        mixer.play()
        for _ in 0..<3000 { _ = mixer.renderFrame() }
        mixer.stop()
        mixer.play()
        XCTAssertEqual(mixer.renderFrame().0, 0.48, accuracy: 0.0001)
        for _ in 1..<1000 { _ = mixer.renderFrame() }
        XCTAssertEqual(mixer.renderFrame().0, 0)
    }

    func testReverbPersistsAcrossLoopBoundary() throws {
        let source = try sample(values: [32767, 0, 0])
        let sequence = try pattern(active: 1) { raw in
            raw[128 + 2] = 1
            raw[128 + 9] = 16 | 4
        }
        var mixer = PreviewMixer()
        mixer.selectPattern(try PatternPreviewPlan(pattern: sequence, samples: [source]))
        mixer.reverbMix = 1
        mixer.play()
        for _ in 0..<6000 { _ = mixer.renderFrame() }
        XCTAssertEqual(mixer.playhead.step, 0)
        var energy = 0.0
        // The next hit cannot reach the first delay line in these frames.
        for _ in 0..<1000 {
            let (left, right) = mixer.renderFrame()
            energy += Double(left * left + right * right)
        }
        XCTAssertGreaterThan(energy, 0.00001)
        XCTAssertEqual(mixer.playhead.state, .playing)
    }
}
