import Foundation

/// Pure validation boundary for macOS application lifecycle capabilities.
/// Common names are pinned to their canonical bundle identifiers. Other apps
/// are supported when Core sends an exact, syntactically valid bundle id.
public enum NativeApplicationRegistry {
    public static let commonBundleIdentifiers: [String: String] = [
        "spotify": "com.spotify.client",
        "calendar": "com.apple.iCal",
        "contacts": "com.apple.AddressBook",
        "finder": "com.apple.finder",
        "mail": "com.apple.mail",
        "maps": "com.apple.Maps",
        "messages": "com.apple.MobileSMS",
        "music": "com.apple.Music",
        "notes": "com.apple.Notes",
        "reminders": "com.apple.reminders",
        "safari": "com.apple.Safari",
        "system-settings": "com.apple.systempreferences",
        "weather": "com.apple.weather",
    ]

    public static func authorizedBundleIdentifier(
        application: String,
        requestedBundleID: String
    ) -> String? {
        guard
            application.range(of: #"^[a-z0-9][a-z0-9-]{0,159}$"#, options: .regularExpression) != nil,
            requestedBundleID.range(
                of: #"^[A-Za-z0-9][A-Za-z0-9.-]{2,254}$"#,
                options: .regularExpression
            ) != nil
        else { return nil }

        if let pinned = commonBundleIdentifiers[application] {
            return pinned == requestedBundleID ? pinned : nil
        }
        return requestedBundleID
    }
}
