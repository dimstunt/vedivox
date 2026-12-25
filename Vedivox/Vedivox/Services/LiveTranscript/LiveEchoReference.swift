import Foundation

/// What the call played lately, for taking its repeat out of the microphone's
/// live windows (`EchoCanceller`).
///
/// Subtracting needs the two tracks matched to a fraction of a millisecond,
/// and callbacks come with a jitter of several. So a track is laid out by
/// counting samples, and the clock only corrects it after a real gap.
final class LiveEchoReference: @unchecked Sendable {
    /// Lays samples that arrive in blocks on a clock.
    struct Timeline {
        /// More than any jitter, and still within what the canceller can align.
        static let maxDrift: TimeInterval = 0.1
        /// When the sample after the last one is due.
        private(set) var end: TimeInterval?

        /// Takes a block that ended at `at` by the clock; returns how many
        /// samples are missing before it (negative: the clock went back).
        mutating func advance(by count: Int, endingAt at: TimeInterval) -> Int {
            let duration = Double(count) / LiveAudioBacklog.sampleRate
            guard let end else {
                self.end = at
                return 0
            }
            let gap = at - (end + duration)
            let resync = abs(gap) > Self.maxDrift
            self.end = resync ? at : end + duration
            return resync ? Int((gap * LiveAudioBacklog.sampleRate).rounded()) : 0
        }
    }

    /// The microphone's window may wait for the model behind a full backlog,
    /// and looks back past itself: 30 + 12 + 12 s.
    private static let capacity = 60 * 16000

    private let lock = NSLock()
    private var samples: [Float] = []
    private var timeline = Timeline()

    /// Called on the audio thread, like `LiveAudioBacklog.push`.
    func push(_ block: [Float], capturedAt: TimeInterval) {
        lock.lock()
        defer { lock.unlock() }
        let gap = timeline.advance(by: block.count, endingAt: capturedAt)
        if gap > 0 {
            samples.append(contentsOf: repeatElement(0, count: min(gap, Self.capacity)))
        } else if gap < 0 {
            samples.removeLast(min(-gap, samples.count))
        }
        samples.append(contentsOf: block)
        // Rarely, not on every callback: dropping from the front moves the rest.
        if samples.count > Self.capacity * 5 / 4 { samples.removeFirst(samples.count - Self.capacity) }
    }

    /// `count` samples ending at `end`; silence where nothing was captured.
    func samples(count: Int, endingAt end: TimeInterval) -> [Float] {
        lock.lock()
        defer { lock.unlock() }
        var out = [Float](repeating: 0, count: count)
        guard let last = timeline.end else { return out }
        // Index in `samples` of the first sample asked for.
        let start = samples.count - Int(((last - end) * LiveAudioBacklog.sampleRate).rounded()) - count
        let from = max(0, start), to = min(samples.count, start + count)
        if from < to { out.replaceSubrange(from - start ..< to - start, with: samples[from ..< to]) }
        return out
    }
}
