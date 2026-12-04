import AppKit
import ApplicationServices
import AutoHushKit

/// The real menu, through the Accessibility API.
///
/// The menu's title is translated, so it's found by its shortcuts instead:
/// it's the menu whose items include ⌘← and ⌘→ (Previous and Next), and its
/// first item is Play or Pause. Measured: TIDAL's Playback menu and Apple
/// Podcasts' Controls menu. Else, as Player Check finds it, one whose first
/// item is on Space and whose items include ← and → under other modifiers
/// (Deezer's Play menu: Space, ⇧← and ⇧→).
package struct AccessibilityPlaybackMenu: PlaybackMenu {
    /// How long to wait for the app to answer each read (its menu bar, each
    /// menu and item), so a stuck app can't hold AutoHush up.
    package static let timeout: Float = 0.5

    package init() {}

    package func isTrusted(prompt: Bool) -> Bool {
        AccessibilityPermission.isTrusted(prompt: prompt)
    }

    /// Finds the item for both, through Accessibility, and remembers it
    /// between reads: one per menu (each `MenuPlayer` has its own). Player
    /// Check makes a new menu for each read, so it walks the menu bar every
    /// time.
    private let finder = MenuToggleFinder(tree: AXMenuTree())

    package func toggle(pid: pid_t, isPlayPause: (String) -> Bool) -> MenuToggle? {
        finder.toggle(pid: pid, isPlayPause: isPlayPause)
    }

    package func pressToggle(pid: pid_t) -> Bool {
        finder.pressToggle(pid: pid)
    }

    /// The menu bar of the app running as `pid`, read waiting `timeout`.
    package static func menuBar(of pid: pid_t) -> AXUIElement? {
        AXUIElement.application(pid, timeout: timeout).element(kAXMenuBarAttribute, timeout: timeout)
    }

    /// The playback menu in an app's `menuBar`, as AutoHush finds it
    /// (`MenuToggleFinder.playbackMenu(in:tree:)`): its menu bar item, and
    /// its first item. Player Check finds an app's menu with this, so a
    /// check keeps only a menu AutoHush finds. Each element read waits
    /// `timeout`.
    package static func playbackMenu(in menuBar: AXUIElement) -> (barItem: AXUIElement, toggle: AXUIElement)? {
        MenuToggleFinder.playbackMenu(in: menuBar, tree: AXMenuTree())
    }

    /// ← and → (Previous and Next), and Space, by their key codes.
    package static let arrows: Set<Int> = [123, 124]
    static let space = 49
}
