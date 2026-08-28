import Foundation
import Testing
@testable import CoreIslandKit

@Suite("Ambient applications")
struct AmbientApplicationTests {
    @Test func keepsIndependentSourcesAndOrdersByAttention() {
        var store = AmbientActivitySurfaceStore()
        let spotify = IslandActivitySurface(
            id: "spotify",
            app: "Spotify",
            title: "Party Over",
            metadata: ["attention_priority": "20"]
        )
        let calendar = IslandActivitySurface(
            id: "calendar",
            app: "Calendar",
            title: "Run with Steve",
            metadata: ["attention_priority": "80"]
        )

        store.update(source: "spotify", surface: spotify)
        let combined = store.update(source: "calendar", surface: calendar)
        #expect(combined.map(\.id) == ["calendar", "spotify"])

        let remaining = store.update(source: "calendar", surface: nil)
        #expect(remaining == [spotify])
        #expect(store.idleSummary.title == "Now playing")
    }

    @Test func projectsImminentCalendarEventButKeepsDistantEventAmbient() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let imminent = observation(start: now.addingTimeInterval(30 * 60), observedAt: now)
        let distant = observation(start: now.addingTimeInterval(2 * 60 * 60), observedAt: now)

        let surface = imminent.activitySurface(now: now, calendar: utcCalendar)
        #expect(surface?.app == "Calendar")
        #expect(surface?.metadata["status"] == "upcoming")
        #expect(surface?.metadata["day"] == String(utcCalendar.component(.day, from: imminent.start)))
        #expect(distant.activitySurface(now: now, calendar: utcCalendar) == nil)
    }

    @Test func emitsProvenanceBearingCalendarSignalEvenWithoutSurface() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let event = observation(start: now.addingTimeInterval(2 * 60 * 60), observedAt: now)
        let data = event.signalData(now: now)

        #expect(data["application"] == "Calendar")
        #expect(data["event_id"] == "event-1")
        #expect(data["observed_at"] == now.ISO8601Format())
        #expect(data["status"] == "upcoming")
        #expect(data["summary"]?.contains("Design review") == true)
    }

    @Test func calendarFingerprintChangesAtMeaningfulProjectionBoundariesOnly() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let event = observation(start: now.addingTimeInterval(70 * 60), observedAt: now)
        let sameEventPolledLater = observation(
            start: event.start,
            observedAt: now.addingTimeInterval(10)
        )

        #expect(event.projectionFingerprint(now: now) == sameEventPolledLater.projectionFingerprint(now: now))
        #expect(event.projectionFingerprint(now: now) != event.projectionFingerprint(now: now.addingTimeInterval(11 * 60)))
        #expect(event.projectionFingerprint(now: event.start.addingTimeInterval(-1)) != event.projectionFingerprint(now: event.start))
    }

    @Test func timedCommitmentOutranksAllDayContext() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let allDay = CalendarObservation(
            eventID: "holiday",
            title: "Holiday",
            start: now.addingTimeInterval(-4 * 60 * 60),
            end: now.addingTimeInterval(20 * 60 * 60),
            isAllDay: true,
            calendarTitle: "Holidays",
            observedAt: now
        )
        let meeting = observation(start: now.addingTimeInterval(30 * 60), observedAt: now)

        #expect(CalendarObservation.next(from: [allDay, meeting], now: now) == meeting)
        #expect(CalendarObservation.next(from: [allDay], now: now) == allDay)
    }

    private var utcCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    private func observation(start: Date, observedAt: Date) -> CalendarObservation {
        CalendarObservation(
            eventID: "event-1",
            title: "Design review",
            start: start,
            end: start.addingTimeInterval(60 * 60),
            isAllDay: false,
            location: "Studio",
            calendarTitle: "Work",
            observedAt: observedAt
        )
    }

    @Test func clockProjectionCarriesDeviceCivilTimeWithoutCreatingAWidget() {
        let zone = TimeZone(identifier: "America/New_York")!
        let observed = Date(timeIntervalSince1970: 1_787_563_230)
        let clock = ClockObservation(
            observedAt: observed,
            timeZone: zone,
            locale: Locale(identifier: "en_US")
        )

        #expect(clock.signalData["timezone"] == "America/New_York")
        #expect(clock.signalData["utc_offset_seconds"] == "-14400")
        #expect(clock.signalData["daylight_saving_time"] == "true")
        #expect(clock.signalData["summary"]?.contains("This Mac's local time") == true)
    }

    @Test func clockFingerprintChangesByMinuteOrTimezoneButNotSecond() {
        let eastern = TimeZone(identifier: "America/New_York")!
        let pacific = TimeZone(identifier: "America/Los_Angeles")!
        let base = Date(timeIntervalSince1970: 1_787_563_200)
        let first = ClockObservation(observedAt: base, timeZone: eastern, locale: Locale(identifier: "en_US"))
        let sameMinute = ClockObservation(observedAt: base.addingTimeInterval(20), timeZone: eastern, locale: Locale(identifier: "en_US"))
        let nextMinute = ClockObservation(observedAt: base.addingTimeInterval(61), timeZone: eastern, locale: Locale(identifier: "en_US"))
        let otherZone = ClockObservation(observedAt: base, timeZone: pacific, locale: Locale(identifier: "en_US"))

        #expect(first.projectionFingerprint == sameMinute.projectionFingerprint)
        #expect(first.projectionFingerprint != nextMinute.projectionFingerprint)
        #expect(first.projectionFingerprint != otherZone.projectionFingerprint)
    }

    @Test func locationProjectionProvidesCivilPlaceWithoutCoordinates() {
        let observation = LocationObservation(
            observedAt: Date(timeIntervalSince1970: 1_787_893_980),
            locality: "Miami",
            administrativeArea: "Florida",
            country: "United States",
            isoCountryCode: "US",
            timeZoneIdentifier: "America/New_York",
            horizontalAccuracyMeters: 42
        )

        #expect(observation.signalData["locality"] == "Miami")
        #expect(observation.signalData["timezone"] == "America/New_York")
        #expect(observation.signalData["summary"]?.contains("Miami, Florida, United States") == true)
        #expect(observation.signalData["latitude"] == nil)
        #expect(observation.signalData["longitude"] == nil)
    }

    @Test func ordinaryWeatherRemainsContextWhileHazardsBecomeASurface() {
        let clear = weather(code: 0, gusts: 8)
        let storm = weather(code: 95, gusts: 42)

        #expect(clear.condition == "Clear")
        #expect(clear.requiresVisualAttention == false)
        #expect(clear.activitySurface == nil)
        #expect(storm.condition == "Thunderstorm")
        #expect(storm.requiresVisualAttention)
        #expect(storm.activitySurface?.app == "Weather")
        #expect(storm.activitySurface?.metadata["status"] == "hazard")
    }

    @Test func weatherSignalIsProviderAttributedAndPrivacyBounded() {
        let observation = weather(code: 2, gusts: 12)
        let data = observation.signalData

        #expect(data["provider"] == "Open-Meteo")
        #expect(data["timezone"] == "America/New_York")
        #expect(data["summary"]?.contains("partly cloudy") == true)
        #expect(data["latitude"] == nil)
        #expect(data["longitude"] == nil)
    }

    private func weather(code: Int, gusts: Double) -> WeatherObservation {
        WeatherObservation(
            temperature: 79,
            apparentTemperature: 83,
            relativeHumidity: 72,
            precipitation: 0,
            weatherCode: code,
            windSpeed: 9,
            windGusts: gusts,
            isDay: true,
            temperatureUnit: "°F",
            windSpeedUnit: "mph",
            precipitationUnit: "inch",
            timezone: "America/New_York",
            provider: "Open-Meteo",
            observedAt: Date(timeIntervalSince1970: 1_787_563_200)
        )
    }

    @Test func ordinaryDeviceEnvironmentRemainsAmbientAndPrivacyBounded() {
        let observation = deviceEnvironment()

        #expect(observation.requiresVisualAttention == false)
        #expect(observation.activitySurface == nil)
        #expect(observation.signalData["network_interfaces"] == "wifi")
        #expect(observation.signalData["summary"]?.contains("battery is 74%") == true)
        #expect(observation.signalData["ssid"] == nil)
        #expect(observation.signalData["ip_address"] == nil)
    }

    @Test func degradedDeviceEnvironmentCreatesOneSystemSurface() {
        let offline = deviceEnvironment(networkStatus: "offline")
        let hot = deviceEnvironment(thermalState: "critical")

        #expect(offline.activitySurface?.title == "Network offline")
        #expect(offline.activitySurface?.metadata["status"] == "degraded")
        #expect(hot.activitySurface?.title == "Mac running hot")
    }

    private func deviceEnvironment(
        networkStatus: String = "online",
        thermalState: String = "nominal"
    ) -> DeviceEnvironmentObservation {
        DeviceEnvironmentObservation(
            networkStatus: networkStatus,
            networkInterfaces: ["wifi"],
            networkIsExpensive: false,
            networkIsConstrained: false,
            batteryPercent: 74,
            isCharging: false,
            powerSource: "Battery Power",
            lowPowerModeEnabled: false,
            thermalState: thermalState,
            availableStorageBytes: 120_000_000_000,
            totalStorageBytes: 1_000_000_000_000,
            observedAt: Date(timeIntervalSince1970: 1_787_563_200)
        )
    }

    @Test func opaqueEntityCoordinatesContainNoPersonalOrHardwareData() {
        let entropy = Array(repeating: UInt8(0xab), count: 32)
        let user = OpaqueEntityIdentifier.make(namespace: "user", entropy: entropy)
        let device = OpaqueEntityIdentifier.make(namespace: "device", entropy: entropy)

        #expect(user == "user.id.h" + String(repeating: "ab", count: 32))
        #expect(device == "device.id.h" + String(repeating: "ab", count: 32))
        #expect(user != device)
        #expect(!user.contains("@"))
    }

    @Test func parsesShortcutsCatalogWithoutTreatingNamesAsIdentifiers() throws {
        let observedAt = Date(timeIntervalSince1970: 1_800_000_000)
        let catalog = ShortcutsCatalogObservation.parse(
            """
            Daily Briefing (CBA13A9E-7B34-4BB7-83D4-4F490E64C621)
            Project (Deep Work) (011828F9-F1CF-4631-B7EE-122D6E312842)
            malformed line
            """,
            observedAt: observedAt
        )

        #expect(catalog.shortcuts.count == 2)
        #expect(catalog.shortcuts.map(\.name) == ["Daily Briefing", "Project (Deep Work)"])
        #expect(catalog.shortcuts[1].identifier == "011828F9-F1CF-4631-B7EE-122D6E312842")
    }

    @Test func shortcutsCatalogRequiresExplicitNameDisclosure() throws {
        let catalog = ShortcutsCatalogObservation(
            shortcuts: [
                ShortcutDescriptor(
                    name: "Private household action",
                    identifier: "CBA13A9E-7B34-4BB7-83D4-4F490E64C621"
                ),
            ],
            observedAt: Date(timeIntervalSince1970: 1_800_000_000)
        )

        let privateProjection = catalog.signalData(includeNames: false)
        let authorizedProjection = catalog.signalData(includeNames: true)
        #expect(privateProjection["shortcut_names_json"] == nil)
        #expect(privateProjection["summary"] == "1 Shortcut is available on this Mac.")

        let encodedNames = try #require(authorizedProjection["shortcut_names_json"])
        let names = try JSONDecoder().decode([String].self, from: Data(encodedNames.utf8))
        #expect(names == ["Private household action"])
        #expect(authorizedProjection["shortcut_names_included"] == "1")
        #expect(authorizedProjection["shortcut_names_truncated"] == "false")
    }

    @Test func shortcutsCatalogKeepsNameProjectionValidAndBounded() throws {
        let catalog = ShortcutsCatalogObservation(
            shortcuts: (0..<10).map { index in
                ShortcutDescriptor(
                    name: "Shortcut \(index) " + String(repeating: "x", count: 1_000),
                    identifier: UUID().uuidString
                )
            },
            observedAt: Date(timeIntervalSince1970: 1_800_000_000)
        )

        let projection = catalog.signalData(includeNames: true)
        let encodedNames = try #require(projection["shortcut_names_json"])
        let names = try JSONDecoder().decode([String].self, from: Data(encodedNames.utf8))
        #expect(Data(encodedNames.utf8).count <= 4 * 1024)
        #expect(names.count < catalog.shortcuts.count)
        #expect(projection["shortcut_names_included"] == String(names.count))
        #expect(projection["shortcut_names_truncated"] == "true")
    }
}
