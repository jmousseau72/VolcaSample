import Foundation

public struct LibraryReadProgress: Equatable, Sendable {
    public let completed: Int
    public let total: Int
    public let detail: String
    public let occupied: Int
    public let audioBytes: Int
    public var fraction: Double { Double(completed) / Double(max(total, 1)) }

    public init(completed: Int = 0, total: Int = 216, detail: String = "Identifying device…", occupied: Int = 0, audioBytes: Int = 0) {
        self.completed = completed
        self.total = total
        self.detail = detail
        self.occupied = occupied
        self.audioBytes = audioBytes
    }
}

/// The catalog is published only after all 200 headers and 16 patterns validate.
/// Audio is then downloaded individually, preserving the catalog even when a PCM reply is short.
public enum VolcaLibraryReader {
    public typealias Query = (VolcaReadRequest) async throws -> [UInt8]
    public typealias Progress = (LibraryReadProgress) -> Void

    @MainActor
    public static func readCatalog(channel: UInt8, query: Query, progress: Progress) async throws -> VolcaLibrary {
        var samples: [VolcaSample] = []
        var patterns: [VolcaPattern] = []
        var totalBytes = 0
        var occupied = 0

        func report(_ detail: String) {
            progress(LibraryReadProgress(completed: samples.count + patterns.count, detail: detail, occupied: occupied, audioBytes: 0))
        }

        for index in 0..<200 {
            let label = String(format: "Sample %03d", index)
            report("Catalog · \(label)")
            do {
                let request = try VolcaReadRequest(channel: channel, command: .sampleHeader, index: index, byteCount: 32)
                let header = try VolcaSampleHeader(bytes: await read(request, query: query))
                let size = header.frameCount * 2
                guard totalBytes + size <= VolcaLibrary.maximumAudioBytes else { throw VolcaReadError.capacityExceeded }
                totalBytes += size
                if size > 0 { occupied += 1 }
                samples.append(VolcaSample(id: index, header: header))
            } catch is CancellationError { throw CancellationError() }
            catch { throw VolcaReadError.item(label, error.localizedDescription) }
        }
        for index in 0..<16 {
            let label = String(format: "Pattern %02d", index + 1)
            report("Catalog · \(label)")
            do {
                let request = try VolcaReadRequest(channel: channel, command: .pattern, index: index, byteCount: 7936)
                let data = try await read(request, query: query)
                patterns.append(try VolcaPattern(id: index, raw: data))
            } catch is CancellationError { throw CancellationError() }
            catch { throw VolcaReadError.item(label, error.localizedDescription) }
        }
        try Task.checkCancellation()
        report("Catalog received")
        return VolcaLibrary(samples: samples, patterns: patterns)
    }

    @MainActor
    public static func readAudio(in catalog: VolcaLibrary, channel: UInt8, query: Query,
                                 progress: Progress, update: (VolcaLibrary) -> Void) async throws -> VolcaLibrary {
        var library = catalog
        let missing = library.samples.filter { !$0.isEmpty && !$0.hasAudio }
        // Try pending items first when resuming a partially completed pass.
        let remaining = missing.filter { $0.audioError == nil } + missing.filter { $0.audioError != nil }
        for (completed, sample) in remaining.enumerated() {
            try Task.checkCancellation()
            let label = String(format: "Sample %03d", sample.id)
            func report(_ detail: String) {
                progress(LibraryReadProgress(completed: completed, total: remaining.count, detail: detail,
                                             occupied: library.occupiedCount, audioBytes: library.downloadedAudioBytes))
            }
            report("Audio · \(label) · \(sample.name)")
            do {
                // Let the device finish its last audio transfer before sending another request.
                try await Task.sleep(for: .milliseconds(150))
                let headerRequest = try VolcaReadRequest(channel: channel, command: .sampleHeader, index: sample.id, byteCount: 32)
                let currentHeader = try VolcaSampleHeader(bytes: await read(headerRequest, query: query))
                guard currentHeader == sample.header else {
                    throw VolcaReadError.sampleChanged
                }
                let request = try VolcaReadRequest(channel: channel, command: .sampleAudio, index: sample.id, byteCount: sample.audioByteCount)
                let pcm = try await read(request, query: query) { attempt in
                    report("Audio · \(label) · retry \(attempt)")
                }
                library = library.replacingSample(try VolcaSample(id: sample.id, header: sample.header, pcm: pcm))
            } catch is CancellationError { throw CancellationError() }
            catch let error as VolcaReadError {
                switch error {
                case .lengthMismatch, .incompleteReply, .invalidReply:
                    // A malformed complete reply cannot be used. Keep the unavailable audio marked.
                    library = library.replacingSample(VolcaSample(id: sample.id, header: sample.header, audioError: error.localizedDescription))
                default: throw VolcaReadError.item(label, error.localizedDescription)
                }
            } catch { throw VolcaReadError.item(label, error.localizedDescription) }
            try Task.checkCancellation()
            update(library)
        }
        progress(LibraryReadProgress(completed: remaining.count, total: remaining.count, detail: "Audio pass complete",
                                     occupied: library.occupiedCount, audioBytes: library.downloadedAudioBytes))
        return library
    }

    @MainActor
    static func read(_ request: VolcaReadRequest, query: Query, retry: (Int) -> Void = { _ in }) async throws -> [UInt8] {
        for attempt in 1...3 {
            try Task.checkCancellation()
            do {
                let response = try await query(request)
                try Task.checkCancellation()
                return try request.decode(response)
            } catch let error as VolcaReadError {
                switch error {
                case .lengthMismatch, .incompleteReply, .invalidReply, .busy:
                    guard attempt < 3 else { throw error }
                    retry(attempt)
                    try await Task.sleep(for: .milliseconds(400 * attempt))
                default: throw error
                }
            }
        }
        throw VolcaReadError.invalidReply("Read attempts exhausted.")
    }
}
