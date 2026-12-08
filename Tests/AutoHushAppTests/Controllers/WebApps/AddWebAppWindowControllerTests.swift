import AppKit
import Testing
@testable import AutoHushApp
import AutoHushTestSupport

@Suite("AddWebAppWindowController", .application, .waitsTimeLimit)
@MainActor
final class AddWebAppWindowControllerTests {
    private let actions = FakeAppActions()
    private let updates = FakeUpdateCommands()

    private func makeModel() -> SettingsModel { .forTests(actions: actions, updates: updates) }

    @Test("Add a Web App's window floats in the top-right corner, its top edge kept as it grows",
          .enabled(if: !NSScreen.screens.isEmpty, "no display here"))
    func floatsInTheCorner() async throws {
        let floating = AddWebAppWindowController(model: AddWebAppModel(), settings: makeModel())
        let window = try #require(floating.window)
        let screen = try #require(NSScreen.screens.last) // as if the pointer were on it
        floating.cornerScreen = { screen }
        floating.show()
        defer { floating.close() }
        let area = screen.visibleFrame
        let margin = HostedWindowController.cornerMargin
        #expect(window.level == .floating)
        #expect(abs(window.frame.maxX - (area.maxX - margin)) <= 1 && abs(window.frame.maxY - (area.maxY - margin)) <= 1)
        for top in [window.frame.maxY, window.frame.maxY - 50] {
            window.setFrameTopLeftPoint(NSPoint(x: window.frame.minX, y: top)) // the second time, moved by the user
            let height = window.frame.height + 40 // grown from its bottom edge, as its content grows it
            window.setFrame(NSRect(origin: window.frame.origin, size: NSSize(width: window.frame.width, height: height)), display: false)
            await TestWait.until { window.frame.maxY == top }
            #expect(window.frame.maxY == top && window.frame.height == height)
        }
    }

    @Test("Add a Web App's window moves off a dialog it covers, beside it, and back after; one it doesn't cover leaves it; moved by the user, it stays",
          .enabled(if: !NSScreen.screens.isEmpty, "no display here"))
    func movesOffADialog() async throws {
        let floating = AddWebAppWindowController(model: AddWebAppModel(), settings: makeModel())
        let window = try #require(floating.window)
        let main = try #require(NSScreen.screens.first) // where Accessibility's frames start
        floating.cornerScreen = { main }
        floating.show()
        defer { floating.close() }
        let corner = NSPoint(x: window.frame.minX, y: window.frame.maxY)
        /// `rect` (AppKit's) as Accessibility gives it.
        func fromTopLeft(_ rect: NSRect) -> CGRect {
            CGRect(x: rect.minX, y: main.frame.maxY - rect.maxY, width: rect.width, height: rect.height)
        }
        // Over its left part, as Safari's dialog was.
        let dialog = NSRect(x: window.frame.minX - 100, y: window.frame.maxY - 200, width: 300, height: 150)
        floating.moveAside(of: fromTopLeft(dialog))
        #expect(!window.frame.intersects(dialog) && window.frame.maxX <= dialog.minX && abs(window.frame.maxY - corner.y) < 1)
        floating.returnFromAside()
        #expect(abs(window.frame.minX - corner.x) < 1 && abs(window.frame.maxY - corner.y) < 1)

        let elsewhere = NSRect(x: main.visibleFrame.minX, y: main.visibleFrame.minY, width: 100, height: 100)
        floating.moveAside(of: fromTopLeft(elsewhere))
        #expect(abs(window.frame.minX - corner.x) < 1)
        floating.returnFromAside()

        floating.moveAside(of: fromTopLeft(dialog))
        let moved = NSPoint(x: window.frame.minX - 30, y: window.frame.maxY - 30)
        window.setFrameTopLeftPoint(moved) // the user drags it meanwhile
        floating.returnFromAside()
        #expect(abs(window.frame.minX - moved.x) < 1 && abs(window.frame.maxY - moved.y) < 1)
    }

    @Test("a floating window keeps its top edge only while it's open: closed, its watch ends, and shown again, it starts again",
          .enabled(if: !NSScreen.screens.isEmpty, "no display here"))
    func floatingWatchEndsAtClose() async throws {
        let floating = AddWebAppWindowController(model: AddWebAppModel(), settings: makeModel())
        let screen = try #require(NSScreen.screens.last)
        floating.cornerScreen = { screen }
        floating.show()
        #expect(!floating.edgeObservers.isEmpty)
        floating.close()
        await TestWait.until { !floating.isOpen && floating.edgeObservers.isEmpty }
        #expect(floating.edgeObservers.isEmpty) // each Learn Again's new window left the old one's behind
        floating.show()
        defer { floating.close() }
        #expect(!floating.edgeObservers.isEmpty)
    }
}
