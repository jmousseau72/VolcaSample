import Foundation

/// When the ticks of a MIDI clock are due. The next tick is kept between calls,
/// so rounding and tempo changes never make the clock drift or jump.
public struct MIDIClockSchedule: Sendable {
    public static let ticksPerBeat = 24
    private var next: Double?

    public init() {}

    /// The ticks due before `limit`, in seconds. After a long pause it carries on from `now`
    /// and does not make up for the ticks that were missed.
    public mutating func ticks(from now: Double, before limit: Double, tempo: Int) -> [Double] {
        let interval = 60 / Double(max(1, tempo) * Self.ticksPerBeat)
        var tick = next ?? now
        if tick < now - 0.1 { tick = now }
        var due: [Double] = []
        while tick < limit {
            due.append(tick)
            tick += interval
        }
        next = tick
        return due
    }
}
