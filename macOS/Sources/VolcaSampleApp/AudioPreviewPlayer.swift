import AVFoundation
import Foundation
import SwiftUI
import VolcaCore

/// Synchronization between the main-thread transport and the native audio render callback.
/// The real-time callback never waits for a contended control lock.
private final class LockedPreviewMixer: @unchecked Sendable {
    private let lock = NSLock()
    private var mixer = PreviewMixer()
    private let clockLock = NSLock()
    private var clock: (hostTime: UInt64, playhead: PreviewPlayhead)?

    /// Where the sequence was at the start of the latest audio buffer, and when that buffer
    /// is heard. It has its own lock, so that drawing never makes the audio skip a buffer.
    var latestClock: (hostTime: UInt64, playhead: PreviewPlayhead)? {
        clockLock.lock()
        defer { clockLock.unlock() }
        return clock
    }

    func resetClock() {
        clockLock.lock()
        clock = nil
        clockLock.unlock()
    }

    func change<T>(_ update: (inout PreviewMixer) throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try update(&mixer)
    }

    func render(frameCount: AVAudioFrameCount, hostTime: UInt64, buffers: UnsafeMutablePointer<AudioBufferList>) -> Bool {
        let outputs = UnsafeMutableAudioBufferListPointer(buffers)
        guard outputs.count == 2,
              let left = outputs[0].mData?.assumingMemoryBound(to: Float.self),
              let right = outputs[1].mData?.assumingMemoryBound(to: Float.self) else {
            for buffer in outputs {
                if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) }
            }
            return false
        }
        let frames = Int(frameCount)
        guard lock.try() else {
            left.update(repeating: 0, count: frames)
            right.update(repeating: 0, count: frames)
            return false
        }
        defer { lock.unlock() }
        let playhead = mixer.playhead
        guard playhead.state == .playing else {
            left.update(repeating: 0, count: frames)
            right.update(repeating: 0, count: frames)
            return false
        }
        if clockLock.try() {
            clock = (hostTime, playhead)
            clockLock.unlock()
        }
        for index in 0..<frames {
            let (l, r) = mixer.renderFrame()
            left[index] = l
            right[index] = r
        }
        return true
    }
}

@MainActor
final class AudioPreviewPlayer: ObservableObject {
    @Published private(set) var playhead = PreviewPlayhead.idle
    /// The pattern that starts when the playing one reaches its end.
    @Published private(set) var queuedPattern: Int?
    @Published private(set) var error: String?
    /// Counts the songs that played to their end, as opposed to being stopped.
    @Published private(set) var finishedSongs = 0
    @Published var tempo = 120 {
        didSet {
            guard playhead.target != .song else { return }
            mixer.change { $0.tempo = tempo }
            refreshPlayhead()
        }
    }
    @Published var loopPattern = true {
        didSet { if playhead.target != .song { mixer.change { $0.loopPattern = loopPattern } } }
    }
    /// Songs normally play once.
    @Published var loopSong = false {
        didSet { if playhead.target == .song { mixer.change { $0.loopPattern = loopSong } } }
    }
    @Published var volume = 0.65 {
        didSet { engine?.mainMixerNode.outputVolume = Float(volume) }
    }
    @Published var reverbMix = 0.35 {
        didSet {
            mixer.change { $0.reverbMix = reverbMix }
            UserDefaults.standard.set(reverbMix, forKey: "previewReverbMix")
        }
    }

    private let mixer = LockedPreviewMixer()
    private var engine: AVAudioEngine?
    private var source: AVAudioSourceNode?
    private var timer: Timer?
    private var idleTimer: Timer?
    private var lastUse = Date.distantPast
    /// How long the output stays open after a preview or the last pointer movement.
    /// Opening it takes about a tenth of a second, which is heard as a late start.
    private static let idleSeconds: TimeInterval = 30
    private var configurationObserver: NSObjectProtocol?

    init() {
        if let saved = UserDefaults.standard.object(forKey: "previewReverbMix") as? Double, saved.isFinite {
            reverbMix = max(0, min(1, saved))
        }
        mixer.change { $0.reverbMix = reverbMix }
    }

    /// Whether the next preview can start without opening the audio output.
    var isOutputOpen: Bool { engine?.isRunning == true }

    deinit {
        timer?.invalidate()
        idleTimer?.invalidate()
        if let configurationObserver { NotificationCenter.default.removeObserver(configurationObserver) }
        engine?.stop()
    }

    func playSample(_ sample: VolcaSample) {
        do {
            try mixer.change { try $0.selectSample(sample) }
            start()
        } catch { fail(error.localizedDescription) }
    }

    func playPattern(_ pattern: VolcaPattern, samples: [VolcaSample]) {
        do {
            let plan = try PatternPreviewPlan(pattern: pattern, samples: samples)
            mixer.change {
                $0.selectPattern(plan)
                $0.tempo = tempo
                $0.loopPattern = loopPattern
            }
            start()
        } catch { fail(error.localizedDescription) }
    }

    func toggleSample(_ sample: VolcaSample) {
        if toggleCurrent(.sample(sample.id)) { return }
        playSample(sample)
    }

    func togglePattern(_ pattern: VolcaPattern, samples: [VolcaSample]) {
        if toggleCurrent(.pattern(pattern.id)) { return }
        // While it waits its turn, pause and play act on the pattern before it.
        if queuedPattern == pattern.id, let target = playhead.target, toggleCurrent(target) { return }
        playPattern(pattern, samples: samples)
    }

    /// With Loop on, a playing pattern finishes before the selected one starts.
    /// Anything else that was playing or paused stops.
    func followSelection(_ pattern: VolcaPattern?, samples: [VolcaSample]) {
        guard let target = playhead.target else { return }
        guard case .pattern = target, playhead.state != .stopped, let pattern, pattern.activeSteps != 0,
              target == .pattern(pattern.id) || (playhead.state == .playing && loopPattern) else { stop(); return }
        do {
            let plan = try PatternPreviewPlan(pattern: pattern, samples: samples)
            mixer.change { $0.queuePattern(plan) }
            refreshPlayhead()
        } catch { fail(error.localizedDescription) }
    }

    func updatePattern(_ pattern: VolcaPattern, samples: [VolcaSample]) {
        guard playhead.target == .pattern(pattern.id) || queuedPattern == pattern.id, playhead.state != .stopped else { return }
        guard pattern.activeSteps != 0 else { stop(); return }
        do {
            let plan = try PatternPreviewPlan(pattern: pattern, samples: samples)
            mixer.change { if $0.queuedPatternID == pattern.id { $0.queuePattern(plan) } else { $0.updatePattern(plan) } }
            refreshPlayhead()
        } catch { fail(error.localizedDescription) }
    }

    func playSong(_ song: VolcaSong, library: VolcaLibrary, from section: VolcaSong.Section.ID? = nil) {
        do {
            let plan = try PatternPreviewPlan(song: song, patterns: library.patterns, samples: library.samples, startingAt: section)
            mixer.change {
                $0.selectPattern(plan)
                $0.tempo = song.tempo
                $0.loopPattern = loopSong
            }
            start()
        } catch { fail(error.localizedDescription) }
    }

    /// Starts at the given section, or continues where the song was paused.
    func toggleSong(_ song: VolcaSong, library: VolcaLibrary, from section: VolcaSong.Section.ID?) {
        if toggleCurrent(.song) { return }
        playSong(song, library: library, from: section)
    }

    /// Moves a playing or paused song to the start of a section. It stays playing or paused.
    func moveSong(_ song: VolcaSong, library: VolcaLibrary, to section: VolcaSong.Section.ID) {
        guard playhead.target == .song, playhead.state != .stopped else { return }
        guard playhead.state == .paused else { playSong(song, library: library, from: section); return }
        do {
            let plan = try PatternPreviewPlan(song: song, patterns: library.patterns, samples: library.samples, startingAt: section)
            mixer.change {
                $0.selectPattern(plan)
                $0.play()
                $0.pause()
            }
            refreshPlayhead()
        } catch { fail(error.localizedDescription) }
    }

    func updateSong(_ song: VolcaSong, library: VolcaLibrary) {
        guard playhead.target == .song, playhead.state != .stopped else { return }
        guard !song.sections.isEmpty else { stop(); return }
        do {
            let plan = try PatternPreviewPlan(song: song, patterns: library.patterns, samples: library.samples)
            mixer.change {
                $0.updateSong(plan)
                $0.tempo = song.tempo
            }
            refreshPlayhead()
        } catch { fail(error.localizedDescription) }
    }

    private func toggleCurrent(_ target: PreviewTarget) -> Bool {
        guard playhead.target == target else { return false }
        switch playhead.state {
        case .playing:
            mixer.change { $0.pause() }
            refreshPlayhead()
            return true
        case .paused:
            start()
            return true
        case .stopped:
            return false
        }
    }

    func stop() {
        error = nil
        mixer.change { $0.stop() }
        refreshPlayhead()
        waitForNextPreview()
    }

    /// Opens the output before it is needed, so that the next preview starts at once.
    func prepare() {
        lastUse = .now
        guard !isOutputOpen else { return }
        // A real problem with the output is reported when something is played.
        guard (try? openOutput()) != nil else { return }
        waitForNextPreview()
    }

    private func start() {
        error = nil
        do {
            try openOutput()
            mixer.resetClock()
            guard mixer.change({ $0.play() }) else { return }
            idleTimer?.invalidate()
            idleTimer = nil
            refreshPlayhead()
            if timer == nil {
                let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
                    Task { @MainActor in self?.tick() }
                }
                self.timer = timer
                RunLoop.main.add(timer, forMode: .common)
            }
        } catch { fail(error.localizedDescription) }
    }

    private func openOutput() throws {
        if let engine, engine.isRunning { return }
        let engine = AVAudioEngine()
        let format = AVAudioFormat(standardFormatWithSampleRate: Double(PreviewMixer.sampleRate), channels: 2)!
        let mixer = self.mixer
        let source = AVAudioSourceNode(format: format) { isSilence, time, frames, output in
            let rendered = mixer.render(frameCount: frames, hostTime: time.pointee.mHostTime, buffers: output)
            isSilence.pointee = ObjCBool(!rendered)
            return noErr
        }
        engine.attach(source)
        engine.connect(source, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.outputVolume = Float(volume)
        engine.prepare()
        try engine.start()
        self.engine = engine
        self.source = source
        configurationObserver = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange,
                                                                       object: engine, queue: .main) { [weak self, weak engine] _ in
            Task { @MainActor in
                guard self?.engine === engine else { return }
                // With nothing playing, the next preview simply opens the new output.
                if self?.playhead.state == .playing { self?.fail("Audio output changed. Press Play to preview again.") }
                else { self?.closeOutput() }
            }
        }
    }

    /// How far the sequence has come at a moment in time, from 0 to 1. The audio moves on a
    /// buffer at a time, so the position between buffers is worked out from the clock.
    func sequenceFraction(at date: Date) -> Double {
        guard playhead.state == .playing, let clock = mixer.latestClock,
              clock.playhead.target == playhead.target, clock.playhead.duration > 0 else { return playhead.fraction }
        let now = ProcessInfo.processInfo.systemUptime + date.timeIntervalSinceNow
        let sinceBuffer = max(-0.1, min(0.1, now - AVAudioTime.seconds(forHostTime: clock.hostTime)))
        let fraction = max(0, (clock.playhead.elapsed + sinceBuffer) / clock.playhead.duration)
        return (playhead.target == .song ? loopSong : loopPattern) ? fraction.truncatingRemainder(dividingBy: 1) : min(1, fraction)
    }

    private func refreshPlayhead(stepChangesOnly: Bool = false) {
        let (next, queued) = mixer.change { ($0.playhead, $0.queuedPatternID) }
        if queued != queuedPattern { queuedPattern = queued }
        // Redrawing a whole screen for every tick is unnecessary. Song shows the time
        // at each step, and the pattern playhead moves by itself, using the audio clock.
        if stepChangesOnly, next.step != nil, next.songPosition == playhead.songPosition,
           next.target == playhead.target, next.state == playhead.state,
           next.step == playhead.step || (next.target != .song && playhead.step != nil), next.duration == playhead.duration {
            return
        }
        if next != playhead { playhead = next }
    }

    private func tick() {
        let wasPlayingSong = playhead.target == .song && playhead.state == .playing
        refreshPlayhead(stepChangesOnly: true)
        if wasPlayingSong, playhead.state == .stopped { finishedSongs += 1 }
        if playhead.state != .playing { waitForNextPreview() }
    }

    /// Keeps the silent output open for a while, then releases it.
    private func waitForNextPreview() {
        timer?.invalidate()
        timer = nil
        lastUse = .now
        closeWhenIdle(after: Self.idleSeconds)
    }

    private func closeWhenIdle(after seconds: TimeInterval) {
        guard isOutputOpen, idleTimer == nil else { return }
        let idleTimer = Timer(timeInterval: seconds, repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.idleTimer = nil
                guard self.playhead.state != .playing else { return }
                let remaining = Self.idleSeconds + self.lastUse.timeIntervalSinceNow
                if remaining > 0 { self.closeWhenIdle(after: remaining) } else { self.closeOutput() }
            }
        }
        self.idleTimer = idleTimer
        RunLoop.main.add(idleTimer, forMode: .common)
    }

    private func closeOutput() {
        timer?.invalidate()
        timer = nil
        idleTimer?.invalidate()
        idleTimer = nil
        if let configurationObserver {
            NotificationCenter.default.removeObserver(configurationObserver)
            self.configurationObserver = nil
        }
        engine?.stop()
        engine = nil
        source = nil
    }

    private func fail(_ message: String) {
        stop()
        closeOutput()
        error = message
    }
}
