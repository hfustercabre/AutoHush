import Foundation
import Testing
@testable import CheckedPlayers
@testable import AutoHushKit
import AutoHushTestSupport
import PlayersTestSupport

@Suite("CheckedPlayers")
struct CheckedPlayersTests {
    @Test("every setup is a player, muted instead of paused when that's its way, one not installed with no place; each kept while its setup stays the same")
    func players() throws {
        let folder = TemporaryFolder("CheckedPlayerTests")
        let installed = folder.appending(path: "Checked.app")
        try FileManager.default.createDirectory(at: installed, withIntermediateDirectories: true)
        let store = MemorySetupStore()
        store.save(PlayerSetup(bundleID: "com.example.installed", name: "Installed", appURL: installed, ways: [.menu(menuName: "Play")]))
        store.save(PlayerSetup(bundleID: "com.example.gone", name: "Gone", appURL: URL(fileURLWithPath: "/nonexistent/Gone.app"),
                               ways: [.menu(menuName: "Play")]))
        store.save(PlayerSetup(bundleID: "com.example.muted", name: "Muted", appURL: installed, ways: [.mute]))
        let players = CheckedPlayers(store: store, locate: { _ in nil })
        let first = players.current()
        #expect(Set(first.map(\.bundleID)) == ["com.example.installed", "com.example.gone", "com.example.muted"])
        #expect(first.first { $0.bundleID == "com.example.installed" } is CheckedPlayer)
        #expect(first.first { $0.bundleID == "com.example.muted" } is MutedApp)
        #expect(first.first { $0.bundleID == "com.example.installed" }?.installedURL == installed)
        #expect(first.first { $0.bundleID == "com.example.gone" }.map { $0.installedURL == nil } == true)
        let again = players.current()
        #expect(again.first { $0.bundleID == "com.example.installed" } === first.first { $0.bundleID == "com.example.installed" })
        withExtendedLifetime(folder) {}
    }

    @Test("an app moved since its check is found where it is now, and kept so")
    func moved() throws {
        let folder = TemporaryFolder("CheckedPlayerTests")
        let now = folder.appending(path: "Moved.app")
        try FileManager.default.createDirectory(at: now, withIntermediateDirectories: true)
        let store = MemorySetupStore()
        store.save(PlayerSetup(bundleID: "com.example.moved", name: "Moved", appURL: URL(fileURLWithPath: "/nonexistent/Moved.app"),
                               ways: [.menu(menuName: "Play")]))
        let players = CheckedPlayers(store: store, locate: { $0 == "com.example.moved" ? now : nil })
        #expect(players.current().first?.setup.appURL == now)
        #expect(store.setups().first?.appURL == now)
        withExtendedLifetime(folder) {}
    }
}
