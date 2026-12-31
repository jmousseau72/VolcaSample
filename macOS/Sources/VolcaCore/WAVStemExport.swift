import Foundation

/// Numbered, time-aligned stereo stems using one isolated render per Volca part.
/// The linear reverb is evaluated independently for each part's contribution
/// so summing the stems restores the mix before the final output clip.
public enum WAVStemExport {
    public struct Result: Equatable, Sendable {
        public let directory: URL
        public let stemCount: Int
    }

    public static func write(_ pattern: VolcaPattern, samples: [VolcaSample], tempo: Int, reverbMix: Double,
                             in parent: URL, progress: (WAVLibraryExport.Progress) async -> Void = { _ in }) async throws -> Result {
        let plan = try WAVExport.preparePattern(pattern, samples: samples)
        let total = pattern.tracks.count
        let directory = try await ExportDirectory.write(in: parent, name: folderName(pattern, tempo: tempo) + " Stems") { staging in
            try await writeParts(plan, samples: samples, tempo: tempo, reverbMix: reverbMix, in: staging) { index, fileName in
                await progress(.init(completed: index, total: total, currentFile: fileName))
            }
            await progress(.init(completed: total, total: total, currentFile: "Finishing stem export"))
        }
        return Result(directory: directory, stemCount: total)
    }

    static func folderName(_ pattern: VolcaPattern, tempo: Int) -> String {
        let slot = String(format: "%02d", pattern.id + 1)
        let bpm = max(40, min(240, tempo))
        return "\(slot) - \(WAVExport.fileNameComponent(pattern.displayName)) - \(bpm) BPM"
    }

    static func writeParts(_ plan: PatternPreviewPlan, samples: [VolcaSample], tempo: Int, reverbMix: Double,
                           in directory: URL, progress: (Int, String) async -> Void) async throws {
        // All files start at frame zero, include exactly the same active steps,
        // and leave the same space for any reverb decay. A muted, empty or
        // otherwise silent part is represented by an equally long silent WAV.
        let cycleFrames = PreviewMixer.cycleFrameCount(activeSteps: plan.activeSteps.count, tempo: tempo)
        let tail = plan.hasReverbHits && reverbMix.isFinite && reverbMix > 0 ? PreviewReverb.tailFrames : 0
        let alignedFrames = cycleFrames + tail
        for track in plan.pattern.tracks {
            let part = String(format: "%02d", track.id + 1)
            let slot = String(format: "%03d", track.sampleIndex)
            let name = samples.first(where: { $0.id == track.sampleIndex })?.name ?? "Unavailable"
            let fileName = "Part \(part) - \(slot) \(WAVExport.fileNameComponent(name)).wav"
            await progress(track.id, fileName)
            try Task.checkCancellation()
            let isolated = plan.isolatingPart(track.id)
            do {
                let result = try WAVExport.writePatternStem(isolated, tempo: tempo, reverbMix: reverbMix,
                                                            alignedFrames: alignedFrames, to: directory.appendingPathComponent(fileName))
                guard result.frameCount == alignedFrames else {
                    throw WAVExportError.stemLengthMismatch(expected: alignedFrames, received: result.frameCount)
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                throw VolcaReadError.item("Part \(part) · \(name)", error.localizedDescription)
            }
        }
    }
}
