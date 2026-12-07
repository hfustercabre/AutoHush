import Foundation
import AutoHushKit

/// The reads and the press that finding an app's Play/Pause item makes in
/// its menu bar (`MenuToggleFinder`): through Accessibility in the app
/// (`AXMenuTree`), a stand-in that counts them in tests. Calls block.
package protocol MenuTree: Sendable {
    /// An element of the tree: the menu bar, a menu bar item, a menu, an item.
    associatedtype Element
    /// The menu bar of the app running as `pid`; `nil` when it can't be read.
    func menuBar(of pid: pid_t) -> Element?
    /// Its children; none when they can't be read.
    func children(of element: Element) -> [Element]
    /// The key code of its shortcut; `nil` without one.
    func shortcutKey(of item: Element) -> Int?
    /// Its shortcut's modifiers (0 is ⌘ alone); `nil` when it doesn't say.
    func shortcutModifiers(of item: Element) -> Int?
    /// Its title, `nil` without one; thrown when the app didn't answer
    /// (busy, gone, or the item replaced).
    func title(of item: Element) throws(AXReadFailed) -> String?
    /// Whether it's enabled; `nil` when that can't be read.
    func isEnabled(_ item: Element) -> Bool?
    /// The process that vends it; `nil` when that can't be read.
    func pid(of element: Element) -> pid_t?
    /// Presses it; `false` when that wasn't possible.
    func press(_ item: Element) -> Bool
}
