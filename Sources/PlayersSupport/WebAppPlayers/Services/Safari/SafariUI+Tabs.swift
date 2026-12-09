import AppKit
import ApplicationServices
import AutoHushKit

extension SafariUI {
    package func closeTab(_ tab: SafariTab) async {
        let closed = await Self.queue.run { () -> TabClosing in
            guard let app = Self.safariElement(), let front = Self.readFront(in: app), tab.isSame(as: front.tab) else {
                return .notInFront
            }
            let closeTab = Self.menuItem("CloseTab", in: app)
            guard let press = Self.closingPress(closeTabEnabled: closeTab?.value(kAXEnabledAttribute) as? Bool,
                                                otherTabs: front.bar.mayHoldOtherTabs) else {
                return front.bar == .unreadable ? .unreadable : .withheld
            }
            guard let item = press == .closeTab ? closeTab : Self.menuItem("CloseWindow", in: app) else { return .failed }
            // Read again right before the press, which acts on whatever is
            // in front then: the user may have gone to another window or tab
            // meanwhile (L1 of 1.4.3's diff review).
            guard Self.stillInFront(front, in: app) else { return .notInFront }
            return AXUIElementPerformAction(item, kAXPressAction as CFString) == .success ? .closed : .failed
        }
        switch closed {
        case .notInFront: logger.notice("The tab Add a Web App opened isn’t in front any more: left open")
        case .withheld: logger.notice("Safari’s Close Tab is off in a window of several tabs: the tab Add a Web App opened was left open")
        case .unreadable: logger.notice("Safari’s tab bar couldn’t be read: the window of the tab Add a Web App opened was left open")
        case .failed: logger.error("Safari’s Close Tab wasn’t found or didn’t take: the tab Add a Web App opened was left open")
        case .closed: break
        }
    }

    /// Whether `front` is still the tab in front: its window focused, its
    /// button (when it has one) still selected, or a window read without a
    /// tab bar still without one (a tab the user opened with ⌘T meanwhile
    /// would go with Close Window: D2 of the diff review). The tab bar's walk
    /// first, the focused window read last, so the press follows it at once
    /// (C-4 of 1.4.4's review).
    private static func stillInFront(_ front: FrontTab, in app: AXUIElement) -> Bool {
        if let button = front.button {
            guard (button.value(kAXValueAttribute) as? NSNumber)?.boolValue == true else { return false }
        } else {
            guard tabBar(in: front.window).bar == front.bar else { return false }
        }
        guard let window = app.element(kAXFocusedWindowAttribute, timeout: timeout) else { return false }
        return CFEqual(window, front.window)
    }

    /// A window's tab bar, as read: Safari puts its tab buttons right in a
    /// group, the buttons 2 to 5 levels under the window, so the group 1 to
    /// 4 (measured 2026-11-19: on macOS 27 an AXOpaqueProviderGroup, buttons
    /// at 2 in the Separate layout, 4 in Compact, a level more in full
    /// screen; on 14.4's Safari 17.4 an AXGroup, buttons at 2). Only the
    /// first such group's buttons count, never another selected tab button
    /// elsewhere in the window (C-4 of 1.4.3's review).
    enum TabBar: Equatable {
        /// None: a window of one tab, in Safari's Separate tab layout.
        case absent
        /// A read on the way failed (Safari busy): unknown.
        case unreadable
        /// Its tab buttons, as many.
        case tabs(Int)

        /// Whether the window may hold tabs besides the one in front: also
        /// when that's unknown (I2 of 1.4.3's diff review), so its window is
        /// never closed for it.
        var mayHoldOtherTabs: Bool {
            switch self {
            case .absent: false
            case .unreadable: true
            case .tabs(let count): count > 1
            }
        }
    }

    static func tabBar<Node: TabBarNode>(in window: Node) -> (bar: TabBar, buttons: [Node]) where Node.Child == Node {
        // A read Safari didn't answer makes it unreadable, whichever it was:
        // a role, a subrole or children (D3 of the diff review).
        var failed = false
        func search(_ element: Node, _ depth: Int) throws(AXReadFailed) -> [Node]? {
            let role = try element.readString(kAXRoleAttribute)
            guard role != "AXWebArea" else { return nil }
            let isCandidate = role.map(tabBarRoles.contains) ?? false
            // At the last level only a candidate's children are read (D1).
            guard depth > 0 || isCandidate else { return nil }
            let children = try element.readChildren(timeout: timeout)
            if isCandidate {
                var buttons: [Node] = []
                for child in children {
                    if try child.readString(kAXSubroleAttribute) == "AXTabButton" { buttons.append(child) }
                }
                if !buttons.isEmpty { return buttons }
            }
            guard depth > 0 else { return nil }
            for child in children {
                do {
                    if let found = try search(child, depth - 1) { return found }
                } catch {
                    failed = true
                }
            }
            return nil
        }
        do {
            if let buttons = try search(window, tabBarDepth) { return (.tabs(buttons.count), buttons) }
        } catch {
            failed = true
        }
        return (failed ? .unreadable : .absent, [])
    }

    /// How deep under the window the tab bar's group is looked for: one
    /// level more than measured (4, Compact in full screen).
    private static let tabBarDepth = 5

    /// The roles of the group holding the tab buttons, as measured.
    private static let tabBarRoles: Set<String> = ["AXOpaqueProviderGroup", "AXGroup"]

    /// What closes the tab in front: Close Tab, or Close Window when Safari
    /// disables Close Tab for a window's only tab (measured on macOS 27, in
    /// both tab layouts: Compact shows that tab's button, Separate none).
    /// Close Tab disabled in a window of several tabs (not that case: a
    /// pinned tab, say) closes nothing, never the window with the user's
    /// other tabs (C-3 of 1.4.3's review).
    enum ClosingPress: Equatable { case closeTab, closeWindow }

    static func closingPress(closeTabEnabled: Bool?, otherTabs: Bool) -> ClosingPress? {
        guard closeTabEnabled == false else { return .closeTab }
        return otherTabs ? nil : .closeWindow
    }


    private enum TabClosing { case notInFront, withheld, unreadable, failed, closed }
}

/// What `SafariUI.tabBar` reads of Safari's window: an element (`AXUIElement`),
/// or a test's tree, as Safari's own can't be made in a test (T-5 of
/// 2026-11-27's full check).
protocol TabBarNode {
    /// Its children's type: its own.
    associatedtype Child: TabBarNode
    func readString(_ attribute: String) throws(AXReadFailed) -> String?
    func readChildren(timeout: Float) throws(AXReadFailed) -> [Child]
}

extension AXUIElement: TabBarNode {}
