import Foundation
import Observation

/// The meetings «This is me» left waiting for a reprocess, and the background
/// run that works through them. The mic attribution of a processed meeting was
/// made for the owner of that time; until it is made again the meeting hides
/// nothing by the foreign-voice rule (`ForeignVoicePolicy.release`).
///
/// Stored in a file of the data directory, so a quit does not leave a meeting
/// released for good: the next launch carries on. Not in UserDefaults: those
/// are shared by every copy of the app, and a second copy on its own data
/// directory would drop this one's meetings as not found.
@MainActor @Observable
final class OwnerChangeReprocess {
    /// Oldest request first; within one «This is me», newest meeting first.
    private(set) var pending: [String]
    private(set) var isRunning = false
    @ObservationIgnored private let file: URL

    init(file: URL = DataDirectory.root.appendingPathComponent("owner-change-reprocess.json")) {
        self.file = file
        pending = (try? JSONDecoder().decode([String].self, from: Data(contentsOf: file))) ?? []
    }

    func enqueue(_ meetingIds: [String]) {
        pending += meetingIds.filter { !pending.contains($0) }
        save()
    }

    /// A meeting reprocessed by other means needs no second run.
    func remove(_ meetingId: String) {
        guard pending.contains(meetingId) else { return }
        pending.removeAll { $0 == meetingId }
        save()
    }

    /// One meeting at a time, each only when `busy` (a recording, a dictation,
    /// other processing) is false; `pause` is the wait between two looks.
    /// A meeting leaves the queue after its attempt, failed or not: a failure
    /// (no audio) would fail again, and it is reported by the reprocess itself.
    func run(
        busy: @MainActor () async -> Bool,
        pause: @MainActor () async -> Void,
        reprocess: @MainActor (String) async -> Void
    ) async {
        guard !isRunning else { return }
        isRunning = true
        defer { isRunning = false }
        while let id = pending.first {
            while await busy() { await pause() }
            guard pending.first == id else { continue }
            await reprocess(id)
            remove(id)
        }
    }

    private func save() {
        do {
            try JSONEncoder().encode(pending).write(to: file, options: .atomic)
        } catch {
            Log.error("Owner-change reprocess queue not saved: \(error)")
        }
    }
}
