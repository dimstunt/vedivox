import XCTest

/// The meeting is timed from the anchor of its files, not from the moment the
/// microphone had opened. Here because this unhosted target compiles the view
/// models and runs in a throwaway data directory; nothing is drawn.
@MainActor
final class RecordingClockWiringTests: XCTestCase {
    private static let switchedOff = [MeetingLiveTranscript.enabledKey, MuteMonitor.enabledKey]

    override func setUp() async throws {
        for key in Self.switchedOff { UserDefaults.standard.set(false, forKey: key) }
    }

    override func tearDown() async throws {
        for key in Self.switchedOff { UserDefaults.standard.removeObject(forKey: key) }
    }

    func testTheOpeningOfTheInputIsPartOfTheRecording() async throws {
        let app = try await ScreenSnapshotTests.state()
        let selected = app.selectedMeetingIds
        defer { app.selectedMeetingIds = selected }
        let repo = MeetingRepository(db: try DatabaseManager(inMemory: true))
        let vm = RecordingViewModel(audioSession: OpenedAfterFourSeconds(), meetingRepo: repo)

        let started = await vm.startRecording(appState: app)
        let id = try XCTUnwrap(started)
        await vm.stopRecording(appState: app)

        let meeting = try await repo.find(id)
        XCTAssertEqual(try XCTUnwrap(meeting?.durationSeconds), 4, accuracy: 1)
    }
}

private actor OpenedAfterFourSeconds: AudioSessionProtocol {
    private(set) var state: CaptureState = .idle
    var systemAudioEnabled = false

    func startRecording(meetingId: String) async throws -> (micURL: URL, systemURL: URL?) {
        state = .recording
        return (FileManager.default.temporaryDirectory.appendingPathComponent("\(meetingId).wav"), nil)
    }

    func recordingAnchor() -> UInt64 { mach_absolute_time() - MicrophoneCapture.hostTicks(fromSeconds: 4) }

    func stopRecording() async -> RecordingResult {
        state = .stopped
        return RecordingResult(micAudioURL: nil, systemAudioURL: nil)
    }

    func setLiveSinks(mic: LiveAudioSink?, system: LiveAudioSink?) async {}
    func reset() async { state = .idle }
}
