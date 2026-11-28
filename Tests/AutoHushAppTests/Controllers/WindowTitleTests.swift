import AppKit
import SwiftUI
import Testing
@testable import AutoHushApp
import AutoHushKit
import AutoHushTestSupport
@testable import CheckPanel
import PlayerCheckKit

/// The logs window and Settings keep their place under a name of their
/// own, which AppKit gives one window at a time: tests run at once, each
/// with its own, removed after.
@Suite("Windows", .application, .waitsTimeLimit)
@MainActor
final class WindowTitleTests {
    private let actions = FakeAppActions()
    private let updates = FakeUpdateCommands()
    private let frameName = "WindowTitleTests-\(UUID().uuidString)"

    deinit {
        UserDefaults.standard.removeObject(forKey: "NSWindow Frame \(frameName)")
    }

    private func makeLogs(_ source: LogsModelTests.FakeLog = LogsModelTests.FakeLog()) -> LogsWindowController {
        LogsWindowController(model: LogsModel(source: source), frameName: frameName)
    }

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
    /// name of its own (SettingsWindowControllerTests, logsWindow).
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

    @Test("the check's warning closes before its Start starts the check (which counts the windows over the app); its Cancel closes it")
    func warningClosesBeforeStart() async throws {
        let world = World()
        let started = CallLog()
        var warningWindow: NSWindow?
        let warning = CheckWarningWindowController(app: world.apps[0], muting: .none, desktopShortcutsOff: { false }) {
            started.calls.append(warningWindow?.isVisible == false ? "started, closed" : "started, open")
        }
        warningWindow = warning.window
        let warningView = try #require(warning.window?.contentViewController as? NSHostingController<CheckWarningView>)
        warning.show()
        warningView.rootView.start()
        await TestWait.until { !started.calls.isEmpty } // after a look at the app's windows (F-6)
        #expect(started.calls == ["started, closed"])
        await TestWait.until { !warning.isOpen }
        warning.show()
        warningView.rootView.cancel()
        await TestWait.until { !warning.isOpen }
        #expect(!warning.isOpen && started.calls.count == 1)
    }

    @Test("the check's warning reads the desktop shortcuts again as it or AutoHush comes back in front: their note goes once they're on")
    func warningReadsShortcutsAgain() async {
        let off = Locked(true)
        let warning = CheckWarningWindowController(app: World().apps[0], muting: .none, desktopShortcutsOff: { off.value }) {}
        #expect(warning.showsDesktopShortcutsNote)
        off.value = false
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: warning.window)
        await TestWait.until { !warning.showsDesktopShortcutsNote }
        #expect(!warning.showsDesktopShortcutsNote)
        off.value = true
        NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: NSApp)
        await TestWait.until { warning.showsDesktopShortcutsNote }
        #expect(warning.showsDesktopShortcutsNote)
    }

    @Test("the check's warning looks at the app's windows as it comes up, comes back in front and at Start: changed at Start, it says what the check will do instead of starting (F-6)")
    func warningLooksAtWindows() async {
        let closed = Locked(false), found = Locked(true) // as last looked at; as a look finds them
        let started = CallLog()
        let warning = CheckWarningWindowController(app: World().apps[0], muting: .none, desktopShortcutsOff: { false },
                                                   windowsClosed: { closed.value },
                                                   lookAtWindows: { closed.value = found.value }) {
            started.calls.append("started")
        }
        let view = warning.window?.contentViewController as? NSHostingController<CheckWarningView>
        await TestWait.until { warning.showsWindowsClosed } // as it came up
        #expect(warning.showsWindowsClosed)
        found.value = false
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: warning.window)
        await TestWait.until { !warning.showsWindowsClosed }
        #expect(!warning.showsWindowsClosed)
        found.value = true
        view?.rootView.start()
        await TestWait.until { warning.showsWindowsClosed }
        #expect(warning.showsWindowsClosed && started.calls.isEmpty)
        view?.rootView.start() // as it now says
        await TestWait.until { !started.calls.isEmpty }
        #expect(started.calls == ["started"])
    }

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

    @Test("the logs window keeps its place and size under its name")
    func logsWindow() {
        let logs = makeLogs()
        // Its place and size kept between launches: the controller gives its
        // window its name (on macOS 14 and 15 it would clear one set before).
        #expect(logs.windowFrameAutosaveName == frameName)
        #expect(logs.window?.frameAutosaveName == frameName)
        #expect(LogsWindowController.frameName == "Logs Window")
    }

    @Test("the logs window, never opened before, opens centered, at least its smallest size")
    func logsWindowCentered() throws {
        let logs = makeLogs() // never opened before: its name is new
        defer { logs.close() }
        logs.show()
        let logsArea = try #require(logs.window?.screen?.visibleFrame)
        #expect(abs((logs.window?.frame.midX ?? 0) - logsArea.midX) <= 1)
        let size = try #require(logs.window.map { $0.contentRect(forFrameRect: $0.frame).size })
        #expect(size.width >= LogsWindowController.minimumSize.width && size.height >= LogsWindowController.minimumSize.height)
    }

    @Test("the logs window can be resized, but never goes full screen")
    func logsWindowResizable() {
        let logs = makeLogs()
        #expect(logs.window?.styleMask.contains(.resizable) == true)
        #expect(logs.window?.collectionBehavior.contains(.fullScreenNone) == true) // never full screen
    }

    @Test("the logs window shown again while open keeps its search")
    func logsWindowKeepsSearch() {
        let log = LogsModelTests.FakeLog()
        let logs = makeLogs(log)
        defer { logs.close() }
        logs.show()
        logs.model.search = "fade"
        logs.show() // shown again while open: the search stays
        #expect(logs.model.search == "fade" && log.handlers.count == 1)
    }

    @Test("the logs window follows new lines while it's open, and no longer once closed")
    func logsWindowFollowsLines() async {
        let log = LogsModelTests.FakeLog()
        let logs = makeLogs(log)
        logs.show()
        #expect(logs.window?.isOpen == true && log.handlers.count == 1) // new lines follow
        logs.close()
        await TestWait.until { logs.window?.isOpen != true }
        #expect(log.handlers.isEmpty)
    }

    @Test("in the logs window, Page Up and Page Down scroll the entries a page, Home and End to the oldest and newest; other keys and windows are left alone, and the keys while an input method composes")
    func logsWindowPagingKeys() async throws {
        let log = LogsModelTests.FakeLog()
        // A second apart, from a minute on: the window shows this launch's,
        // which in a test process may start as it opens.
        let start = Date().addingTimeInterval(60)
        log.entries = (0..<200).map {
            LogEntry(date: start.addingTimeInterval(Double($0)), level: .notice, category: "PlayerSession", message: "Line \($0)")
        }
        let logs = makeLogs(log)
        defer { logs.close() }
        logs.show()
        await TestWait.until { logs.model.shown.count == 200 }
        let window = try #require(logs.window)
        func entries() -> NSScrollView? {
            var found: [NSScrollView] = []
            func walk(_ view: NSView) {
                if let scroll = view as? NSScrollView { found.append(scroll) }
                view.subviews.forEach(walk)
            }
            window.contentView.map(walk)
            return found.max { $0.frame.height < $1.frame.height }
        }
        await TestWait.until {
            guard let scroll = entries(), let document = scroll.documentView else { return false }
            return document.frame.height > scroll.contentView.bounds.height * 3
        }
        let scroll = try #require(entries())
        let document = try #require(scroll.documentView)
        /// How far down the entries are scrolled, from the top.
        func fromTop() -> CGFloat {
            let visible = scroll.contentView.documentVisibleRect
            return document.isFlipped ? visible.minY : document.frame.height - visible.maxY
        }
        let bottom = document.frame.height - scroll.contentView.bounds.height
        let press = { (keyCode: UInt16) in
            logs.scrollEntries(keyCode: keyCode, flags: [], windowNumber: window.windowNumber)
        }
        #expect(press(115)) // Home: the oldest
        #expect(fromTop() == 0)
        #expect(press(121)) // Page Down: a page on, but not to the end
        let page = fromTop()
        #expect(page > scroll.contentView.bounds.height / 2 && page < bottom)
        #expect(press(116)) // Page Up: back to the top
        #expect(fromTop() == 0)
        #expect(press(119)) // End: the newest
        // Its end read now: on macOS 14 the list grows as rows scrolled to
        // are measured (the old-macOS round, 2026-11-10).
        let end = document.frame.height - scroll.contentView.bounds.height
        #expect(abs(fromTop() - end) <= 1, "at \(fromTop()), the end \(end), \(bottom) before")
        #expect(!press(0)) // a letter: the search's
        #expect(!logs.scrollEntries(keyCode: 115, flags: [], windowNumber: window.windowNumber + 1)) // another window's
        #expect(!logs.scrollEntries(keyCode: 115, flags: .command, windowNumber: window.windowNumber)) // ⌘Home: not its
        // While an input method composes in the search, its keys are its own (app-controllers-2).
        let editor = ComposingEditor(frame: NSRect(x: 0, y: 0, width: 100, height: 20))
        window.contentView?.addSubview(editor)
        defer { editor.removeFromSuperview() }
        #expect(window.makeFirstResponder(editor))
        #expect(!press(115)) // Home: the input method's
        #expect(abs(fromTop() - end) <= 1) // still at the newest
        editor.composing = false
        #expect(press(115)) // done composing: the entries' again
    }

    /// The logs window's entries' scroll view: its tallest.
    private func logsEntries(_ window: NSWindow) -> NSScrollView? {
        var found: [NSScrollView] = []
        func walk(_ view: NSView) {
            if let scroll = view as? NSScrollView { found.append(scroll) }
            view.subviews.forEach(walk)
        }
        window.contentView.map(walk)
        return found.max { $0.frame.height < $1.frame.height }
    }

    /// How far down `scroll` is scrolled from its top, and how far it goes.
    private func scrolled(_ scroll: NSScrollView) -> (fromTop: CGFloat, end: CGFloat) {
        let height = scroll.documentView?.frame.height ?? 0
        let visible = scroll.contentView.documentVisibleRect
        let flipped = scroll.documentView?.isFlipped ?? true
        return (flipped ? visible.minY : height - visible.maxY, max(0, height - scroll.contentView.bounds.height))
    }

    @Test("in the logs window, keyboard navigation off, Tab goes through the pop-ups, the entries, Follow new entries, Save… and Copy Logs, and the search's ✕ while it shows; Return presses the lit one; ↑ on the entries scrolls them; → changes a pop-up's choice (R3, R6)")
    func logsWindowKeys() async throws {
        let log = LogsModelTests.FakeLog()
        let start = Date().addingTimeInterval(60)
        log.entries = (0..<200).map {
            LogEntry(date: start.addingTimeInterval(Double($0)), level: .notice, category: "PlayerSession", message: "Line \($0)")
        }
        let logs = makeLogs(log)
        defer { logs.close() }
        logs.fullKeyboardAccess = { false }
        logs.keys.highlight.followsPointer = false
        logs.show()
        await TestWait.until { logs.model.shown.count == 200 }
        let window = try #require(logs.window)
        let highlight = logs.keys.highlight
        await TestWait.until { highlight.rows.joined().count == 6 && !highlight.controls.values.contains { $0.frame == .zero } }
        window.makeFirstResponder(nil)
        let key = { (keyCode: UInt16, flags: NSEvent.ModifierFlags) in
            logs.handleKey(keyCode, flags: flags, windowNumber: window.windowNumber)
        }
        let order = Array(highlight.rows.joined())
        #expect(order.count == 6) // Time range, Levels; the entries; Follow new entries, Save…, Copy Logs
        for index in 0..<4 {
            #expect(key(48, []))
            #expect(highlight.highlighted == order[index])
        }
        // Return on Follow new entries (never on Save…, whose panel would wait for a click).
        try #require(highlight.highlighted == highlight.rows.last?.first)
        #expect(key(36, [])) // Return on Follow new entries: off
        #expect(!logs.model.followsNewEntries)
        #expect(key(48, .shift)) // Shift-Tab: the entries
        #expect(highlight.highlighted == order[2])
        let scroll = try #require(logsEntries(window))
        await TestWait.until { scrolled(scroll).end > 0 && scrolled(scroll).fromTop > 0 }
        let before = scrolled(scroll).fromTop
        #expect(key(126, [])) // ↑: they scroll, the highlight stays
        #expect(scrolled(scroll).fromTop < before && highlight.highlighted == order[2])
        // The search's ✕, while something is typed: Tab's first stop, Return clears it.
        logs.model.search = "Line 1"
        highlight.clear()
        await TestWait.until { highlight.rows.joined().count == 7 && highlight.controls.values.contains { $0.tabOnly } }
        #expect(key(48, []))
        // Never Return on a pop-up: its menu would wait for a click.
        try #require(highlight.highlighted.flatMap { highlight.controls[$0]?.tabOnly } == true)
        #expect(key(36, []))
        #expect(logs.model.search.isEmpty)
        #expect(key(48, [])) // Time range
        #expect(key(48, [])) // Levels
        #expect(key(124, [])) // →: Problems Only
        #expect(logs.model.levels == .problems)
        // A letter with nothing focused: nothing, without a beep (K3b-2).
        window.makeFirstResponder(nil)
        #expect(logs.handleKey(0, flags: [], characters: "a", windowNumber: window.windowNumber))
        #expect(!logs.handleKey(0, flags: .command, characters: "a", windowNumber: window.windowNumber))
    }

    @Test("following new entries, a line that comes as the oldest goes (24 hours on), the count unchanged, is scrolled to all the same (app-views-1)")
    func logsWindowFollowsWhenOldestGoes() async throws {
        let log = LogsModelTests.FakeLog()
        final class Clock: @unchecked Sendable { var now = Date() }
        let clock = Clock()
        // The oldest a second from expiring: from 24 hours ago, one a second.
        let start = clock.now.addingTimeInterval(-LogFile.keptFor + 1)
        log.entries = (0..<100).map {
            LogEntry(date: start.addingTimeInterval(Double($0)), level: .notice, category: "PlayerSession", message: "Line \($0)")
        }
        let logs = LogsWindowController(model: LogsModel(source: log, launch: .distantPast, now: { clock.now }), frameName: frameName)
        defer { logs.close() }
        logs.show()
        await TestWait.until { logs.model.shown.count == 100 }
        let window = try #require(logs.window)
        let scroll = try #require(logsEntries(window))
        await TestWait.until { scrolled(scroll).end > 0 && abs(scrolled(scroll).fromTop - scrolled(scroll).end) <= 1 }
        let end = scrolled(scroll).end
        // Two seconds on, a long line comes, several lines tall: the oldest goes.
        clock.now = clock.now.addingTimeInterval(2)
        let message = String(repeating: "A long line that wraps in the window. ", count: 40)
        log.log(LogEntry(date: clock.now, level: .notice, category: "PlayerSession", message: message))
        await TestWait.until { logs.model.shown.last?.message == message }
        #expect(logs.model.shown.count == 100)
        await TestWait.until { scrolled(scroll).end > end + 20 } // drawn, taller
        await TestWait.until { abs(scrolled(scroll).fromTop - scrolled(scroll).end) <= 1 }
        #expect(abs(scrolled(scroll).fromTop - scrolled(scroll).end) <= 1)
    }

    /// Each test reads its panel and shades from its own controller, not
    /// from the process's windows: other suites in the same test process
    /// (AddAppFeature's) show check panels and shades of their own meanwhile
    /// (B2, the full check, 2026-10-27: a test took another's panel as its
    /// own).
    @MainActor
    @Suite("The check's panel", .serialized, .application)
    struct CheckPanelWindows {
        /// A check running on the stand-ins, its panel shown.
        private func panelShown() async throws -> (world: World, model: AddAppModel, sut: CheckPanelController, panel: NSPanel) {
            let world = World()
            let model = await AddAppModel.ready(on: world)
            model.startCheck()
            await TestWait.until { world.report != nil }
            let sut = CheckPanelController()
            sut.show(world.apps[0], model: model)
            let panel = try #require(sut.panel)
            return (world, model, sut, panel)
        }

        /// Ends the check and waits until the model has taken its end: its
        /// task holds the model, and the model the world, until then (B6, the
        /// full check, 2026-10-20: a world freed only after the test process
        /// ended left its folder behind).
        private func endCheck(_ world: World, _ model: AddAppModel) async {
            world.run.finish(.stopped)
            await TestWait.until { model.stage != .checking }
        }

        @Test("the check's panel is on every desktop, in the screen's corner, and never takes the keyboard")
        func checkPanel() async throws {
            let (world, model, sut, panel) = try await panelShown()
            #expect(panel.isVisible && panel.styleMask.contains(.nonactivatingPanel) && !panel.canBecomeKey)
            #expect(panel.collectionBehavior.contains(.canJoinAllSpaces) && panel.level == CheckPanelController.floatingLevel)
            let corner = NSScreen.screens.first?.visibleFrame ?? .zero // the main display's, above the Dock
            #expect(abs(panel.frame.maxX - (corner.maxX - 16)) <= 1 && abs(panel.frame.minY - (corner.minY + 16)) <= 1)
            sut.hide()
            await endCheck(world, model)
        }

        @Test("only while the check blocks input does a shade under its panel dim each screen")
        func checkPanelShades() async throws {
            let (world, model, sut, panel) = try await panelShown()
            #expect(sut.shades.isEmpty)
            world.report?(CheckReportLine.blocked)
            await TestWait.until { panel.level == CheckPanelController.panelLevel && sut.shades.count == NSScreen.screens.count }
            let shades = sut.shades
            #expect(shades.allSatisfy { shade in shade.isVisible && NSScreen.screens.contains { $0.frame == shade.frame } })
            #expect(shades.allSatisfy { $0.ignoresMouseEvents && $0.collectionBehavior.contains(.canJoinAllSpaces) && $0.level.rawValue < panel.level.rawValue })
            world.report?(CheckReportLine.free)
            // Undimmed at once, then they fade out and go.
            await TestWait.until { panel.level == CheckPanelController.floatingLevel && sut.shades.isEmpty }
            await TestWait.until { !shades.contains(where: \.isVisible) }
            sut.hide()
            await endCheck(world, model)
        }

        @Test("the check's panel hidden, it and its shades all go")
        func checkPanelHidden() async throws {
            let (world, model, sut, panel) = try await panelShown()
            world.report?(CheckReportLine.blocked)
            await TestWait.until { !sut.shades.isEmpty }
            let shades = sut.shades
            sut.hide()
            #expect(!panel.isVisible && !shades.contains(where: \.isVisible) && sut.panel == nil && sut.shades.isEmpty)
            await endCheck(world, model)
        }
    }

    @Test("AutoHush stays in the Dock for its own windows only: titled ones, not panels or borderless ones")
    func dockCountsAppWindows() {
        let titled = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: true)
        let panel = NSPanel(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: true)
        let borderless = NSWindow(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: true)
        #expect(DockPresence.isAppWindow(titled))
        #expect(!DockPresence.isAppWindow(panel)) // alerts, file panels
        #expect(!DockPresence.isAppWindow(borderless)) // the menu's
    }

    @Test("Return in the welcome window's search picks the one player it narrowed down to, if it can be picked")
    func returnPicksOnlyMatch() {
        let url = URL(fileURLWithPath: "/Applications/Safari.app")
        let options = [
            PlayerOption(bundleID: "com.example.streamer", name: "Streamer", appURL: url),
            PlayerOption(bundleID: "com.example.music", name: "Music", appURL: url),
            PlayerOption(bundleID: "org.example.viewer", name: "Viewer", appURL: nil), // not installed
        ]
        #expect(PlayerChooserView.onlyMatch(of: options, search: "str")?.bundleID == "com.example.streamer")
        #expect(PlayerChooserView.onlyMatch(of: options, search: "m") == nil) // Streamer and Music
        #expect(PlayerChooserView.onlyMatch(of: options, search: "viewer") == nil) // can't be picked
        #expect(PlayerChooserView.onlyMatch(of: options, search: "xyz") == nil)
        #expect(PlayerChooserView.onlyMatch(of: options, search: "") == nil) // nothing typed: Return is Continue
        #expect(PlayerChooserView.onlyMatch(of: options, search: "  ") == nil)
    }

    @Test("tiles that share a name count as one for Return: the app first, then an added web app, then a suggested one")
    func returnPicksAmongSameName() {
        let url = URL(fileURLWithPath: "/Applications/Safari.app")
        let app = PlayerOption(bundleID: "com.example.streamer", name: "Streamer", appURL: url)
        var suggested = PlayerOption(bundleID: "com.example.webapp.streamer", name: "Streamer", appURL: nil)
        suggested.kind = .safariWebApp
        suggested.webAddress = "open.streamer.example"
        #expect(PlayerChooserView.onlyMatch(of: [app, suggested], search: "str")?.bundleID == app.bundleID)

        // Without the app, the suggestion is the one that can be picked.
        let missing = PlayerOption(bundleID: app.bundleID, name: "Streamer", appURL: nil)
        #expect(PlayerChooserView.onlyMatch(of: [missing, suggested], search: "streamer")?.bundleID == suggested.bundleID)

        // An app and an added web app of the same name: the app.
        let music = PlayerOption(bundleID: "com.example.music", name: "Acme Music", appURL: url)
        var added = PlayerOption(bundleID: "com.example.webapp.music", name: "Acme Music", appURL: url)
        added.kind = .safariWebApp
        #expect(PlayerChooserView.onlyMatch(of: [added, music], search: "acme music")?.bundleID == music.bundleID)

        // Different names still need a closer search.
        var yodel = PlayerOption(bundleID: "com.example.webapp.yt", name: "Yodel Music", appURL: url)
        yodel.kind = .safariWebApp
        #expect(PlayerChooserView.onlyMatch(of: [music, yodel], search: "music") == nil)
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
