import Foundation

/// Four stored motion points span one sequencer step (KORG MIDI implementation, Table 3).
/// Missing points use the part's base value. Convert speed to octaves before interpolating
/// so a switch between chromatic and continuous encoding cannot introduce a numeric jump.
struct PreviewMotionCurve: Sendable {
    private let first: Double
    private let second: Double
    private let third: Double
    private let fourth: Double

    init(pattern: VolcaPattern, part: Int, step: Int, field: PatternParameter, convert: (UInt8) -> Double) {
        let offset = 128 + part * 768
        let base = pattern.raw[offset + field.rawValue]
        let recording = pattern.raw[offset + 9] & PatternPartFlag.motion.rawValue != 0
        let location = offset + 64 * (field.rawValue - 9) + step * 4
        func point(_ index: Int) -> Double {
            let value = recording ? pattern.raw[location + index] : 0
            return convert(value == 0 ? base : value)
        }
        first = point(0)
        second = point(1)
        third = point(2)
        fourth = point(3)
    }

    func value(at phase: Double) -> Double {
        if first == second && second == third && third == fourth { return first }
        let segment = min(3, max(0, phase * 3))
        if segment < 1 { return first + (second - first) * segment }
        if segment < 2 { return second + (third - second) * (segment - 1) }
        return third + (fourth - third) * (segment - 2)
    }
}

/// The part's base speed and pitch/filter automation for a step. Reverb is a part flag;
/// its wet/dry balance is a separate global preview control, just as on the instrument.
struct PreviewPartEffects: Sendable {
    let speed: PreviewMotionCurve
    let pitchDepth: PreviewMotionCurve
    let pitchAttack: PreviewMotionCurve
    let pitchDecay: PreviewMotionCurve
    let highCut: PreviewMotionCurve
    let reverb: Bool

    init(pattern: VolcaPattern, part: Int, step: Int) {
        func curve(_ field: PatternParameter, convert: (UInt8) -> Double = { Double($0 & 127) }) -> PreviewMotionCurve {
            PreviewMotionCurve(pattern: pattern, part: part, step: step, field: field, convert: convert)
        }
        speed = curve(.speed) { value in
            let octaves = value < 128 ? Double(Int(value) - 64) / 12 : Double(Int(value & 127) - 64) / 32
            return max(-3, min(3, octaves))
        }
        // The center value is no modulation. The hardware's exact depth curve is
        // unpublished; use a symmetric two-octave range for the bipolar EG control.
        pitchDepth = curve(.pitchEnvelope) { value in
            let centered = Double(Int(value & 127) - 64)
            return 2 * centered / (centered < 0 ? 64 : 63)
        }
        pitchAttack = curve(.pitchAttack)
        pitchDecay = curve(.pitchDecay)
        highCut = curve(.highCut)
        reverb = pattern.raw[128 + part * 768 + 9] & PatternPartFlag.reverb.rawValue != 0
    }
}

struct PreviewPitchEnvelope {
    private var attack = 0.0
    private var decay = 1.0

    mutating func trigger(attack: Double, decay: Double) {
        let rate = Double(PreviewMixer.sampleRate)
        let attackUnit = max(0, min(1, attack / 127))
        let decayUnit = max(0, min(1, decay / 127))
        // Match the existing amplitude envelope's curved time controls. A few
        // milliseconds at minimum decay retain the short pitch transient.
        self.attack = attackUnit * attackUnit * rate
        self.decay = decayUnit >= 1 ? .infinity : max(rate * 0.004, decayUnit * decayUnit * rate * 2)
    }

    func amount(at age: Int) -> Double {
        let elapsed = Double(age)
        if elapsed < attack { return elapsed / attack }
        return max(0, 1 - (elapsed - attack) / decay)
    }
}

/// Stable, two-pole low-pass with independent state for each voice. The logarithmic
/// curve approximates the hardware's hi-cut control over the sample's audio bandwidth.
struct PreviewHiCut {
    private static let coefficients: [Double] = (0...127).map { value in
        if value == 127 { return 1 }
        let lowest = 75.0
        let highest = VolcaSample.sampleRate / 2
        let frequency = lowest * pow(highest / lowest, Double(value) / 127)
        return 1 - exp(-2 * Double.pi * frequency / Double(PreviewMixer.sampleRate))
    }

    private var stage1 = 0.0
    private var stage2 = 0.0

    init() { _ = Self.coefficients } // initialize the table before the real-time callback

    mutating func reset() { stage1 = 0; stage2 = 0 }

    mutating func process(_ input: Double, control: Double) -> Double {
        let position = max(0, min(127, control))
        if position >= 127 {
            stage1 = input
            stage2 = input
            return input
        }
        let index = Int(position)
        let coefficient = Self.coefficients[index] + (Self.coefficients[index + 1] - Self.coefficients[index]) * (position - Double(index))
        stage1 += coefficient * (input - stage1)
        stage2 += coefficient * (stage1 - stage2)
        return stage2
    }
}

/// A compact stereo digital reverb with short input diffusion and a damped,
/// orthogonal four-delay feedback network. Its impulse response approximates
/// the Volca's built-in ambience; it is independent of the PCM voice lifetime.
struct PreviewReverb {
    static let tailFrames = PreviewMixer.sampleRate * 3
    private var leftA = Diffuser(frames: 149, feedback: 0.65)
    private var leftB = Diffuser(frames: 421, feedback: 0.65)
    private var rightA = Diffuser(frames: 181, feedback: 0.65)
    private var rightB = Diffuser(frames: 463, feedback: 0.65)
    private var lineA = Delay(frames: 1423)
    private var lineB = Delay(frames: 1879)
    private var lineC = Delay(frames: 2131)
    private var lineD = Delay(frames: 2687)
    private let gainA = PreviewReverb.feedbackGain(frames: 1423)
    private let gainB = PreviewReverb.feedbackGain(frames: 1879)
    private let gainC = PreviewReverb.feedbackGain(frames: 2131)
    private let gainD = PreviewReverb.feedbackGain(frames: 2687)
    private let damping = 1 - exp(-2 * Double.pi * 4000 / Double(PreviewMixer.sampleRate))
    private var dampA = 0.0
    private var dampB = 0.0
    private var dampC = 0.0
    private var dampD = 0.0

    private static func feedbackGain(frames: Int) -> Double {
        // About 1.65 seconds to -60 dB in the low-frequency feedback path.
        pow(0.001, Double(frames) / Double(PreviewMixer.sampleRate) / 1.65)
    }

    mutating func process(left: Double, right: Double) -> (Double, Double) {
        let leftInput = leftA.process(left)
        let rightInput = rightA.process(right)
        let l = leftB.process(leftInput)
        let r = rightB.process(rightInput)
        let a = lineA.current, b = lineB.current, c = lineC.current, d = lineD.current
        dampA += damping * (a - dampA)
        dampB += damping * (b - dampB)
        dampC += damping * (c - dampC)
        dampD += damping * (d - dampD)
        // Normalized Hadamard matrix preserves energy instead of accumulating feedback.
        let fbA = (dampA + dampB + dampC + dampD) * 0.5
        let fbB = (dampA - dampB + dampC - dampD) * 0.5
        let fbC = (dampA + dampB - dampC - dampD) * 0.5
        let fbD = (dampA - dampB - dampC + dampD) * 0.5
        lineA.push((l + r) * 0.25 + fbA * gainA)
        lineB.push((l - r) * 0.25 + fbB * gainB)
        lineC.push((r - l) * 0.25 + fbC * gainC)
        lineD.push((-l - r) * 0.25 + fbD * gainD)
        return ((a + b + c - d) * 0.35, (a - b + c + d) * 0.35)
    }

    mutating func reset() {
        leftA.reset(); leftB.reset(); rightA.reset(); rightB.reset()
        lineA.reset(); lineB.reset(); lineC.reset(); lineD.reset()
        dampA = 0; dampB = 0; dampC = 0; dampD = 0
    }

    private struct Delay {
        private var buffer: [Double]
        private var index = 0
        init(frames: Int) { buffer = [Double](repeating: 0, count: frames) }
        var current: Double { buffer[index] }
        mutating func push(_ value: Double) {
            buffer[index] = abs(value) < 1e-20 ? 0 : value
            index += 1
            if index == buffer.count { index = 0 }
        }
        mutating func reset() {
            buffer.withUnsafeMutableBufferPointer { $0.baseAddress?.update(repeating: 0, count: $0.count) }
            index = 0
        }
    }

    private struct Diffuser {
        private var delay: Delay
        private let feedback: Double
        init(frames: Int, feedback: Double) {
            delay = Delay(frames: frames)
            self.feedback = feedback
        }
        mutating func process(_ input: Double) -> Double {
            let output = delay.current - feedback * input
            delay.push(input + feedback * output)
            return output
        }
        mutating func reset() { delay.reset() }
    }
}
