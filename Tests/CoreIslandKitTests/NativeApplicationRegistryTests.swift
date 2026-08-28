import Testing
@testable import CoreIslandKit

@Suite("Native application dispatch registry")
struct NativeApplicationRegistryTests {
    @Test("pins common application names to the canonical bundle id")
    func pinsKnownApplication() {
        #expect(NativeApplicationRegistry.authorizedBundleIdentifier(
            application: "spotify",
            requestedBundleID: "com.spotify.client"
        ) == "com.spotify.client")
        #expect(NativeApplicationRegistry.authorizedBundleIdentifier(
            application: "spotify",
            requestedBundleID: "com.example.fake"
        ) == nil)
        #expect(NativeApplicationRegistry.authorizedBundleIdentifier(
            application: "weather",
            requestedBundleID: "com.apple.weather"
        ) == "com.apple.weather")
        #expect(NativeApplicationRegistry.authorizedBundleIdentifier(
            application: "calendar",
            requestedBundleID: "com.apple.iCal"
        ) == "com.apple.iCal")
        #expect(NativeApplicationRegistry.authorizedBundleIdentifier(
            application: "mail",
            requestedBundleID: "com.apple.mail"
        ) == "com.apple.mail")
        #expect(NativeApplicationRegistry.authorizedBundleIdentifier(
            application: "contacts",
            requestedBundleID: "com.apple.AddressBook"
        ) == "com.apple.AddressBook")
    }

    @Test("supports other installed apps through an exact bundle identifier")
    func supportsExactBundleIdentifier() {
        #expect(NativeApplicationRegistry.authorizedBundleIdentifier(
            application: "visual-studio-code",
            requestedBundleID: "com.microsoft.VSCode"
        ) == "com.microsoft.VSCode")
    }

    @Test("rejects malformed application coordinates")
    func rejectsMalformedCoordinate() {
        #expect(NativeApplicationRegistry.authorizedBundleIdentifier(
            application: "../../Spotify",
            requestedBundleID: "com.spotify.client"
        ) == nil)
    }
}
