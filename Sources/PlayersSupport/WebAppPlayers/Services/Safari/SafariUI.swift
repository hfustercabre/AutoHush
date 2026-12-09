import AppKit
import ApplicationServices
import AutoHushKit

/// Safari, driven through Accessibility. Its menu items and the dialog's
/// fields and buttons are found by their identifiers, the same in every
/// language (measured on macOS 27): `AddToDock` (Safari 17.4 on macOS 14.4:
/// `generateWebAppForCurrentPage:`), `CloseTab`,
/// `AddToDockFormNameTextField`, `AddToDockFormURLTextField`,
/// `AddToDockFormAddButton`, `AddToDockFormCancelButton`.
package struct SafariUI: SafariDriving {
    package static let bundleID = "com.apple.Safari"
    /// The page gets at least this long, so the menu reflects the new tab.
    static let settleTime: TimeInterval = 1.5
    static let pageTimeout: TimeInterval = 30
    /// A heavy page can keep Safari from showing the dialog for several
    /// seconds (a first try on Deezer gave up after 5).
    static let dialogTimeout: TimeInterval = 15
    /// How long a dialog that may still come after a cancel is looked for
    /// (`cancelLateDialog`).
    static let lateDialogWait: TimeInterval = 1
    /// The same after `dialogTimeout`: the dialog late already, a while longer.
    static let lateDialogAfterTimeoutWait: TimeInterval = 5
    /// While the dialog is open, how often it's looked at: still there, or
    /// closed by the user.
    static let dialogCheckInterval: TimeInterval = 0.3
    static let timeout: Float = 1
    /// How far up from the focused field the dialog is looked for.
    static let parentDepth = 30
    /// Accessibility calls block: they run here, one at a time, as the
    /// players' do.
    static let queue = DispatchQueue(label: "AutoHush.SafariUI", qos: .userInitiated)
    let logger = AutoHushLogger(category: "WebAppPlayer")

    init() {}

    package func isTrusted(prompt: Bool) async -> Bool {
        await Self.queue.run { AccessibilityPermission.isTrusted(prompt: prompt) }
    }

    package func open(_ url: URL) async -> Bool {
        guard let safari = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleID) else { return false }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        do {
            _ = try await NSWorkspace.shared.open([url], withApplicationAt: safari, configuration: configuration)
            return true
        } catch {
            return false
        }
    }

    package func waitForPage() async -> SafariTab? {
        try? await Task.sleep(for: .seconds(Self.settleTime))
        // On a clock the Mac's time setting doesn't move (R2 of the
        // 2026-12-09 fixes' diff review).
        let deadline = ContinuousClock.now + .seconds(Self.pageTimeout)
        while ContinuousClock.now < deadline, !Task.isCancelled {
            let tab = await Self.queue.run { () -> SafariTab? in
                guard let app = Self.safariElement(), Self.pageLoaded(in: app),
                      let item = Self.addToDockItem(in: app), item.value(kAXEnabledAttribute) as? Bool == true,
                      let tab = Self.frontTab(in: app)
                else { return nil }
                return tab
            }
            if let tab { return tab }
            try? await Task.sleep(for: .milliseconds(300))
        }
        return nil
    }

    package func frontTab() async -> SafariTab? {
        await Self.queue.run {
            guard let app = Self.safariElement() else { return nil }
            return Self.frontTab(in: app)
        }
    }

    package func frontPageURL() async -> URL? {
        await Self.queue.run {
            guard let app = Self.safariElement(), let page = Self.frontPage(in: app) else { return nil }
            return page.value(kAXURLAttribute) as? URL
        }
    }

    // MARK: - Accessibility

    // Every element read here waits `timeout` (macOS's 6 s otherwise): each
    // one is given it as it's found.

    static func safariElement() -> AXUIElement? {
        guard let safari = NSRunningApplication.running(bundleID) else { return nil }
        return AXUIElement.application(safari.processIdentifier, timeout: timeout)
    }

    /// The front window's page has loaded (Safari's browser view says so in
    /// its identifier, e.g. "BrowserView?IsPageLoaded=true&…").
    private static func pageLoaded(in app: AXUIElement) -> Bool {
        guard let window = app.element(kAXFocusedWindowAttribute, timeout: timeout) else { return false }
        return first(in: window, depth: 6) { $0.string("AXIdentifier")?.contains("IsPageLoaded=true") == true } != nil
    }

    /// The page in the front window's tab: the same element for as long as
    /// that tab shows that page.
    private static func frontPage(in app: AXUIElement) -> AXUIElement? {
        guard let window = app.element(kAXFocusedWindowAttribute, timeout: timeout) else { return nil }
        return first(in: window, depth: 8) { $0.string(kAXRoleAttribute) == "AXWebArea" }
    }

    /// The front window's tab (`SafariTab`): the window, its selected tab
    /// button and its page. A page loading in the tab keeps the window and
    /// the button, its page becoming another element (measured on macOS 27
    /// and on 14.4's Safari 17.4, 2026-11-18). The button is read from the
    /// window's tab bar (`tabBar`); its page isn't walked for it. A window of
    /// one tab shows no button (Separate tab layout; Compact shows one): its
    /// page tells it (the diff review's R1), and still does once a second tab
    /// adds the tab bar (C-1 of 1.4.3's review; both measured on macOS 27,
    /// 2026-11-19).
    private static func frontTab(in app: AXUIElement) -> SafariTab? { readFront(in: app)?.tab }

    /// The front window's tab as read, with what `closeTab` needs of it.
    struct FrontTab {
        let tab: SafariTab
        let window: AXUIElement
        let button: AXUIElement?
        let bar: TabBar
    }

    static func readFront(in app: AXUIElement) -> FrontTab? {
        guard let window = app.element(kAXFocusedWindowAttribute, timeout: timeout) else { return nil }
        let (bar, buttons) = tabBar(in: window)
        let button = buttons.first { ($0.value(kAXValueAttribute) as? NSNumber)?.boolValue == true }
        let tab = SafariTab(window: AnyHashable(window), button: button.map { AnyHashable($0) },
                            page: frontPage(in: app).map { AnyHashable($0) })
        return FrontTab(tab: tab, window: window, button: button, bar: bar)
    }

    static func menuItem(_ identifier: String, in app: AXUIElement) -> AXUIElement? {
        guard let bar = app.element(kAXMenuBarAttribute, timeout: timeout) else { return nil }
        for menu in bar.children(timeout: timeout).flatMap({ $0.children(timeout: timeout) }) {
            if let item = menu.children(timeout: timeout).first(where: { $0.string("AXIdentifier") == identifier }) {
                return item
            }
        }
        return nil
    }

    /// An element of the dialog, by identifier: in the front window's sheet,
    /// else around the focused field, else in any window's sheet (the user
    /// may have gone to another Safari window, or another app, meanwhile).
    static func find(_ identifier: String, in app: AXUIElement) -> AXUIElement? {
        let matches: (AXUIElement) -> Bool = { $0.string("AXIdentifier") == identifier }
        var roots: [AXUIElement] = []
        if let window = app.element(kAXFocusedWindowAttribute, timeout: timeout) { roots.append(window) }
        if let focused = app.element(kAXFocusedUIElementAttribute, timeout: timeout) {
            var node = focused
            for _ in 0..<parentDepth {
                guard let parent = node.element(kAXParentAttribute, timeout: timeout) else { break }
                if parent.string(kAXRoleAttribute) == "AXSheet" { roots.append(parent) }
                node = parent
            }
        }
        for root in roots + app.elements(kAXWindowsAttribute, timeout: timeout) {
            for sheet in [root] + root.children(timeout: timeout) where sheet.string(kAXRoleAttribute) == "AXSheet" {
                if let found = first(in: sheet, depth: 4, where: matches) { return found }
            }
        }
        return nil
    }

    private static func first(in element: AXUIElement, depth: Int, skipping skippedRole: String? = nil,
                              where matches: (AXUIElement) -> Bool) -> AXUIElement? {
        if matches(element) { return element }
        guard depth > 0 else { return nil }
        if let skippedRole, element.string(kAXRoleAttribute) == skippedRole { return nil }
        for child in element.children(timeout: timeout) {
            if let found = first(in: child, depth: depth - 1, skipping: skippedRole, where: matches) { return found }
        }
        return nil
    }
}