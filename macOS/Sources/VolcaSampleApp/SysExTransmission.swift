import CoreMIDI
import Foundation

/// Sends one long SysEx message in small packets at a steady rate.
/// `MIDISendSysex` is not used, because it holds a USB device to the speed of a MIDI cable.
final class SysExTransmission: @unchecked Sendable {
    private static let packetSize = 256
    private let bytes: [UInt8]
    private let bytesPerSecond: Int
    private let completion: @Sendable (Int) -> Void
    private let lock = NSLock()
    private var isCancelled = false

    /// `completion` receives the number of bytes that were not sent. It is called on another thread.
    init(bytes: [UInt8], bytesPerSecond: Int, completion: @escaping @Sendable (Int) -> Void) {
        self.bytes = bytes
        self.bytesPerSecond = bytesPerSecond
        self.completion = completion
    }

    func start(from port: MIDIPortRef, to destination: MIDIEndpointRef) {
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            let started = DispatchTime.now().uptimeNanoseconds
            var sent = 0
            while sent < bytes.count {
                lock.lock()
                let isCancelled = isCancelled
                lock.unlock()
                if isCancelled {
                    // Closes the message, so that the Volca does not wait for the rest of it.
                    if sent > 0 { _ = Self.send([0xF7], from: port, to: destination) }
                    break
                }
                let end = min(sent + Self.packetSize, bytes.count)
                guard Self.send(Array(bytes[sent..<end]), from: port, to: destination) == noErr else { break }
                sent = end
                let due = started + UInt64(Double(sent) / Double(bytesPerSecond) * 1e9)
                let now = DispatchTime.now().uptimeNanoseconds
                if due > now { Thread.sleep(forTimeInterval: Double(due - now) / 1e9) }
            }
            completion(bytes.count - sent)
        }
    }

    func cancel() {
        lock.lock()
        isCancelled = true
        lock.unlock()
    }

    private static func send(_ packet: [UInt8], from port: MIDIPortRef, to destination: MIDIEndpointRef) -> OSStatus {
        let size = MemoryLayout<MIDIPacketList>.size + packetSize
        let storage = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: MemoryLayout<MIDIPacketList>.alignment)
        defer { storage.deallocate() }
        let list = storage.assumingMemoryBound(to: MIDIPacketList.self)
        MIDIPacketListAdd(list, size, MIDIPacketListInit(list), 0, packet.count, packet)
        return MIDISend(port, destination, list)
    }
}
