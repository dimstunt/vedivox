/// One meeting edit at a time — split, trim, merge and their undo, from the
/// window or the socket, and none before the launch recovery of an
/// interrupted merge is done (cli-meeting-edit, review 3, 4, 6). The
/// window's sheet is modal, the socket is not: two commands, or a command
/// and a button, wrote the same temporary files. Taken before the first await.
///
/// Reprocesses are kept here too: many run at once, none of a meeting being
/// edited, and a meeting under either is not deleted.
struct MeetingEditLock {
    /// Taken from launch until the recovery lets it go.
    private(set) var busy = true
    /// The meetings the running edit touches: reprocess leaves them alone.
    private(set) var meetingIds: Set<String> = []
    private(set) var reprocessing: Set<String> = []

    mutating func begin(_ ids: [String]) -> Bool {
        guard !busy, reprocessing.isDisjoint(with: ids) else { return false }
        busy = true
        meetingIds = Set(ids)
        return true
    }

    /// More meetings for the running edit; false when one is being reprocessed.
    mutating func add(_ ids: [String]) -> Bool {
        guard reprocessing.isDisjoint(with: ids) else { return false }
        meetingIds.formUnion(ids)
        return true
    }

    mutating func end() {
        busy = false
        meetingIds = []
    }

    mutating func beginReprocess(_ id: String) -> Bool {
        !meetingIds.contains(id) && reprocessing.insert(id).inserted
    }

    mutating func endReprocess(_ id: String) { reprocessing.remove(id) }

    func holds(_ id: String) -> Bool { meetingIds.contains(id) || reprocessing.contains(id) }
}
