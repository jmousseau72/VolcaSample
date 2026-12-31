import XCTest
import AVFoundation
@testable import VolcaCore

final class SampleEditingTests: XCTestCase {
    private func sample(_ id: Int, _ name: String, _ pcm: [UInt8]) throws -> VolcaSample {
        try VolcaSample(id: id, header: VolcaSampleHeader(name: name, frameCount: pcm.count / 2), pcm: pcm)
    }

    func testHeaderAndWritePackingRoundTrip() throws {
        let original = try sample(151, "Test", [0, 128, 255, 127, 1, 2, 3, 255])
        XCTAssertEqual(try VolcaSampleHeader(bytes: original.header.bytes), original.header)
        for (command, readCommand, expected) in [(VolcaWriteRequest.Command.sampleHeader, VolcaReadRequest.Command.sampleHeader, original.header.bytes),
                                                 (.sampleAudio, .sampleAudio, original.pcm)] {
            let packet = try VolcaWriteRequest(channel: 2, command: command, sample: original)
            XCTAssertEqual(packet.bytes.prefix(9), [0xF0, 0x42, 0x32, 0, 1, 0x2D, command.rawValue, 23, 1])
            let request = try VolcaReadRequest(channel: 2, command: readCommand, index: original.id, byteCount: expected.count)
            XCTAssertEqual(try request.decode(packet.bytes), expected)
            XCTAssertNoThrow(try packet.validate([0xF0, 0x42, 0x32, 0, 1, 0x2D, 0x23, 0xF7]))
            XCTAssertThrowsError(try packet.validate([0xF0, 0x42, 0x32, 0, 1, 0x2D, 0x25, 0xF7]))
            XCTAssertThrowsError(try packet.validate([0xF0, 0x42, 0x30, 0, 1, 0x2D, 0x23, 0xF7]))
        }
    }

    func testLargeWriteTimeoutsAllowForTheSendingSpeed() throws {
        let source = try sample(150, "Long", [UInt8](repeating: 0, count: 93_750))
        let request = try VolcaWriteRequest(channel: 0, command: .sampleAudio, sample: source)
        XCTAssertEqual(request.bytes.count, 107_153)
        XCTAssertEqual(request.transmissionSeconds, 2.679, accuracy: 0.001)
        XCTAssertGreaterThan(Double(request.transmissionTimeoutMilliseconds), request.transmissionSeconds * 1000 + 10_000)
        XCTAssertGreaterThan(request.replyTimeoutMilliseconds, VolcaWriteRequest.acknowledgementTimeoutMilliseconds)
    }

    @MainActor
    func testBusyVolcaIsAskedAgain() async throws {
        let request = try VolcaWriteRequest(channel: 0, command: .sampleHeader, sample: .empty(slot: 7))
        func reply(_ status: UInt8) -> [UInt8] { [0xF0, 0x42, 0x30, 0, 1, 0x2D, status, 0xF7] }
        var replies = [reply(0x24), reply(0x24), reply(0x23)]
        var sent = 0
        let accepted = try await request.sendWhenReady { message in
            XCTAssertEqual(message, request)
            sent += 1
            return replies.removeFirst()
        }
        XCTAssertEqual(accepted, reply(0x23))
        XCTAssertEqual(sent, 3)
        // Other errors are final.
        sent = 0
        let refused = try await request.sendWhenReady { _ in sent += 1; return reply(0x25) }
        XCTAssertEqual(refused, reply(0x25))
        XCTAssertEqual(sent, 1)
    }

    func testTrimReverseAndNormalize() throws {
        let source = try sample(5, "Source", [0, 0, 0, 192, 0, 32, 0, 0])
        var edit = SampleEdit(source)
        edit.start = 1
        edit.end = 3
        edit.reverse = true
        edit.normalize = true
        edit.name = "Edited"
        edit.level = 32768
        edit.speed = 8192
        let result = try edit.apply(to: source)
        XCTAssertEqual(result.header.name, "Edited")
        XCTAssertEqual(result.header.frameCount, 2)
        XCTAssertEqual(result.header.level, 32768)
        XCTAssertEqual(result.speedRatio, 0.5)
        XCTAssertEqual(result.pcm, [0, 64, 1, 128])
        XCTAssertEqual(source.pcm.count, 8)
    }

    func testImportResamplesStereoAudio() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        defer { try? FileManager.default.removeItem(at: url) }
        let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4800)!
        buffer.frameLength = 4800
        for index in 0..<4800 {
            buffer.floatChannelData![0][index] = 0.25
            buffer.floatChannelData![1][index] = 0.25
        }
        do {
            let wav = try AVAudioFile(forWriting: url, settings: format.settings)
            try wav.write(from: buffer)
        }
        let converted = try AudioSampleImport.read(url, slot: 150)
        XCTAssertEqual(converted.id, 150)
        XCTAssertEqual(converted.header.frameCount, 3125, accuracy: 2)
        XCTAssertTrue(converted.hasAudio)
        XCTAssertGreaterThan(converted.waveformEnvelope(count: 10).map(\.maximum).max() ?? 0, 0.2)
    }

    @MainActor
    func testTransferChecksAllSlotsAndVerifiesBeforeMarkingComplete() async throws {
        let blank = try VolcaSample.empty(slot: 150)
        let desired = try sample(150, "Test", [1, 2, 3, 4])
        var actual = blank
        var sent: [VolcaWriteRequest.Command] = []
        var reads = 0
        var verified: [VolcaSample] = []
        let query: VolcaLibraryReader.Query = { request in
            reads += 1
            let slot = request.index == 150 ? actual : try VolcaSample.empty(slot: request.index)
            let command: VolcaWriteRequest.Command = request.command == .sampleHeader ? .sampleHeader : .sampleAudio
            return try VolcaWriteRequest(channel: request.channel, command: command, sample: slot).bytes
        }
        try await VolcaSampleWriter.transfer(channel: 0, desired: [desired], originals: [150: blank], query: query, send: { request in
            XCTAssertGreaterThanOrEqual(reads, 200)
            XCTAssertTrue(verified.isEmpty)
            sent.append(request.command)
            if request.command == .sampleAudio { actual = desired }
            return [0xF0, 0x42, 0x30, 0, 1, 0x2D, 0x23, 0xF7]
        }, shouldStop: { false }, progress: { _ in }, starting: { XCTAssertEqual($0, 150) }, verified: { verified.append($0) })
        XCTAssertEqual(sent, [.sampleHeader, .sampleAudio])
        XCTAssertEqual(verified, [desired])
    }

    @MainActor
    func testTransferConflictDoesNotSendAnyWrite() async throws {
        let blank = try VolcaSample.empty(slot: 150)
        let desired = try sample(150, "New", [1, 2])
        let external = try sample(150, "Existing", [3, 4])
        do {
            try await VolcaSampleWriter.transfer(channel: 0, desired: [desired], originals: [150: blank], query: { request in
                let slot = request.index == 150 ? external : try VolcaSample.empty(slot: request.index)
                let command: VolcaWriteRequest.Command = request.command == .sampleHeader ? .sampleHeader : .sampleAudio
                return try VolcaWriteRequest(channel: request.channel, command: command, sample: slot).bytes
            }, send: { _ in XCTFail("Conflict must not write"); return [] }, shouldStop: { false }, progress: { _ in }, starting: { _ in XCTFail() }, verified: { _ in XCTFail() })
            XCTFail("Expected conflict")
        } catch SampleEditError.conflict(let slot) { XCTAssertEqual(slot, 150) }
    }

    @MainActor
    func testLostFinalAcknowledgementCanBeRecoveredByExactReadback() async throws {
        let blank = try VolcaSample.empty(slot: 150)
        let desired = try sample(150, "Test", [1, 2, 3, 4])
        var actual = blank
        var sent: [VolcaWriteRequest.Command] = []
        var verified: [VolcaSample] = []
        let query: VolcaLibraryReader.Query = { request in
            let slot = request.index == 150 ? actual : try VolcaSample.empty(slot: request.index)
            let command: VolcaWriteRequest.Command = request.command == .sampleHeader ? .sampleHeader : .sampleAudio
            return try VolcaWriteRequest(channel: request.channel, command: command, sample: slot).bytes
        }
        try await VolcaSampleWriter.transfer(channel: 0, desired: [desired], originals: [150: blank], query: query, send: { request in
            sent.append(request.command)
            if request.command == .sampleAudio {
                actual = desired
                throw VolcaWriteError.acknowledgementTimeout(slot: 150, command: .sampleAudio)
            }
            return [0xF0, 0x42, 0x30, 0, 1, 0x2D, 0x23, 0xF7]
        }, shouldStop: { false }, progress: { _ in }, starting: { _ in }, verified: { verified.append($0) })
        XCTAssertEqual(sent, [.sampleHeader, .sampleAudio])
        XCTAssertEqual(verified, [desired])
    }

    @MainActor
    func testMissingHeaderAcknowledgementNeverSendsAudio() async throws {
        let blank = try VolcaSample.empty(slot: 150)
        let desired = try sample(150, "Test", [1, 2])
        var sent: [VolcaWriteRequest.Command] = []
        do {
            try await VolcaSampleWriter.transfer(channel: 0, desired: [desired], originals: [150: blank], query: { request in
                try VolcaWriteRequest(channel: request.channel, command: .sampleHeader, sample: .empty(slot: request.index)).bytes
            }, send: { request in
                sent.append(request.command)
                throw VolcaWriteError.acknowledgementTimeout(slot: request.index, command: request.command)
            }, shouldStop: { false }, progress: { _ in }, starting: { _ in }, verified: { _ in XCTFail("Unverified write") })
            XCTFail("Expected header failure")
        } catch VolcaWriteError.acknowledgementTimeout(let slot, let command) {
            XCTAssertEqual(slot, 150)
            XCTAssertEqual(command, .sampleHeader)
        }
        XCTAssertEqual(sent, [.sampleHeader])
    }
}
