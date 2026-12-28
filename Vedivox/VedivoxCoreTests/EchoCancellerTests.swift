import AVFoundation
import os
import XCTest

/// The call coming back from the speakers into the microphone, in the final
/// processing and in both kinds of live text. The scenes are noise in the
/// rhythm of speech: the other side and the owner are different noises, so
/// what is left of either can be measured.
final class EchoCancellerTests: XCTestCase {
    private static let rate = 16000

    /// Syllables of low-passed noise, four to eight a second by the seed, in the given seconds.
    private static func voice(_ seconds: [Range<Double>], of total: Double, seed: UInt64) -> [Float] {
        var state = seed
        var low: Float = 0
        return (0 ..< Int(total * Double(rate))).map { index in
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            let noise = Float(Int32(truncatingIfNeeded: state >> 32)) / Float(Int32.max)
            low += 0.4 * (noise - low)
            let time = Double(index) / Double(rate)
            guard seconds.contains(where: { $0.contains(time) }) else { return 0 }
            let syllable = Float(abs(sin(.pi * (3 + Double(seed)) * time)))
            return low * syllable * 0.4
        }
    }

    /// Speakers → room → microphone: a delay, then reflections that die away.
    private static func echo(of system: [Float], gain: Float = 0.5, delay: Double = 0.04) -> [Float] {
        let taps: [(Double, Float)] = [(0, 1), (0.011, -0.5), (0.023, 0.35), (0.047, 0.2), (0.09, -0.1)]
        var out = [Float](repeating: 0, count: system.count)
        for (after, level) in taps {
            let shift = Int((delay + after) * Double(rate))
            for index in shift ..< max(shift, system.count) { out[index] += system[index - shift] * level * gain }
        }
        return out
    }

    private static func room(_ count: Int) -> [Float] {
        voice([0 ..< .infinity], of: Double(count) / Double(rate), seed: 5).map { $0 * 0.002 }
    }

    private static func sum(_ tracks: [Float]...) -> [Float] {
        tracks[0].indices.map { index in tracks.reduce(0) { $0 + $1[index] } }
    }

    private static func power(_ samples: [Float], _ seconds: Range<Double>) -> Float {
        let part = samples[Int(seconds.lowerBound * Double(rate)) ..< Int(seconds.upperBound * Double(rate))]
        return part.reduce(0) { $0 + $1 * $1 } / Float(part.count)
    }

    /// How far `result` in `seconds` is below `before`, in dB.
    private static func drop(_ result: [Float], from before: [Float], _ seconds: Range<Double>) -> Float {
        10 * log10(power(before, seconds) / max(power(result, seconds), 1e-12))
    }

    private static func error(_ result: [Float], against wanted: [Float], _ seconds: Range<Double>) -> Float {
        10 * log10(power(zip(result, wanted).map { $0 - $1 }, seconds) / power(wanted, seconds))
    }

    /// 60 s: the other side talks most of the time, the owner answers in a
    /// pause (22–25) and talks over them (32–36).
    private static let system = voice([1 ..< 20, 26 ..< 45, 48 ..< 59], of: 60, seed: 1)
    private static let owner = voice([22 ..< 25, 32 ..< 36], of: 60, seed: 2)

    // MARK: The whole recording

    func testTheRepeatGoesAndTheOwnerStaysEvenOverTheOtherSide() throws {
        let echo = Self.echo(of: Self.system)
        let mic = Self.sum(echo, Self.owner, Self.room(echo.count))

        let result = try XCTUnwrap(EchoCanceller.suppress(mic: mic, system: Self.system))

        XCTAssertEqual(result.count, mic.count)
        XCTAssertGreaterThan(Self.drop(result, from: mic, 3 ..< 19), 20)
        XCTAssertGreaterThan(Self.drop(result, from: mic, 49 ..< 58), 20)
        XCTAssertLessThan(Self.error(result, against: Self.owner, 22.2 ..< 24.8), -15)
        XCTAssertLessThan(Self.error(result, against: Self.owner, 32.5 ..< 35.5), -8)
    }

    func testHeadphonesAreLeftAlone() {
        let mic = Self.sum(Self.owner, Self.room(Self.owner.count))
        XCTAssertNil(EchoCanceller.suppress(mic: mic, system: Self.system))
    }

    func testFromHeadphonesToSpeakersOnlyTheSpeakersPartChanges() throws {
        var echo = Self.echo(of: Self.system)
        for index in 0 ..< 47 * Self.rate { echo[index] = 0 }
        let mic = Self.sum(echo, Self.owner, Self.room(echo.count))

        let result = try XCTUnwrap(EchoCanceller.suppress(mic: mic, system: Self.system))

        XCTAssertEqual(Array(result[..<(20 * Self.rate)]), Array(mic[..<(20 * Self.rate)]))
        XCTAssertLessThan(Self.error(result, against: Self.owner, 32.5 ..< 35.5), -15)
        XCTAssertGreaterThan(Self.drop(result, from: mic, 49 ..< 58), 20)
    }

    func testFromSpeakersToHeadphonesOnlyTheSpeakersPartChanges() throws {
        var echo = Self.echo(of: Self.system)
        for index in 21 * Self.rate ..< echo.count { echo[index] = 0 }
        let mic = Self.sum(echo, Self.owner, Self.room(echo.count))

        let result = try XCTUnwrap(EchoCanceller.suppress(mic: mic, system: Self.system))

        XCTAssertGreaterThan(Self.drop(result, from: mic, 3 ..< 19), 20)
        XCTAssertLessThan(Self.error(result, against: Self.owner, 32.5 ..< 35.5), -15)
        XCTAssertEqual(Array(result[(40 * Self.rate)...]), Array(mic[(40 * Self.rate)...]))
    }

    /// Clocks too far apart to subtract: the old gate still takes the repeat
    /// out of the stretch, and only there.
    func testAnEchoThatCannotBeSubtractedIsGatedInItsStretch() throws {
        // The same rhythm, another waveform.
        let loudness = Self.voice([1 ..< 20], of: 60, seed: 1).map(abs)
        let other = Self.voice([1 ..< 20], of: 60, seed: 8)
        let echo = zip(loudness, other).map { $0 * ($1 > 0 ? 0.5 : -0.5) }
        let mic = Self.sum(echo, Self.owner, Self.room(echo.count))
        let system = Self.voice([1 ..< 20], of: 60, seed: 1)

        let result = try XCTUnwrap(EchoCanceller.suppress(mic: mic, system: system))

        XCTAssertGreaterThan(Self.drop(result, from: mic, 3 ..< 19), 20)
        XCTAssertEqual(Array(result[(22 * Self.rate)...]), Array(mic[(22 * Self.rate)...]))
    }

    // MARK: A virtual microphone the system capture hears too

    /// The owner's voice through an app: 20 ms later, a little quieter.
    private static func loopback(of mic: [Float]) -> [Float] {
        let late = [Float](repeating: 0, count: 320)
        let quieter: [Float] = mic.dropLast(320).map { $0 * 0.7 }
        return late + quieter
    }

    func testACopyOfTheMicrophoneIsTakenOutOfTheSystemTrack() throws {
        let mic = Self.sum(Self.owner, Self.room(Self.owner.count))
        let system = Self.sum(Self.system, Self.loopback(of: mic))

        let result = EchoCanceller.clean(mic: mic, system: system)

        XCTAssertNil(result.mic, "the microphone is the owner, not the repeat")
        let cleaned = try XCTUnwrap(result.system)
        XCTAssertGreaterThan(Self.drop(cleaned, from: system, 22.2 ..< 24.8), 20)
        XCTAssertLessThan(Self.error(cleaned, against: Self.system, 27 ..< 31), -15)
        XCTAssertLessThan(Self.error(cleaned, against: Self.system, 32.5 ..< 35.5), -8)
    }

    func testTheSameSignalOnBothTracksStaysOnTheMicrophone() throws {
        let mic = Self.sum(Self.owner, Self.room(Self.owner.count))
        let result = EchoCanceller.clean(mic: mic, system: mic)
        XCTAssertNil(result.mic)
        XCTAssertGreaterThan(Self.drop(try XCTUnwrap(result.system), from: mic, 22.2 ..< 24.8), 20)
    }

    func testSpeakersAndHeadphonesAreNotTakenForACopy() {
        let echo = Self.echo(of: Self.system)
        let speakers = EchoCanceller.clean(mic: Self.sum(echo, Self.owner, Self.room(echo.count)), system: Self.system)
        XCTAssertNotNil(speakers.mic)
        XCTAssertNil(speakers.system)

        let headphones = EchoCanceller.clean(mic: Self.sum(Self.owner, Self.room(echo.count)), system: Self.system)
        XCTAssertNil(headphones.mic)
        XCTAssertNil(headphones.system)
    }

    /// A headset whose microphone picks its own wire up: sharp, but faint.
    func testAFaintLeakOfTheCallIsNotTakenForACopy() {
        let leak = [Float](Self.system.dropFirst(320)) + [Float](repeating: 0, count: 320)
        XCTAssertNil(EchoCanceller.clean(mic: leak.map { $0 * 0.002 }, system: Self.system).system)
    }

    // MARK: Live text

    /// «Recognises» a window by naming the seconds in which something sounds.
    private static func loudSeconds(_ window: [Float]) -> [TokenGrouper.Segment] {
        var segments: [TokenGrouper.Segment] = []
        for second in 0 ..< window.count / rate {
            let start = Double(second)
            let end = start + 1
            guard power(window, start ..< end) > 2e-4 else { continue }
            segments.append(TokenGrouper.Segment(startTime: start, endTime: end, text: "x", confidence: nil))
        }
        return segments
    }

    /// Counts the audio the recogniser is done with.
    private actor CountingRecogniser: LiveRecognising {
        private let inner: LiveWindowRecogniser
        private(set) var readiness: MeetingLiveTranscript.Readiness = .loading
        private(set) var processed = 0

        init(_ inner: LiveWindowRecogniser) { self.inner = inner }

        func prepare() async {
            await inner.prepare()
            readiness = await inner.readiness
        }

        func append(_ samples: [Float], endingAt elapsed: TimeInterval) async -> [LivePiece] {
            let pieces = await inner.append(samples, endingAt: elapsed)
            processed += samples.count
            return pieces
        }

        func removeEcho(of call: LiveEchoReference, origin: TimeInterval) async {
            await inner.removeEcho(of: call, origin: origin)
        }
    }

    private struct NotProcessedInTime: Error { let processed: Int, fed: Int }

    /// Feeds both taps in blocks of their own sizes, the way a recording does,
    /// and returns the moments the microphone's live text has words at.
    private func quickText(mic: [Float], system: [Float]) async throws -> [TimeInterval] {
        let now = OSAllocatedUnfairLock(initialState: 100.0)
        let recogniser = CountingRecogniser(LiveWindowRecogniser(load: {}, transcribe: { Self.loudSeconds($0) }))
        let live = MeetingLiveTranscript(
            mic: recogniser,
            system: LiveWindowRecogniser(load: {}, transcribe: { _ in [] }),
            passInterval: .seconds(3600), capacity: mic.count,
            clock: { now.withLock { $0 } }
        )
        var events: [(at: Int, track: [Float], from: Int, sink: LiveAudioSink)] = []
        for (track, sink, size) in [(mic, live.micSink, 1600), (system, live.systemSink, 480)] {
            for from in stride(from: 0, to: track.count - size, by: size) {
                events.append((from + size, Array(track[from ..< from + size]), from, sink))
            }
        }
        let format = try XCTUnwrap(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false))
        for event in events.sorted(by: { $0.at < $1.at }) {
            now.withLock { $0 = 100 + Double(event.at) / Double(Self.rate) }
            let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(event.track.count)))
            buffer.frameLength = AVAudioFrameCount(event.track.count)
            event.track.withUnsafeBufferPointer { buffer.floatChannelData![0].update(from: $0.baseAddress!, count: $0.count) }
            event.sink.feed(buffer)
        }
        now.withLock { $0 = 100 }
        await live.begin()
        let fed = events.filter { $0.sink === live.micSink }.reduce(0) { $0 + $1.track.count }
        let deadline = ContinuousClock.now + .seconds(60)
        while await recogniser.processed < fed {
            guard ContinuousClock.now < deadline else {
                throw NotProcessedInTime(processed: await recogniser.processed, fed: fed)
            }
            try await Task.sleep(for: .milliseconds(20))
        }
        // Waits for the feed loop, so the last block's words are in the log.
        await live.end()
        let entries = await live.snapshot().log.entries
        return entries.filter { $0.track == .mic }.map { ($0.start + $0.end) / 2 }.sorted()
    }

    private func count(_ moments: [TimeInterval], in seconds: Range<Double>) -> Int {
        moments.filter(seconds.contains).count
    }

    func testQuickTextDoesNotGiveTheOwnerTheOtherSidesWords() async throws {
        let echo = Self.echo(of: Self.system)
        let words = try await quickText(mic: Self.sum(echo, Self.owner, Self.room(echo.count)), system: Self.system)
        XCTAssertEqual(count(words, in: 2 ..< 19), 0)
        XCTAssertEqual(count(words, in: 38 ..< 44), 0)
        XCTAssertGreaterThanOrEqual(count(words, in: 22 ..< 25), 2)
        XCTAssertGreaterThanOrEqual(count(words, in: 32 ..< 36), 3)
    }

    func testQuickTextWhenHeadphonesAreTakenOffAndPutBackOn() async throws {
        var echo = Self.echo(of: Self.system)
        for index in echo.indices where index < 21 * Self.rate || index > 46 * Self.rate { echo[index] = 0 }
        let words = try await quickText(mic: Self.sum(echo, Self.owner, Self.room(echo.count)), system: Self.system)
        XCTAssertEqual(count(words, in: 0 ..< 20) + count(words, in: 38 ..< 44) + count(words, in: 48 ..< 60), 0)
        XCTAssertGreaterThanOrEqual(count(words, in: 22 ..< 25), 2)
        XCTAssertGreaterThanOrEqual(count(words, in: 32 ..< 36), 3)
    }

    /// The two tails of a precise pass do not start at the same moment.
    func testAPrecisePassLinesTheTailsUpByTheirOwnTimes() throws {
        let echo = Self.echo(of: Self.system)
        let mic = Self.sum(echo, Self.owner, Self.room(echo.count))
        let skipped = Self.rate * 3 / 2
        let result = try XCTUnwrap(EchoCanceller.suppress(
            mic: mic, from: 10, system: Array(Self.system[skipped...]), from: 11.5
        ))
        XCTAssertGreaterThan(Self.drop(result, from: mic, 3 ..< 19), 20)
        XCTAssertLessThan(Self.error(result, against: Self.owner, 22.2 ..< 24.8), -15)
    }
}
