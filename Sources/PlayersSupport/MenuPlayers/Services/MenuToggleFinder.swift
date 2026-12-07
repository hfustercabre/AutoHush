import Foundation
import AutoHushKit

/// Finds an app's Play/Pause item in its menu bar (`playbackMenu(in:tree:)`)
/// and remembers it, so each later read of its state reads only the item's
/// title and whether it's enabled: 2 calls, where a walk of the menu bar
/// made 84 (TIDAL) to 100 (Podcasts) a second (kit-players-3, 2026-12-03).
/// It walks the menu bar again when the remembered item can't be read (the
/// app replaced it: TIDAL rebuilds its whole menu bar whenever its state
/// changes), was found for another process (the app relaunched), or its title
/// is no longer Play or Pause. Not when the app doesn't answer in time: the
/// walk would wait as long again, holding the player's queue past
/// `PolledStateObserver.readAllowance`. That read finds nothing and forgets
/// the item, so the next walks: an item that fails so every time (the error
/// also stands for other messaging failures) isn't kept for good (the diff
/// review of the known small bugs, 2026-12-07). Pressing always looks the
/// item up afresh.
///
/// `@unchecked Sendable`: `remembered` is read and written only under
/// `lock`, and its tree is `Sendable`. An element is only read and pressed,
/// never changed (an `AXUIElement` is an immutable CoreFoundation object
/// whose calls may come from any thread).
package final class MenuToggleFinder<Tree: MenuTree>: @unchecked Sendable {
    private let tree: Tree
    private let lock = NSLock()
    /// The item the last walk found, and the process it belongs to.
    private var remembered: (pid: pid_t, toggle: Tree.Element)?

    package init(tree: Tree) {
        self.tree = tree
    }

    /// The Play/Pause item of the app running as `pid`; `nil` when the menu
    /// can't be found. `isPlayPause` tells whether a title is still Play or
    /// Pause in the app's words.
    package func toggle(pid: pid_t, isPlayPause: (String) -> Bool) -> MenuToggle? {
        if let toggle = lock.withLock({ remembered?.pid == pid ? remembered?.toggle : nil }) {
            switch read(remembered: toggle, isPlayPause: isPlayPause) {
            case .success(let read?): return read
            case .failure(.timedOut): // no walk now: the app doesn't answer
                lock.withLock { remembered = nil }
                return nil
            default: break
            }
        }
        guard let toggle = walk(pid: pid) else { return nil }
        return MenuToggle(title: (try? tree.title(of: toggle)) ?? "", isEnabled: tree.isEnabled(toggle))
    }

    /// The remembered item as it reads now; `nil` when its title is none or
    /// no longer Play or Pause, or whether it's enabled can't be read; a
    /// failure when its title can't be read.
    private func read(remembered toggle: Tree.Element, isPlayPause: (String) -> Bool) -> Result<MenuToggle?, MenuReadFailed> {
        Result { () throws(MenuReadFailed) -> MenuToggle? in
            guard let title = try tree.title(of: toggle), isPlayPause(title),
                  let isEnabled = tree.isEnabled(toggle)
            else { return nil }
            return MenuToggle(title: title, isEnabled: isEnabled)
        }
    }

    /// Presses the Play/Pause item, found afresh; `false` when that wasn't possible.
    package func pressToggle(pid: pid_t) -> Bool {
        guard let toggle = walk(pid: pid) else { return false }
        return tree.press(toggle)
    }

    /// Looks the item up through the whole menu bar, and remembers it (or
    /// that none was found). Only the app's own: one another process vends
    /// is never read or pressed (`ElementOwner`; X-2 of 1.4.12's review),
    /// so a remembered item is the app's too.
    private func walk(pid: pid_t) -> Tree.Element? {
        let found = tree.menuBar(of: pid).flatMap { Self.playbackMenu(in: $0, tree: tree)?.toggle }
        let toggle = ElementOwner.keep(found.map { [$0] } ?? [], ownedBy: pid, pid: tree.pid(of:)).first
        lock.withLock { remembered = toggle.map { (pid, $0) } }
        return toggle
    }

    /// The playback menu in an app's `menuBar`, as AutoHush finds it: the
    /// one whose items include ⌘← and ⌘→ (each saying its modifiers are ⌘
    /// alone), else one whose first item is on Space and whose items include
    /// ← and → under any modifiers; its menu bar item, and its first item.
    package static func playbackMenu(in menuBar: Tree.Element, tree: Tree) -> (barItem: Tree.Element, toggle: Tree.Element)? {
        let arrows = AccessibilityPlaybackMenu.arrows
        var onOtherArrows: (barItem: Tree.Element, toggle: Tree.Element)?
        for barItem in tree.children(of: menuBar) {
            guard let menu = tree.children(of: barItem).first else { continue }
            let items = tree.children(of: menu)
            guard let first = items.first else { continue }
            var withCommand: Set<Int> = [], anyModifiers: Set<Int> = []
            for item in items {
                guard let key = tree.shortcutKey(of: item) else { continue }
                anyModifiers.insert(key)
                // Modifiers 0 is ⌘ alone (kAXMenuItemModifierNone).
                if tree.shortcutModifiers(of: item) == 0 { withCommand.insert(key) }
            }
            if withCommand.isSuperset(of: arrows) { return (barItem, first) }
            if onOtherArrows == nil, anyModifiers.isSuperset(of: arrows),
               tree.shortcutKey(of: first) == AccessibilityPlaybackMenu.space {
                onOtherArrows = (barItem, first)
            }
        }
        return onOtherArrows
    }
}
