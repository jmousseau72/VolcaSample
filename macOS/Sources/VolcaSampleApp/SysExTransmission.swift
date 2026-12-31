import CoreMIDI
import Foundation

/// Owns the asynchronous CoreMIDI request and original storage until CoreMIDI calls completion.
/// Cancellation only sets the documented `complete` flag; the callback still releases storage.
final class SysExTransmission: @unchecked Sendable {
    private let lock = NSLock()
    private let data: UnsafeMutablePointer<UInt8>
    private let count: Int
    private let completion: @Sendable (Int) -> Void
    private var request: UnsafeMutablePointer<MIDISysexSendRequest>?

    init(bytes: [UInt8], completion: @escaping @Sendable (Int) -> Void) {
        count = bytes.count
        data = .allocate(capacity: count)
        data.initialize(from: bytes, count: count)
        self.completion = completion
    }

    deinit { data.deallocate() }

    func start(to destination: MIDIEndpointRef) -> OSStatus {
        let context = Unmanaged.passRetained(self).toOpaque()
        let request = UnsafeMutablePointer<MIDISysexSendRequest>.allocate(capacity: 1)
        request.initialize(to: MIDISysexSendRequest(destination: destination, data: UnsafePointer(data), bytesToSend: UInt32(count),
                                                    complete: false, reserved: (0, 0, 0), completionProc: { completed in
            guard let context = completed.pointee.completionRefCon else { return }
            let transmission = Unmanaged<SysExTransmission>.fromOpaque(context).takeRetainedValue()
            transmission.didFinish(completed)
        }, completionRefCon: context))
        lock.lock()
        self.request = request
        lock.unlock()

        let status = MIDISendSysex(request)
        if status != noErr {
            // CoreMIDI only takes ownership of a successful send.
            lock.lock()
            self.request = nil
            request.deinitialize(count: 1)
            request.deallocate()
            lock.unlock()
            Unmanaged<SysExTransmission>.fromOpaque(context).release()
        }
        return status
    }

    func cancel() {
        lock.lock()
        // CoreMIDI documents this field as client-settable to abort an active send.
        request?.pointee.complete = true
        lock.unlock()
    }

    private func didFinish(_ completed: UnsafeMutablePointer<MIDISysexSendRequest>) {
        lock.lock()
        let remaining = Int(completed.pointee.bytesToSend)
        request = nil
        completed.deinitialize(count: 1)
        completed.deallocate()
        lock.unlock()
        completion(remaining)
    }
}
