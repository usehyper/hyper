import Foundation

public struct CalendarObservation: Equatable, Sendable {
    public let eventID: String
    public let title: String
    public let start: Date
    public let end: Date
    public let isAllDay: Bool
    public let location: String?
    public let calendarTitle: String
    public let observedAt: Date

    public init(
        eventID: String,
        title: String,
        start: Date,
        end: Date,
        isAllDay: Bool,
        location: String? = nil,
        calendarTitle: String,
        observedAt: Date
    ) {
        self.eventID = eventID
        self.title = title
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.location = location
        self.calendarTitle = calendarTitle
        self.observedAt = observedAt
    }

    /// Picks the next useful event for Core's bounded NOW projection. Timed
    /// commitments outrank all-day context so a holiday or birthday does not
    /// hide an imminent meeting; all-day events remain available as fallback.
    public static func next(
        from observations: [CalendarObservation],
        now: Date
    ) -> CalendarObservation? {
        observations
            .filter { $0.end > now }
            .sorted { lhs, rhs in
                if lhs.isAllDay != rhs.isAllDay { return !lhs.isAllDay }
                let lhsActive = lhs.start <= now
                let rhsActive = rhs.start <= now
                if lhsActive != rhsActive { return lhsActive }
                if lhs.start != rhs.start { return lhs.start < rhs.start }
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            }
            .first
    }

    public func activitySurface(
        now: Date,
        calendar: Calendar = .autoupdatingCurrent,
        leadTime: TimeInterval = 60 * 60
    ) -> IslandActivitySurface? {
        guard !isAllDay, end > now, start.timeIntervalSince(now) <= leadTime else { return nil }

        let status = start <= now ? "in_progress" : "upcoming"
        let detail: String
        if start <= now {
            detail = "Now · until \(end.formatted(date: .omitted, time: .shortened))"
        } else {
            detail = "\(start.formatted(date: .omitted, time: .shortened))–\(end.formatted(date: .omitted, time: .shortened))"
        }

        return IslandActivitySurface(
            id: "calendar-\(eventID)",
            app: "Calendar",
            title: title,
            detail: detail,
            metadata: signalData(now: now).merging([
                "attention_priority": status == "in_progress" ? "100" : "80",
                "status": status,
                "weekday": start.formatted(.dateTime.weekday(.abbreviated)).uppercased(),
                "day": String(calendar.component(.day, from: start)),
            ]) { _, new in new }
        )
    }

    public func signalData(now: Date) -> [String: String] {
        let status = end <= now ? "ended" : start <= now ? "in_progress" : "upcoming"
        var data = [
            "application": "Calendar",
            "event_id": eventID,
            "title": title,
            "start_at": start.ISO8601Format(),
            "end_at": end.ISO8601Format(),
            "is_all_day": isAllDay ? "true" : "false",
            "calendar": calendarTitle,
            "observed_at": observedAt.ISO8601Format(),
            "status": status,
            "summary": summary(now: now),
        ]
        if let location, !location.isEmpty { data["location"] = location }
        return data
    }

    /// Stable across polling timestamps, but changes when Core's meaningful
    /// projection changes (for example, when an event enters the one-hour
    /// visible window or transitions from upcoming to in progress).
    public func projectionFingerprint(
        now: Date,
        leadTime: TimeInterval = 60 * 60
    ) -> String {
        let visible = !isAllDay && end > now && start.timeIntervalSince(now) <= leadTime
        let status = end <= now ? "ended" : start <= now ? "in_progress" : "upcoming"
        return [
            eventID,
            title,
            start.ISO8601Format(),
            end.ISO8601Format(),
            isAllDay ? "all_day" : "timed",
            location ?? "",
            calendarTitle,
            status,
            visible ? "visible" : "ambient",
        ].joined(separator: "|")
    }

    private func summary(now: Date) -> String {
        if isAllDay { return "Calendar has an all-day event: \(title)." }
        if start <= now, end > now {
            return "Calendar event \(title) is in progress until \(end.formatted(date: .omitted, time: .shortened))."
        }
        return "Next Calendar event is \(title) at \(start.formatted(date: .abbreviated, time: .shortened))."
    }
}
