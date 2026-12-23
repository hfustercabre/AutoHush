import AppKit
import ApplicationServices
import AutoHushKit

/// The panel from macOS 27.3 on, where the menu bar's item is gone: a Live
/// Activity stands for it in the menu bar, only while something plays (it
/// goes about 6 s after everything is paused), and opens the rows in
/// MenuBarAgent's own window. Without it, Control Center's Now Playing opens
/// the panel, paused apps included (measured on 27.3.1, 2026-12-23).
extension AccessibilityNowPlayingPanel {
    /// Whether Now Playing is a Live Activity on this Mac.
    package static var isLiveActivity: Bool {
        if #available(macOS 27.3, *) { true } else { false }
    }

    static let liveActivityIdentifier = "live-activity-pill-com.apple.MediaRemoteUIService"
    /// MenuBarAgent's window for the Live Activity it shows opened.
    private static let expandedIdentifier = "live-activity-expanded"
    private static let controlCenterIdentifier = "com.apple.menuextra.controlcenter"
    /// Control Center's Now Playing, among its controls.
    private static let moduleIdentifier = "module-NowPlaying"

    /// The Live Activity while it's in the menu bar, else Control Center's icon.
    static func liveActivityOpener() -> PanelOpener? {
        listedItem(liveActivityIdentifier).map(PanelOpener.menuBar) ?? controlCenterOpener()
    }

    static func controlCenterOpener() -> PanelOpener? {
        listedItem(controlCenterIdentifier).map(PanelOpener.controlCenter)
    }

    /// The window of the opened Live Activity; MenuBarAgent's others hold
    /// other apps' items, with all their windows, and are never read as rows.
    static func expandedWindows() -> [AXUIElement] {
        guard isLiveActivity, let agent = NSRunningApplication.running("com.apple.MenuBarAgent") else { return [] }
        return AXUIElement.application(agent.processIdentifier, timeout: ownTimeout)
            .elements(kAXWindowsAttribute, timeout: ownTimeout).filter { $0.string(kAXIdentifierAttribute) == expandedIdentifier }
    }

    /// Closes the opened Live Activity, waiting up to 2 s for its window to
    /// go; nothing when it's not open, which a press would do.
    static func closeLiveActivity(_ item: AXUIElement) {
        guard !expandedWindows().isEmpty else { return }
        _ = press(item)
        Polling.wait(seconds: 2, every: 0.05) { expandedWindows().isEmpty }
    }

    /// Opens Control Center (unless it's open), then its Now Playing, which
    /// lists every app's row; `nil`, Control Center closed again, when it
    /// has no Now Playing (the user can take it out) or shows no rows in 2 s.
    static func openInControlCenter(_ icon: AXUIElement) -> [ShownRow]? {
        if !isControlCenterOpen { _ = press(icon) }
        let module = Polling.wait(seconds: 2, every: 0.02, reading: Self.module, until: { $0 != nil })
        // Until its Now Playing has opened, its rows are the playing app's alone.
        if let module, press(module) {
            let rows = Polling.wait(seconds: 2, every: 0.02, reading: { Self.module() == nil ? Self.rows() : [] }, until: { !$0.isEmpty })
            if !rows.isEmpty { return rows }
        }
        closeControlCenter(icon)
        return nil
    }

    /// Closes Control Center: a press of its icon goes back from its Now
    /// Playing to its controls, and one more closes it.
    static func closeControlCenter(_ icon: AXUIElement) {
        closeByPresses(isOpen: { isControlCenterOpen }, showsControls: { module() != nil }, press: { _ = press(icon) })
    }

    /// `closeControlCenter`'s presses, two at most, each given `wait`
    /// seconds to show: never one more once it closed, which would open it.
    static func closeByPresses(waitingUpTo wait: Double = 2, isOpen: () -> Bool, showsControls: () -> Bool, press: () -> Void) {
        for _ in 0..<2 where isOpen() {
            let atControls = showsControls()
            press()
            Polling.wait(seconds: wait, every: 0.02, lookingFirst: false) { !isOpen() || (!atControls && showsControls()) }
        }
    }

    private static var isControlCenterOpen: Bool { !controlCenterWindows().isEmpty }

    /// Control Center's own panel, not the other windows it may show.
    private static func controlCenterWindows() -> [AXUIElement] {
        guard let center = NSRunningApplication.running("com.apple.controlcenter") else { return [] }
        return AXUIElement.application(center.processIdentifier, timeout: ownTimeout)
            .elements(kAXWindowsAttribute, timeout: ownTimeout).filter { $0.string(kAXSubroleAttribute) == kAXSystemDialogSubrole }
    }

    private static func module() -> AXUIElement? {
        controlCenterWindows().lazy.compactMap { descendant(of: $0, identified: moduleIdentifier) }.first
    }

    private static func press(_ element: AXUIElement) -> Bool {
        AXUIElementPerformAction(element, kAXPressAction as CFString) == .success
    }
}
