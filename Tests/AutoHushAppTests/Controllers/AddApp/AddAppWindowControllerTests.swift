import AppKit
import Testing
@testable import AutoHushApp
import AutoHushTestSupport
import CheckedPlayers
import PlayerCheckKit

/// The Add an App window's own asks: Change… once the check has run.
@Suite("AddAppWindowController", .application, .waitsTimeLimit)
@MainActor
struct AddAppWindowControllerTests {
    @Test("Change… after the check asks first in a sheet on the Add an App window itself, not on whichever window is key; Cancel keeps the app, Change chooses again (K3a-3)")
    func changeAsksOnItsOwnWindow() async throws {
        let world = World()
        let model = await AddAppModel.ready(on: world)
        model.startCheck()
        await TestWait.until { world.panel == ["shown"] }
        world.run.finish(.finished(CheckResult(ways: [CheckResult.WayResult(kind: .panel, mark: .works)],
                                               setup: PlayerSetup(bundleID: "com.example.player", name: "Player",
                                                                  appURL: URL(filePath: "/Applications/Player.app"),
                                                                  ways: [.panel(rememberedRow: nil)]))))
        await TestWait.until { model.result != nil }
        let sut = AddAppWindowController(model: model)
        sut.appIsActive = { true }
        defer { sut.close() }
        sut.show()
        let window = try #require(sut.window)
        // Another of AutoHush's windows key (Settings, say), as a press that doesn't make it key leaves it:
        // a panel that needn't make the app active, which tests can't.
        let other = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.titled, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        other.isReleasedWhenClosed = false
        other.makeKeyAndOrderFront(nil)
        defer { other.close() }
        // Made key again while waiting: another suite's window may take the key meanwhile (T-3 of 2026-12-08).
        // The wait's last look and the press below run in one turn of the main actor.
        await TestWait.until {
            if !other.isKeyWindow { other.makeKey() }
            return NSApp.keyWindow === other
        }
        sut.changeApp()
        #expect(other.attachedSheet == nil)
        let sheet = try #require(window.attachedSheet) // on its own window
        window.endSheet(sheet, returnCode: .alertSecondButtonReturn) // Cancel
        await TestWait.until { window.attachedSheet == nil }
        #expect(model.changeAppForgetsCheck && model.stage != .choosing)
        sut.changeApp()
        let again = try #require(window.attachedSheet)
        window.endSheet(again, returnCode: .alertFirstButtonReturn) // Change
        await TestWait.until { model.stage == .choosing }
        #expect(!model.changeAppForgetsCheck)
    }
}
