import Foundation
import Testing
@testable import CoreIslandKit

@Suite("Spotify resource requests")
struct SpotifyResourceRequestTests {
    @Test func createsEncodedSearchURL() throws {
        let url = try #require(SpotifyResourceRequest.searchURL(for: " Massive Attack Teardrop "))
        #expect(url.scheme == "spotify")
        #expect(url.absoluteString == "spotify:search:Massive%20Attack%20Teardrop")
    }

    @Test func acceptsOnlyExactTrackURIs() {
        #expect(SpotifyResourceRequest.validatedTrackURI("spotify:track:0hDQV9X1Da5JrwhK8gu86p") != nil)
        #expect(SpotifyResourceRequest.validatedTrackURI("spotify:playlist:0hDQV9X1Da5JrwhK8gu86p") == nil)
        #expect(SpotifyResourceRequest.validatedTrackURI("spotify:track:bad\" & quit") == nil)
    }
}
