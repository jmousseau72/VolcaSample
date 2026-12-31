import XCTest
@testable import VolcaCore

final class MIDIClockScheduleTests: XCTestCase {
    func testTicksStayEvenAcrossCallsAndTempoChanges() {
        var schedule = MIDIClockSchedule()
        var ticks: [Double] = []
        // 120 BPM is 48 ticks a second, asked for in uneven steps.
        for step in 0..<100 { ticks += schedule.ticks(from: Double(step) * 0.01, before: Double(step + 1) * 0.01, tempo: 120) }
        XCTAssertEqual(ticks.count, 48)
        for (first, second) in zip(ticks, ticks.dropFirst()) { XCTAssertEqual(second - first, 1.0 / 48, accuracy: 1e-9) }
        let faster = schedule.ticks(from: 1, before: 2, tempo: 240)
        XCTAssertEqual(faster[0], ticks[47] + 1.0 / 48, accuracy: 1e-9)
        XCTAssertEqual(faster[1] - faster[0], 1.0 / 96, accuracy: 1e-9)
    }

    func testMissedTicksAreNotSentInABurst() {
        var schedule = MIDIClockSchedule()
        _ = schedule.ticks(from: 0, before: 0.06, tempo: 120)
        let ticks = schedule.ticks(from: 10, before: 10.06, tempo: 120)
        XCTAssertEqual(ticks.first, 10)
        XCTAssertEqual(ticks.count, 3)
    }
}
