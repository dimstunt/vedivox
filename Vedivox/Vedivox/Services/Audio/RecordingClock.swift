import Foundation

/// Seconds into the running recording, as its files count them.
///
/// Marks, live text and the length of the meeting must sit on the clock of the
/// audio. The files start at an anchor taken before the devices open and run on
/// host time, which stands still while the Mac sleeps. Wall time from the moment
/// the microphone had opened was late by the opening (seconds on AirPods) and
/// jumped ahead by every sleep, so «not in the transcript» hid the wrong words.
struct RecordingClock: Sendable {
    /// Second zero of both tracks (`mach_absolute_time`).
    let startHostTime: UInt64
    var hostTime: @Sendable () -> UInt64 = { mach_absolute_time() }

    var elapsed: TimeInterval {
        let now = hostTime()
        return now > startHostTime ? MicrophoneCapture.seconds(fromHostTicks: now - startHostTime) : 0
    }

    /// The same for a moment just passed that is known by wall time only.
    func elapsed(at moment: Date, now: Date = Date()) -> TimeInterval {
        max(0, elapsed - now.timeIntervalSince(moment))
    }
}
