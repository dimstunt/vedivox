import CoreAudio
import Foundation

/// Some process started or stopped using a microphone — the signal behind the
/// orange dot in the menu bar. The meeting detector looks at once when it
/// fires instead of on its next tick. The tick stays for what gives no signal:
/// a mic already in use (Vedivox dictating or recording, another app holding
/// it) and a call in a browser tab.
enum MicUseChanges {
    private final class Box: Sendable {
        let continuation: AsyncStream<Void>.Continuation
        init(_ continuation: AsyncStream<Void>.Continuation) { self.continuation = continuation }
    }

    private static let address = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
        mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain
    )

    /// A C callback, not a block, as in `AudioDeviceChanges`. Runs on the HAL thread.
    private static let listener: AudioObjectPropertyListenerProc = { _, _, _, clientData in
        guard let clientData else { return noErr }
        Unmanaged<Box>.fromOpaque(clientData).takeUnretainedValue().continuation.yield()
        return noErr
    }

    /// One element per change on any device with inputs, not only the default
    /// one: a call app may be set to another microphone. Follows microphones
    /// plugged in and out; ends when the consumer stops.
    static func stream() -> AsyncStream<Void> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let box = Unmanaged.passRetained(Box(continuation))
            let registrar = Task {
                var watched: Set<AudioDeviceID> = []
                func watch(_ devices: Set<AudioDeviceID>) {
                    var address = Self.address
                    for device in devices.subtracting(watched)
                        where AudioObjectAddPropertyListener(device, &address, listener, box.toOpaque()) == noErr {
                        watched.insert(device)
                    }
                    for device in watched.subtracting(devices) {
                        // Unplugged devices are gone already: the error is expected.
                        AudioObjectRemovePropertyListener(device, &address, listener, box.toOpaque())
                        watched.remove(device)
                    }
                }
                watch(inputs())
                for await _ in AudioDeviceChanges.stream() { watch(inputs()) }
                watch([])
                // A callback already on the HAL thread may still read the box: free it a moment later.
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { box.release() }
            }
            continuation.onTermination = { _ in registrar.cancel() }
        }
    }

    private static func inputs() -> Set<AudioDeviceID> {
        Set(AudioObjectID.readAllAudioDevices().filter { $0.hasInputStreams() })
    }
}
