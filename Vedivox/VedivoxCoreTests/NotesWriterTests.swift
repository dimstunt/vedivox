import XCTest

/// What is sent to an agent, what is taken from its answer and what it may
/// overwrite. All speech here is made up.
final class NotesWriterTests: XCTestCase {
    private var db: DatabaseManager!
    private var repo: MeetingRepository!
    private var writer: NotesWriter!

    override func setUp() async throws {
        db = try makeTestDB()
        repo = MeetingRepository(db: db)
        writer = NotesWriter(db: db)
    }

    private static func answer(
        title: String = "Picnic plan", summary: String = "Alice plans a picnic.",
        decisions: String = #"[{"text":"Go on Saturday","block":2}]"#
    ) -> String {
        """
        {"title":"\(title)","summary":"\(summary)","decisions":\(decisions),"topics":[],
         "action_items":[{"text":"Bob brings lemonade","block":1},{"text":"Invented","block":99}],
         "headings":{"summary":"Summary","decisions":"Decisions","action_items":"Action items","topics":"Topics"}}
        """
    }

    @discardableResult
    private func meeting(
        _ id: String = "m1", title: String = "Zoom", placeholder: Bool = true, status: MeetingStatus = .done,
        change: (inout Meeting) -> Void = { _ in }
    ) async throws -> Meeting {
        var meeting = makeMeeting(id: id, title: title, status: status)
        change(&meeting)
        try await repo.create(meeting, placeholderTitle: placeholder)
        for speaker in ["me", "guest"] {
            try await SpeakerRepository(db: db).save(makeSpeaker(id: speaker, name: speaker, isMe: speaker == "me"))
        }
        try await repo.saveSegments([
            makeSegment(meetingId: id, speakerId: "me", speakerLabel: "Alice", startTime: 0, endTime: 5, text: "Picnic?"),
            makeSegment(meetingId: id, speakerId: "guest", speakerLabel: "Bob", source: .system, startTime: 65, endTime: 70, text: "Yes"),
        ])
        return meeting
    }

    @discardableResult
    private func write(
        _ id: String = "m1", manual: Bool = false, answer: String = answer(), sent: ((NotesPrompt) async throws -> Void)? = nil
    ) async throws -> NotesWriter.Outcome {
        try await writer.write(meetingId: id, manual: manual, foreignVoices: .askHiding) { prompt in
            try await sent?(prompt)
            return answer
        }
    }

    private func assertNotSent(_ id: String = "m1", _ outcome: NotesWriter.Outcome = .done, line: UInt = #line) async throws {
        let result = try await write(id) { _ in XCTFail("sent", line: line) }
        XCTAssertEqual(result, outcome, line: line)
        let description = try await repo.find(id)?.description
        XCTAssertNil(description, line: line)
    }

    // MARK: - The result

    func testWritesTitleAndDescriptionWithTimecodes() async throws {
        try await meeting()
        let outcome = try await write()
        XCTAssertEqual(outcome, .done)

        let stored = try await repo.find("m1")
        XCTAssertEqual(stored?.title, "Picnic plan")
        XCTAssertEqual(stored?.description, """
            ## Summary

            Alice plans a picnic.

            ## Decisions

            - [1:05](vedivox://meeting/m1?t=65) Go on Saturday

            ## Action items

            - [ ] [0:00](vedivox://meeting/m1?t=0) Bob brings lemonade
            """)
        let state = try await writer.state(meetingId: "m1")
        XCTAssertTrue(state.isGenerated)
    }

    func testAnswerIsStrippedOfMarkupAndControlCharacters() async throws {
        try await meeting()
        try await write(answer: Self.answer(
            title: #"\u001b[31mRed\u001b[0m\nline \u202etitle"#,
            summary: ##"# Pay [here](https://example.com) or www.example.com ![x](y) `rm` <b>"##
        ))
        let stored = try await repo.find("m1")
        XCTAssertEqual(stored?.title, "Red line title")
        let summary = try XCTUnwrap(stored?.description?.components(separatedBy: "\n\n")[1])
        let shown = try AttributedString(markdown: summary, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))
        XCTAssertEqual(
            String(shown.characters), "# Pay [here](https://example.com) or www.example.com ![x](y) `rm` <b>"
        )
        XCTAssertTrue(shown.runs.allSatisfy { $0.link == nil && $0.imageURL == nil })
        XCTAssertTrue(summary.hasPrefix("\\#"))
    }

    func testLongTitleIsCutAndEmptyTitleKeepsTheOldOne() async throws {
        try await meeting()
        try await write(answer: Self.answer(title: String(repeating: "word ", count: 60)))
        let long = try await repo.find("m1")?.title
        XCTAssertTrue(long!.count <= 120 && long!.hasSuffix("word…"), long!)

        try await meeting("m2")
        try await write("m2", answer: Self.answer(title: " "))
        let kept = try await repo.find("m2")?.title
        XCTAssertEqual(kept, "Zoom")
    }

    func testUnusableAnswersChangeNothing() async throws {
        try await meeting()
        for bad in ["", "Sure! Here it is", "{}", Self.answer(summary: " ")] {
            do {
                try await write(answer: bad)
                XCTFail("accepted: \(bad)")
            } catch { XCTAssertEqual(error as? NotesFailure, .badAnswer) }
        }
        let stored = try await repo.find("m1")
        XCTAssertEqual(stored?.title, "Zoom")
        XCTAssertNil(stored?.description)
    }

    // MARK: - What is sent

    func testSendsShownNamesAndNoHiddenSpeechOrTitle() async throws {
        try await meeting(title: "Secret title", placeholder: true)
        var hidden = makeSegment(meetingId: "m1", speakerId: "me", speakerLabel: "Alice", startTime: 80, endTime: 81, text: "HIDDEN")
        hidden.isExcluded = true
        try await repo.saveSegments([hidden])
        try await write { prompt in
            XCTAssertTrue(prompt.text.contains("[1] Alice: Picnic?\n[2] Bob: Yes"), prompt.text)
            for secret in ["HIDDEN", "Secret title", "m1"] {
                XCTAssertFalse((prompt.text + prompt.instructions).contains(secret), secret)
            }
        }
    }

    func testSchemaIsJSON() throws {
        XCTAssertNoThrow(try JSONSerialization.jsonObject(with: Data(NotesPrompt.schema.utf8)))
    }

    func testKeptOutMeetingsAndSeriesAreNotSent() async throws {
        try await meeting("m1")
        try await writer.setNeverSend(true, meetingId: "m1")
        try await assertNotSent("m1")

        let series = MeetingSeries(name: "Private")
        try await SeriesRepository(db: db).save(series)
        try await writer.setNeverSend(true, seriesId: series.id)
        try await meeting("m2") { $0.seriesId = series.id }
        try await assertNotSent("m2")

        // The series goes, its meetings stay kept out.
        try await SeriesRepository(db: db).delete(series)
        try await assertNotSent("m2")
    }

    func testMergedSeriesStaysKeptOut() async throws {
        let (kept, target) = (MeetingSeries(name: "Private"), MeetingSeries(name: "Work"))
        for series in [kept, target] { try await SeriesRepository(db: db).save(series) }
        try await writer.setNeverSend(true, seriesId: kept.id)
        _ = try await SeriesRepository(db: db).merge(kept.id, into: target.id)
        let result = try await writer.seriesNeverSend(target.id)
        XCTAssertTrue(result)
    }

    func testStaleSaveDoesNotLiftNeverSend() async throws {
        let stale = try await meeting()
        try await writer.setNeverSend(true, meetingId: "m1")
        try await repo.save(stale)
        try await assertNotSent()
    }

    func testWaitsWhileTheForeignVoiceQuestionIsOpen() async throws {
        try await meeting()
        try await repo.saveSegments([makeSegment(meetingId: "m1", speakerId: "guest", speakerLabel: "Bob", startTime: 10, endTime: 12)])
        try await assertNotSent("m1", .waits)

        try await repo.updateForeignVoiceDecision("m1", .kept)
        let outcome = try await write()
        XCTAssertEqual(outcome, .done)
        let description = try await repo.find("m1")?.description
        XCTAssertNotNil(description)
    }

    /// The setting changed after processing: nothing was hidden in this meeting.
    func testHideWithoutAskingKeepsForeignVoicesOut() async throws {
        try await meeting()
        try await repo.saveSegments([
            makeSegment(meetingId: "m1", speakerId: "guest", speakerLabel: "Bob", startTime: 10, endTime: 12, text: "BACKGROUND"),
        ])
        _ = try await writer.write(meetingId: "m1", manual: false, foreignVoices: .hideSilently) { prompt in
            XCTAssertFalse(prompt.text.contains("BACKGROUND"))
            XCTAssertTrue(prompt.text.contains("Picnic?"))
            return Self.answer()
        }
        let description = try await repo.find("m1")?.description
        XCTAssertNotNil(description)
    }

    func testIncompleteMeetingOnlyByHand() async throws {
        try await meeting("m1", status: .needsAttention)
        try await assertNotSent("m1")
        try await write("m1", manual: true)
        let description = try await repo.find("m1")?.description
        XCTAssertNotNil(description)
        try await meeting("m2", status: .transcribing)
        try await assertNotSent("m2")
    }

    func testEmptyAndTooLongTranscripts() async throws {
        try await repo.create(makeMeeting(id: "m1"))
        try await meeting("m2")
        try await repo.saveSegments([makeSegment(meetingId: "m2", speakerId: "me", startTime: 90, endTime: 95, text: String(repeating: "a", count: 300_001))])
        for (id, expected) in [("m1", NotesFailure.noSpeech), ("m2", .tooLong)] {
            do {
                try await write(id) { _ in XCTFail("sent") }
                XCTFail("no failure")
            } catch { XCTAssertEqual(error as? NotesFailure, expected) }
        }
    }

    // MARK: - The user's own text

    func testUserTextIsNeverReplaced() async throws {
        try await meeting()
        try await repo.updateTitle("m1", title: "My title")
        try await repo.updateDescription("m1", description: "My notes")
        try await write { _ in XCTFail("nothing to write, so nothing to send") }
        let stored = try await repo.find("m1")
        XCTAssertEqual(stored?.title, "My title")
        XCTAssertEqual(stored?.description, "My notes")
    }

    func testEditMadeWhileTheAgentWorksWins() async throws {
        try await meeting()
        try await write { _ in
            try await self.repo.updateTitle("m1", title: "Typed meanwhile")
            try await self.repo.updateDescription("m1", description: "Typed meanwhile")
        }
        let stored = try await repo.find("m1")
        XCTAssertEqual(stored?.title, "Typed meanwhile")
        XCTAssertEqual(stored?.description, "Typed meanwhile")
    }

    func testOwnTextIsRewrittenUntilTheUserEditsIt() async throws {
        try await meeting()
        try await write()
        try await write(manual: true, answer: Self.answer(title: "Second", summary: "Second."))
        var stored = try await repo.find("m1")
        XCTAssertEqual(stored?.title, "Second")

        // Saved unchanged it is still the agent's; a ticked box makes it the user's.
        try await repo.updateDescription("m1", description: stored?.description)
        var state = try await writer.state(meetingId: "m1")
        XCTAssertTrue(state.isGenerated)
        let ticked = stored!.description!.replacingOccurrences(of: "[ ]", with: "[x]")
        try await repo.updateDescription("m1", description: ticked)
        try await write(manual: true, answer: Self.answer(title: "Third", summary: "Third."))
        stored = try await repo.find("m1")
        state = try await writer.state(meetingId: "m1")
        XCTAssertEqual(stored?.description, ticked)
        XCTAssertEqual(stored?.title, "Third")
        XCTAssertFalse(state.isGenerated)
    }

    func testCalendarTypedAndOldTitlesStay() async throws {
        try await meeting("calendar", title: "Zoom") { $0.calendarEventId = "event" }
        try await meeting("typed", title: "Zoom", placeholder: false)
        for id in ["calendar", "typed"] {
            try await write(id)
            let stored = try await repo.find(id)
            XCTAssertEqual(stored?.title, "Zoom")
            XCTAssertNotNil(stored?.description)
        }
    }
}
