import XCTest

/// Stop pressed while the microphone is still opening (seconds on AirPods).
/// Here because this unhosted target compiles the view models and runs in a
/// throwaway data directory; nothing is drawn.
@MainActor
final class StopDuringStartTests: XCTestCase {
    private static let switchedOff = [MeetingLiveTranscript.enabledKey, MuteMonitor.enabledKey]

    override func setUp() async throws {
        for key in Self.switchedOff { UserDefaults.standard.set(false, forKey: key) }
    }

    override func tearDown() async throws {
        for key in Self.switchedOff { UserDefaults.standard.removeObject(forKey: key) }
    }

    /// It used to stop the capture and leave «Recording» on the screen: the
    /// start went on, made a meeting and ran the timer over silence.
    func testStopWaitsForTheStartAndThenStops() async throws {
        let app = try await ScreenSnapshotTests.state()
        let selected = app.selectedMeetingIds
        defer { app.selectedMeetingIds = selected }
        let session = SlowAudioSession()
        let repo = MeetingRepository(db: try DatabaseManager(inMemory: true))
        let vm = RecordingViewModel(audioSession: session, meetingRepo: repo)

        async let start = vm.startRecording(appState: app)
        await session.waitUntilOpening()
        async let stop = vm.stopRecording(appState: app)
        for _ in 0 ..< 20 { await Task.yield() }
        let early = await session.stops
        XCTAssertEqual(early, 0, "nothing to stop while the input is opening")
        let second = await vm.stopRecording(appState: app)
        XCTAssertFalse(second, "one stop is enough")
        await session.finishOpening()

        let (started, stopped) = await (start, stop)
        let id = try XCTUnwrap(started)
        XCTAssertTrue(stopped)
        XCTAssertFalse(vm.isRecording)
        let capturing = await session.state
        XCTAssertEqual(capturing, .stopped)
        let meeting = try await repo.find(id)
        XCTAssertNotNil(meeting?.endTime, "the meeting has ended")
    }

    /// The start fails after Stop was pressed: its error stays, nothing hangs.
    func testStopDuringAStartThatFails() async throws {
        let app = try await ScreenSnapshotTests.state()
        let session = SlowAudioSession(fails: true)
        let vm = RecordingViewModel(
            audioSession: session, meetingRepo: MeetingRepository(db: try DatabaseManager(inMemory: true))
        )

        async let start = vm.startRecording(appState: app)
        await session.waitUntilOpening()
        async let stop = vm.stopRecording(appState: app)
        for _ in 0 ..< 20 { await Task.yield() }
        await session.finishOpening()

        let (started, stopped) = await (start, stop)
        XCTAssertNil(started)
        XCTAssertFalse(stopped)
        guard case .error = vm.state else { return XCTFail("the reason must stay on the screen, got \(vm.state)") }
    }
}

/// An input that opens only when the test says so.
private actor SlowAudioSession: AudioSessionProtocol {
    struct Failed: Error {}
    private(set) var state: CaptureState = .idle
    var systemAudioEnabled = false
    private(set) var stops = 0
    private let fails: Bool
    private var opening: CheckedContinuation<Void, Never>?
    private var watcher: CheckedContinuation<Void, Never>?

    init(fails: Bool = false) { self.fails = fails }

    func waitUntilOpening() async {
        if opening == nil { await withCheckedContinuation { watcher = $0 } }
    }

    func finishOpening() {
        opening?.resume()
        opening = nil
    }

    func startRecording(meetingId: String) async throws -> (micURL: URL, systemURL: URL?) {
        await withCheckedContinuation {
            opening = $0
            watcher?.resume()
            watcher = nil
        }
        if fails { throw Failed() }
        state = .recording
        return (FileManager.default.temporaryDirectory.appendingPathComponent("\(meetingId).wav"), nil)
    }

    func stopRecording() async -> RecordingResult {
        stops += 1
        state = .stopped
        return RecordingResult(micAudioURL: nil, systemAudioURL: nil)
    }

    func setLiveSinks(mic: LiveAudioSink?, system: LiveAudioSink?) async {}
    func reset() async { state = .idle }
}
