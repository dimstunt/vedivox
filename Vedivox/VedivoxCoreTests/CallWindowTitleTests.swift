import XCTest

/// Every meeting name here is made up.
final class CallWindowTitleTests: XCTestCase {
    // MARK: - Zoom

    private let zoomSuffixes = ZoomMenuTitles(tables: [["Zoom Meeting": "Конференция Zoom"]]).meetingWindow

    func testZoomTakesTheNameBeforeItsOwnSuffixInAnyLanguage() {
        XCTAssertEqual(CallWindowTitle.zoom(["Zoom Workplace", "Garden Planning - Zoom Meeting"], suffixes: zoomSuffixes), "Garden Planning")
        XCTAssertEqual(CallWindowTitle.zoom(["План сада - Конференция Zoom"], suffixes: zoomSuffixes), "План сада")
        XCTAssertEqual(CallWindowTitle.zoom(["Garden - Spring - Zoom Meeting"], suffixes: zoomSuffixes), "Garden - Spring")
    }

    func testZoomWindowsWithoutAMeetingNameGiveNothing() {
        for title in [
            "", "Zoom", "Zoom Workplace", "Zoom Meeting", "Конференция Zoom", "Zoom - Licensed Account",
            "Zoom Meeting - 40 Minutes", "Participants (3)", "Chat - Garden Club",
            "123 4567 8901 - Zoom Meeting", "Waiting Room - Zoom Meeting",
        ] {
            XCTAssertNil(CallWindowTitle.zoom([title], suffixes: zoomSuffixes), title)
        }
    }

    func testZoomsTopicWithoutGeneralTextsAndPersonalRooms() {
        XCTAssertEqual(CallWindowTitle.zoomTopic("Garden Planning"), "Garden Planning")
        XCTAssertEqual(CallWindowTitle.zoomTopic("План сада"), "План сада")
        for text in ["", "Zoom Meeting", "Meeting info", "Meeting information", "123 4567 8901", "Alice Example's Personal Meeting Room"] {
            XCTAssertNil(CallWindowTitle.zoomTopic(text), text)
        }
    }

    func testZoomIsAskedOnEveryPollForFiveMinutesAndOthersOnceMore() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        func retry(_ app: String, after seconds: TimeInterval) -> TimeInterval? {
            MeetingDetector.titleRetry(appId: app, detectedAt: start, now: start + seconds)?.timeIntervalSince(start)
        }
        XCTAssertEqual(retry("us.zoom.xos", after: 1), 1)
        XCTAssertEqual(retry("us.zoom.xos", after: 299), 299)
        XCTAssertNil(retry("us.zoom.xos", after: 300))
        XCTAssertEqual(retry("com.microsoft.teams2", after: 0), 30)
        XCTAssertNil(retry("com.microsoft.teams2", after: 31))
    }

    // MARK: - Teams

    func testTeamsTakesTheNameWithoutItsSuffixAndAccount() {
        for title in [
            "Garden Planning | Microsoft Teams",
            "Garden Planning",
            "\u{200E}Garden Planning | Microsoft Teams\u{200E}",
            "Garden Planning | Example Org | user@example.com | Microsoft Teams",
            "Meeting compact view | Garden Planning | Microsoft Teams",
            "Компактное представление собрания | Garden Planning | Microsoft Teams",
        ] {
            XCTAssertEqual(CallWindowTitle.teams([title]), "Garden Planning", title)
        }
        XCTAssertEqual(CallWindowTitle.teams(["Garden | Spring | Microsoft Teams"]), "Garden | Spring")
    }

    func testTheCompactViewInAnUnknownLanguageYieldsToTheCallWindow() {
        let titles = ["Kompaktansicht | Garden Planning | Microsoft Teams", "Garden Planning | Microsoft Teams"]
        XCTAssertEqual(CallWindowTitle.teams(titles), "Garden Planning")
    }

    func testTeamsWindowsWithoutAMeetingNameGiveNothing() {
        for title in [
            "", "Microsoft Teams", "Calendar | Microsoft Teams", "Чат | Garden Club | Microsoft Teams",
            "Meeting | Microsoft Teams", "Собрание | Microsoft Teams", "Meeting compact view | Microsoft Teams",
        ] {
            XCTAssertNil(CallWindowTitle.teams([title]), title)
        }
        XCTAssertNil(CallWindowTitle.teams([]))
    }

    // MARK: - Browser tabs

    func testAMeetTabNamedAfterItsMeeting() {
        for title in [
            "Meet - Garden Planning", "Meet – Garden Planning", "Garden Planning - Google Meet",
            "Meet - Garden Planning - abc-defg-hij",
        ] {
            XCTAssertEqual(CallWindowTitle.tab(title, service: .googleMeet), "Garden Planning", title)
        }
        XCTAssertEqual(CallWindowTitle.tab("Meet - План сада - весна", service: .googleMeet), "План сада - весна")
    }

    func testTabsWithoutAMeetingNameGiveNothing() {
        for title in ["", "Meet", "Google Meet", "Meet - abc-defg-hij", "meet.google.com/abc-defg-hij", "https://meet.google.com/abc-defg-hij"] {
            XCTAssertNil(CallWindowTitle.tab(title, service: .googleMeet), title)
        }
        for title in ["Яндекс Телемост", "Yandex Telemost", "Звонок в Яндекс Телемосте - 1234 5678 9012 34", "Встреча — Яндекс Телемост"] {
            XCTAssertNil(CallWindowTitle.tab(title, service: .telemost), title)
        }
        XCTAssertEqual(CallWindowTitle.tab("План сада — Яндекс Телемост", service: .telemost), "План сада")
    }

    func testOnlyTheRoomsTabIsReadAndTwoRoomsAreAmbiguous() {
        let mail = "https://example.com/\tGarden mail"
        let room = "https://meet.google.com/abc-defg-hij?authuser=1\tMeet - Garden Planning"
        let other = "https://meet.google.com/xyz-abcd-efg\tMeet - Book Club"
        XCTAssertEqual(WebMeetingService.googleMeet.roomName(in: [mail, room]), "Garden Planning")
        XCTAssertEqual(WebMeetingService.googleMeet.roomName(in: [room, room]), "Garden Planning")
        XCTAssertNil(WebMeetingService.googleMeet.roomName(in: [room, other]))
        XCTAssertNil(WebMeetingService.googleMeet.roomName(in: [mail]))
        XCTAssertNil(WebMeetingService.googleMeet.roomName(in: ["https://meet.google.com/abc-defg-hij\t"]))
    }

    // MARK: - Which title wins

    func testTheCalendarWinsOverTheWindowAndTheWindowOverTheApp() {
        let event = CalendarService.CalendarEvent(
            title: "Seed Order", startDate: Date(), endDate: Date(), calendarItemIdentifier: "1", hasRecurrenceRules: false
        )
        func name(_ event: CalendarService.CalendarEvent?, _ window: String?) -> String {
            DetectedMeetingInfo(appBundleId: "us.zoom.xos", appName: "Zoom", calendarEvent: event, windowTitle: window).displayName
        }
        XCTAssertEqual(name(event, "Garden Planning"), "Seed Order")
        XCTAssertEqual(name(nil, "Garden Planning"), "Garden Planning")
        XCTAssertEqual(name(nil, nil), "Zoom")
    }

    func testOnlyADefaultTitleOfThisCallIsReplaced() async throws {
        let db = try makeTestDB()
        let repo = MeetingRepository(db: db)
        let detected = Date()
        func titleAfter(_ title: String, startedAfter: TimeInterval = 1, event: String? = nil) async throws -> String? {
            var meeting = makeMeeting(title: title, startTime: detected.addingTimeInterval(startedAfter), status: .recording)
            meeting.calendarEventId = event
            try await repo.save(meeting)
            _ = try await repo.replaceDefaultTitle(meeting.id, "Zoom", with: "Garden Planning", recordedSince: detected)
            return try await repo.find(meeting.id)?.title
        }
        let renamed = try await titleAfter("Zoom")
        XCTAssertEqual(renamed, "Garden Planning")
        let edited = try await titleAfter("My notes")
        XCTAssertEqual(edited, "My notes")
        let fromCalendar = try await titleAfter("Zoom", event: "1")
        XCTAssertEqual(fromCalendar, "Zoom")
        let earlierCall = try await titleAfter("Zoom", startedAfter: -60)
        XCTAssertEqual(earlierCall, "Zoom")
    }

    func testANameFromTheWindowPicksTheSeries() async throws {
        let db = try makeTestDB()
        let repo = MeetingRepository(db: db)
        let series = MeetingSeries(name: "Garden", autoRulePattern: "^garden")
        try await SeriesRepository(db: db).save(series)
        let meeting = makeMeeting(title: "Zoom", status: .recording)
        try await repo.save(meeting)
        let replaced = try await repo.replaceDefaultTitle(meeting.id, "Zoom", with: "Garden Planning", recordedSince: .distantPast)
        XCTAssertTrue(replaced)
        let seriesId = try await repo.find(meeting.id)?.seriesId
        XCTAssertEqual(seriesId, series.id)
    }
}
