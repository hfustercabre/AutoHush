import AppKit
import Testing
@testable import AutoHushApp
import AutoHushKit
import AutoHushTestSupport

/// The logs window keeps its place under a name of its own, which AppKit
/// gives one window at a time: tests run at once, each with its own,
/// removed after.
@Suite("LogsWindowController", .application, .waitsTimeLimit)
@MainActor
final class LogsWindowControllerTests {
    private let frameName = "LogsWindowControllerTests-\(UUID().uuidString)"

    deinit {
        UserDefaults.standard.removeObject(forKey: "NSWindow Frame \(frameName)")
    }

    private func makeLogs(_ source: LogsModelTests.FakeLog = LogsModelTests.FakeLog()) -> LogsWindowController {
        LogsWindowController(model: LogsModel(source: source), frameName: frameName)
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

    @Test("the logs window's keys are watched from when it shows, and no longer once it closes (D-5 of the 2026-12-02 check)")
    func logsWindowKeysWatchedWhileOpen() async throws {
        let logs = makeLogs()
        let attachment = try #require(logs.keysAttachment)
        #expect(!attachment.isWatching) // not before it shows
        logs.show()
        #expect(attachment.isWatching)
        logs.close()
        // Not watched once closed: a monitor left would take keys from every window.
        await TestWait.until { !attachment.isWatching }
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
        #expect(press(119)) // End: the newest, by SwiftUI's scroll, a moment later
        // Its end read each time: the list's height changes as rows
        // scrolled to are measured (the old-macOS round, 2026-11-10).
        func fromEnd() -> CGFloat { abs(fromTop() - (document.frame.height - scroll.contentView.bounds.height)) }
        await TestWait.until(otherwise: { "at \(fromTop()), \(fromEnd()) from the end, \(bottom) before" }) {
            fromEnd() <= 1 && logs.model.follower.looks == nil
        }
        #expect(!press(0)) // a letter: the search's
        #expect(!logs.scrollEntries(keyCode: 115, flags: [], windowNumber: window.windowNumber + 1)) // another window's
        #expect(!logs.scrollEntries(keyCode: 115, flags: .command, windowNumber: window.windowNumber)) // ⌘Home: not its
        // While an input method composes in the search, its keys are its own (app-controllers-2).
        let editor = ComposingEditor(frame: NSRect(x: 0, y: 0, width: 100, height: 20))
        window.contentView?.addSubview(editor)
        defer { editor.removeFromSuperview() }
        #expect(window.makeFirstResponder(editor))
        #expect(!press(115)) // Home: the input method's
        #expect(fromEnd() <= 1) // still at the newest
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

    @Test("in the logs window, a click on an entry's text lets go of the keys' highlight, so Space or Return presses nothing the user isn't looking at (C-3 of 1.4.19's review; on macOS 14 the click gives the text the field editor)")
    func clickOnEntryTextLetsGo() async throws {
        let log = LogsModelTests.FakeLog()
        log.entries = [LogEntry(date: Date().addingTimeInterval(60), level: .notice, category: "PlayerSession", message: "Line")]
        let logs = makeLogs(log)
        defer { logs.close() }
        logs.fullKeyboardAccess = { false }
        logs.keys.highlight.followsPointer = false
        logs.show()
        let window = try #require(logs.window)
        let highlight = logs.keys.highlight
        await TestWait.until { highlight.rows.joined().count >= 3 && !highlight.controls.values.contains { $0.frame == .zero } }
        window.makeFirstResponder(nil)
        #expect(logs.handleKey(48, flags: [], windowNumber: window.windowNumber)) // Tab: a control lit
        #expect(highlight.highlighted != nil)
        let text = NSTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 20))
        text.isEditable = false
        try #require(window.contentView).addSubview(text)
        defer { text.removeFromSuperview() }
        logs.currentEvent = { .leftMouseDown } // the click on the entry
        #expect(window.makeFirstResponder(text))
        #expect(highlight.highlighted == nil)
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

    @Test("following new entries, the window scrolled up, closed and opened again with nothing new logged, opens at the newest entry (L-1 of 1.4.18's review)")
    func logsWindowReopensAtNewest() async throws {
        let log = LogsModelTests.FakeLog()
        let start = Date().addingTimeInterval(60)
        log.entries = (0..<100).map {
            LogEntry(date: start.addingTimeInterval(Double($0)), level: .notice, category: "PlayerSession", message: "Line \($0)")
        }
        let logs = LogsWindowController(model: LogsModel(source: log, launch: .distantPast), frameName: frameName)
        defer { logs.close() }
        logs.show()
        await TestWait.until { logs.model.shown.count == 100 }
        var window = try #require(logs.window)
        var scroll = try #require(logsEntries(window))
        await TestWait.until { scrolled(scroll).end > 0 && abs(scrolled(scroll).fromTop - scrolled(scroll).end) <= 1 }
        // Up to the top with the scroll wheel, as the user would: through
        // SwiftUI, which a move of the clip view alone doesn't tell on
        // macOS 14; again while it isn't there (a busy runner).
        let wheel = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1,
                                         wheel1: 100_000, wheel2: 0, wheel3: 0).flatMap(NSEvent.init(cgEvent:)))
        await TestWait.until {
            if scrolled(scroll).fromTop < 1 { return true }
            scroll.scrollWheel(with: wheel)
            return false
        }
        #expect(logs.model.followsNewEntries)
        logs.close()
        await TestWait.until { logs.window?.isVisible != true }
        logs.show()
        await TestWait.until { logs.window?.isVisible == true && !logs.model.isLoading }
        window = try #require(logs.window)
        scroll = try #require(logsEntries(window))
        await TestWait.until { abs(scrolled(scroll).fromTop - scrolled(scroll).end) <= 1 }
        #expect(abs(scrolled(scroll).fromTop - scrolled(scroll).end) <= 1)
    }

    /// macOS 14 isn't told of a move AppKit makes, and scrolls by a call,
    /// not by a position set again.
    @available(macOS 15, *)
    @Test("the entries moved up by nobody just after a new one showed: the same scroll to the end, asked again with nothing else changing, takes them back (CI's macOS 15, 2026-12-25)")
    func scrollAskedAgainScrolls() async throws {
        let log = LogsModelTests.FakeLog()
        let start = Date().addingTimeInterval(60)
        // All as tall: none measured late changes their height.
        let lines = (0...100).map { LogEntry(date: start.addingTimeInterval(Double($0)), level: .notice, category: "PlayerSession", message: "Line \($0)") }
        log.entries = Array(lines.dropLast())
        // Its looks, once `held`, wait while the end shows, and are slow
        // until then: a scroll that lands late on a busy Mac finds some left.
        final class Looks { var held = false; weak var follower: NewestFollower? }
        let looks = Looks()
        let follower = NewestFollower {
            try? await Task.sleep(for: looks.held ? .seconds(1) : .milliseconds(20))
            while looks.held, looks.follower?.wantsEnd == false, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(5)) }
        }
        looks.follower = follower
        let logs = LogsWindowController(model: LogsModel(source: log, launch: .distantPast, follower: follower), frameName: frameName)
        defer { logs.close() }
        logs.show()
        await TestWait.until { logs.model.shown.count == 100 }
        let window = try #require(logs.window)
        let scroll = try #require(logsEntries(window))
        func atEnd() -> Bool { scrolled(scroll).end > 0 && abs(scrolled(scroll).fromTop - scrolled(scroll).end) <= 1 }
        await TestWait.until { atEnd() && follower.looks == nil }
        looks.held = true
        log.log(lines[100])
        await TestWait.until { logs.model.shown.count == 101 && follower.looks != nil && !follower.wantsEnd && atEnd() }
        // No event says it, as when SwiftUI moves them itself.
        let visible = scroll.contentView.documentVisibleRect
        let up = (scroll.documentView?.isFlipped ?? true) ? -300.0 : 300.0
        scroll.contentView.scroll(to: NSPoint(x: visible.minX, y: visible.minY + up))
        scroll.reflectScrolledClipView(scroll.contentView)
        #expect(!atEnd())
        await TestWait.until { atEnd() }
        #expect(atEnd())
    }

    @Test("the user's scroll, by the wheel, the scroller or the keys, lets go of the end the entries are taken to; another window's doesn't", arguments: ["wheel", "scroller", "key", "other"])
    func userScrollLetsGo(_ kind: String) async throws {
        let log = LogsModelTests.FakeLog()
        log.entries = wrappingLines(100, from: Date().addingTimeInterval(60))
        // Its looks never end by themselves.
        let follower = NewestFollower { try? await Task.sleep(for: .seconds(600)) }
        let logs = LogsWindowController(model: LogsModel(source: log, launch: .distantPast, follower: follower), frameName: frameName)
        defer { logs.close() }
        logs.show()
        await TestWait.until { logs.model.shown.count == 100 }
        let window = try #require(logs.window)
        let scroll = try #require(logsEntries(window))
        await TestWait.until { scrolled(scroll).end > 0 && scrolled(scroll).fromTop > 0 && follower.looks != nil }
        switch kind {
        case "wheel":
            let wheel = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1,
                                             wheel1: 200, wheel2: 0, wheel3: 0).flatMap(NSEvent.init(cgEvent:)))
            await TestWait.until {
                if follower.looks == nil { return true }
                scroll.scrollWheel(with: wheel)
                return false
            }
        case "scroller":
            NotificationCenter.default.post(name: NSScrollView.didLiveScrollNotification, object: scroll)
            #expect(follower.looks == nil)
        case "key":
            #expect(logs.scrollEntries(keyCode: 119, flags: [], windowNumber: window.windowNumber)) // End: where they go anyway
            #expect(follower.looks != nil)
            // Let go of before the entries move: SwiftUI may tell the move
            // within it, and the rows measured then would take them back
            // (L-1 of 1.4.23's review).
            let clip = scroll.contentView
            clip.postsBoundsChangedNotifications = true
            var moves = 0
            let moved = NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: clip, queue: nil) { _ in
                MainActor.assumeIsolated {
                    moves += 1
                    #expect(follower.looks == nil && !follower.wantsEnd, "still taken to the newest as the key moves them")
                }
            }
            defer { NotificationCenter.default.removeObserver(moved) }
            #expect(logs.scrollEntries(keyCode: 116, flags: [], windowNumber: window.windowNumber)) // Page Up
            #expect(moves > 0)
            #expect(follower.looks == nil && !follower.wantsEnd)
        default:
            NotificationCenter.default.post(name: NSScrollView.didLiveScrollNotification, object: NSScrollView(frame: .zero))
            #expect(follower.looks != nil)
        }
        logs.close()
        #expect(follower.looks == nil)
    }

    @Test("End from the top, past rows never measured, shows the newest entry, not an empty list; also not following (1.4.23's live check)", arguments: [true, false])
    func endShowsNewest(following: Bool) async throws {
        let log = LogsModelTests.FakeLog()
        // As the live check, the last 24 hours chosen in the open window:
        // 300 lines come at once, only the rows near the end measured.
        let start = Date().addingTimeInterval(-300 * 60)
        log.entries = (0..<300).map {
            LogEntry(date: start.addingTimeInterval(Double($0) * 60), level: .info, category: "PlayerSession",
                     message: "Line \($0) " + String(repeating: "wraps in the window ", count: $0 % 9 * 4))
        }
        let logs = LogsWindowController(model: LogsModel(source: log, launch: Date()), frameName: frameName)
        defer { logs.close() }
        logs.show()
        await TestWait.until { logs.window?.isVisible == true && !logs.model.isLoading }
        logs.model.range = .last24Hours
        await TestWait.until { logs.model.shown.count == 300 }
        let window = try #require(logs.window)
        let scroll = try #require(logsEntries(window))
        let document = try #require(scroll.documentView)
        /// The entries' texts in view, by the views that let them be selected.
        func texts() -> [NSRect] {
            func walk(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(walk) }
            return walk(document).filter { String(describing: type(of: $0)).contains("TextInteraction") }
                .map { $0.convert($0.bounds, to: document) }.filter { $0.intersects(scroll.contentView.documentVisibleRect) }
        }
        func atEnd() -> Bool { scrolled(scroll).end > 0 && abs(scrolled(scroll).fromTop - scrolled(scroll).end) <= 1 }
        await TestWait.until { atEnd() && logs.model.follower.looks == nil }
        guard !texts().isEmpty else { // an earlier macOS's texts may have other views: nothing to tell by
            if #available(macOS 27, *) { Issue.record("no texts in view as it opened") }
            return
        }
        logs.model.followsNewEntries = following
        // To the top, a page down and back: the rows there measured, those
        // between not.
        for key: UInt16 in [115, 121, 115] {
            #expect(logs.scrollEntries(keyCode: key, flags: [], windowNumber: window.windowNumber))
            try await Task.sleep(for: .milliseconds(200))
        }
        await TestWait.until { scrolled(scroll).fromTop == 0 && !texts().isEmpty }
        #expect(logs.scrollEntries(keyCode: 119, flags: [], windowNumber: window.windowNumber)) // End
        await TestWait.until(otherwise: { "\(texts().count) texts in view, \(scrolled(scroll))" }) {
            atEnd() && logs.model.follower.looks == nil
                && texts().contains { (document.isFlipped ? document.bounds.maxY - $0.maxY : $0.minY) < 60 }
        }
    }

    @Test("↓ on entries already at their end scrolls nothing and goes on to the next control: they're still taken to the newest (1.4.23's review)")
    func arrowAtTheEndLetsNothingGo() async throws {
        let log = LogsModelTests.FakeLog() // one line: both ends show
        log.entries = [LogEntry(date: Date().addingTimeInterval(60), level: .notice, category: "PlayerSession", message: "Line")]
        // Its looks never end by themselves.
        let follower = NewestFollower { try? await Task.sleep(for: .seconds(600)) }
        let logs = LogsWindowController(model: LogsModel(source: log, launch: .distantPast, follower: follower), frameName: frameName)
        defer { logs.close() }
        logs.fullKeyboardAccess = { false }
        logs.keys.highlight.followsPointer = false
        logs.show()
        let window = try #require(logs.window)
        let highlight = logs.keys.highlight
        await TestWait.until {
            highlight.rows.joined().count == 6 && !highlight.controls.values.contains { $0.frame == .zero } && follower.looks != nil
        }
        window.makeFirstResponder(nil)
        let order = Array(highlight.rows.joined())
        for _ in 0..<3 { #expect(logs.handleKey(48, flags: [], windowNumber: window.windowNumber)) } // Tab, to the entries
        try #require(highlight.highlighted == order[2])
        #expect(logs.handleKey(125, flags: [], windowNumber: window.windowNumber)) // ↓
        #expect(highlight.highlighted == order[3])
        #expect(follower.looks != nil)
    }

    /// `count` lines a second apart from `start`, of many lengths: the
    /// longer wrap in the window, so rows measured late change the height.
    private func wrappingLines(_ count: Int, from start: Date) -> [LogEntry] {
        (0..<count).map {
            LogEntry(date: start.addingTimeInterval(Double($0)), level: .notice, category: "PlayerSession",
                     message: "Line \($0) " + String(repeating: "wraps in the window ", count: $0 % 9 * 3))
        }
    }

    @Test("following new entries, the window opens at the newest entry when lines wrap (on macOS 14 it stayed well above it)")
    func logsWindowOpensAtNewestWhenLinesWrap() async throws {
        let log = LogsModelTests.FakeLog()
        log.entries = wrappingLines(150, from: Date().addingTimeInterval(60))
        let logs = LogsWindowController(model: LogsModel(source: log, launch: .distantPast), frameName: frameName)
        defer { logs.close() }
        logs.show()
        await TestWait.until { logs.model.shown.count == 150 }
        let window = try #require(logs.window)
        let scroll = try #require(logsEntries(window))
        await TestWait.until(otherwise: { "at \(scrolled(scroll).fromTop) of \(scrolled(scroll).end)" }) {
            scrolled(scroll).end > 0 && abs(scrolled(scroll).fromTop - scrolled(scroll).end) <= 1
        }
        // Still there once the rows are measured: the end unchanged for half
        // a second (reached at once, it could still be pulled above it).
        var end = scrolled(scroll).end
        for _ in 0..<10 {
            try await Task.sleep(for: .milliseconds(500))
            if scrolled(scroll).end == end { break }
            end = scrolled(scroll).end
        }
        #expect(abs(scrolled(scroll).fromTop - scrolled(scroll).end) <= 1,
                "at \(scrolled(scroll).fromTop) of \(scrolled(scroll).end)")
    }
}
