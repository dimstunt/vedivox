import AVFoundation
import Foundation

/// Capture lifecycle state.
enum CaptureState {
    case idle
    case recording
    case stopped
}

/// Result of a completed recording session.
struct RecordingResult {
    let micAudioURL: URL?
    let systemAudioURL: URL?
}

/// Whether what the devices deliver reaches the disk. A full disk used to be a
/// line in the log: the timer ran on over a file that no longer grew.
struct RecordingWriteHealth: Equatable, Sendable {
    /// The last write failed, or silence is still owed for ones that did.
    var failing = false
    /// Some audio of this recording was lost, even if writes work again.
    var lostAudio = false

    static let bannerTitle = "The recording is not being saved"
    /// The cause by the free space: the write error itself (−40) does not name
    /// it. `lostSeconds`: how long writes have been failing.
    static func bannerMessage(freeBytes: Int64?, lostSeconds: TimeInterval, silenceIsFree: Bool) -> String {
        let perSecond = RecordingSpace.bytesPerHour / 3600
        let needed = RecordingSpace.bytesToResume(
            lost: Int64(perSecond * lostSeconds), bytesPerSecond: perSecond, silenceIsFree: silenceIsFree
        )
        let cause = if let freeBytes, freeBytes < needed {
            "The disk is full. Free up at least \(ByteCountFormatter.string(fromByteCount: needed - freeBytes, countStyle: .file))\(silenceIsFree ? "" : ", more the longer it takes")"
        } else {
            "Vedivox cannot write to the disk. Check that it is connected and not read-only"
        }
        return cause + ": the recording picks up by itself, with silence in place of what was lost."
    }

    /// The menu bar's status line while the warning is up.
    static let menuLine = "The recording is not being saved — check the disk"
    /// The menu bar's one status line, the worst of the recording's warnings first.
    static func statusLine(notSaved: Bool, silentCall: Bool, choppedCall: Bool) -> String? {
        if notSaved { return menuLine }
        if silentCall { return SilentCallTrack.menuLine }
        return choppedCall ? TapChopDetector.menuLine : nil
    }

    /// The pipeline's attention name for the meeting afterwards.
    static let attention = "audio not written"
}

extension AVAudioFile {
    /// Writes `buffer` and says how much of it went in. The position is asked
    /// and not the error alone: at the edge of a full disk a write takes a part
    /// of the buffer, or nothing, and still reports success.
    func writeCounting(_ buffer: AVAudioPCMBuffer) -> (frames: Int64, failure: String?) {
        let start = framePosition
        var failure: String?
        do { try write(from: buffer) } catch { failure = error.localizedDescription }
        let frames = framePosition - start
        if frames < Int64(buffer.frameLength), failure == nil { failure = "short write, \(frames) of \(buffer.frameLength) frames" }
        return (frames, failure)
    }
}

/// Protocol for audio session management, enabling dependency injection and testing.
protocol AudioSessionProtocol: Actor {
    var state: CaptureState { get }
    var systemAudioEnabled: Bool { get set }
    func setLiveSinks(mic: LiveAudioSink?, system: LiveAudioSink?) async
    func startRecording(meetingId: String) async throws -> (micURL: URL, systemURL: URL?)
    func stopRecording() async -> RecordingResult
    /// Second zero of the running recording's files, in host ticks.
    func recordingAnchor() async -> UInt64
    func reset() async
    /// When the mic of the running recording last heard speech, nil before any.
    nonisolated var lastMicSpeechAt: Date? { get }
    /// Whether the running recording's system track has had any non-zero
    /// sample; digital zero all along is what a refusal records.
    func systemHeardSound() async -> Bool
    /// The call audio comes through chopped and rebuilding the tap did not
    /// fix it.
    func systemCallAudioChopped() async -> Bool
    /// Whether both tracks of the running recording reach the disk.
    func writeHealth() async -> RecordingWriteHealth
}

extension AudioSessionProtocol {
    nonisolated var lastMicSpeechAt: Date? { nil }
    func recordingAnchor() async -> UInt64 { mach_absolute_time() }
    func systemHeardSound() async -> Bool { true }
    func systemCallAudioChopped() async -> Bool { false }
    func writeHealth() async -> RecordingWriteHealth { RecordingWriteHealth() }
}
