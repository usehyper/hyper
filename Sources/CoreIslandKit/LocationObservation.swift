import Foundation

/// A privacy-bounded description of the Mac's current place. Precise
/// coordinates remain inside the native client; Core receives only the civil
/// locality needed for weather, time, calendar, and nearby-place reasoning.
public struct LocationObservation: Equatable, Sendable {
    public let observedAt: Date
    public let locality: String
    public let administrativeArea: String
    public let country: String
    public let isoCountryCode: String
    public let timeZoneIdentifier: String
    public let horizontalAccuracyMeters: Int

    public init(
        observedAt: Date,
        locality: String,
        administrativeArea: String,
        country: String,
        isoCountryCode: String,
        timeZoneIdentifier: String,
        horizontalAccuracyMeters: Int
    ) {
        self.observedAt = observedAt
        self.locality = locality
        self.administrativeArea = administrativeArea
        self.country = country
        self.isoCountryCode = isoCountryCode
        self.timeZoneIdentifier = timeZoneIdentifier
        self.horizontalAccuracyMeters = max(0, horizontalAccuracyMeters)
    }

    public var signalData: [String: String] {
        var data = [
            "application": "Location Services",
            "locality": locality,
            "administrative_area": administrativeArea,
            "country": country,
            "iso_country_code": isoCountryCode,
            "timezone": timeZoneIdentifier,
            "horizontal_accuracy_m": String(horizontalAccuracyMeters),
            "observed_at": observedAt.ISO8601Format(),
        ]
        let place = [locality, administrativeArea, country]
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .joined(separator: ", ")
        data["summary"] = "This Mac is currently in \(place) (coarse location)."
        return data
    }
}
