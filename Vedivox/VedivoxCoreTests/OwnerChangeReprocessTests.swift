import XCTest

@MainActor
final class OwnerChangeReprocessTests: XCTestCase {
    private let file = FileManager.default.temporaryDirectory
        .appendingPathComponent("owner-change-reprocess-\(UUID().uuidString).json")

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: file)
    }

    /// The queue outlives the app: a quit mid-way must not leave meetings
    /// released for good.
    func testQueueIsStoredWithoutDuplicates() {
        let queue = OwnerChangeReprocess(file: file)
        queue.enqueue(["a", "b"])
        queue.enqueue(["b", "c"])
        queue.remove("a")

        XCTAssertEqual(OwnerChangeReprocess(file: file).pending, ["b", "c"])
    }

    /// One meeting at a time, in order, only once nothing else is going on;
    /// a meeting reprocessed meanwhile by its own button is not run twice.
    func testRunWaitsWhileBusyAndGoesOneByOne() async {
        let queue = OwnerChangeReprocess(file: file)
        queue.enqueue(["a", "b", "c"])
        var busyLooks = 2
        var log: [String] = []

        await queue.run(
            busy: { busyLooks > 0 },
            pause: {
                busyLooks -= 1
                log.append("pause")
                queue.remove("b")
            },
            reprocess: { log.append($0) }
        )

        XCTAssertEqual(log, ["pause", "pause", "a", "c"])
        XCTAssertEqual(queue.pending, [])
        XCTAssertEqual(OwnerChangeReprocess(file: file).pending, [])
    }
}
