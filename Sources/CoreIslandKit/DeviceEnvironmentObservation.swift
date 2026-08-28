import Foundation

/// A privacy-bounded projection of the Mac's current operating environment.
/// It intentionally excludes SSIDs, IP addresses, process lists, and device
/// serials. Those require separate, explicitly scoped observations.
public struct DeviceEnvironmentObservation: Equatable, Sendable {
    public let networkStatus: String
    public let networkInterfaces: [String]
    public let networkIsExpensive: Bool
    public let networkIsConstrained: Bool
    public let batteryPercent: Int?
    public let isCharging: Bool?
    public let powerSource: String?
    public let lowPowerModeEnabled: Bool
    public let thermalState: String
    public let availableStorageBytes: Int64?
    public let totalStorageBytes: Int64?
    public let observedAt: Date

    public init(
        networkStatus: String,
        networkInterfaces: [String],
        networkIsExpensive: Bool,
        networkIsConstrained: Bool,
        batteryPercent: Int?,
        isCharging: Bool?,
        powerSource: String?,
        lowPowerModeEnabled: Bool,
        thermalState: String,
        availableStorageBytes: Int64?,
        totalStorageBytes: Int64?,
        observedAt: Date
    ) {
        self.networkStatus = networkStatus
        self.networkInterfaces = networkInterfaces.sorted()
        self.networkIsExpensive = networkIsExpensive
        self.networkIsConstrained = networkIsConstrained
        self.batteryPercent = batteryPercent
        self.isCharging = isCharging
        self.powerSource = powerSource
        self.lowPowerModeEnabled = lowPowerModeEnabled
        self.thermalState = thermalState
        self.availableStorageBytes = availableStorageBytes
        self.totalStorageBytes = totalStorageBytes
        self.observedAt = observedAt
    }

    public var requiresVisualAttention: Bool {
        networkStatus == "offline" ||
            thermalState == "serious" || thermalState == "critical" ||
            (batteryPercent.map { $0 <= 10 } == true && isCharging != true) ||
            (availableStorageBytes.map { $0 < 5_000_000_000 } == true)
    }

    public var activitySurface: IslandActivitySurface? {
        guard requiresVisualAttention else { return nil }

        let issue: (title: String, detail: String)
        if networkStatus == "offline" {
            issue = ("Network offline", "Core can continue local work, but connected capabilities are unavailable.")
        } else if thermalState == "critical" || thermalState == "serious" {
            issue = ("Mac running hot", "Thermal state is (thermalState); intensive local work should slow down.")
        } else if let batteryPercent, batteryPercent <= 10, isCharging != true {
            issue = ("Battery low", "(batteryPercent)% remaining · connect power to protect active work.")
        } else {
            issue = ("Storage low", "Less than 5 GB remains available on the system volume.")
        }

        return IslandActivitySurface(
            id: "device-environment",
            app: "System",
            title: issue.title,
            detail: issue.detail,
            metadata: signalData.merging([
                "attention_priority": "95",
                "status": "degraded",
            ]) { _, new in new }
        )
    }

    public var signalData: [String: String] {
        var data: [String: String] = [
            "application": "macOS",
            "network_status": networkStatus,
            "network_interfaces": networkInterfaces.joined(separator: ","),
            "network_expensive": networkIsExpensive ? "true" : "false",
            "network_constrained": networkIsConstrained ? "true" : "false",
            "low_power_mode": lowPowerModeEnabled ? "true" : "false",
            "thermal_state": thermalState,
            "observed_at": observedAt.ISO8601Format(),
            "summary": summary,
        ]
        if let batteryPercent { data["battery_percent"] = String(batteryPercent) }
        if let isCharging { data["battery_charging"] = isCharging ? "true" : "false" }
        if let powerSource { data["power_source"] = powerSource }
        if let availableStorageBytes { data["storage_available_bytes"] = String(availableStorageBytes) }
        if let totalStorageBytes { data["storage_total_bytes"] = String(totalStorageBytes) }
        return data
    }

    public var projectionFingerprint: String {
        [
            networkStatus,
            networkInterfaces.joined(separator: ","),
            networkIsExpensive ? "expensive" : "ordinary",
            networkIsConstrained ? "constrained" : "unconstrained",
            batteryPercent.map { String(($0 / 5) * 5) } ?? "battery-unknown",
            isCharging.map { $0 ? "charging" : "discharging" } ?? "charging-unknown",
            powerSource ?? "power-unknown",
            lowPowerModeEnabled ? "low-power" : "normal-power",
            thermalState,
            availableStorageBytes.map { String($0 / 1_000_000_000) } ?? "storage-unknown",
        ].joined(separator: "|")
    }

    private var summary: String {
        var parts = ["This Mac is \(networkStatus)"]
        if !networkInterfaces.isEmpty {
            parts[0] += " over \(networkInterfaces.joined(separator: " and "))"
        }
        if let batteryPercent {
            parts.append("battery is \(batteryPercent)%\(isCharging == true ? " and charging" : "")")
        }
        parts.append("thermal state is \(thermalState)")
        if let availableStorageBytes {
            parts.append("\(availableStorageBytes / 1_000_000_000) GB storage is available")
        }
        return parts.joined(separator: ", ") + "."
    }
}
