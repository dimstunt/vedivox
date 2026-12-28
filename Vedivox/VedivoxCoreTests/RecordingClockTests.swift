import XCTest

/// The clock marks and live text are placed by, against the one of the files.
final class RecordingClockTests: XCTestCase {
    private static func ticks(_ seconds: Double) -> UInt64 { MicrophoneCapture.hostTicks(fromSeconds: seconds) }

    private func clock(startedAt start: Double, now: Double) -> RecordingClock {
        RecordingClock(startHostTime: Self.ticks(start), hostTime: { Self.ticks(now) })
    }

    /// The microphone took 4 s to open: the files hold them as silence, so a
    /// mute 100 s after the anchor is second 100, not 96.
    func testCountsFromTheAnchorNotFromTheOpenedInput() {
        XCTAssertEqual(clock(startedAt: 1000, now: 1004).elapsed, 4, accuracy: 0.001)
        XCTAssertEqual(clock(startedAt: 1000, now: 1100).elapsed, 100, accuracy: 0.001)
        XCTAssertEqual(clock(startedAt: 1000, now: 999).elapsed, 0)
    }

    /// The lid was closed for ten minutes at second 60: host time stood still,
    /// and so did the files. A dictation that ended 2 s ago is second 63.
    func testSleepIsNotRecordedTime() {
        let awake = Date(timeIntervalSince1970: 1_000_000)
        let now = awake.addingTimeInterval(65 + 600)
        let clock = clock(startedAt: 1000, now: 1065)
        XCTAssertEqual(clock.elapsed, 65, accuracy: 0.001)
        XCTAssertEqual(clock.elapsed(at: now.addingTimeInterval(-2), now: now), 63, accuracy: 0.001)
        XCTAssertEqual(clock.elapsed(at: now.addingTimeInterval(-90), now: now), 0, "never before the start")
    }

    /// Host time is what `mach_absolute_time` gives, in real seconds.
    func testRunsOnHostTime() async throws {
        let clock = RecordingClock(startHostTime: mach_absolute_time())
        let uptime = ProcessInfo.processInfo.systemUptime
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(clock.elapsed, ProcessInfo.processInfo.systemUptime - uptime, accuracy: 0.05)
    }
}
