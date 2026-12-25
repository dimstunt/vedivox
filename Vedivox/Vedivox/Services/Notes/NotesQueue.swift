import Foundation
import Observation

/// Processed meetings waiting for a title and a summary, one at a time, after
/// the transcript is ready: a slow or broken agent delays nothing else.
///
/// Stored in the data directory like `OwnerChangeReprocess`: a meeting leaves
/// the queue only after its attempt, so a quit midway starts it again.
@MainActor @Observable
final class NotesQueue {
    struct Item: Codable, Equatable {
        let meetingId: String
        /// Asked for by the button, not by the end of processing.
        let manual: Bool
    }

    private struct Stored: Codable {
        var pending: [Item] = []
        var failures: [String: NotesFailure] = [:]
    }

    private(set) var pending: [Item]
    /// Why the last attempt at a meeting gave nothing, until the next one.
    private(set) var failures: [String: NotesFailure]
    private(set) var running: String?
    /// Meetings whose question about other voices is open.
    private(set) var waiting: Set<String> = []
    /// Set when no meeting can succeed; the queue stands until `resume`.
    private(set) var stopped: NotesFailure?

    @ObservationIgnored private let file: URL
    @ObservationIgnored private var attempt: Task<NotesWriter.Outcome, Error>?
    @ObservationIgnored private var isRunning = false
    @ObservationIgnored private var lookAgain = false

    init(file: URL = DataDirectory.root.appendingPathComponent("notes-queue.json")) {
        self.file = file
        let stored = (try? JSONDecoder().decode(Stored.self, from: Data(contentsOf: file))) ?? Stored()
        pending = stored.pending
        failures = stored.failures
    }

    func enqueue(_ meetingId: String, manual: Bool) {
        failures[meetingId] = nil
        let item = Item(meetingId: meetingId, manual: manual)
        if let index = pending.firstIndex(where: { $0.meetingId == meetingId }) {
            if manual { pending[index] = item }
        } else {
            pending.append(item)
        }
        if manual { stopped = nil }
        save()
    }

    /// The user's «Cancel», or the meeting was kept out: an answer still on its
    /// way is thrown away.
    func cancel(_ meetingId: String) {
        pending.removeAll { $0.meetingId == meetingId }
        failures[meetingId] = nil
        if running == meetingId { attempt?.cancel() }
        save()
    }

    /// The agent was turned off.
    func clear() {
        pending = []
        failures = [:]
        waiting = []
        stopped = nil
        attempt?.cancel()
        save()
    }

    func resume() { stopped = nil }

    /// Works through the queue. Called whenever something may have changed; a
    /// call during a run makes it look at the waiting meetings once more.
    func run(
        retryPause: Duration = .seconds(20),
        write: @escaping @MainActor (Item) async throws -> NotesWriter.Outcome
    ) async {
        lookAgain = true
        guard !isRunning else { return }
        isRunning = true
        defer { isRunning = false }
        while lookAgain {
            lookAgain = false
            waiting = []
            while stopped == nil, let item = pending.first(where: { !waiting.contains($0.meetingId) }) {
                await process(item, retryPause: retryPause, write: write)
            }
        }
    }

    private func process(
        _ item: Item, retryPause: Duration, write: @escaping @MainActor (Item) async throws -> NotesWriter.Outcome
    ) async {
        let id = item.meetingId
        let task = Task { @MainActor in
            do {
                return try await write(item)
            } catch NotesFailure.unavailable {
                // The network or an overloaded service: once more, never in a loop.
                try await Task.sleep(for: retryPause)
                return try await write(item)
            }
        }
        attempt = task
        running = id
        let result = await task.result
        attempt = nil
        running = nil
        // Cancelled: `cancel` has already said what becomes of the meeting.
        guard !task.isCancelled else { return }

        switch result {
        case .success(.waits):
            waiting.insert(id)
            return
        case .success(.done):
            Log.info("Notes: \(id) finished")
        case .failure(let error):
            // The reason only: an error text could carry the transcript.
            let failure = error as? NotesFailure ?? .badAnswer
            Log.error("Notes: \(id) failed (\(failure.rawValue))")
            if failure.stopsQueue {
                stopped = failure
                return
            }
            failures[id] = failure
        }
        pending.removeAll { $0.meetingId == id }
        save()
    }

    private func save() {
        do {
            try JSONEncoder().encode(Stored(pending: pending, failures: failures)).write(to: file, options: .atomic)
        } catch {
            Log.error("Notes queue not saved: \(error)")
        }
    }
}
