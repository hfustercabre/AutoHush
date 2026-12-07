import Foundation
@testable import AutoHushKit
@testable import MenuPlayers

/// Stands in for apps' menu bars, logging every read and press. Its
/// elements are numbers; one made invalid (its menu bar rebuilt) fails each
/// read, as Accessibility does for a replaced element; an app that doesn't
/// answer fails each read of its elements as timed out.
final class CountingMenuTree: MenuTree, @unchecked Sendable {
    enum Call: Equatable {
        case menuBar(pid_t), children(Int), key(Int), modifiers(Int), title(Int), enabled(Int), press(Int)
    }

    /// An item of a menu: its title, and its shortcut's key and modifiers.
    struct Item {
        var title: String
        var key: Int?
        var modifiers: Int?
        init(_ title: String, key: Int? = nil, modifiers: Int? = nil) {
            self.title = title
            self.key = key
            self.modifiers = modifiers
        }
    }

    private struct Node {
        var children: [Int] = []
        var item: Item?
        var enabled: Bool? = true
    }

    // Read and written only under `lock`.
    private let lock = NSLock()
    private var nodes: [Int: Node] = [:]
    private var invalid: Set<Int> = []
    private var bars: [pid_t: Int] = [:]
    /// Each element's process, where it isn't its menu bar's app's.
    private var owners: [Int: pid_t] = [:]
    /// The apps that don't answer (busy, hung).
    private var silent: Set<pid_t> = []
    private var _calls: [Call] = []

    var calls: [Call] { lock.withLock { _calls } }
    func clearCalls() { lock.withLock { _calls = [] } }

    /// Gives the app running as `pid` a menu bar of `menus` (each a menu's
    /// items, in order), the one it had made invalid; each menu's items, as
    /// elements.
    @discardableResult
    func setMenuBar(pid: pid_t, _ menus: [[Item]]) -> [[Int]] {
        lock.withLock {
            if let old = bars[pid] { invalidate(old) }
            let bar = add(Node())
            bars[pid] = bar
            return menus.map { items in
                let ids = items.map { add(Node(item: $0)) }
                let menu = add(Node(children: ids))
                let barItem = add(Node(children: [menu]))
                nodes[bar]?.children.append(barItem)
                return ids
            }
        }
    }

    /// Takes the app's menu bar away (it doesn't answer, or has none), its
    /// elements made invalid.
    func removeMenuBar(pid: pid_t) {
        lock.withLock { if let old = bars.removeValue(forKey: pid) { invalidate(old) } }
    }

    /// Makes the app running as `pid` stop answering, or answer again.
    func setAnswering(_ answering: Bool, pid: pid_t) {
        lock.withLock { if answering { silent.remove(pid) } else { silent.insert(pid) } }
    }

    /// Makes `element` one that process `pid` vends (a remote view).
    func setOwner(_ pid: pid_t, of element: Int) { lock.withLock { owners[element] = pid } }

    func setTitle(_ title: String, of item: Int) { lock.withLock { nodes[item]?.item?.title = title } }
    func setEnabled(_ enabled: Bool?, of item: Int) { lock.withLock { nodes[item]?.enabled = enabled } }

    private func add(_ node: Node) -> Int {
        let id = nodes.count
        nodes[id] = node
        return id
    }

    private func invalidate(_ id: Int) {
        invalid.insert(id)
        nodes[id]?.children.forEach(invalidate)
    }

    /// The node, logging the call; `nil` when it's invalid or its app doesn't answer.
    private func read(_ call: Call, _ id: Int) -> Node? {
        lock.withLock {
            _calls.append(call)
            return invalid.contains(id) || isSilent(id) ? nil : nodes[id]
        }
    }

    /// Whether `element`'s app doesn't answer. Called under `lock`.
    private func isSilent(_ element: Int) -> Bool {
        bars.contains { silent.contains($0.key) && Self.holds($0.value, element, in: nodes) }
    }

    func menuBar(of pid: pid_t) -> Int? {
        lock.withLock {
            _calls.append(.menuBar(pid))
            return silent.contains(pid) ? nil : bars[pid]
        }
    }

    func children(of element: Int) -> [Int] { read(.children(element), element)?.children ?? [] }
    func shortcutKey(of item: Int) -> Int? { read(.key(item), item)?.item?.key }
    func shortcutModifiers(of item: Int) -> Int? { read(.modifiers(item), item)?.item?.modifiers }
    func isEnabled(_ item: Int) -> Bool? { read(.enabled(item), item)?.enabled }

    func title(of item: Int) throws(MenuReadFailed) -> String? {
        guard let node = read(.title(item), item) else {
            let timedOut = lock.withLock { isSilent(item) }
            throw timedOut ? MenuReadFailed.timedOut : .unreadable
        }
        return node.item?.title
    }

    func press(_ item: Int) -> Bool { read(.press(item), item) != nil }

    /// Not logged: read from the element itself, without asking its app.
    func pid(of element: Int) -> pid_t? {
        lock.withLock {
            if let owner = owners[element] { return owner }
            return bars.first { bar in Self.holds(bar.value, element, in: nodes) }?.key
        }
    }

    private static func holds(_ root: Int, _ element: Int, in nodes: [Int: Node]) -> Bool {
        root == element || (nodes[root]?.children ?? []).contains { holds($0, element, in: nodes) }
    }
}
