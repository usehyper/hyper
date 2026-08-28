import CoreIslandKit
import Foundation
import IOKit.ps
import Network

@MainActor
final class DeviceEnvironmentObserver {
    var onChange: ((DeviceEnvironmentObservation) -> Void)?

    private var pathMonitor: NWPathMonitor?
    private let monitorQueue = DispatchQueue(label: "com.hyper.core-island.network-observer")
    private var timer: Timer?
    private var latestPath: NWPath?
    private var lastProjectionFingerprint: String?

    func start() {
        stop()
        let monitor = NWPathMonitor()
        pathMonitor = monitor
        monitor.pathUpdateHandler = { [weak self] path in
            Task { @MainActor [weak self] in
                self?.latestPath = path
                self?.refresh(force: false)
            }
        }
        monitor.start(queue: monitorQueue)
        refresh(force: true)
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.refresh(force: true) }
        }
        timer?.tolerance = 5
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        pathMonitor?.cancel()
        pathMonitor = nil
        latestPath = nil
        lastProjectionFingerprint = nil
    }

    private func refresh(force: Bool) {
        let observation = snapshot()
        guard force || observation.projectionFingerprint != lastProjectionFingerprint else { return }
        lastProjectionFingerprint = observation.projectionFingerprint
        onChange?(observation)
    }

    private func snapshot() -> DeviceEnvironmentObservation {
        let process = ProcessInfo.processInfo
        let battery = batterySnapshot()
        let storage = storageSnapshot()
        let path = latestPath
        return DeviceEnvironmentObservation(
            networkStatus: networkStatus(path),
            networkInterfaces: networkInterfaces(path),
            networkIsExpensive: path?.isExpensive ?? false,
            networkIsConstrained: path?.isConstrained ?? false,
            batteryPercent: battery?.percent,
            isCharging: battery?.isCharging,
            powerSource: battery?.source,
            lowPowerModeEnabled: process.isLowPowerModeEnabled,
            thermalState: thermalState(process.thermalState),
            availableStorageBytes: storage.available,
            totalStorageBytes: storage.total,
            observedAt: Date()
        )
    }

    private func networkStatus(_ path: NWPath?) -> String {
        guard let path else { return "unknown" }
        switch path.status {
        case .satisfied: return "online"
        case .unsatisfied: return "offline"
        case .requiresConnection: return "requires_connection"
        @unknown default: return "unknown"
        }
    }

    private func networkInterfaces(_ path: NWPath?) -> [String] {
        guard let path else { return [] }
        return [
            (NWInterface.InterfaceType.wifi, "wifi"),
            (.wiredEthernet, "ethernet"),
            (.cellular, "cellular"),
            (.loopback, "loopback"),
            (.other, "other"),
        ].compactMap { path.usesInterfaceType($0.0) ? $0.1 : nil }
    }

    private func thermalState(_ state: ProcessInfo.ThermalState) -> String {
        switch state {
        case .nominal: "nominal"
        case .fair: "fair"
        case .serious: "serious"
        case .critical: "critical"
        @unknown default: "unknown"
        }
    }

    private func storageSnapshot() -> (available: Int64?, total: Int64?) {
        let keys: Set<URLResourceKey> = [
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeTotalCapacityKey,
        ]
        let values = try? URL(fileURLWithPath: "/").resourceValues(forKeys: keys)
        return (
            values?.volumeAvailableCapacityForImportantUsage,
            values?.volumeTotalCapacity.map(Int64.init)
        )
    }

    private func batterySnapshot() -> (percent: Int, isCharging: Bool, source: String?)? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return nil }

        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  let current = description[kIOPSCurrentCapacityKey] as? Int,
                  let maximum = description[kIOPSMaxCapacityKey] as? Int,
                  maximum > 0
            else { continue }

            let state = description[kIOPSPowerSourceStateKey] as? String
            let charging = (description[kIOPSIsChargingKey] as? Bool) ?? false
            return (
                percent: min(100, max(0, Int((Double(current) / Double(maximum) * 100).rounded()))),
                isCharging: charging,
                source: state
            )
        }
        return nil
    }
}
