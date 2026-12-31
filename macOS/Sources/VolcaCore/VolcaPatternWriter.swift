import Foundation

public enum VolcaPatternWriter {
    /// Check every affected pattern before writing any of them. Keep each acknowledged
    /// (or fully read-back) pattern independent so a cancelled/failed batch retains its progress.
    @MainActor
    public static func transfer(channel: UInt8, desired: [VolcaPattern], originals: [Int: VolcaPattern],
                                query: VolcaLibraryReader.Query, send: VolcaSampleWriter.Send,
                                shouldStop: () -> Bool, progress: (SampleTransferProgress) -> Void,
                                starting: (Int) -> Void, verified: (VolcaPattern) -> Void) async throws {
        var toWrite: [VolcaPattern] = []
        var alreadyVerified: [VolcaPattern] = []
        func report(_ completed: Int, _ detail: String) {
            progress(SampleTransferProgress(completed: completed, total: desired.count * 2, detail: detail))
        }
        for (checked, target) in desired.enumerated() {
            try Task.checkCancellation()
            if shouldStop() { return }
            let label = String(format: "pattern %02d", target.id + 1)
            report(checked, "Checking device \(label)")
            let actual = try await read(channel: channel, index: target.id, query: query)
            if actual == target {
                alreadyVerified.append(target)
            } else {
                guard actual == originals[target.id] else { throw PatternEditError.conflict(target.id) }
                toWrite.append(target)
            }
        }
        for target in alreadyVerified { verified(target) }
        var done = alreadyVerified.count
        for target in toWrite {
            try Task.checkCancellation()
            if shouldStop() { return }
            let label = String(format: "pattern %02d", target.id + 1)
            let write = try VolcaWriteRequest(channel: channel, pattern: target)
            report(desired.count + done, "Sending \(label) · \(target.displayName)")
            starting(target.id)
            let acknowledged = try await write.sendFinal(using: send)
            try await Task.sleep(for: .milliseconds(150))
            report(desired.count + done, acknowledged ? "Verifying \(label)" : "Verifying \(label) after missing acknowledgement")
            let actual = try await read(channel: channel, index: target.id, query: query)
            guard actual == target else { throw PatternEditError.verification(target.id) }
            verified(target)
            done += 1
        }
        report(desired.count + done, "Verified \(done) patterns")
    }

    @MainActor
    private static func read(channel: UInt8, index: Int, query: VolcaLibraryReader.Query) async throws -> VolcaPattern {
        let request = try VolcaReadRequest(channel: channel, command: .pattern, index: index, byteCount: 7936)
        return try VolcaPattern(id: index, raw: await VolcaLibraryReader.read(request, query: query))
    }
}
