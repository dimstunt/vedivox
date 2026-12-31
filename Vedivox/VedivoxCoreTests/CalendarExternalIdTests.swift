import GRDB
import XCTest

/// `icalUid` and `eventStart`: what a recording takes from its calendar event,
/// and how meetings recorded before the columns get the first of them.
final class CalendarExternalIdTests: XCTestCase {
    private var db: DatabaseManager!
    private var repo: MeetingRepository!
    private var defaults: UserDefaults!
    private let suite = "CalendarExternalIdTests-\(UUID().uuidString)"

    override func setUp() async throws {
        db = try makeTestDB()
        repo = MeetingRepository(db: db)
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
    }

    func testARecordingTakesTheIdentifiersOfItsEvent() async throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        var linked = makeMeeting(id: "linked")
        linked.link(to: CalendarService.CalendarEvent(
            title: "Garden Planning", startDate: start.addingTimeInterval(600), endDate: start.addingTimeInterval(4200),
            calendarItemIdentifier: "local-1", hasRecurrenceRules: true,
            externalIdentifier: "uid-1@example.com", occurrenceDate: start
        ))
        try await repo.create(linked)
        try await repo.create(makeMeeting(id: "plain"))

        let stored = try await repo.find("linked")
        XCTAssertEqual(stored?.calendarEventId, "local-1")
        XCTAssertEqual(stored?.icalUid, "uid-1@example.com")
        XCTAssertEqual(stored?.eventStart, start, "the original start, not the moved one")
        let plain = try await repo.find("plain")
        XCTAssertNotNil(plain)
        XCTAssertNil(plain?.calendarEventId)
        XCTAssertNil(plain?.icalUid)
        XCTAssertNil(plain?.eventStart)
    }

    // MARK: - Meetings recorded before the columns

    private func save(_ id: String, event: String?, uid: String? = nil) async throws {
        var meeting = makeMeeting(id: id)
        meeting.calendarEventId = event
        meeting.icalUid = uid
        try await repo.save(meeting)
    }

    /// Runs the fill over a calendar holding `events`; returns the ids it asked for.
    private func fill(_ events: [String: String], hasAccess: Bool = true) async throws -> [String] {
        var asked: [String] = []
        try await repo.fillMissingICalUids(hasAccess: hasAccess, defaults: defaults) {
            asked.append($0)
            return events[$0]
        }
        return asked.sorted()
    }

    func testFillsOnlyEmptyOnesAndLooksEachEventUpOnce() async throws {
        try await save("a1", event: "local-a")
        try await save("a2", event: "local-a")
        try await save("gone", event: "local-gone")
        try await save("filled", event: "local-filled", uid: "kept")
        try await save("no-event", event: nil)
        let calendar = ["local-a": "uid-a", "local-filled": "other"]

        let first = try await fill(calendar)
        XCTAssertEqual(first, ["local-a", "local-gone"])

        let meetings = try await db.reader.read { try Meeting.fetchAll($0) }
        XCTAssertEqual(meetings.count, 5)
        let uids = Dictionary(uniqueKeysWithValues: meetings.compactMap { m in m.icalUid.map { (m.id, $0) } })
        XCTAssertEqual(uids, ["a1": "uid-a", "a2": "uid-a", "filled": "kept"])
        XCTAssertTrue(meetings.allSatisfy { $0.eventStart == nil }, "never guessed")

        let second = try await fill(calendar)
        XCTAssertEqual(second, [], "neither found nor missing events are looked up again")
    }

    func testWithoutAccessNothingIsAskedOrRemembered() async throws {
        try await save("a", event: "local-a")

        let denied = try await fill(["local-a": "uid-a"], hasAccess: false)
        XCTAssertEqual(denied, [])
        let before = try await repo.find("a")
        XCTAssertNil(before?.icalUid)

        _ = try await fill(["local-a": "uid-a"])
        let after = try await repo.find("a")
        XCTAssertEqual(after?.icalUid, "uid-a", "access given later is used")
    }
}
