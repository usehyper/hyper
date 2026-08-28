import CoreIslandKit
import Foundation

@MainActor
final class ClockObserver {
    var onChange: ((ClockObservation) -> Void)?

    private var timer: Timer?
    private var lastProjectionFingerprint: String?

    func start() {
        stop()
        refresh()
        // A short tolerant poll notices minute, timezone, DST, and manual clock
        // changes without binding Core to a display refresh loop.
        timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.refresh() }
        }
        timer?.tolerance = 2
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        lastProjectionFingerprint = nil
    }

    private func refresh() {
        let observation = ClockObservation(
            observedAt: Date(),
            timeZone: .autoupdatingCurrent,
            locale: .autoupdatingCurrent
        )
        guard observation.projectionFingerprint != lastProjectionFingerprint else { return }
        lastProjectionFingerprint = observation.projectionFingerprint
        onChange?(observation)
    }
}
