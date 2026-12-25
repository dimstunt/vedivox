import XCTest

/// Opening a meeting from outside the window. Here because this unhosted
/// target compiles `AppState` and runs in a throwaway data directory.
@MainActor
final class OpenMeetingTests: XCTestCase {
    /// ContentView switches the section on a change of the selection only: a
    /// link to the meeting selected before left Settings on the screen.
    func testALinkToTheSelectedMeetingLeavesSettings() async throws {
        let app = try await ScreenSnapshotTests.state()
        let before = (app.selectedMeetingIds, app.view, app.pendingSeekTime)
        defer { (app.selectedMeetingIds, app.view, app.pendingSeekTime) = before }
        let meeting = Meeting(title: "Weekly", status: .done)
        try await MeetingRepository().create(meeting)
        app.selectedMeetingId = meeting.id
        app.view = .settings

        let response = await app.commandOpenMeeting(id: meeting.id, seekTime: 12)
        try await MeetingRepository().delete(meeting.id)

        XCTAssertTrue(response.ok)
        XCTAssertEqual(app.view, .meetings)
        XCTAssertEqual(app.selectedMeetingId, meeting.id)
        XCTAssertEqual(app.pendingSeekTime, 12)
    }
}
