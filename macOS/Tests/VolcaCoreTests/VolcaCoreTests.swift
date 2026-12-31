import XCTest
@testable import VolcaCore

final class VolcaCoreTests: XCTestCase {
    private let reply: [UInt8] = [0xF0, 0x42, 0x50, 1, 9, 17, 0x2D, 1, 8, 0, 0, 0, 0, 0, 0xF7]

    func testIdentityHandshakeAndStaleEcho() {
        XCTAssertEqual(VolcaIdentity.request(echo: 17), [0xF0, 0x42, 0x50, 0, 17, 0xF7])
        XCTAssertEqual(VolcaIdentity.parse(reply, echo: 17), .identified(channel: 9))
        XCTAssertEqual(VolcaIdentity.parse(reply, echo: 18), .unrelated)
        var wrong = reply
        wrong[6] = 0x2C
        XCTAssertEqual(VolcaIdentity.parse(wrong, echo: 17), .wrongModel)
        wrong = reply
        wrong[4] = 16
        XCTAssertEqual(VolcaIdentity.parse(wrong, echo: 17), .wrongModel)
    }

    func testFragmentedSysExWithRealtimeAndMultipleMessages() {
        var accumulator = SysExAccumulator()
        XCTAssertTrue(accumulator.append([0x90, 0x30, 0x7F] + Array(reply.prefix(5))).isEmpty)
        XCTAssertEqual(accumulator.pendingByteCount, 5)
        XCTAssertEqual(accumulator.append([0xF8] + Array(reply.dropFirst(5)) + reply), [reply, reply])
        XCTAssertEqual(accumulator.pendingByteCount, 0)
    }

    func testMalformedAndOversizedFramesRecover() {
        var accumulator = SysExAccumulator(maximumLength: 15)
        XCTAssertTrue(accumulator.append([0xF0, 1, 0x90, 0xF7]).isEmpty)
        XCTAssertTrue(accumulator.append([0xF0] + Array(repeating: 1, count: 30) + [0xF7]).isEmpty)
        XCTAssertEqual(accumulator.append(reply), [reply])
    }

    func testEndpointPairing() {
        let input = MIDIEndpoint(id: 1, name: "MIDI IN", deviceName: "volca sample 2", deviceID: 99, direction: .input)
        let output = MIDIEndpoint(id: 2, name: "MIDI OUT", deviceName: "volca sample 2", deviceID: 99, direction: .output)
        let other = MIDIEndpoint(id: 3, name: "Other MIDI", deviceName: "Keyboard", deviceID: 88, direction: .output)
        let mismatched = MIDIEndpoint(id: 4, name: "volca sample", deviceName: "volca sample 2", deviceID: 100, direction: .output)
        XCTAssertEqual(VolcaPorts.discover(in: [other]), .missing)
        XCTAssertEqual(VolcaPorts.discover(in: [input, other]), .incomplete)
        XCTAssertEqual(VolcaPorts.discover(in: [input, output, other]), .available(VolcaPorts(input: input, output: output)))
        XCTAssertEqual(VolcaPorts.discover(in: [input, output, mismatched]), .ambiguous)
        XCTAssertEqual(VolcaPorts.discover(in: [input, mismatched]), .ambiguous)
    }
}
