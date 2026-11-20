import Observation
import XCTest

/// Not a snapshot: this unhosted target is the one that compiles the view
/// model and is safe to run next to a live Vedivox.
/// The transcript list observes `activeSegmentId`. It must change on a segment
/// boundary only: when it followed every 10 Hz playback tick, a long meeting
/// saturated the main thread with layout (2026-11-20).
@MainActor
final class PlaybackActiveSegmentTests: XCTestCase {
    private func viewModel() -> MeetingDetailViewModel {
        let vm = MeetingDetailViewModel()
        vm.segments = [segment(1, from: 0, to: 5), segment(2, from: 5, to: 10)]
        return vm
    }

    private func segment(_ id: Int64, from start: Double, to end: Double) -> TranscriptSegment {
        TranscriptSegment(id: id, meetingId: "m", source: .mic, startTime: start, endTime: end, text: "")
    }

    /// True when reading `activeSegmentId` got an observation change from `change`.
    private func notifies(_ vm: MeetingDetailViewModel, _ change: () -> Void) -> Bool {
        let fired = Flag()
        withObservationTracking { _ = vm.activeSegmentId } onChange: { fired.value = true }
        change()
        return fired.value
    }

    /// `onChange` is `@Sendable`; it fires synchronously on this thread in the
    /// setter, so the unchecked box is safe here.
    private final class Flag: @unchecked Sendable { var value = false }

    func testFollowsPlayheadAcrossSegments() {
        let vm = viewModel()
        XCTAssertNil(vm.activeSegmentId, "nothing is active before playback starts")
        vm.playback.currentTime = 1
        XCTAssertEqual(vm.activeSegmentId, 1)
        vm.playback.currentTime = 6
        XCTAssertEqual(vm.activeSegmentId, 2)
        vm.playback.currentTime = 0
        XCTAssertNil(vm.activeSegmentId, "back at 0:00 while paused nothing is active")
    }

    func testTickInsideSegmentDoesNotNotify() {
        let vm = viewModel()
        vm.playback.currentTime = 1
        XCTAssertFalse(notifies(vm) { vm.playback.currentTime = 1.1 })
        XCTAssertTrue(notifies(vm) { vm.playback.currentTime = 5.5 })
    }

    func testNewSegmentsRefreshActive() {
        let vm = viewModel()
        vm.playback.currentTime = 6
        vm.segments = [segment(7, from: 0, to: 10)]
        XCTAssertEqual(vm.activeSegmentId, 7)
    }
}
