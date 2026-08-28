import Foundation

enum SystemVolumeController {
    static func adjust(direction: String, amount: Int) async -> (Bool, String) {
        let signedAmount = direction == "down" ? -abs(amount) : abs(amount)
        return await Task.detached(priority: .userInitiated) {
            let script = """
            set currentVolume to output volume of (get volume settings)
            set nextVolume to currentVolume + (\(signedAmount))
            if nextVolume < 0 then set nextVolume to 0
            if nextVolume > 100 then set nextVolume to 100
            set volume output volume nextVolume
            return nextVolume
            """
            let process = Process()
            let output = Pipe()
            let error = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", script]
            process.standardOutput = output
            process.standardError = error
            do {
                try process.run()
                process.waitUntilExit()
            } catch {
                return (false, error.localizedDescription)
            }
            let errorText = String(
                data: error.fileHandleForReading.readDataToEndOfFile(),
                encoding: .utf8
            )?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard process.terminationStatus == 0 else {
                return (false, errorText.isEmpty ? "Volume adjustment failed." : errorText)
            }
            let level = String(
                data: output.fileHandleForReading.readDataToEndOfFile(),
                encoding: .utf8
            )?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return (true, level.isEmpty ? "Adjusted system volume." : "System volume is now \(level) percent.")
        }.value
    }
}
