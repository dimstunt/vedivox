import XCTest

/// Review 3, 4, 6 of cli-meeting-edit: one meeting edit at a time, none before the launch recovery.
final class MeetingEditLockTests: XCTestCase {
    func testOneEditAtATimeAndNoneBeforeTheRecovery() {
        var lock = MeetingEditLock()
        XCTAssertFalse(lock.begin(["a"]), "taken from launch until the recovery lets it go")
        lock.end()

        XCTAssertTrue(lock.begin(["a", "b"]))
        XCTAssertFalse(lock.begin(["c"]), "a second edit waits")
        XCTAssertTrue(lock.add(["d"]))
        XCTAssertEqual(lock.meetingIds, ["a", "b", "d"])
        lock.end()
        XCTAssertTrue(lock.meetingIds.isEmpty)
        XCTAssertTrue(lock.begin(["c"]))
    }

    /// A reprocess writes the transcript and the audio paths of its meeting for
    /// minutes: a trim or a split under it was overwritten by lines timed
    /// against the old audio.
    func testAnEditAndAReprocessKeepOffEachOthersMeetings() {
        var lock = MeetingEditLock()
        lock.end()

        XCTAssertTrue(lock.beginReprocess("a"))
        XCTAssertFalse(lock.beginReprocess("a"), "one reprocess of a meeting at a time")
        XCTAssertFalse(lock.begin(["a"]))
        XCTAssertFalse(lock.begin(["b", "a"]), "a merge with a meeting being reprocessed waits")
        XCTAssertFalse(lock.busy, "a refused edit holds nothing")

        XCTAssertTrue(lock.begin(["b"]))
        XCTAssertFalse(lock.add(["a"]), "the other half of a split is being reprocessed")
        XCTAssertFalse(lock.beginReprocess("b"))
        XCTAssertTrue(lock.beginReprocess("c"))
        XCTAssertEqual(["a", "b", "c", "d"].filter(lock.holds), ["a", "b", "c"], "none of these may be deleted")

        lock.end()
        lock.endReprocess("a")
        XCTAssertTrue(lock.begin(["a"]))
        XCTAssertFalse(lock.holds("b"))
    }
}
