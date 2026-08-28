import Foundation

/// A bounded projection of the Mac's local civil time. The server clock still
/// timestamps transport; this observation tells Core what time the user's
/// current device is actually presenting, including timezone and DST state.
public struct ClockObservation: Equatable, Sendable {
    public let observedAt: Date
    public let timeZoneIdentifier: String
    public let utcOffsetSeconds: Int
    public let isDaylightSavingTime: Bool
    public let localDate: String
    public let localTime: String
    public let localeIdentifier: String

    public init(
        observedAt: Date,
        timeZone: TimeZone,
        locale: Locale = .autoupdatingCurrent
    ) {
        self.observedAt = observedAt
        self.timeZoneIdentifier = timeZone.identifier
        self.utcOffsetSeconds = timeZone.secondsFromGMT(for: observedAt)
        self.isDaylightSavingTime = timeZone.isDaylightSavingTime(for: observedAt)
        self.localDate = Self.format(observedAt, pattern: "yyyy-MM-dd", timeZone: timeZone)
        self.localTime = Self.format(observedAt, pattern: "HH:mm", timeZone: timeZone)
        self.localeIdentifier = locale.identifier
    }

    public var signalData: [String: String] {
        [
            "application": "System Clock",
            "local_date": localDate,
            "local_time": localTime,
            "timezone": timeZoneIdentifier,
            "utc_offset_seconds": String(utcOffsetSeconds),
            "daylight_saving_time": isDaylightSavingTime ? "true" : "false",
            "locale": localeIdentifier,
            "observed_at": observedAt.ISO8601Format(),
            "summary": "This Mac's local time is \(localTime) on \(localDate) in \(timeZoneIdentifier).",
        ]
    }

    /// Seconds do not create new neural traffic. A new minute, civil date,
    /// timezone, UTC offset, DST state, or locale produces a fresh projection.
    public var projectionFingerprint: String {
        [
            localDate,
            localTime,
            timeZoneIdentifier,
            String(utcOffsetSeconds),
            isDaylightSavingTime ? "dst" : "standard",
            localeIdentifier,
        ].joined(separator: "|")
    }

    private static func format(_ date: Date, pattern: String, timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = pattern
        return formatter.string(from: date)
    }
}
