import CoreIslandKit
import EventKit
import Foundation

@MainActor
final class CalendarObserver {
    var onChange: ((CalendarObservation?) -> Void)?
    var onAuthorizationFailure: ((String) -> Void)?

    private let eventStore = EKEventStore()
    private var timer: Timer?
    private var storeObserver: NSObjectProtocol?
    private var lastProjectionFingerprint: String?

    func start() {
        stop()
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess:
            beginObserving()
        case .notDetermined:
            Task { [weak self] in
                guard let self else { return }
                do {
                    if try await eventStore.requestFullAccessToEvents() {
                        beginObserving()
                    } else {
                        onAuthorizationFailure?("Calendar access was not granted.")
                    }
                } catch {
                    onAuthorizationFailure?(error.localizedDescription)
                }
            }
        case .denied, .restricted, .writeOnly:
            onAuthorizationFailure?("Calendar read access is unavailable.")
        @unknown default:
            onAuthorizationFailure?("Calendar returned an unknown authorization state.")
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        if let storeObserver {
            NotificationCenter.default.removeObserver(storeObserver)
            self.storeObserver = nil
        }
        lastProjectionFingerprint = nil
    }

    private func beginObserving() {
        storeObserver = NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged,
            object: eventStore,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.refresh() }
        }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.refresh() }
        }
        timer?.tolerance = 3
    }

    private func refresh() {
        let now = Date()
        let predicate = eventStore.predicateForEvents(
            withStart: now.addingTimeInterval(-24 * 60 * 60),
            end: now.addingTimeInterval(24 * 60 * 60),
            calendars: nil
        )
        let observations = eventStore.events(matching: predicate)
            .filter { $0.endDate > now && $0.status != .canceled }
            .map {
                CalendarObservation(
                eventID: $0.eventIdentifier ?? $0.calendarItemIdentifier,
                title: $0.title?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty ?? "Untitled event",
                start: $0.startDate,
                end: $0.endDate,
                isAllDay: $0.isAllDay,
                location: $0.location?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
                calendarTitle: $0.calendar.title,
                observedAt: now
            )
        }
        let observation = CalendarObservation.next(from: observations, now: now)
        let fingerprint = observation?.projectionFingerprint(now: now) ?? "calendar.empty"
        guard fingerprint != lastProjectionFingerprint else { return }
        lastProjectionFingerprint = fingerprint
        onChange?(observation)
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
