import Testing
@testable import CoreIsland

@Suite("Core entity identity authority")
struct KeychainEntityIdentityStoreTests {
    @Test("uses the canonical UES authority for authenticated sessions")
    func authenticatedAuthorityMatchesKernelIngress() {
        #expect(KeychainEntityIdentityStore.authenticatedAuthority == "usehyper")
    }
}
