import GRDB
import XCTest

/// `icalUid` and `eventStart`: what a recording takes from its calendar event,
/// and how meetings recorded before the columns get them by the time they began.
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

    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func save(_ id: String, at time: Date, event: String? = "local", uid: String? = nil, eventStart: Date? = nil) async throws {
        var meeting = makeMeeting(id: id, startTime: time)
        meeting.calendarEventId = event
        meeting.icalUid = uid
        meeting.eventStart = eventStart
        try await repo.save(meeting)
    }

    private func event(_ uid: String?, occurrence: Date? = nil) -> CalendarService.CalendarEvent {
        CalendarService.CalendarEvent(
            title: "Renamed", startDate: start, endDate: start.addingTimeInterval(1800),
            calendarItemIdentifier: "other-local", hasRecurrenceRules: false,
            externalIdentifier: uid, occurrenceDate: occurrence
        )
    }

    /// Runs the fill over a calendar holding `events` by time; a `nil` calendar
    /// cannot be read. Returns the times it asked for.
    @discardableResult
    private func fill(_ events: [Date: [CalendarService.CalendarEvent]]?, hasAccess: Bool = true, calendarsChanged: Bool = false) async throws -> [Date] {
        var asked: [Date] = []
        try await repo.fillMissingICalUids(hasAccess: hasAccess, calendarsChanged: calendarsChanged, defaults: defaults) { time in
            asked.append(time)
            guard let events else { return nil }
            return events[time] ?? []
        }
        return asked.sorted()
    }

    private var unmatched: [String]? { defaults.stringArray(forKey: MeetingRepository.unmatchedMeetingsKey) }

    func testTakesTheOnlyEventOfThatTime() async throws {
        try await save("one", at: start)
        try await fill([start: [event("uid-1", occurrence: start)]])

        let stored = try await repo.find("one")
        XCTAssertEqual(stored?.icalUid, "uid-1")
        XCTAssertEqual(stored?.eventStart, start)
        XCTAssertEqual(stored?.calendarEventId, "local", "the stored id stays")
    }

    func testOccurrencesOfASeriesKeepTheirOwnStart() async throws {
        let late = start.addingTimeInterval(120)
        let nextWeek = start.addingTimeInterval(7 * 86400)
        try await save("first", at: late)
        try await save("second", at: nextWeek)
        try await fill([
            late: [event("uid-series", occurrence: start)],
            nextWeek: [event("uid-series", occurrence: nextWeek)],
        ])

        let first = try await repo.find("first")
        let second = try await repo.find("second")
        XCTAssertEqual([first?.icalUid, second?.icalUid], ["uid-series", "uid-series"])
        XCTAssertEqual([first?.eventStart, second?.eventStart], [start, nextWeek])
    }

    func testTwoEventsOrNoneLeaveItEmptyAndAreNotLookedUpAgain() async throws {
        let later = start.addingTimeInterval(86400)
        let unnamed = start.addingTimeInterval(2 * 86400)
        try await save("two", at: start)
        try await save("none", at: later)
        try await save("no-uid", at: unnamed)
        let calendar = [start: [event("uid-1"), event("uid-2")], unnamed: [event(nil, occurrence: unnamed)]]

        let first = try await fill(calendar)
        XCTAssertEqual(first, [start, later, unnamed])
        for id in ["two", "none", "no-uid"] {
            let stored = try await repo.find(id)
            XCTAssertNotNil(stored)
            XCTAssertNil(stored?.icalUid, id)
            XCTAssertNil(stored?.eventStart, id)
        }
        XCTAssertEqual(unmatched, ["no-uid", "none", "two"])

        let second = try await fill(calendar)
        XCTAssertEqual(second, [])
    }

    func testFilledFieldsAndMeetingsWithoutAnEventAreLeftAlone() async throws {
        let later = start.addingTimeInterval(86400)
        try await save("filled", at: start, uid: "kept")
        try await save("no-event", at: start, event: nil)
        try await save("has-start", at: later, eventStart: start)

        let asked = try await fill([
            start: [event("other", occurrence: later)], later: [event("uid-1", occurrence: later)],
        ])
        XCTAssertEqual(asked, [later])
        let filled = try await repo.find("filled")
        XCTAssertEqual(filled?.icalUid, "kept")
        XCTAssertNil(filled?.eventStart)
        let plain = try await repo.find("no-event")
        XCTAssertNotNil(plain)
        XCTAssertNil(plain?.icalUid)
        let hasStart = try await repo.find("has-start")
        XCTAssertEqual(hasStart?.icalUid, "uid-1")
        XCTAssertEqual(hasStart?.eventStart, start)
    }

    func testWithoutAccessOrCalendarsNothingIsRemembered() async throws {
        try await save("a", at: start)
        let calendar = [start: [event("uid-a", occurrence: start)]]

        let denied = try await fill(calendar, hasAccess: false)
        XCTAssertEqual(denied, [])
        XCTAssertNil(unmatched)

        let noCalendars = try await fill(nil)
        XCTAssertEqual(noCalendars, [start])
        XCTAssertNil(unmatched)

        try await fill(calendar)
        let after = try await repo.find("a")
        XCTAssertEqual(after?.icalUid, "uid-a", "looked up once the calendar can be read")
    }

    func testAnotherChoiceOfCalendarsLooksUpEveryMeetingAgain() async throws {
        try await save("a", at: start)
        try await fill([:])
        XCTAssertEqual(unmatched, ["a"])

        try await fill([start: [event("uid-a", occurrence: start)]], calendarsChanged: true)
        let stored = try await repo.find("a")
        XCTAssertEqual(stored?.icalUid, "uid-a")
        XCTAssertEqual(unmatched, [])
    }

    func testMeetingsTheOldLookupGaveUpOnAreCheckedOnceMore() async throws {
        defaults.set(["local"], forKey: "calendarEventsNotFound")
        try await save("a", at: start)
        try await save("gone", at: start.addingTimeInterval(86400))

        let first = try await fill([start: [event("uid-a", occurrence: start)]])
        XCTAssertEqual(first.count, 2)
        XCTAssertNil(defaults.object(forKey: "calendarEventsNotFound"))
        let stored = try await repo.find("a")
        XCTAssertEqual(stored?.icalUid, "uid-a")

        let second = try await fill([:])
        XCTAssertEqual(second, [])
    }
}
