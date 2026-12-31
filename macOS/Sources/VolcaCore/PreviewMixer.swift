import Foundation

public enum PreviewTarget: Equatable, Sendable {
    case sample(Int)
    case pattern(Int)
    case song
}

public enum PreviewState: Equatable, Sendable {
    case stopped, playing, paused
}

public struct PreviewPlayhead: Equatable, Sendable {
    public let target: PreviewTarget?
    public let state: PreviewState
    public let elapsed: Double
    public let duration: Double
    public let step: Int?
    /// Set while a song is selected and not stopped or fading out.
    public internal(set) var songPosition: SongPosition?
    public var fraction: Double { duration > 0 ? min(1, elapsed / duration) : 0 }

    public static let idle = PreviewPlayhead(target: nil, state: .stopped, elapsed: 0, duration: 0, step: nil)
}

public enum PreviewError: LocalizedError, Equatable {
    case missingSample(Int)
    case noActiveSteps

    public var errorDescription: String? {
        switch self {
        case .missingSample(let slot): String(format: "Sample %03d has not been downloaded yet.", slot)
        case .noActiveSteps: "This pattern has no active steps."
        }
    }
}

/// A prepared preview of the user's stored sequence, with voice settings resolved at each hit.
/// Empty slots are legitimate silence; an occupied, unavailable sample cannot be previewed.
public struct PatternPreviewPlan: Sendable {
    public let pattern: VolcaPattern
    public let activeSteps: [Int]
    fileprivate let hits: [[VoiceSettings?]]
    fileprivate let effects: [[PreviewPartEffects]]
    /// Only for songs, where every array above holds one entry per step of the
    /// whole song and `pattern` is the first section's.
    fileprivate var song: SongTimeline?
    fileprivate var startOrdinal = 0

    public init(pattern: VolcaPattern, samples: [VolcaSample]) throws {
        self.pattern = pattern
        activeSteps = (0..<16).filter(pattern.isStepActive)
        guard !activeSteps.isEmpty else { throw PreviewError.noActiveSteps }
        var steps: [[VoiceSettings?]] = []
        var effectSteps: [[PreviewPartEffects]] = []
        for step in activeSteps {
            var parts: [VoiceSettings?] = []
            var partEffects: [PreviewPartEffects] = []
            for track in pattern.tracks {
                partEffects.append(PreviewPartEffects(pattern: pattern, part: track.id, step: step))
                guard track.enabled, track.hasHit(at: step) else {
                    parts.append(nil)
                    continue
                }
                guard let sample = samples.first(where: { $0.id == track.sampleIndex }) else {
                    throw PreviewError.missingSample(track.sampleIndex)
                }
                if sample.isEmpty { parts.append(nil); continue }
                guard sample.hasAudio else { throw PreviewError.missingSample(sample.id) }
                parts.append(VoiceSettings(sample: sample, pattern: pattern, part: track.id, step: step))
            }
            steps.append(parts)
            effectSteps.append(partEffects)
        }
        hits = steps
        effects = effectSteps
    }

    /// Lay a song out as one long sequence, optionally starting at one of its sections.
    public init(song: VolcaSong, patterns: [VolcaPattern], samples: [VolcaSample], startingAt section: UUID? = nil) throws {
        let timeline = try SongTimeline(song, patterns: patterns)
        var plans: [Int: PatternPreviewPlan] = [:]
        var hits: [[VoiceSettings?]] = []
        var effects: [[PreviewPartEffects]] = []
        // Repeated patterns share their prepared steps, so a long song stays small.
        for (start, end) in zip(timeline.sectionStarts, timeline.sectionStarts.dropFirst() + [timeline.steps.count]) {
            let pattern = timeline.steps[start].pattern
            let plan = try plans[pattern.id] ?? PatternPreviewPlan(pattern: pattern, samples: samples)
            plans[pattern.id] = plan
            for index in 0..<(end - start) {
                hits.append(plan.hits[index % plan.hits.count])
                effects.append(plan.effects[index % plan.effects.count])
            }
        }
        self.init(pattern: timeline.steps[0].pattern, activeSteps: timeline.steps.map(\.position.step), hits: hits, effects: effects)
        self.song = timeline
        if let section, let index = song.sections.firstIndex(where: { $0.id == section }) { startOrdinal = timeline.sectionStarts[index] }
    }

    private init(pattern: VolcaPattern, activeSteps: [Int], hits: [[VoiceSettings?]], effects: [[PreviewPartEffects]]) {
        self.pattern = pattern
        self.activeSteps = activeSteps
        self.hits = hits
        self.effects = effects
    }

    /// Preserve the complete sequence clock, resolved motion and original part
    /// settings, while removing the other parts' triggers from this render.
    func isolatingPart(_ part: Int) -> PatternPreviewPlan {
        let isolatedHits = hits.map { step in
            step.enumerated().map { index, settings in index == part ? settings : nil }
        }
        var isolated = PatternPreviewPlan(pattern: pattern, activeSteps: activeSteps, hits: isolatedHits, effects: effects)
        isolated.song = song
        return isolated
    }

    var hasHits: Bool { hits.contains { $0.contains { $0 != nil } } }

    var hasReverbHits: Bool {
        zip(hits, effects).contains { step, settings in
            zip(step, settings).contains { hit, effect in hit != nil && effect.reverb }
        }
    }

    /// Whether any part that plays in a song also has reverb somewhere in it. A
    /// sound can ring from a dry section into a wet one, so hits alone do not tell.
    var canFeedReverb: Bool {
        (0..<10).contains { part in hits.contains { $0[part] != nil } && effects.contains { $0[part].reverb } }
    }
}

/// The sample-clock preview mixer. The application owns synchronization and the audio device.
/// Timing and voice parameters follow the existing VolcaDesk desktop preview.
public struct PreviewMixer {
    public static let sampleRate = 48_000
    static let stepUnits = sampleRate * 15

    private var target: PreviewTarget?
    private var sample: VolcaSample?
    private var pattern: PatternPreviewPlan?
    private var queued: PatternPreviewPlan?
    /// Kept until the next change from the main thread, so the audio thread never frees it.
    private var replaced: PatternPreviewPlan?
    private var state: PreviewState = .stopped
    private var samplePosition = 0.0
    private var patternPosition = 0
    private var lastOrdinal = -1
    private var voices = [PreviewVoice](repeating: PreviewVoice(), count: 10)
    private var reverb = PreviewReverb()
    private var reverbWasFed = false
    private var tailFrames = 0
    private var wetMix = 0.35
    private var bpm = 120
    public var loopPattern = true
    public var reverbMix: Double {
        get { wetMix }
        set { wetMix = newValue.isFinite ? max(0, min(1, newValue)) : 0 }
    }
    public var tempo: Int {
        get { bpm }
        set { bpm = max(40, min(240, newValue)) }
    }

    public init() {}

    /// The pattern that starts when the playing one reaches its end.
    public var queuedPatternID: Int? { queued?.pattern.id }

    static func cycleFrameCount(activeSteps: Int, tempo: Int) -> Int {
        let bpm = max(40, min(240, tempo))
        return (activeSteps * stepUnits + bpm - 1) / bpm
    }

    public var playhead: PreviewPlayhead {
        if let pattern {
            let units = pattern.activeSteps.count * Self.stepUnits
            let scale = Double(bpm * Self.sampleRate)
            let ordinal = min(pattern.activeSteps.count - 1, patternPosition / Self.stepUnits)
            let isAtStep = state != .stopped && tailFrames == 0
            return PreviewPlayhead(target: target, state: state,
                                   elapsed: Double(patternPosition) / scale, duration: Double(units) / scale,
                                   step: isAtStep ? pattern.activeSteps[ordinal] : nil,
                                   songPosition: isAtStep ? pattern.song?.steps[ordinal].position : nil)
        }
        if let sample {
            return PreviewPlayhead(target: target, state: state,
                                   elapsed: samplePosition / VolcaSample.sampleRate / sample.speedRatio,
                                   duration: sample.duration, step: nil)
        }
        return .idle
    }

    public mutating func selectSample(_ sample: VolcaSample) throws {
        guard sample.hasAudio else { throw PreviewError.missingSample(sample.id) }
        stop()
        target = .sample(sample.id)
        self.sample = sample
        pattern = nil
    }

    public mutating func selectPattern(_ plan: PatternPreviewPlan) {
        stop()
        target = plan.song == nil ? .pattern(plan.pattern.id) : .song
        pattern = plan
        sample = nil
    }

    /// Start another pattern when the playing one reaches its end. Queuing the pattern
    /// that is already playing cancels the change.
    public mutating func queuePattern(_ plan: PatternPreviewPlan) {
        guard case .pattern(let current) = target, state != .stopped, plan.song == nil else { return }
        replaced = nil
        queued = plan.pattern.id == current ? nil : plan
    }

    /// Sounds ring on, as between the sections of a song, unless the part is muted or changes its sample.
    private mutating func startQueuedPattern(_ next: PatternPreviewPlan, after previous: PatternPreviewPlan) {
        for part in voices.indices {
            let old = previous.pattern.tracks[part], new = next.pattern.tracks[part]
            if !new.enabled || old.sampleIndex != new.sampleIndex { voices[part].silence() }
        }
        replaced = previous
        target = .pattern(next.pattern.id)
        pattern = next
        queued = nil
    }

    /// Replace the playing sequence with an edited plan while retaining its musical
    /// position. Changed assignments and newly muted parts silence their current voices.
    public mutating func updatePattern(_ plan: PatternPreviewPlan) {
        guard let previous = pattern, previous.song == nil, plan.song == nil, previous.pattern.id == plan.pattern.id else { return }
        guard state != .stopped else { selectPattern(plan); return }
        if tailFrames > 0 {
            pattern = plan
            patternPosition = plan.activeSteps.count * Self.stepUnits
            return
        }
        let oldOrdinal = min(previous.activeSteps.count - 1, patternPosition / Self.stepUnits)
        let step = previous.activeSteps[oldOrdinal]
        let phase = patternPosition % Self.stepUnits
        let nextOrdinal = plan.activeSteps.firstIndex(of: step) ?? plan.activeSteps.firstIndex(where: { $0 > step }) ?? 0
        pattern = plan
        patternPosition = nextOrdinal * Self.stepUnits + phase
        if lastOrdinal >= 0 { lastOrdinal = plan.activeSteps[nextOrdinal] == step ? nextOrdinal : -1 }
        for index in voices.indices {
            let old = previous.pattern.tracks[index]
            let new = plan.pattern.tracks[index]
            voices[index].updateEffects(plan.effects[nextOrdinal][index])
            if !new.enabled || old.sampleIndex != new.sampleIndex || new.steps & plan.pattern.activeSteps == 0 {
                voices[index].silence()
            }
        }
    }

    /// Replace the playing song with an edited one, staying at the same step of
    /// the same section. If that section is gone, continue at the one that took its place.
    public mutating func updateSong(_ plan: PatternPreviewPlan) {
        guard let previous = pattern, let old = previous.song, let new = plan.song else { return }
        guard state != .stopped else { selectPattern(plan); return }
        if tailFrames > 0 {
            pattern = plan
            patternPosition = plan.activeSteps.count * Self.stepUnits
            return
        }
        let oldOrdinal = min(old.steps.count - 1, patternPosition / Self.stepUnits)
        let position = old.steps[oldOrdinal].position
        let section = old.sectionStarts.lastIndex { $0 <= oldOrdinal } ?? 0
        let isSame = { (step: SongTimeline.Step) in step.position.sectionID == position.sectionID && step.position.step == position.step }
        let same = new.steps.firstIndex { isSame($0) && $0.position.pass == position.pass } ?? new.steps.lastIndex(where: isSame)
        let next = same ?? new.sectionStarts[min(section, new.sectionStarts.count - 1)]
        let phase = same == nil ? 0 : patternPosition % Self.stepUnits
        pattern = plan
        patternPosition = next * Self.stepUnits + phase
        // A step that has already sounded does not sound again.
        lastOrdinal = same != nil && lastOrdinal >= 0 ? next : -1
        for (index, tracks) in zip(old.steps[oldOrdinal].pattern.tracks, new.steps[next].pattern.tracks).enumerated() {
            voices[index].updateEffects(plan.effects[next][index])
            if !tracks.1.enabled || tracks.0.sampleIndex != tracks.1.sampleIndex { voices[index].silence() }
        }
    }

    @discardableResult
    public mutating func play() -> Bool {
        guard target != nil else { return false }
        if state == .stopped { rewind() }
        state = .playing
        return true
    }

    public mutating func pause() {
        if state == .playing { state = .paused }
    }

    public mutating func stop() {
        state = .stopped
        queued = nil
        replaced = nil
        rewind()
    }

    private mutating func rewind() {
        samplePosition = 0
        patternPosition = (pattern?.startOrdinal ?? 0) * Self.stepUnits
        lastOrdinal = -1
        for part in voices.indices { voices[part].silence() }
        reverb.reset()
        reverbWasFed = false
        tailFrames = 0
    }

    /// Produces one normalized stereo frame. Voices are independent and retrigger on their own part.
    public mutating func renderFrame() -> (Float, Float) {
        let (left, right) = renderUnclippedFrame()
        return (clip(left), clip(right))
    }

    /// Offline float stems retain their mixer gain and headroom. The hardware
    /// preview and existing PCM mix exports still apply the final stereo clip.
    mutating func renderUnclippedFrame() -> (Double, Double) {
        guard state == .playing else { return (0, 0) }
        if let pattern {
            if tailFrames > 0 { return renderReverbTail() }
            let ordinal = patternPosition / Self.stepUnits
            if ordinal != lastOrdinal {
                lastOrdinal = ordinal
                let cuts = pattern.song?.cuts[ordinal] ?? 0
                for part in voices.indices {
                    if cuts & (1 << UInt16(part)) != 0 { voices[part].silence() }
                    voices[part].updateEffects(pattern.effects[ordinal][part])
                    if let settings = pattern.hits[ordinal][part] {
                        voices[part].start(settings, tempo: bpm)
                    }
                }
            }
            let phase = Double(patternPosition % Self.stepUnits) / Double(Self.stepUnits)
            var left = 0.0, right = 0.0, sendLeft = 0.0, sendRight = 0.0
            for part in voices.indices {
                let routed = voices[part].reverbEnabled
                let (l, r) = voices[part].nextFrame(stepPhase: phase)
                if routed {
                    sendLeft += l
                    sendRight += r
                } else {
                    left += l
                    right += r
                }
            }
            // The global wet/dry knob affects only the parts with reverb enabled.
            left += sendLeft * (1 - wetMix)
            right += sendRight * (1 - wetMix)
            if sendLeft != 0 || sendRight != 0 { reverbWasFed = true }
            if reverbWasFed {
                let (wetLeft, wetRight) = reverb.process(left: sendLeft, right: sendRight)
                left += wetLeft * wetMix
                right += wetRight * wetMix
            }
            patternPosition += bpm
            let cycleUnits = pattern.activeSteps.count * Self.stepUnits
            if patternPosition >= cycleUnits {
                if let queued {
                    patternPosition -= cycleUnits
                    lastOrdinal = -1
                    startQueuedPattern(queued, after: pattern)
                } else if loopPattern {
                    patternPosition -= cycleUnits
                    lastOrdinal = -1
                } else {
                    patternPosition = cycleUnits
                    // A one-shot preview releases its reverb tail after the final step.
                    // Voices stop at the sequence boundary, as in the existing transport.
                    for part in voices.indices { voices[part].silence() }
                    if reverbWasFed && wetMix > 0 { tailFrames = PreviewReverb.tailFrames }
                    else { state = .stopped }
                }
            }
            return (left * 0.48, right * 0.48)
        }
        if let sample {
            let value = interpolatedPCM(sample.pcm, position: samplePosition) * Double(sample.header.level) / 65535
            samplePosition += VolcaSample.sampleRate / Double(Self.sampleRate) * sample.speedRatio
            if samplePosition + 1e-8 >= Double(sample.header.frameCount) {
                samplePosition = Double(sample.header.frameCount)
                state = .stopped
            }
            return (value, value)
        }
        return (0, 0)
    }

    private mutating func renderReverbTail() -> (Double, Double) {
        guard wetMix > 0 else {
            tailFrames = 0
            state = .stopped
            return (0, 0)
        }
        let (left, right) = reverb.process(left: 0, right: 0)
        tailFrames -= 1
        if tailFrames == 0 { state = .stopped }
        return (left * wetMix * 0.48, right * wetMix * 0.48)
    }
}

private struct VoiceSettings: Sendable {
    let pcm: [UInt8]
    let start: Double
    let end: Double
    let rate: Double
    let left: Double
    let right: Double
    let attack: Double
    let decay: Double
    let delayFraction: Double
    let loop: Bool
    let reverse: Bool

    init(sample: VolcaSample, pattern: VolcaPattern, part: Int, step: Int) {
        let offset = 128 + part * 768
        let flags = pattern.raw[offset + 9]
        let parameters = PatternStepParameters(pattern: pattern, part: part, step: step)
        func unit(_ field: PatternParameter) -> Double { Double(parameters.value(field) & 127) / 127 }
        let frames = Double(sample.header.frameCount)
        let level = unit(.level) * Double(sample.header.level) / 65535
        let pan = Double(Int(parameters.value(.pan) & 127) - 64) / 64
        let base = min(frames - 1, floor(unit(.sampleStart) * frames))
        let sustain = unit(.ampDecay)

        pcm = sample.pcm
        start = base
        end = base + max(1, floor(unit(.sampleLength) * (frames - base)))
        rate = VolcaSample.sampleRate / Double(PreviewMixer.sampleRate) * sample.speedRatio
        left = level * min(1, 1 - pan)
        right = level * min(1, 1 + pan)
        attack = pow(unit(.ampAttack), 2) * Double(PreviewMixer.sampleRate)
        decay = sustain == 1 ? .infinity : max(1, pow(sustain, 2) * Double(PreviewMixer.sampleRate) * 2)
        delayFraction = unit(.triggerDelay)
        loop = flags & 2 != 0
        reverse = flags & 8 != 0
    }
}

private struct PreviewVoice {
    private var settings: VoiceSettings?
    private var effects: PreviewPartEffects?
    private var pitchEnvelope = PreviewPitchEnvelope()
    private var highCut = PreviewHiCut()
    private var cursor = 0.0
    private var age = 0
    private var delay = 0

    var reverbEnabled: Bool { effects?.reverb ?? false }

    mutating func silence() { settings = nil; highCut.reset() }

    mutating func updateEffects(_ effects: PreviewPartEffects) { self.effects = effects }

    mutating func start(_ settings: VoiceSettings, tempo: Int) {
        self.settings = settings
        cursor = 0
        age = 0
        highCut.reset()
        delay = Int(settings.delayFraction * 15 * Double(PreviewMixer.sampleRate) / Double(tempo))
    }

    mutating func nextFrame(stepPhase: Double) -> (Double, Double) {
        guard let settings, let effects else { return (0, 0) }
        if delay > 0 { delay -= 1; return (0, 0) }
        if age == 0 {
            pitchEnvelope.trigger(attack: effects.pitchAttack.value(at: stepPhase), decay: effects.pitchDecay.value(at: stepPhase))
        }
        let elapsed = Double(age)
        let envelope = elapsed < settings.attack ? elapsed / settings.attack : 1 - (elapsed - settings.attack) / settings.decay
        if envelope <= 0 && age > 0 { silence(); return (0, 0) }
        let position = settings.reverse ? max(settings.start, settings.end - 1 - cursor) : settings.start + cursor
        let pcm = interpolatedPCM(settings.pcm, position: position)
        let value = highCut.process(pcm, control: effects.highCut.value(at: stepPhase)) * envelope
        let pitch = effects.speed.value(at: stepPhase) + effects.pitchDepth.value(at: stepPhase) * pitchEnvelope.amount(at: age)
        age += 1
        cursor += settings.rate * (pitch == 0 ? 1 : exp2(pitch))
        if cursor >= settings.end - settings.start {
            if settings.loop { cursor.formTruncatingRemainder(dividingBy: settings.end - settings.start) }
            else { silence() }
        }
        return (value * settings.left, value * settings.right)
    }
}

/// Linear interpolation over the sample's original signed 16-bit little-endian PCM.
private func interpolatedPCM(_ pcm: [UInt8], position: Double) -> Double {
    let frames = pcm.count / 2
    let index = min(frames - 1, Int(position))
    func value(_ frame: Int) -> Double {
        let offset = frame * 2
        return Double(Int16(bitPattern: UInt16(pcm[offset]) | UInt16(pcm[offset + 1]) << 8))
    }
    let a = value(index)
    let b = value(min(index + 1, frames - 1))
    return (a + (b - a) * (position - Double(index))) / 32768
}

private func clip(_ value: Double) -> Float { Float(min(1, max(-1, value))) }
