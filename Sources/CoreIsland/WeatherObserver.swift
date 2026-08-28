import CoreIslandKit
import CoreLocation
import Foundation
import AppKit

@MainActor
final class WeatherObserver: NSObject, @preconcurrency CLLocationManagerDelegate {
    var onChange: ((WeatherObservation?) -> Void)?
    var onLocationChange: ((LocationObservation) -> Void)?
    var onAuthorizationFailure: ((String) -> Void)?

    private let locationManager = CLLocationManager()
    private let provider: any WeatherProviding
    private var refreshTimer: Timer?
    private var lastCoordinate: (latitude: Double, longitude: Double)?
    private var lastProjectionFingerprint: String?
    private var requestTask: Task<Void, Never>?
    private var geocodeTask: Task<Void, Never>?
    private var locationTimeoutTask: Task<Void, Never>?

    init(provider: any WeatherProviding = OpenMeteoWeatherProvider()) {
        self.provider = provider
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyKilometer
        locationManager.distanceFilter = 5_000
    }

    func start() {
        stop(clearProjection: false)
        handleAuthorization(locationManager.authorizationStatus)
    }

    func stop(clearProjection: Bool = true) {
        refreshTimer?.invalidate()
        refreshTimer = nil
        requestTask?.cancel()
        requestTask = nil
        geocodeTask?.cancel()
        geocodeTask = nil
        locationTimeoutTask?.cancel()
        locationTimeoutTask = nil
        locationManager.stopUpdatingLocation()
        if clearProjection {
            lastCoordinate = nil
            lastProjectionFingerprint = nil
            onChange?(nil)
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        handleAuthorization(manager.authorizationStatus)
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last(where: isUsableLocation) else { return }
        accept(location, source: "live")
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        locationTimeoutTask?.cancel()
        locationTimeoutTask = nil
        manager.stopUpdatingLocation()
        NSLog("Core weather location failed: %@", error.localizedDescription)
        onAuthorizationFailure?("Location is unavailable: \(error.localizedDescription)")
    }

    private func handleAuthorization(_ status: CLAuthorizationStatus) {
        NSLog("Core weather location authorization state: %d", status.rawValue)
        switch status {
        case .authorized, .authorizedAlways:
            acquireLocation()
        case .notDetermined:
            // Core normally runs as an accessory application. Bring it
            // forward for the system-owned first-use prompt; otherwise macOS
            // can leave the request pending with no visible consent surface.
            NSApp.activate(ignoringOtherApps: true)
            locationManager.requestWhenInUseAuthorization()
        case .denied, .restricted:
            onAuthorizationFailure?("Location access is unavailable. Enable it in System Settings to provide local weather context.")
        @unknown default:
            onAuthorizationFailure?("Core Location returned an unknown authorization state.")
        }
    }

    private func scheduleRefresh() {
        guard refreshTimer == nil else { return }
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 15 * 60, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.acquireLocation() }
        }
        refreshTimer?.tolerance = 60
    }

    private func acquireLocation() {
        if let cachedLocation = locationManager.location, isUsableLocation(cachedLocation) {
            accept(cachedLocation, source: "cached")
            return
        }

        locationTimeoutTask?.cancel()
        NSLog("Core weather waiting for a fresh location")
        locationManager.startUpdatingLocation()
        locationTimeoutTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(15))
            guard !Task.isCancelled, let self, lastCoordinate == nil else { return }
            locationManager.stopUpdatingLocation()
            NSLog("Core weather location timed out")
            onAuthorizationFailure?("Location did not become available in time. Check Core's Location Services permission.")
        }
    }

    private func isUsableLocation(_ location: CLLocation) -> Bool {
        guard location.horizontalAccuracy >= 0, location.horizontalAccuracy <= 10_000 else { return false }
        return abs(location.timestamp.timeIntervalSinceNow) <= 30 * 60
    }

    private func accept(_ location: CLLocation, source: String) {
        locationTimeoutTask?.cancel()
        locationTimeoutTask = nil
        locationManager.stopUpdatingLocation()
        lastCoordinate = (location.coordinate.latitude, location.coordinate.longitude)
        NSLog(
            "Core weather accepted %@ location (age=%.0fs accuracy=%.0fm)",
            source,
            abs(location.timestamp.timeIntervalSinceNow),
            location.horizontalAccuracy
        )
        refreshWeather()
        refreshPlace(for: location)
        scheduleRefresh()
    }

    private func refreshPlace(for location: CLLocation) {
        geocodeTask?.cancel()
        geocodeTask = Task { [weak self] in
            do {
                let placemark = try await CLGeocoder().reverseGeocodeLocation(location).first
                guard !Task.isCancelled, let self, let placemark else { return }
                let locality = placemark.locality ?? placemark.subAdministrativeArea ?? ""
                let administrativeArea = placemark.administrativeArea ?? ""
                let country = placemark.country ?? ""
                guard !locality.isEmpty || !administrativeArea.isEmpty || !country.isEmpty else { return }
                let observation = LocationObservation(
                    observedAt: Date(),
                    locality: locality,
                    administrativeArea: administrativeArea,
                    country: country,
                    isoCountryCode: placemark.isoCountryCode ?? "",
                    timeZoneIdentifier: placemark.timeZone?.identifier ?? TimeZone.autoupdatingCurrent.identifier,
                    horizontalAccuracyMeters: Int(location.horizontalAccuracy.rounded())
                )
                onLocationChange?(observation)
                NSLog("Core coarse location context refreshed: %@, %@", locality, administrativeArea)
            } catch is CancellationError {
                return
            } catch {
                NSLog("Core coarse location reverse geocoding failed: %@", error.localizedDescription)
            }
        }
    }

    private func refreshWeather() {
        guard let coordinate = lastCoordinate else { return }
        requestTask?.cancel()
        let provider = self.provider
        requestTask = Task { [weak self] in
            do {
                let observation = try await provider.currentWeather(
                    latitude: coordinate.latitude,
                    longitude: coordinate.longitude
                )
                guard !Task.isCancelled, let self else { return }
                guard observation.projectionFingerprint != lastProjectionFingerprint else { return }
                lastProjectionFingerprint = observation.projectionFingerprint
                NSLog("Core weather context refreshed")
                onChange?(observation)
            } catch is CancellationError {
                return
            } catch {
                guard let self else { return }
                onAuthorizationFailure?("Weather context is unavailable: \(error.localizedDescription)")
            }
        }
    }
}
