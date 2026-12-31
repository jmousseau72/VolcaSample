import Foundation

/// Sends changed samples, then changed patterns, so that a pattern never arrives
/// before the samples it uses. Both lists are checked before anything is written.
public enum VolcaLibraryWriter {
    @MainActor
    public static func transfer(channel: UInt8, samples: [VolcaSample], sampleOriginals: [Int: VolcaSample],
                                patterns: [VolcaPattern], patternOriginals: [Int: VolcaPattern],
                                query: VolcaLibraryReader.Query, send: VolcaSampleWriter.Send,
                                shouldStop: () -> Bool, progress: (SampleTransferProgress) -> Void,
                                startingSample: (Int) -> Void, verifiedSample: (VolcaSample) -> Void,
                                startingPattern: (Int) -> Void, verifiedPattern: (VolcaPattern) -> Void) async throws {
        let checkSteps = samples.isEmpty ? 0 : patterns.count
        let sampleSteps = samples.isEmpty ? 0 : 200 + samples.count
        let total = checkSteps + sampleSteps + patterns.count * 2
        func report(_ step: SampleTransferProgress, after offset: Int) {
            progress(SampleTransferProgress(completed: offset + step.completed, total: total, detail: step.detail))
        }

        if !samples.isEmpty {
            // The pattern writer checks again, but only after the samples are written.
            for (index, target) in patterns.enumerated() {
                try Task.checkCancellation()
                if shouldStop() { return }
                progress(SampleTransferProgress(completed: index, total: total,
                                                detail: String(format: "Checking device pattern %02d", target.id + 1)))
                let request = try VolcaReadRequest(channel: channel, command: .pattern, index: target.id, byteCount: 7936)
                let actual = try VolcaPattern(id: target.id, raw: await VolcaLibraryReader.read(request, query: query))
                guard actual == target || actual == patternOriginals[target.id] else { throw PatternEditError.conflict(target.id) }
            }
            try await VolcaSampleWriter.transfer(channel: channel, desired: samples, originals: sampleOriginals,
                                                 query: query, send: send, shouldStop: shouldStop,
                                                 progress: { report($0, after: checkSteps) },
                                                 starting: startingSample, verified: verifiedSample)
        }
        if patterns.isEmpty || shouldStop() { return }
        try await VolcaPatternWriter.transfer(channel: channel, desired: patterns, originals: patternOriginals,
                                              query: query, send: send, shouldStop: shouldStop,
                                              progress: { report($0, after: checkSteps + sampleSteps) },
                                              starting: startingPattern, verified: verifiedPattern)
    }
}
