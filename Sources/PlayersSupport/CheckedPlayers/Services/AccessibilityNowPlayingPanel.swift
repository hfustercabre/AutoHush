import AppKit
import ApplicationServices
import AutoHushKit

/// The real panel: its menu bar item found in the windows of the app that
/// draws the menu bar's items (MenuBarAgent or Control Center, both tried on
/// every macOS), else by hit-testing along the menu bar; its rows read from
/// Control Center's windows (macOS 14's laid out as `flatRows` reads them).
/// From macOS 27.3, a Live Activity or Control Center's own Now Playing
/// instead (`AccessibilityNowPlayingPanel+ControlCenter`).
/// Player Check opens, reads and closes it with the same calls.
package struct AccessibilityNowPlayingPanel: NowPlayingPanel {
    /// A row as the open panel shows it, with its Play/Pause.
    package typealias ShownRow = (row: PanelRow, button: AXUIElement)

    /// How long a hit-tested point waits for an answer: macOS waits 6 s
    /// otherwise.
    static let timeout: Float = 0.25
    /// How long MenuBarAgent and Control Center, which draw the menu bar's
    /// items and the panel, get to answer each read.
    static let ownTimeout: Float = 1

    package init() {}

    /// From macOS 27.3, always: Control Center opens the panel whatever the
    /// menu bar shows.
    func isInMenuBar() -> Bool { Self.isLiveActivity || Self.item(hidden: NowPlayingSetting.isHidden) != nil }

    package func pressRow(_ pick: ([PanelRow]) -> PanelRow?) -> Bool? {
        // Hidden by the user: shown for this press only (the user, 2026-10-16),
        // looked for meanwhile only in the menu bar's own windows.
        if NowPlayingSetting.isHidden, Self.item(hidden: true) == nil {
            return NowPlayingSetting.whileShown(until: { Self.listedItem() != nil }) { Self.press(pick) } ?? nil
        }
        return Self.press(pick)
    }

    private static func press(_ pick: ([PanelRow]) -> PanelRow?) -> Bool? {
        guard let found = Self.opener(), let (opener, rows) = Self.open(found) else { return nil }
        defer { Self.close(opener) }
        guard let chosen = pick(rows.map(\.row)), let button = rows.first(where: { $0.row == chosen })?.button else { return false }
        return pressOwnButton(button)
    }

    /// Presses a row's Play/Pause in the open panel (`ShownRow.button`), only
    /// one of the apps that show it (`itemApps`): one another process vends
    /// is never pressed (`ElementOwner`; X-2 of 1.4.12's review). Whether it
    /// took. Player Check presses its rows with it too (X-2 of 1.4.13's review).
    package static func pressOwnButton(_ button: AXUIElement) -> Bool {
        let owners = itemApps.map { NSRunningApplication.running($0)?.processIdentifier }
        guard owners.contains(where: { !ElementOwner.keep([button], ownedBy: $0, pid: \.ownerPID).isEmpty }) else { return false }
        return AXUIElementPerformAction(button, kAXPressAction as CFString) == .success
    }

    /// What opens the panel now: the menu bar's Now Playing item, in the
    /// windows of the app that draws the menu bar's items, else hit-tested
    /// along it (hidden in System Settings, it's in neither: macOS removes
    /// it); from macOS 27.3, `liveActivityOpener()`.
    package static func opener() -> PanelOpener? {
        isLiveActivity ? liveActivityOpener() : (listedItem() ?? hitTestedItem()).map(PanelOpener.menuBar)
    }

    /// The menu bar's item, as `opener()` finds it; with Now Playing
    /// hidden in the menu bar (`NowPlayingSetting.isHidden`, a defaults
    /// read), only in the menu bar's own windows: macOS removes a hidden
    /// item, so the hit-test sweep (about 200 points in two apps, each up
    /// to `timeout`) would find nothing, and every press would wait for it.
    private static func item(hidden: Bool) -> AXUIElement? {
        item(hidden: hidden, listed: { listedItem() }, hitTested: hitTestedItem)
    }

    /// `item(hidden:)`'s rule, with the ways to find it given.
    static func item<Item>(hidden: Bool, listed: () -> Item?, hitTested: () -> Item?) -> Item? {
        hidden ? listed() : listed() ?? hitTested()
    }

    static let identifier = "com.apple.menuextra.now-playing"
    /// The apps that may draw the menu bar's items, tried in this order on
    /// every macOS: MenuBarAgent (macOS 27's, measured 2026-10-15), then
    /// Control Center.
    static let itemApps = ["com.apple.MenuBarAgent", "com.apple.controlcenter"]

    /// The item in its own window: the app that draws the menu bar's items
    /// keeps each in a window (MenuBarAgent does), named by its identifier
    /// there (its list of the menu bar's items doesn't name them), wherever
    /// it is and whatever covers it: a wide app's menus by the notch,
    /// another app's window over it. `package`, as `hitTestedItem()`: a
    /// probe outside the module reads both, to tell which one finds it.
    package static func listedItem(_ identifier: String = identifier) -> AXUIElement? {
        for id in itemApps {
            guard let app = NSRunningApplication.running(id) else { continue }
            // Each element waits macOS's default otherwise, not its app's.
            let element = AXUIElement.application(app.processIdentifier, timeout: ownTimeout)
            for window in element.elements(kAXWindowsAttribute, timeout: ownTimeout) {
                if let found = descendant(of: window, identified: identifier) { return found }
            }
            // Control Center on macOS 14 keeps its items in its extras menu
            // bar, not in windows (measured on 14.4, 2026-10-18).
            if let extras = element.element("AXExtrasMenuBar", timeout: ownTimeout),
               let found = extras.children(timeout: ownTimeout).first(where: { $0.string(kAXIdentifierAttribute) == identifier }) {
                return found
            }
        }
        return nil
    }

    /// `element` or the first in it, four levels down at most, named by `identifier`.
    static func descendant(of element: AXUIElement, identified identifier: String, depth: Int = 0) -> AXUIElement? {
        if element.string(kAXIdentifierAttribute) == identifier { return element }
        guard depth < 4 else { return nil }
        for child in element.children(timeout: ownTimeout) {
            if let found = descendant(of: child, identified: identifier, depth: depth + 1) { return found }
        }
        return nil
    }

    /// The item hit-tested along the primary display's menu bar (hit-test
    /// coordinates start at its top left; the main display, read off the
    /// main thread through CoreGraphics, which AppKit's screens aren't), in
    /// the apps that may draw it (`itemApps`) only, never in the front app
    /// (its menus) or another app (its item), which may not answer. Each
    /// point waits `timeout` at most, set on each app's element: set on the
    /// system-wide element, it would be every element's in this process
    /// while the sweep runs.
    package static func hitTestedItem() -> AXUIElement? {
        let apps = itemApps.compactMap { NSRunningApplication.running($0) }.map { AXUIElement.application($0.processIdentifier, timeout: timeout) }
        guard !apps.isEmpty else { return nil }
        let width = Float(CGDisplayBounds(CGMainDisplayID()).width)
        var x = width - 20
        while x > width / 3 {
            for app in apps {
                var hit: AXUIElement?
                if AXUIElementCopyElementAtPosition(app, x, 12, &hit) == .success, let hit,
                   hit.waiting(timeout).string(kAXIdentifierAttribute) == identifier {
                    return hit
                }
            }
            x -= 6
        }
        return nil
    }

    /// Opens the panel with `opener` and waits up to 2 s for its rows (0.5 s
    /// more for each other copy a Live Activity is pressed by); `nil` when it
    /// didn't open. A Live Activity that didn't (it goes once nothing
    /// plays) leaves it to Control Center: `opener` in the answer is the one
    /// that opened it, to close it with. It shows under the menu bar, and
    /// takes the keyboard while it's open.
    package static func open(_ opener: PanelOpener) -> (opener: PanelOpener, rows: [ShownRow])? {
        switch opener {
        case .controlCenter(let icon):
            return openInControlCenter(icon).map { (opener, $0) }
        case .menuBar(let item) where isLiveActivity:
            let opened = openLiveActivity(item)
            if let opened, !opened.rows.isEmpty { return (.menuBar(opened.opener), opened.rows) }
            closeLiveActivity(opened?.opener ?? item) // opened with no rows, or late
            return controlCenterOpener().flatMap(open)
        case .menuBar(let item):
            guard AXUIElementPerformAction(item, kAXPressAction as CFString) == .success else { return nil }
            return (opener, Polling.wait(seconds: 2, every: 0.05, lookingFirst: false, reading: Self.rows, until: { !$0.isEmpty }))
        }
    }

    /// The open panel's rows, with their Play/Pause; none while it's closed.
    package static func rows() -> [ShownRow] {
        let center = NSRunningApplication.running("com.apple.controlcenter")
        let windows = center.map {
            AXUIElement.application($0.processIdentifier, timeout: ownTimeout).elements(kAXWindowsAttribute, timeout: ownTimeout)
        } ?? []
        return rows(in: windows, liveActivity: expandedWindows(), words: panelWords,
                    children: { $0.children(timeout: ownTimeout) }, read: { $0.string($1) })
    }

    /// The same over any elements: the rows in Control Center's `windows`,
    /// then in the opened Live Activity's.
    static func rows<Element>(in windows: [Element], liveActivity: [Element], words: (play: Set<String>, pause: Set<String>),
                              children: (Element) -> [Element], read: (Element, String) -> String?) -> [(row: PanelRow, button: Element)] {
        var found: [(row: PanelRow, button: Element)] = []
        func walk(_ element: Element, _ depth: Int, inLiveActivity: Bool) {
            guard depth < 20 else { return }
            let parts = children(element)
            if let button = parts.first(where: { ["play.fill", "pause.fill"].contains(read($0, kAXIdentifierAttribute)) }) {
                let text = parts.compactMap { read($0, kAXValueAttribute) }.filter { !$0.isEmpty }.joined(separator: " ")
                found.append((PanelRow(text: text, playing: read(button, kAXIdentifierAttribute) == "pause.fill"), button))
                return
            }
            let flat = flatRows(in: parts, words: words, inLiveActivity: inLiveActivity, read: read)
            guard flat.isEmpty else {
                found += flat
                return
            }
            parts.forEach { walk($0, depth + 1, inLiveActivity: inLiveActivity) }
        }
        windows.forEach { walk($0, 0, inLiveActivity: false) }
        liveActivity.forEach { walk($0, 0, inLiveActivity: true) }
        return found
    }

    /// macOS 14's panel and the opened Live Activity: one group with every
    /// row's parts in a line (its text, its Play/Pause, its Next), the buttons
    /// named only by their description, in macOS's language (measured on 14.4
    /// and 27.3.1). The Live Activity's song and artist are two texts, said as
    /// Control Center says a row with no album ("Song, Artist – "); one app
    /// alone in it has them as one element's description, "Song, Artist", or
    /// "Song" with no artist (measured on 27.3.1, 2026-12-27; a song's own
    /// comma can't be told from theirs), read only `inLiveActivity`.
    ///
    /// Each attribute is read by `read`, `words` being the Play and Pause
    /// it's said in: tests stand in for both.
    static func flatRows<Element>(in children: [Element], words: (play: Set<String>, pause: Set<String>),
                                  inLiveActivity: Bool = false,
                                  read: (Element, String) -> String?) -> [(row: PanelRow, button: Element)] {
        var rows: [(row: PanelRow, button: Element)] = []
        var texts: [String] = [], pastButton = false
        for child in children {
            switch read(child, kAXRoleAttribute) {
            case kAXStaticTextRole:
                // The next row's: this one's button was neither (a live
                // stream's Stop), or couldn't be read.
                if pastButton { texts = [] }
                pastButton = false
                if let text = read(child, kAXValueAttribute), !text.isEmpty { texts.append(text) }
            case kAXUnknownRole where inLiveActivity:
                if pastButton { texts = [] }
                pastButton = false
                if let said = read(child, kAXDescriptionAttribute).map(PanelRows.withPlainCommas), !said.isEmpty {
                    texts.append(said.contains(", ") ? said + " – " : said)
                }
            case kAXButtonRole:
                pastButton = true
                guard !texts.isEmpty, let word = read(child, kAXDescriptionAttribute)?.lowercased() else { continue }
                let said = texts.count == 1 ? texts[0] : texts.joined(separator: ", ") + " – "
                // It says what a press does: Pause while the row plays.
                if words.pause.contains(word) { rows.append((PanelRow(text: said, playing: true), child)) }
                else if words.play.contains(word) { rows.append((PanelRow(text: said, playing: false), child)) }
                else { continue }
                texts = []
            default:
                break
            }
        }
        return rows
    }

    /// macOS's words for the panel's Play and Pause, in every language it
    /// has: Control Center's NowPlaying table and, from macOS 27.3, the Live
    /// Activity's, which differ in a few languages; English when neither can
    /// be read.
    static let panelWords: (play: Set<String>, pause: Set<String>) = {
        var words: (play: Set<String>, pause: Set<String>) = (["play"], ["pause"])
        let tables = [("/System/Library/CoreServices/ControlCenter.app/Contents/Resources/NowPlaying.loctable", "play", "pause"),
                      ("/System/Library/PrivateFrameworks/NowPlayingUI.framework/Resources/Localizable.loctable", "Play", "Pause")]
        for (path, playKey, pauseKey) in tables {
            guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
                  let table = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { continue }
            for strings in table.values.compactMap({ $0 as? [String: Any] }) {
                if let play = strings[playKey] as? String { words.play.insert(play.lowercased()) }
                if let pause = strings[pauseKey] as? String { words.pause.insert(pause.lowercased()) }
            }
        }
        return words
    }()

    /// Closes it, waiting up to 2 s for its rows to go (from macOS 27.3, up
    /// to 2 s for each press it takes).
    package static func close(_ opener: PanelOpener) {
        switch opener {
        case .controlCenter(let icon):
            closeControlCenter(icon)
            // Its Live Activity may have opened after all, once given up on
            // (with rows: another app's Live Activity is left alone).
            if !rows().isEmpty, let item = listedItem(liveActivityIdentifier) { closeLiveActivity(item) }
        case .menuBar(let item) where isLiveActivity:
            closeLiveActivity(item)
        case .menuBar(let item):
            _ = AXUIElementPerformAction(item, kAXPressAction as CFString)
            Polling.wait(seconds: 2, every: 0.05, until: { rows().isEmpty })
        }
    }
}
