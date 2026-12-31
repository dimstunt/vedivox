import EventKit
import Foundation

/// EventKit integration: calendar permission, and event matching.
///
/// `EKEventStore` and `EKEvent` are not `Sendable`. Actor isolation ensures
/// single-threaded access to the store. A `Sendable` DTO (`CalendarEvent`)
/// is used for values that cross the actor boundary.
actor CalendarService {

    // MARK: - Sendable DTO

    /// Lightweight, Sendable representation of an EKEvent for use outside the actor.
    struct CalendarEvent: Sendable {
        let title: String
        let startDate: Date
        let endDate: Date
        let calendarItemIdentifier: String
        let hasRecurrenceRules: Bool
        var externalIdentifier: String?
        var occurrenceDate: Date?
    }

    // MARK: - Types

    enum AuthStatus: Sendable {
        case notDetermined
        case authorized
        case denied
    }

    // MARK: - Properties

    private let eventStore = EKEventStore()

    // MARK: - Authorization

    /// Current calendar authorization status (synchronous check).
    nonisolated var authorizationStatus: AuthStatus {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .notDetermined: .notDetermined
        case .fullAccess, .authorized: .authorized
        default: .denied
        }
    }

    /// Request full calendar access. Returns `true` if granted.
    func requestAccess() async -> Bool {
        do {
            return try await eventStore.requestFullAccessToEvents()
        } catch {
            Log.error("Access request failed: \(error.localizedDescription)")
            return false
        }
    }

    // MARK: - Calendar Listing

    /// Fetch user-visible calendars as `(id, title)` pairs.
    func availableCalendars() -> [(id: String, title: String)] {
        eventStore.calendars(for: .event).map { ($0.calendarIdentifier, $0.title) }
    }

    // MARK: - Event Matching

    /// Whether any calendar, watched or not, still has the event with this id.
    func hasEvent(_ calendarItemIdentifier: String) -> Bool {
        eventStore.calendarItem(withIdentifier: calendarItemIdentifier) != nil
    }

    /// Find the closest calendar event within +/-15 min of now, filtered to watched calendar IDs.
    func matchCurrentEvent(watchedCalendarIDs: [String]) -> CalendarEvent? {
        let now = Date()
        return events(around: now, watchedCalendarIDs: watchedCalendarIDs)?.min(by: {
            abs($0.startDate.timeIntervalSince(now)) < abs($1.startDate.timeIntervalSince(now))
        })
    }

    /// The events a recording begun at `date` could belong to: within +/-15 min, in the
    /// watched calendars, all-day ones left out. `nil` when none of those calendars can be
    /// read now, which is not the same as no event. Never asks for access.
    /// Returns `Sendable` DTOs so callers don't hold a non-Sendable `EKEvent`.
    func events(around date: Date, watchedCalendarIDs: [String]) -> [CalendarEvent]? {
        let calendars = eventStore.calendars(for: .event).filter {
            watchedCalendarIDs.contains($0.calendarIdentifier)
        }
        guard !calendars.isEmpty else { return nil }

        let predicate = eventStore.predicateForEvents(
            withStart: date.addingTimeInterval(-15 * 60),
            end: date.addingTimeInterval(15 * 60),
            calendars: calendars
        )
        return eventStore.events(matching: predicate)
            .filter { !$0.isAllDay }
            .map {
                CalendarEvent(
                    title: $0.title ?? "Untitled",
                    startDate: $0.startDate,
                    endDate: $0.endDate,
                    calendarItemIdentifier: $0.calendarItemIdentifier,
                    hasRecurrenceRules: $0.hasRecurrenceRules,
                    externalIdentifier: $0.calendarItemExternalIdentifier,
                    occurrenceDate: $0.occurrenceDate
                )
            }
    }
}
