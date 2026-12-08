import AppKit
import Testing
@testable import AutoHushApp
import AutoHushKit
import AutoHushTestSupport
import PlayerCheckKit

/// What every window does, or several: their titles, never full screen,
/// where Add an App's windows open, and when a window counts as open.
@Suite("Windows", .application, .waitsTimeLimit)
@MainActor
final class HostedWindowControllerTests {
    private let actions = FakeAppActions()
    private let updates = FakeUpdateCommands()

    private func makeModel() -> SettingsModel { .forTests(actions: actions, updates: updates) }

    @Test("the welcome window's title is its page's, and follows it")
    func welcomeTitle() async {
        let model = makeModel()
        let sut = PlayerChooserWindowController(model: model, tallestPage: 600)
        #expect(sut.window?.title == "Choose Your Media Player")
        model.welcomeAsksPermissions = true
        await TestWait.until { sut.window?.title == "Allow AutoHush to Work" }
        model.showWelcomePlayers()
        await TestWait.until { sut.window?.title == "Choose Your Media Player" }
    }

    @Test("the learning window's title names the chosen player, and follows it; closed (Later, or its close button), it says so")
    func learningTitle() async {
        let model = makeModel()
        model.state.status.playerOptions = [
            PlayerOption(bundleID: "com.apple.Safari.WebApp.A", name: "Yodel Music", appURL: URL(fileURLWithPath: "/Applications/A.app"),
                         kind: .safariWebApp),
            PlayerOption(bundleID: "com.apple.Safari.WebApp.B", name: "Discs", appURL: URL(fileURLWithPath: "/Applications/B.app"),
                         kind: .safariWebApp),
        ]
        model.state.status.chosenPlayerID = "com.apple.Safari.WebApp.A"
        let sut = LearningWindowController(model: model)
        #expect(sut.window?.title == "Learn Yodel Music’s Controls")
        model.state.status.chosenPlayerID = "com.apple.Safari.WebApp.B"
        await TestWait.until { sut.window?.title == "Learn Discs’s Controls" }

        let closes = CallLog()
        sut.onClose = { closes.calls.append("closed") } // AppDelegate keeps what was learned then
        sut.show()
        sut.close()
        #expect(closes.calls == ["closed"])
    }

    /// Settings and the logs window take the name their place is kept
    /// under, which a second window can't have: their tests give each one a
    /// name of its own (SettingsWindowControllerTests, LogsWindowControllerTests).
    @Test("no AutoHush window can go full screen: welcome and Add an App's none; Add a Web App and learning only over another app's")
    func noFullScreen() {
        let model = makeModel()
        let world = World()
        let addApp = AddAppModel(world)
        let windows: [NSWindow?] = [
            PlayerChooserWindowController(model: model, tallestPage: 600).window,
            AddAppWindowController(model: addApp).window,
            AppChooserWindowController(model: addApp).window,
            CheckWarningWindowController(app: world.apps[0], muting: .none, desktopShortcutsOff: { false }) {}.window,
            AddWebAppWindowController(model: AddWebAppModel(), settings: model).window,
            LearningWindowController(model: model).window,
        ]
        for window in windows {
            let behavior = window?.collectionBehavior ?? []
            #expect(!behavior.contains(.fullScreenPrimary))
            #expect(behavior.contains(.fullScreenNone) || behavior.contains(.fullScreenAuxiliary))
        }
        #expect(windows.prefix(4).allSatisfy { $0?.collectionBehavior.contains(.fullScreenNone) == true })
        #expect(windows.suffix(2).allSatisfy { $0?.collectionBehavior.contains(.fullScreenAuxiliary) == true })
    }

    /// The windows that open centered: Add an App's, its list of apps, and
    /// the warning before its check.
    private func centeredWindows() -> (world: World, windows: [HostedWindowController]) {
        let world = World()
        let addApp = AddAppModel(world)
        return (world, [
            AddAppWindowController(model: addApp),
            AppChooserWindowController(model: addApp),
            CheckWarningWindowController(app: world.apps[0], muting: .none, desktopShortcutsOff: { false }) {},
        ])
    }

    @Test("a window opens centered, under a title bar of the usual height")
    func opensCentered() throws {
        for sut in centeredWindows().windows {
            let window = try #require(sut.window)
            sut.show()
            let area = try #require(window.screen?.visibleFrame)
            #expect(sut.isOpen && abs(window.frame.midX - area.midX) <= 1)
            #expect(window.frame.height - window.contentLayoutRect.height == HostedWindowController.titleBarHeight)
            sut.close()
        }
    }

    @Test("a window's content starts below its title bar, not under it: there, on macOS 14 and 15, its layout looped as it resized")
    func contentBelowTitleBar() throws {
        for sut in centeredWindows().windows {
            let window = try #require(sut.window)
            #expect(!window.styleMask.contains(.fullSizeContentView))
            #expect(window.contentView?.frame.height == window.contentLayoutRect.height)
        }
    }

    @Test("a window shown again stays where the user moved it")
    func shownAgainStaysPut() throws {
        for sut in centeredWindows().windows {
            let window = try #require(sut.window)
            sut.show()
            let area = try #require(window.screen?.visibleFrame)
            let moved = NSPoint(x: area.minX + 10, y: area.minY + 10) // by the user
            window.setFrameOrigin(moved)
            sut.show()
            #expect(window.frame.origin == moved)
            sut.close()
        }
    }

    @Test("brought forward as the menu opens, a window comes in front if it's open; a closed one stays closed")
    func broughtForwardIfOpen() async throws {
        for sut in centeredWindows().windows {
            let window = try #require(sut.window)
            sut.show()
            // Another app's window over it, as the menu opens.
            let other = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.titled], backing: .buffered, defer: false)
            other.isReleasedWhenClosed = false
            other.orderFrontRegardless()
            sut.bringForward()
            let order = NSApp.orderedWindows
            #expect((order.firstIndex(of: window) ?? .max) < (order.firstIndex(of: other) ?? .max))
            other.close()
            sut.close()
            await TestWait.until { !sut.isOpen }
            sut.bringForward() // as when the menu opens: a closed window stays closed
            #expect(!sut.isOpen)
        }
    }

    @Test("Add an App's window closed, what it opened closes too")
    func addAppClosesWhatItOpened() async throws {
        let (world, windows) = centeredWindows()
        let sut = try #require(windows.first)
        sut.show()
        sut.close()
        await TestWait.until { !sut.isOpen }
        #expect(world.warningsClosed == 1)
    }

    @Test("a window shown stays open while macOS counts it as not visible (AutoHush hidden with ⌘H), until it closes")
    func shownIsOpenUntilClosed() async {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.titled, .closable],
                              backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        #expect(!window.isOpen)
        window.showInFront()
        window.orderOut(nil) // as AutoHush hidden leaves it: not visible
        #expect(!window.isVisible && window.isOpen)
        window.close()
        await TestWait.until { !window.isOpen }
    }

    @Test("a closed window brought forward follows the user to the desktop they're on for a moment, then stays where it opened")
    func closedWindowComesToTheActiveDesktop() async {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.titled, .closable],
                              backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        defer { window.orderOut(nil) }
        #expect(!window.isVisible && !window.collectionBehavior.contains(.moveToActiveSpace))
        window.bringForward(following: 0) // a second in the app
        #expect(window.collectionBehavior.contains(.moveToActiveSpace))
        await TestWait.until { !window.collectionBehavior.contains(.moveToActiveSpace) }
    }
}
