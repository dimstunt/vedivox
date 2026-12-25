import AVFoundation
import Foundation

/// Whether the disk has room for a recording. Asked when one starts, before the
/// devices open: a warning in the middle of a call comes too late to act on.
enum RecordingSpace {
    /// Both tracks as they are written: 48 kHz Float32, a mono microphone and
    /// the stereo call.
    static let bytesPerHour = 48_000.0 * 4 * 3 * 3600
    /// Less than this many hours is worth a word; most calls fit into it.
    static let enoughHours = 2.0
    static let title = "Low disk space for this recording"

    /// What to tell the user, or nil when there is room (or no telling).
    static func warning(freeBytes: Int64?) -> String? {
        guard let freeBytes, Double(freeBytes) < bytesPerHour * enoughHours else { return nil }
        let minutes = Int(Double(freeBytes) / bytesPerHour * 60)
        let free = ByteCountFormatter.string(fromByteCount: freeBytes, countStyle: .file)
        return "About \(minutes) min of recording fit on the disk (\(free) free). Free up some space so that it is not cut short."
    }

    /// Free space from which a track goes on after the disk refused `lost` of
    /// it. The silence owed goes in first, or what follows would sit too early,
    /// and it takes as much room as sound: paid out of a few freed megabytes it
    /// would only fill the disk again. So as much again must be left for what
    /// comes next, and at least a minute of it.
    static func bytesToResume(lost: Int64, bytesPerSecond: Double) -> Int64 {
        lost * 2 + Int64(bytesPerSecond * 60)
    }

    /// What a write can take right now, with nothing cached: a few microseconds.
    /// macOS may purge more when asked, but a recording does not ask.
    static func freeBytes(at url: URL) -> Int64? {
        var volume = statfs()
        guard statfs(url.path, &volume) == 0 else { return nil }
        return Int64(volume.f_bavail) * Int64(volume.f_bsize)
    }

    static func canResume(_ file: AVAudioFile, lostFrames: Int64) -> Bool {
        let format = file.fileFormat.streamDescription.pointee
        guard let free = freeBytes(at: file.url) else { return true } // no telling: try
        return free >= bytesToResume(
            lost: lostFrames * Int64(format.mBytesPerFrame),
            bytesPerSecond: format.mSampleRate * Double(format.mBytesPerFrame)
        )
    }
}
