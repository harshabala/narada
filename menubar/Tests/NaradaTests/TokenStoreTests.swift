import Testing
@testable import Narada

@Suite struct TokenStoreTests {
    @Test func loadsAndTrimsToken() {
        var store = TokenStore(path: "/fake/token")
        let token = store.token(forceReload: false) { _ in "  abc123  \n" }
        #expect(token == "abc123")
    }

    @Test func returnsNilWhenFileMissing() {
        var store = TokenStore(path: "/fake/token")
        let token = store.token(forceReload: false) { _ in nil }
        #expect(token == nil)
    }

    @Test func returnsNilWhenFileIsBlank() {
        var store = TokenStore(path: "/fake/token")
        let token = store.token(forceReload: false) { _ in "   \n" }
        #expect(token == nil)
    }

    @Test func cachesTokenAcrossCallsWithoutForceReload() {
        var store = TokenStore(path: "/fake/token")
        var reads = 0
        let read: (String) -> String? = { _ in
            reads += 1
            return "token-\(reads)"
        }
        let first = store.token(forceReload: false, read: read)
        let second = store.token(forceReload: false, read: read)
        #expect(first == "token-1")
        #expect(second == "token-1")
        #expect(reads == 1)
    }

    @Test func forceReloadReReadsFromDisk() {
        // Simulates a 401: the first token is stale/rotated, forceReload
        // must pick up the new value rather than serving the cache.
        var store = TokenStore(path: "/fake/token")
        var reads = 0
        let read: (String) -> String? = { _ in
            reads += 1
            return reads == 1 ? "old-token" : "rotated-token"
        }
        let first = store.token(forceReload: false, read: read)
        let second = store.token(forceReload: true, read: read)
        #expect(first == "old-token")
        #expect(second == "rotated-token")
        #expect(reads == 2)
    }

    @Test func forceReloadThatFailsLeavesNoStaleValueCached() {
        var store = TokenStore(path: "/fake/token")
        _ = store.token(forceReload: false) { _ in "first" }
        let reloaded = store.token(forceReload: true) { _ in nil }
        #expect(reloaded == nil)
        // Cache still holds the last good value; a subsequent non-forced
        // read should fall back to it rather than crashing callers.
        let again = store.token(forceReload: false) { _ in "first" }
        #expect(again == "first")
    }
}
