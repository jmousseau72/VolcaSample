import AVFoundation
import Foundation
import SwiftUI
import VolcaCore

/// Synchronization between the main-thread transport and the native audio render callback.
/// The real-time callback never waits for a contended control lock.
private final class LockedPreviewMixer: @unchecked Sendable {
    private let lock = NSLock()
    private var mixer = PreviewMixer()

    func change<T>(_ update: (inout PreviewMixer) throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try update(&mixer)
    }

    func render(frameCount: AVAudioFrameCount, buffers: UnsafeMutablePointer<AudioBufferList>) -> Bool {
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
        guard mixer.playhead.state == .playing else {
            left.update(repeating: 0, count: frames)
            right.update(repeating: 0, count: frames)
            return false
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
    @Published private(set) var error: String?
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
    /// Songs normally play once, and keep their own tempo.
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
    /// How long the output stays open after a preview ends or pauses. Opening it
    /// takes about a tenth of a second, which is heard as a late start.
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
        playPattern(pattern, samples: samples)
    }

    func updatePattern(_ pattern: VolcaPattern, samples: [VolcaSample]) {
        guard playhead.target == .pattern(pattern.id), playhead.state != .stopped else { return }
        guard pattern.activeSteps != 0 else { stop(); return }
        do {
            let plan = try PatternPreviewPlan(pattern: pattern, samples: samples)
            mixer.change { $0.updatePattern(plan) }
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

    func toggleSong(_ song: VolcaSong, library: VolcaLibrary) {
        if toggleCurrent(.song) { return }
        playSong(song, library: library)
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
        closeOutput()
    }

    private func start() {
        error = nil
        do {
            try openOutput()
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
        let source = AVAudioSourceNode(format: format) { isSilence, _, frames, output in
            let rendered = mixer.render(frameCount: frames, buffers: output)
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

    private func refreshPlayhead(stepChangesOnly: Bool = false) {
        let next = mixer.change { $0.playhead }
        // The pattern grid shows the current step. Redrawing its buttons, table
        // and typography for every fractional playhead tick is unnecessary.
        if stepChangesOnly, next.step != nil, next.songPosition == playhead.songPosition,
           next.target == playhead.target, next.state == playhead.state,
           next.step == playhead.step, next.duration == playhead.duration {
            return
        }
        if next != playhead { playhead = next }
    }

    private func tick() {
        refreshPlayhead(stepChangesOnly: true)
        if playhead.state != .playing { waitForNextPreview() }
    }

    /// Keeps the silent output open for a while, then releases it. stop() releases it at once.
    private func waitForNextPreview() {
        timer?.invalidate()
        timer = nil
        guard idleTimer == nil else { return }
        let idleTimer = Timer(timeInterval: Self.idleSeconds, repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.playhead.state != .playing else { return }
                self.closeOutput()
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
        error = message
    }
}
