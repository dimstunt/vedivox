import Foundation
import GRDB

/// One meeting from the database to an agent and back. The agent only answers;
/// what is sent, whether it is sent and what is written is decided here.
struct NotesWriter {
    enum Outcome: Equatable {
        /// Written, or there was nothing to do: the meeting leaves the queue.
        case done
        /// Not now — the question about other voices is open. Stays queued.
        case waits
    }

    /// What the meeting's screen shows about its description.
    struct State: Equatable {
        var isGenerated = false
        var neverSend = false
        var seriesNeverSend = false
    }

    private let db: DatabaseManager

    init(db: DatabaseManager = .shared) {
        self.db = db
    }

    /// `ask` sends the prompt to the agent. Checked right before it, in one read:
    /// everything that keeps the meeting on this Mac, and the lines themselves.
    func write(
        meetingId: String, manual: Bool,
        foreignVoices: ForeignVoiceDefault = .current,
        ask: (NotesPrompt) async throws -> String
    ) async throws -> Outcome {
        let read = try await db.reader.read { db -> (Meeting, [TranscriptSegment], [MeetingMark], String?)? in
            guard let meeting = try Meeting.fetchOne(db, key: meetingId),
                  // Part of the speech is missing: only at the user's own request.
                  meeting.status == .done || (manual && meeting.status == .needsAttention),
                  try Bool.fetchOne(db, sql: """
                      SELECT NOT (m.neverSend OR COALESCE(s.neverSend, 0)) AND (\(Self.descriptionIsFree) OR \(Self.titleIsFree))
                      FROM meetings m LEFT JOIN meeting_series s ON s.id = m.seriesId WHERE m.id = ?
                      """, arguments: [meetingId]) == true
            else { return nil }
            return (
                meeting,
                try TranscriptSegment.filter(TranscriptSegment.Columns.meetingId == meetingId)
                    .order(TranscriptSegment.Columns.startTime).fetchAll(db),
                try MeetingMark.filter(MeetingMark.Columns.meetingId == meetingId).fetchAll(db),
                try String.fetchOne(db, sql: "SELECT id FROM speakers WHERE isMe")
            )
        }
        guard let (meeting, segments, marks, ownerId) = read else { return .done }
        // Sent now, the text could hold what the user is about to hide.
        let foreign = ForeignVoicePolicy.foreignSegments(segments, ownerId: ownerId, marks: marks)
        if ForeignVoicePolicy.isQuestionOpen(meeting.foreignVoiceDecision, foreign: foreign, setting: foreignVoices) {
            return .waits
        }
        // «Hide without asking», chosen after the meeting was processed, has not
        // hidden anything in it yet.
        let unhidden = meeting.foreignVoiceDecision == .undecided && foreignVoices == .hideSilently
            ? Set(foreign.compactMap(\.id)) : []

        let prompt = NotesPrompt(
            meeting: meeting, segments: segments.filter { !($0.id.map(unhidden.contains) ?? false) }
        )
        guard !prompt.blockStarts.isEmpty else { throw NotesFailure.noSpeech }
        guard prompt.text.count <= NotesPrompt.maxCharacters else { throw NotesFailure.tooLong }
        let reply = try NotesReply(json: await ask(prompt), prompt: prompt, meetingId: meetingId)
        try Task.checkCancellation()
        try await store(reply, meetingId: meetingId)
        return .done
    }

    // The user's text is never replaced. Checked in the UPDATE itself, so an
    // edit made while the agent was working wins.
    private static let descriptionIsFree =
        "(m.description IS NULL OR m.description = '' OR m.description = m.generatedDescription)"
    private static let titleIsFree = "(m.title = m.generatedTitle AND m.calendarEventId IS NULL)"

    private func store(_ reply: NotesReply, meetingId: String) async throws {
        try await db.writer.write { db in
            try db.execute(
                sql: """
                    UPDATE meetings AS m SET description = ?1, generatedDescription = ?1
                    WHERE m.id = ?2 AND \(Self.descriptionIsFree)
                    """,
                arguments: [reply.description, meetingId]
            )
            guard !reply.title.isEmpty else { return }
            try db.execute(
                sql: "UPDATE meetings AS m SET title = ?1, generatedTitle = ?1 WHERE m.id = ?2 AND \(Self.titleIsFree)",
                arguments: [reply.title, meetingId]
            )
        }
    }

    // MARK: - Kept out

    func state(meetingId: String) async throws -> State {
        try await db.reader.read { db in
            let row = try Row.fetchOne(db, sql: """
                SELECT COALESCE(m.description = m.generatedDescription, 0) AS isGenerated, m.neverSend,
                       COALESCE(s.neverSend, 0) AS seriesNeverSend
                FROM meetings m LEFT JOIN meeting_series s ON s.id = m.seriesId WHERE m.id = ?
                """, arguments: [meetingId])
            guard let row else { return State() }
            return State(isGenerated: row["isGenerated"], neverSend: row["neverSend"], seriesNeverSend: row["seriesNeverSend"])
        }
    }

    func setNeverSend(_ value: Bool, meetingId: String) async throws {
        try await db.writer.write { db in
            try db.execute(sql: "UPDATE meetings SET neverSend = ? WHERE id = ?", arguments: [value, meetingId])
        }
    }

    func seriesNeverSend(_ seriesId: String) async throws -> Bool {
        try await db.reader.read { db in
            try Bool.fetchOne(db, sql: "SELECT neverSend FROM meeting_series WHERE id = ?", arguments: [seriesId]) ?? false
        }
    }

    func setNeverSend(_ value: Bool, seriesId: String) async throws {
        try await db.writer.write { db in
            try db.execute(sql: "UPDATE meeting_series SET neverSend = ? WHERE id = ?", arguments: [value, seriesId])
        }
    }
}
