import Foundation
import Testing
@testable import AutoHushApp
import AutoHushTestSupport
import CheckedPlayers

@Suite("KeptCheckStore")
struct KeptCheckStoreTests {
    private let app = CheckableApp(bundleID: "com.example.player", name: "Player", url: URL(filePath: "/Applications/Player.app"), browserName: "Brave Browser")

    /// A check finished at 1000 s, whose Reopen step was skipped.
    private var kept: KeptCheck {
        KeptCheck(app: app, result: CheckResult(ways: [], setup: nil), at: Date(timeIntervalSince1970: 1000),
                  needsReopen: true, reopenOutcome: .skipped)
    }

    @Test("a finished check is kept, with how its Reopen step went")
    func keeping() {
        let store = KeptCheckStore(defaults: MemoryDefaults())
        store.save(kept)
        #expect(store.load(now: Date(timeIntervalSince1970: 1000 + 60)) == kept)
    }

    @Test("a kept check can be forgotten")
    func forgetting() {
        let store = KeptCheckStore(defaults: MemoryDefaults())
        store.save(kept)
        store.forget()
        #expect(store.load(now: Date(timeIntervalSince1970: 1000)) == nil)
    }

    @Test("a check is kept a day at most, then forgotten once found")
    func keptADayAtMost() {
        let store = KeptCheckStore(defaults: MemoryDefaults())
        store.save(kept)
        #expect(store.load(now: Date(timeIntervalSince1970: 1000 + KeptCheck.maxAge)) == nil)
        #expect(store.defaults.data(forKey: KeptCheckStore.key) == nil)
    }
}
