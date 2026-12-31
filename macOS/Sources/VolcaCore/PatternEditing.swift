import Foundation

public enum PatternEditError: LocalizedError, Equatable {
    case invalidName, invalidValue, conflict(Int), verification(Int)

    public var errorDescription: String? {
        switch self {
        case .invalidName: "Use up to 32 printable ASCII characters for the pattern name."
        case .invalidValue: "The step, part or parameter value is outside the Volca's supported range."
        case .conflict(let index): String(format: "Pattern %02d changed on the Volca. Save the local library and compare with the device again.", index + 1)
        case .verification(let index): String(format: "Readback of pattern %02d did not match the pattern sent.", index + 1)
        }
    }
}

/// Byte offsets from the Volca Sample 2 MIDI implementation, Table 2.
public enum PatternParameter: Int, CaseIterable, Identifiable, Sendable {
    case level = 10, pan, speed, ampAttack, ampDecay, pitchEnvelope, pitchAttack, pitchDecay, sampleStart, sampleLength, highCut, triggerDelay
    public var id: Self { self }
    public var title: String {
        switch self {
        case .level: "Level"
        case .pan: "Pan"
        case .speed: "Speed"
        case .ampAttack: "Amp attack"
        case .ampDecay: "Amp decay"
        case .pitchEnvelope: "Pitch EG intensity"
        case .pitchAttack: "Pitch EG attack"
        case .pitchDecay: "Pitch EG decay"
        case .sampleStart: "Sample start"
        case .sampleLength: "Sample length"
        case .highCut: "Hi cut"
        case .triggerDelay: "Trigger delay"
        }
    }
}

public enum PatternPartFlag: UInt8, CaseIterable, Identifiable, Sendable {
    case motion = 1, loop = 2, reverb = 4, reverse = 8, enabled = 16
    public var id: Self { self }
    public var title: String {
        switch self {
        case .motion: "Motion"
        case .loop: "Loop"
        case .reverb: "Reverb"
        case .reverse: "Reverse"
        case .enabled: "Enabled"
        }
    }
}

public enum PatternSpeedMode: String, CaseIterable, Identifiable, Sendable {
    case chromatic = "Chromatic", continuous = "Continuous"
    public var id: Self { self }
}

/// Resolve the recorded value used at a trigger, including trigger delay's
/// separate per-step motion field. Shared by the preview and MIDI renderer.
struct PatternStepParameters {
    let pattern: VolcaPattern
    let part: Int
    let step: Int

    func value(_ parameter: PatternParameter) -> UInt8 {
        let offset = 128 + part * 768
        let base = pattern.raw[offset + parameter.rawValue]
        guard pattern.raw[offset + 9] & PatternPartFlag.motion.rawValue != 0 else { return base }
        let location = parameter == .triggerDelay
            ? offset + 48 + step
            : offset + 64 * (parameter.rawValue - 9) + step * 4
        let motion = pattern.raw[location]
        return motion == 0 ? base : motion
    }
}

public extension VolcaPattern {
    /// How loud a hit plays, 0–127: the level recorded for its step, or else the part's.
    func level(part: Int, step: Int) -> Int {
        Int(PatternStepParameters(pattern: self, part: part, step: step).value(.level) & 127)
    }
}

/// A draft edits only documented fields of the original 7,936-byte sequence. Reserved
/// bytes and recorded motion curves remain intact through grid and part edits.
public struct PatternEdit: Equatable, Sendable {
    public let id: Int
    public private(set) var raw: [UInt8]

    public init(_ pattern: VolcaPattern) {
        id = pattern.id
        raw = pattern.raw
    }

    /// Initialize a blank sequence in an existing hardware slot, keeping its
    /// reserved bytes. Defaults match the Volca Sample 2's Init Pattern.
    public init(blankIn destination: VolcaPattern, name: String, stepCount: Int, sampleSlots: [Int]) throws {
        guard (1...16).contains(stepCount), sampleSlots.count == 10,
              sampleSlots.allSatisfy({ (0..<200).contains($0) }) else { throw PatternEditError.invalidValue }
        self.init(destination)
        try rename(name)
        reset()
        for step in 0..<16 {
            try setActiveStep(step, enabled: step < stepCount)
        }
        for (part, slot) in sampleSlots.enumerated() {
            try setSample(part: part, slot: slot)
        }
    }

    /// Return every part to its default sound with no hits, and turn all 16 steps on.
    /// The name and the parts' samples stay.
    public mutating func reset() {
        for part in 0..<10 { try! reset(part: part) }
        for step in 0..<16 { try! setActiveStep(step, enabled: true) }
    }

    /// Remove a part's hits, recorded motion and sound settings. Its sample stays.
    public mutating func reset(part: Int) throws {
        let offset = try partOffset(part)
        try clearHits(part: part)
        try clearMotion(part: part)
        // Enable the part, disable loop/reverse/reverb, and retain reserved flag bits.
        raw[offset + 9] = (raw[offset + 9] & 0xe0) | PatternPartFlag.enabled.rawValue
        // Level, pan, chromatic speed, amp EG, pitch EG, start, length, hi cut, delay.
        raw.replaceSubrange((offset + 10)..<(offset + 22), with: [127, 64, 64, 0, 127, 64, 0, 127, 0, 127, 127, 0])
    }

    /// Use the factory initial kit wherever its slots are occupied, otherwise
    /// fill it from the available library without repeating slots unnecessarily.
    public static func initialSampleSlots(availableSlots: [Int]) -> [Int] {
        let factory = [0, 18, 31, 63, 72, 87, 102, 140, 38, 50]
        let available = Set(availableSlots.filter { (0..<200).contains($0) })
        guard let first = available.min() else { return factory }
        var unused = available.subtracting(factory).sorted()
        return factory.map { slot in
            if available.contains(slot) { return slot }
            if !unused.isEmpty { return unused.removeFirst() }
            return first
        }
    }

    /// Replace everything the user can see or hear with another pattern: its name, steps,
    /// hits, samples, sound settings and recorded motion. The slot's reserved bytes stay.
    public mutating func paste(_ source: VolcaPattern) {
        raw.replaceSubrange(16..<48, with: source.raw[16..<48])
        raw.replaceSubrange(8..<10, with: source.raw[8..<10])
        for part in 0..<10 {
            let offset = 128 + part * 768
            raw.replaceSubrange((offset + 2)..<(offset + 4), with: source.raw[(offset + 2)..<(offset + 4)])
            try! copySoundSettings(from: source, part: part)
            raw.replaceSubrange((offset + 48)..<(offset + 768), with: source.raw[(offset + 48)..<(offset + 768)])
        }
    }

    public func pattern() throws -> VolcaPattern { try VolcaPattern(id: id, raw: raw) }

    public mutating func rename(_ name: String) throws {
        guard name.utf8.count <= 32, name.utf8.allSatisfy({ (32...126).contains($0) }) else { throw PatternEditError.invalidName }
        let bytes = Array(name.utf8)
        raw.replaceSubrange(16..<48, with: bytes + [UInt8](repeating: 0, count: 32 - bytes.count))
    }

    public mutating func setHit(part: Int, step: Int, enabled: Bool) throws {
        let offset = try partOffset(part)
        try setStep(at: offset + 2, step: step, enabled: enabled)
    }

    public mutating func setActiveStep(_ step: Int, enabled: Bool) throws {
        try setStep(at: 8, step: step, enabled: enabled)
    }

    public mutating func clearHits() {
        for part in 0..<10 { try! clearHits(part: part) }
    }

    public mutating func clearHits(part: Int) throws {
        let offset = try partOffset(part)
        raw[offset + 2] = 0
        raw[offset + 3] = 0
    }

    public mutating func setSample(part: Int, slot: Int) throws {
        guard (0..<200).contains(slot) else { throw PatternEditError.invalidValue }
        raw[try partOffset(part)] = UInt8(slot)
    }

    public func sampleSlot(part: Int) -> Int { Int(raw[128 + part * 768]) }

    public func flag(_ flag: PatternPartFlag, part: Int) -> Bool {
        raw[128 + part * 768 + 9] & flag.rawValue != 0
    }

    public mutating func setFlag(_ flag: PatternPartFlag, part: Int, enabled: Bool) throws {
        let offset = try partOffset(part) + 9
        if enabled { raw[offset] |= flag.rawValue }
        else { raw[offset] &= ~flag.rawValue }
    }

    public func speedMode(part: Int) -> PatternSpeedMode {
        raw[128 + part * 768 + PatternParameter.speed.rawValue] < 128 ? .chromatic : .continuous
    }

    public func parameterRange(_ parameter: PatternParameter, part: Int) -> ClosedRange<Int> {
        if parameter == .speed && speedMode(part: part) == .chromatic { return -24...24 }
        if parameter == .pan || parameter == .pitchEnvelope { return -64...63 }
        return 0...127
    }

    public func parameter(_ parameter: PatternParameter, part: Int) -> Int {
        let value = Int(raw[128 + part * 768 + parameter.rawValue] & 127)
        if parameter == .pan || parameter == .pitchEnvelope || (parameter == .speed && speedMode(part: part) == .chromatic) { return value - 64 }
        return value
    }

    public mutating func setParameter(_ parameter: PatternParameter, part: Int, value: Int) throws {
        let offset = try partOffset(part) + parameter.rawValue
        guard parameterRange(parameter, part: part).contains(value) else { throw PatternEditError.invalidValue }
        let centered = parameter == .pan || parameter == .pitchEnvelope || (parameter == .speed && speedMode(part: part) == .chromatic)
        let encoded = UInt8(centered ? value + 64 : value)
        // Preserve the high bit of stored values, including the continuous speed mode.
        raw[offset] = (raw[offset] & 0x80) | encoded
    }

    public mutating func setSpeedMode(_ mode: PatternSpeedMode, part: Int) throws {
        let offset = try partOffset(part) + PatternParameter.speed.rawValue
        guard speedMode(part: part) != mode else { return }
        let value = parameter(.speed, part: part)
        switch mode {
        case .chromatic:
            let semitones = Int((Double(value - 64) * 12 / 32).rounded())
            raw[offset] = UInt8(max(-24, min(24, semitones)) + 64)
        case .continuous:
            let speed = Int((Double(value) * 32 / 12).rounded()) + 64
            raw[offset] = UInt8(max(0, min(127, speed))) | 0x80
        }
    }

    /// A new MIDI sequence replaces recorded automation while retaining the
    /// part's base sound settings and the destination's reserved bytes.
    mutating func clearMotion(part: Int) throws {
        let offset = try partOffset(part)
        raw.replaceSubrange((offset + 48)..<(offset + 768), with: repeatElement(0, count: 720))
        try setFlag(.motion, part: part, enabled: false)
    }

    mutating func copySoundSettings(from template: VolcaPattern, part: Int) throws {
        let offset = try partOffset(part)
        raw[offset] = template.raw[offset]
        raw[offset + 9] = (raw[offset + 9] & 0xe0) | (template.raw[offset + 9] & 0x1f)
        raw.replaceSubrange((offset + 10)..<(offset + 22), with: template.raw[(offset + 10)..<(offset + 22)])
    }

    /// Table 3 uses zero for an absent motion point, 1–127 for chromatic
    /// speed, and 128–255 for the other 7-bit motion values. The trigger
    /// delay has one dedicated point per step; the other fields have four.
    mutating func setStepMotion(_ parameter: PatternParameter, part: Int, step: Int, value: Int) throws {
        let offset = try partOffset(part)
        guard (0..<16).contains(step), parameterRange(parameter, part: part).contains(value) else {
            throw PatternEditError.invalidValue
        }
        let chromatic = parameter == .speed && speedMode(part: part) == .chromatic
        let centered = chromatic || parameter == .pan || parameter == .pitchEnvelope
        let encoded = UInt8(centered ? value + 64 : value)
        let motion = chromatic ? encoded : encoded | 0x80
        if parameter == .triggerDelay {
            raw[offset + 48 + step] = motion
        } else {
            let position = offset + 64 * (parameter.rawValue - 9) + step * 4
            raw.replaceSubrange(position..<(position + 4), with: repeatElement(motion, count: 4))
        }
        try setFlag(.motion, part: part, enabled: true)
    }

    private func partOffset(_ part: Int) throws -> Int {
        guard (0..<10).contains(part) else { throw PatternEditError.invalidValue }
        return 128 + part * 768
    }

    private mutating func setStep(at offset: Int, step: Int, enabled: Bool) throws {
        guard (0..<16).contains(step) else { throw PatternEditError.invalidValue }
        let index = offset + step / 8
        let mask: UInt8 = 1 << (step % 8)
        if enabled { raw[index] |= mask }
        else { raw[index] &= ~mask }
    }
}
