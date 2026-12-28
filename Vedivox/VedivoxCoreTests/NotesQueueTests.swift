import XCTest

@MainActor
final class NotesQueueTests: XCTestCase {
    private let file = FileManager.default.temporaryDirectory.appendingPathComponent("notes-queue-\(UUID().uuidString).json")

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: file)
    }

    private func queue(_ ids: String...) -> NotesQueue {
        let queue = NotesQueue(file: file)
        ids.forEach { queue.enqueue($0, manual: false) }
        return queue
    }

    private func ids(_ queue: NotesQueue) -> [String] { queue.pending.map(\.meetingId) }

    func testOneByOneWithoutDuplicates_storedUntilDone() async {
        let queue = queue("a", "b", "a")
        var log: [String] = []
        await queue.run {
            // A quit right now starts this meeting again.
            XCTAssertTrue(NotesQueue(file: self.file).pending.contains($0))
            log.append($0.meetingId)
            return .done
        }
        XCTAssertEqual(log, ["a", "b"])
        XCTAssertEqual(NotesQueue(file: file).pending, [])
    }

    func testNetworkFailureIsRetriedOnceThenShown() async {
        let queue = queue("a", "b")
        var attempts: [String] = []
        await queue.run(retryPause: .zero) {
            attempts.append($0.meetingId)
            if $0.meetingId == "a" { throw NotesFailure.unavailable }
            return .done
        }
        XCTAssertEqual(attempts, ["a", "a", "b"])
        XCTAssertEqual(NotesQueue(file: file).failures, ["a": .unavailable])
        XCTAssertEqual(queue.pending, [])
    }

    func testOtherFailuresAreNotRetried() async {
        let queue = queue("a")
        var attempts = 0
        await queue.run(retryPause: .zero) { _ in
            attempts += 1
            throw NotesFailure.badAnswer
        }
        XCTAssertEqual(attempts, 1)
        XCTAssertEqual(queue.failures, ["a": .badAnswer])
    }

    /// Signed out or over the limit: not one call per waiting meeting.
    func testStopsForAllUntilRetry() async {
        for reason in [NotesFailure.notInstalled, .needsUpdate, .notSignedIn, .usageLimit] {
            let queue = queue("a", "b")
            var attempts = 0
            let fail: @MainActor (NotesQueue.Item) async throws -> NotesWriter.Outcome = { _ in
                attempts += 1
                throw reason
            }
            await queue.run(retryPause: .zero, write: fail)
            queue.enqueue("c", manual: false)
            await queue.run(retryPause: .zero, write: fail)
            XCTAssertEqual(attempts, 1)
            XCTAssertEqual(queue.stopped, reason)
            XCTAssertEqual(ids(queue), ["a", "b", "c"])

            queue.resume()
            await queue.run { _ in .done }
            XCTAssertEqual(queue.pending, [])
        }
    }

    func testWaitingMeetingLetsOthersPassAndIsLookedAtAgain() async {
        let queue = queue("asks", "b")
        var open = true
        let write: @MainActor (NotesQueue.Item) async throws -> NotesWriter.Outcome = {
            $0.meetingId == "asks" && open ? .waits : .done
        }
        await queue.run(write: write)
        XCTAssertEqual(ids(queue), ["asks"])
        XCTAssertEqual(queue.waiting, ["asks"])
        open = false
        await queue.run(write: write)
        XCTAssertEqual(queue.pending, [])
        XCTAssertEqual(queue.waiting, [])
    }

    func testCancelDropsTheRunningMeetingAndGoesOn() async {
        let queue = queue("a", "b")
        var finished: [String] = []
        await queue.run {
            if $0.meetingId == "a" {
                queue.cancel("a")
                try await Task.sleep(for: .seconds(60))
            }
            finished.append($0.meetingId)
            return .done
        }
        XCTAssertEqual(finished, ["b"])
        XCTAssertEqual(queue.pending, [])
        XCTAssertEqual(queue.failures, [:])
    }

    func testTurningOffForgetsEverything() async {
        let queue = queue("a", "b")
        await queue.run { _ in
            queue.clear()
            try await Task.sleep(for: .seconds(60))
            return .done
        }
        XCTAssertEqual(NotesQueue(file: file).pending, [])
        XCTAssertNil(queue.running)
    }
}
