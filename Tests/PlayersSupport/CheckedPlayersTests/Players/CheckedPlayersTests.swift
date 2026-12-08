import Foundation
import Testing
@testable import CheckedPlayers
@testable import AutoHushKit
import WebAppPlayers
import AutoHushTestSupport
import PlayersTestSupport

@Suite("CheckedPlayers")
struct CheckedPlayersTests {
    private let recipe = PlayPauseRecipe(playLabel: "Play", pauseLabel: "Pause",
                                         places: [ButtonPlace(path: ["AXGroup", "AXToolbar"], distanceFromBottom: 40)])
    private let setup = PlayerSetup(bundleID: "com.example.jukebox", name: "Jukebox", appURL: URL(fileURLWithPath: "/Applications/Jukebox.app"),
                                    ways: [.page(PageAccess(interface: .electron, switchAttribute: PageAccess.electronSwitch))],
                                    needsLaunchOption: true)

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

    @Test("keeping it keeps the setup, and its page's button as a web app's; nothing when no way worked")
    func keeping() {
        let store = MemorySetupStore()
        let recipes = MemoryRecipeStore()
        let players = CheckedPlayers(store: store)
        players.keep(CheckResult(ways: [], setup: nil, pageButton: recipe), recipes: recipes)
        #expect(store.setups().isEmpty && recipes.recipe(for: setup.bundleID) == nil)
        players.keep(CheckResult(ways: [CheckResult.WayResult(kind: .page, mark: .works)], setup: setup, pageButton: recipe), recipes: recipes)
        #expect(store.setups() == [setup])
        #expect(recipes.recipe(for: setup.bundleID) == recipe)
    }

    @Test("an app checked again gets a new player, even with the same setup: the one made before doesn't know the button the new check learned")
    func checkedAgain() {
        let store = MemorySetupStore()
        let players = CheckedPlayers(store: store, locate: { _ in nil })
        players.keep(CheckResult(ways: [CheckResult.WayResult(kind: .page, mark: .works)], setup: setup), recipes: MemoryRecipeStore())
        let first = players.current()
        #expect(players.current().first === first.first) // kept while nothing changes
        players.keep(CheckResult(ways: [CheckResult.WayResult(kind: .page, mark: .works)], setup: setup, pageButton: recipe), recipes: MemoryRecipeStore())
        #expect(players.current().map(\.bundleID) == [setup.bundleID])
        #expect(players.current().first !== first.first)
    }

    @Test("removing an added app forgets its setup and its page's button; it's no longer offered")
    func forgetting() {
        let store = MemorySetupStore()
        let recipes = MemoryRecipeStore()
        let players = CheckedPlayers(store: store, locate: { _ in nil })
        players.keep(CheckResult(ways: [CheckResult.WayResult(kind: .page, mark: .works)], setup: setup, pageButton: recipe), recipes: recipes)
        #expect(players.current().map(\.bundleID) == [setup.bundleID])
        players.forget(setup.bundleID, recipes: recipes)
        #expect(store.setups().isEmpty && recipes.recipe(for: setup.bundleID) == nil)
        #expect(players.current().isEmpty)
    }
}
