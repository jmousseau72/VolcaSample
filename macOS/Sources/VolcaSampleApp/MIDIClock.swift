import CoreAudio
import CoreMIDI
import Foundation
import VolcaCore

/// Sends MIDI timing clock, which sets the tempo of an instrument that follows it.
/// It never sends Start, Stop or Continue. Ticks are handed over a little early with
/// the time they are due, so a busy app does not make the tempo uneven.
final class MIDIClock: @unchecked Sendable {
    private static let period = 0.02
    private static let lead = 0.06
    /// Everything below is only used on this queue.
    private let queue = DispatchQueue(label: "VolcaSample MIDI clock", qos: .userInteractive)
    private var timer: DispatchSourceTimer?
    private var schedule = MIDIClockSchedule()
    private var tempo = 120
    private var port = MIDIPortRef()
    private var destination = MIDIEndpointRef()
    /// Keeps the timer exact while the app is in the background.
    private var background: NSObjectProtocol?

    func setTempo(_ tempo: Int) { queue.async { self.tempo = tempo } }

    func start(from port: MIDIPortRef, to destination: MIDIEndpointRef) {
        queue.async { [self] in
            guard timer == nil || self.port != port || self.destination != destination else { return }
            halt()
            self.port = port
            self.destination = destination
            schedule = MIDIClockSchedule()
            background = ProcessInfo.processInfo.beginActivity(options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical],
                                                               reason: "Sending the tempo to the Volca")
            let timer = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
            timer.schedule(deadline: .now(), repeating: Self.period, leeway: .milliseconds(1))
            timer.setEventHandler { [weak self] in self?.send() }
            timer.resume()
            self.timer = timer
        }
    }

    func stop() { queue.async { self.halt() } }

    private func halt() {
        timer?.cancel()
        timer = nil
        if let background { ProcessInfo.processInfo.endActivity(background) }
        background = nil
    }

    private func send() {
        let now = Double(AudioConvertHostTimeToNanos(AudioGetCurrentHostTime())) / 1e9
        for tick in schedule.ticks(from: now, before: now + Self.lead, tempo: tempo) {
            var list = MIDIPacketList()
            let packet = MIDIPacketListInit(&list)
            MIDIPacketListAdd(&list, MemoryLayout<MIDIPacketList>.size, packet, AudioConvertNanosToHostTime(UInt64(tick * 1e9)), 1, [0xF8])
            MIDISend(port, destination, &list)
        }
    }

    deinit {
        timer?.cancel()
        if let background { ProcessInfo.processInfo.endActivity(background) }
    }
}
