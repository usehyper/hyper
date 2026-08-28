import Foundation

/// Temporarily turns the system Dock into a hidden edge service while Core is
/// running. The user's prior Dock preferences are captured once and restored
/// when Core quits or the setting is disabled.
@MainActor
final class SystemDockController {
    static let shared = SystemDockController()
    static let preferenceKey = "core.hideSystemDockWhenActive"

    private let defaults = UserDefaults.standard
    private let capturedKey = "core.systemDockOriginal.captured"
    private let autoHideKey = "core.systemDockOriginal.autohide"
    private let delayKey = "core.systemDockOriginal.autohideDelay"
    private let autoHideExistedKey = "core.systemDockOriginal.autohideExisted"
    private let delayExistedKey = "core.systemDockOriginal.autohideDelayExisted"

    private init() {}

    func applySavedPreference() {
        let enabled = defaults.object(forKey: Self.preferenceKey) == nil
            ? true
            : defaults.bool(forKey: Self.preferenceKey)
        defaults.set(enabled, forKey: Self.preferenceKey)
        enabled ? hide() : restore()
    }

    func setEnabled(_ enabled: Bool) {
        defaults.set(enabled, forKey: Self.preferenceKey)
        enabled ? hide() : restore()
    }

    func restoreForTermination() {
        restore()
    }

    private func hide() {
        captureOriginalPreferencesIfNeeded()
        runDefaults(["write", "com.apple.dock", "autohide", "-bool", "true"])
        // A very long reveal delay makes the Dock effectively absent without
        // terminating the process that also owns Spaces and Mission Control.
        runDefaults(["write", "com.apple.dock", "autohide-delay", "-float", "1000"])
        restartDock()
    }

    private func restore() {
        guard defaults.bool(forKey: capturedKey) else { return }
        if defaults.bool(forKey: autoHideExistedKey) {
            runDefaults([
                "write", "com.apple.dock", "autohide", "-bool",
                defaults.bool(forKey: autoHideKey) ? "true" : "false"
            ])
        } else {
            runDefaults(["delete", "com.apple.dock", "autohide"])
        }

        if defaults.bool(forKey: delayExistedKey) {
            runDefaults([
                "write", "com.apple.dock", "autohide-delay", "-float",
                String(defaults.double(forKey: delayKey))
            ])
        } else {
            runDefaults(["delete", "com.apple.dock", "autohide-delay"])
        }
        restartDock()
        defaults.removeObject(forKey: capturedKey)
        defaults.removeObject(forKey: autoHideKey)
        defaults.removeObject(forKey: delayKey)
        defaults.removeObject(forKey: autoHideExistedKey)
        defaults.removeObject(forKey: delayExistedKey)
    }

    private func captureOriginalPreferencesIfNeeded() {
        guard !defaults.bool(forKey: capturedKey) else { return }
        let autoHide = readDockPreference("autohide")
        let delay = readDockPreference("autohide-delay")
        defaults.set(autoHide != nil, forKey: autoHideExistedKey)
        defaults.set(delay != nil, forKey: delayExistedKey)
        defaults.set(parseBool(autoHide), forKey: autoHideKey)
        defaults.set(Double(delay ?? "") ?? 0, forKey: delayKey)
        defaults.set(true, forKey: capturedKey)
    }

    private func readDockPreference(_ key: String) -> String? {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
        process.arguments = ["read", "com.apple.dock", key]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return nil }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
        } catch {
            return nil
        }
    }

    private func parseBool(_ value: String?) -> Bool {
        guard let value else { return false }
        return ["1", "true", "yes"].contains(value.lowercased())
    }

    private func runDefaults(_ arguments: [String]) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
        process.waitUntilExit()
    }

    private func restartDock() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        process.arguments = ["Dock"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
        process.waitUntilExit()
    }
}
