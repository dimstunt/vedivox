import Foundation

/// The meetings the pipeline is working on, for the sidebar's
/// «Processing N meetings…» line.
enum ProcessingMeetings {
    /// `recordingId`: the meeting being recorded right now, if any. A stopped
    /// recording keeps `.recording` in memory while it is processed (the
    /// pipeline writes `.transcribing` to the database without reloading the
    /// list), so `.recording` counts unless it is that meeting.
    static func of(_ meetings: [Meeting], recordingId: String?) -> [Meeting] {
        meetings.filter { $0.status.isInProgress && $0.id != recordingId }
    }

    /// `queued`: meetings waiting for their turn (the reprocess after «This is me»).
    static func label(_ count: Int, queued: Int = 0) -> String {
        let waiting = queued == 1 ? "1 meeting waits to be reprocessed" : "\(queued) meetings wait to be reprocessed"
        guard count > 0 else { return waiting }
        let processing = count == 1 ? "Processing 1 meeting…" : "Processing \(count) meetings…"
        return queued > 0 ? "\(processing) \(queued) more waiting" : processing
    }
}
