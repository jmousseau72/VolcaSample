import XCTest
@testable import VolcaCore

final class VolcaLibraryTests: XCTestCase {
    private func reply(for request: VolcaReadRequest, raw: [UInt8]) -> [UInt8] {
        var packet = Array(request.bytes.dropLast())
        packet[6] += 0x30
        for start in stride(from: 0, to: raw.count, by: 7) {
            let group = raw[start..<min(start + 7, raw.count)]
            var mask: UInt8 = 0
            for (bit, byte) in group.enumerated() { mask |= (byte >> 7) << bit }
            packet.append(mask)
            packet.append(contentsOf: group.map { $0 & 127 })
        }
        packet.append(0xF7)
        return packet
    }

    private func pattern() -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: 7936)
        bytes.replaceSubrange(0..<4, with: "PTST".utf8)
        bytes.replaceSubrange(7932..<7936, with: "PTED".utf8)
        bytes.replaceSubrange(16..<20, with: "Beat".utf8)
        bytes[8] = 0x01
        bytes[9] = 0x80
        bytes[128] = 130
        bytes[130] = 0x03
        bytes[131] = 0x80
        bytes[137] = 16
        return bytes
    }

    func testReadRequestAndSevenBitDecoder() throws {
        let request = try VolcaReadRequest(channel: 3, command: .sampleAudio, index: 130, byteCount: 8)
        XCTAssertEqual(request.bytes, [0xF0, 0x42, 0x33, 0, 1, 0x2D, 0x1F, 2, 1, 0xF7])
        let raw: [UInt8] = [0, 128, 255, 127, 250, 12, 99, 129]
        let packed = reply(for: request, raw: raw)
        XCTAssertEqual(packed.count, request.expectedReplyLength)
        XCTAssertEqual(try request.decode(packed), raw)
        var wrong = packed
        wrong[7] = 3
        XCTAssertThrowsError(try request.decode(wrong))
        XCTAssertThrowsError(try request.decode(Array(packed.dropLast())))
        XCTAssertThrowsError(try request.decode([0xF0, 0x42, 0x33, 0, 1, 0x2D, 0x24, 0xF7])) { error in
            XCTAssertEqual(error as? VolcaReadError, .busy)
        }
    }

    func testSampleAndPatternMetadata() throws {
        var header = [UInt8](repeating: 0, count: 32)
        header.replaceSubrange(0..<4, with: "Kick".utf8)
        header[24] = 2
        header[28] = 255
        header[29] = 255
        header[31] = 64
        let sample = try VolcaSample(id: 130, header: VolcaSampleHeader(bytes: header), pcm: [0, 128, 255, 127])
        XCTAssertEqual(sample.name, "Kick")
        XCTAssertEqual(sample.levelPercent, 100)
        XCTAssertEqual(sample.speedRatio, 1)
        let envelope = sample.waveformEnvelope(count: 1)
        XCTAssertEqual(envelope.first?.minimum, -1)
        XCTAssertEqual(envelope.first?.maximum, 32767.0 / 32768)
        let signed = sample.waveformEnvelope(count: 2)
        XCTAssertEqual(signed.first?.maximum, -1)
        XCTAssertEqual(signed.last?.minimum, 32767.0 / 32768)
        XCTAssertThrowsError(try VolcaSample(id: 130, header: sample.header, pcm: [0, 128]))
        header[27] = 255
        XCTAssertThrowsError(try VolcaSampleHeader(bytes: header))
        let sequence = try VolcaPattern(id: 0, raw: pattern())
        XCTAssertEqual(sequence.name, "Beat")
        XCTAssertEqual(sequence.tracks.count, 10)
        XCTAssertEqual(sequence.tracks[0].sampleIndex, 130)
        XCTAssertTrue(sequence.tracks[0].enabled)
        XCTAssertTrue(sequence.tracks[0].hasHit(at: 15))
        XCTAssertFalse(sequence.isStepActive(1))
        XCTAssertEqual(sequence.hitCount, 3)
        var malformed = pattern()
        malformed[128] = 200
        XCTAssertThrowsError(try VolcaPattern(id: 0, raw: malformed))
    }

    @MainActor
    func testFullLibraryReadIncludesEmptySlotsAndPreservesPCM() async throws {
        var requests: [VolcaReadRequest] = []
        var latest: LibraryReadProgress?
        let audio: [UInt8] = [0, 128, 255, 127]
        let query: VolcaLibraryReader.Query = { [self] request in
            requests.append(request)
            switch request.command {
            case .sampleHeader:
                var raw = [UInt8](repeating: 0, count: 32)
                if request.index == 130 {
                    raw.replaceSubrange(0..<4, with: "Kick".utf8)
                    raw[24] = 2
                    raw[31] = 64
                }
                return reply(for: request, raw: raw)
            case .sampleAudio: return reply(for: request, raw: audio)
            case .pattern: return reply(for: request, raw: pattern())
            }
        }
        let catalog = try await VolcaLibraryReader.readCatalog(channel: 0, query: query) { latest = $0 }
        XCTAssertEqual(latest?.completed, 216)
        XCTAssertEqual(catalog.samples[130].audioByteCount, 4)
        XCTAssertFalse(catalog.samples[130].hasAudio)
        XCTAssertNil(catalog.pcmSHA256)
        let library = try await VolcaLibraryReader.readAudio(in: catalog, channel: 0, query: query, progress: { latest = $0 }, update: { _ in })
        XCTAssertEqual(requests.count, 218)
        XCTAssertEqual(library.samples.count, 200)
        XCTAssertEqual(library.patterns.count, 16)
        XCTAssertEqual(library.occupiedCount, 1)
        XCTAssertEqual(library.samples[130].pcm, audio)
        XCTAssertTrue(library.samples[129].isEmpty)
        XCTAssertEqual(library.audioBytes, 4)
        XCTAssertEqual(library.pcmSHA256, "2aed958d5854d1f6c01ab0dbb269214baaca68bdbec3a918a2f2b7fe74432dc6")
        XCTAssertEqual(latest?.completed, 1)
    }

    @MainActor
    func testReadStopsAfterBoundedInvalidReplyRetries() async throws {
        var requests = 0
        do {
            _ = try await VolcaLibraryReader.readCatalog(channel: 0) { _ in
                requests += 1
                return [0xF0, 0xF7]
            } progress: { _ in }
            XCTFail("Expected invalid response")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("Sample 000"))
        }
        XCTAssertEqual(requests, 3)
    }

    func testUniversalPacketSysExFraming() {
        let words: [UInt32] = [0x30160102, 0x03040506, 0x21903C7F, 0x30260708, 0x090A0B0C, 0x30320D0E, 0]
        let bytes = words.withUnsafeBufferPointer { MIDIUniversalPacket.sysExBytes($0) }
        XCTAssertEqual(bytes, [0xF0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 0xF7])
        let complete: [UInt32] = [0x30044250, 0x00110000]
        XCTAssertEqual(complete.withUnsafeBufferPointer { MIDIUniversalPacket.sysExBytes($0) }, [0xF0, 0x42, 0x50, 0, 0x11, 0xF7])
    }

    @MainActor
    func testShortAudioNeverBecomesPlayableData() async throws {
        var raw = [UInt8](repeating: 0, count: 32)
        raw[24] = 4
        let header = try VolcaSampleHeader(bytes: raw)
        let catalog = VolcaLibrary(samples: [VolcaSample(id: 0, header: header)], patterns: [])
        var audioAttempts = 0
        let snapshot = try await VolcaLibraryReader.readAudio(in: catalog, channel: 0) { request in
            if request.command == .sampleHeader { return reply(for: request, raw: raw) }
            audioAttempts += 1
            return reply(for: request, raw: [0, 0, 1, 1])
        } progress: { _ in } update: { _ in }
        XCTAssertEqual(audioAttempts, 3)
        XCTAssertEqual(snapshot.occupiedCount, 1)
        XCTAssertEqual(snapshot.downloadedAudioCount, 0)
        XCTAssertEqual(snapshot.samples[0].audioByteCount, 8)
        XCTAssertTrue(snapshot.samples[0].pcm.isEmpty)
        XCTAssertNotNil(snapshot.samples[0].audioError)
    }


    @MainActor
    func testIncompleteAudioRetryCanRecover() async throws {
        var raw = [UInt8](repeating: 0, count: 32)
        raw[24] = 2
        let header = try VolcaSampleHeader(bytes: raw)
        let catalog = VolcaLibrary(samples: [VolcaSample(id: 0, header: header)], patterns: [])
        let pcm: [UInt8] = [0, 128, 255, 127]
        var attempts = 0
        let snapshot = try await VolcaLibraryReader.readAudio(in: catalog, channel: 0) { request in
            if request.command == .sampleHeader { return reply(for: request, raw: raw) }
            attempts += 1
            if attempts == 1 { throw VolcaReadError.incompleteReply(received: 10) }
            return reply(for: request, raw: pcm)
        } progress: { _ in } update: { _ in }
        XCTAssertEqual(attempts, 2)
        XCTAssertEqual(snapshot.downloadedAudioCount, 1)
        XCTAssertEqual(snapshot.samples[0].pcm, pcm)
    }


    func testExpectedLengthAssemblyRecoversPrematureEndMarkers() throws {
        let request = try VolcaReadRequest(channel: 0, command: .sampleAudio, index: 130, byteCount: 64)
        let raw = (0..<64).map { UInt8(($0 * 29) % 256) }
        let expected = reply(for: request, raw: raw)
        var accumulator = SysExAccumulator(maximumLength: 256, expectedReply: request)
        XCTAssertTrue(accumulator.append(Array(expected.prefix(17)) + [0xF7, 0xF8]).isEmpty)
        XCTAssertTrue(accumulator.append(Array(expected[17..<43]) + [0xF7]).isEmpty)
        let messages = accumulator.append(Array(expected.dropFirst(43)))
        XCTAssertEqual(messages, [expected])
        XCTAssertEqual(accumulator.prematureEndCount, 2)
        XCTAssertEqual(try request.decode(messages[0]), raw)
    }

    func testExpectedLengthNeverJoinsSeparateFramesOrSuppressesBusyReply() throws {
        let request = try VolcaReadRequest(channel: 0, command: .sampleAudio, index: 1, byteCount: 8)
        let expected = reply(for: request, raw: [1, 2, 3, 4, 5, 6, 7, 8])
        var accumulator = SysExAccumulator(maximumLength: 256, expectedReply: request)
        let short = Array(expected.prefix(12)) + [0xF7]
        XCTAssertTrue(accumulator.append(short).isEmpty)
        XCTAssertEqual(accumulator.pendingByteCount, 12)
        let unrelated = [UInt8](arrayLiteral: 0xF0, 0x42, 0x30, 0, 1, 0x2D, 0x24, 0xF7)
        XCTAssertEqual(accumulator.append(unrelated), [unrelated])
        XCTAssertThrowsError(try request.decode(unrelated)) { error in
            XCTAssertEqual(error as? VolcaReadError, .busy)
        }
        XCTAssertEqual(accumulator.append(expected), [expected])
        // Even with every data byte present, a missing final terminator must not be synthesized.
        XCTAssertTrue(accumulator.append(Array(expected.dropLast())).isEmpty)
        XCTAssertEqual(accumulator.append(unrelated), [unrelated])
    }

    func testUnexpectedSlotIsNotEligibleForPrematureEndRecovery() throws {
        let expected = try VolcaReadRequest(channel: 0, command: .sampleAudio, index: 1, byteCount: 8)
        let wrong = try VolcaReadRequest(channel: 0, command: .sampleAudio, index: 2, byteCount: 8)
        let bytes = reply(for: wrong, raw: [0, 1, 2, 3])
        var accumulator = SysExAccumulator(maximumLength: 256, expectedReply: expected)
        XCTAssertEqual(accumulator.append(bytes), [bytes])
        XCTAssertEqual(accumulator.prematureEndCount, 0)
        XCTAssertThrowsError(try expected.decode(bytes))
    }

}
