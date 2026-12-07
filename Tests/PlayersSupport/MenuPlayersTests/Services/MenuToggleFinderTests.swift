import Foundation
import Testing
@testable import MenuPlayers

@Suite("MenuToggleFinder")
struct MenuToggleFinderTests {
    private typealias Item = CountingMenuTree.Item
    private static let words = PlayPauseWords(play: ["Play"], pause: ["Pause"])
    private static let file = [Item("New Window", key: 45, modifiers: 0), Item("Close", key: 13, modifiers: 0)]
    /// A playback menu as TIDAL's and Podcasts': Play/Pause first, ⌘← and ⌘→.
    private static let playback = [
        Item("Pause", key: 49, modifiers: 8), Item("Next", key: 124, modifiers: 0), Item("Previous", key: 123, modifiers: 0),
    ]

    /// A finder over a tree whose app 7 has a File and a playback menu; its Play/Pause item.
    private func finder() -> (MenuToggleFinder<CountingMenuTree>, CountingMenuTree, toggle: Int) {
        let tree = CountingMenuTree()
        let toggle = tree.setMenuBar(pid: 7, [Self.file, Self.playback])[1][0]
        return (MenuToggleFinder(tree: tree), tree, toggle)
    }

    private func read(_ finder: MenuToggleFinder<CountingMenuTree>, pid: pid_t = 7) -> MenuToggle? {
        finder.toggle(pid: pid, isPlayPause: Self.words.contains)
    }

    @Test("the first read walks the menu bar; the next reads only the remembered item's title and whether it's enabled")
    func secondReadReadsOnlyTheItem() {
        let (finder, tree, toggle) = finder()
        #expect(read(finder) == MenuToggle(title: "Pause", isEnabled: true))
        #expect(tree.calls.count > 10)
        tree.clearCalls()
        tree.setTitle("Play", of: toggle)
        #expect(read(finder) == MenuToggle(title: "Play", isEnabled: true))
        #expect(tree.calls == [.title(toggle), .enabled(toggle)])
        tree.clearCalls()
        tree.setEnabled(false, of: toggle) // nothing to play: still the item
        #expect(read(finder) == MenuToggle(title: "Play", isEnabled: false))
        #expect(tree.calls == [.title(toggle), .enabled(toggle)])
    }

    @Test("a remembered item that can't be read (its menu bar rebuilt) is looked up again, and the new one remembered")
    func unreadableItemWalksAgain() {
        let (finder, tree, old) = finder()
        _ = read(finder)
        let toggle = tree.setMenuBar(pid: 7, [Self.file, Self.playback])[1][0] // as TIDAL does on each change
        tree.setTitle("Play", of: toggle)
        tree.clearCalls()
        #expect(read(finder) == MenuToggle(title: "Play", isEnabled: true))
        #expect(tree.calls.first == .title(old) && tree.calls.contains(.menuBar(7)))
        tree.clearCalls()
        #expect(read(finder) == MenuToggle(title: "Play", isEnabled: true))
        #expect(tree.calls == [.title(toggle), .enabled(toggle)])
    }

    @Test("an app that doesn't answer its remembered item's title isn't walked then (it would wait again), the item forgotten: the next read walks, so an item that fails so every time isn't kept for good (diff review of the known small bugs)")
    func timedOutReadDoesNotWalk() {
        let (finder, tree, toggle) = finder()
        _ = read(finder)
        tree.setAnswering(false, pid: 7)
        tree.clearCalls()
        #expect(read(finder) == nil)
        #expect(tree.calls == [.title(toggle)]) // no walk
        tree.clearCalls()
        #expect(read(finder) == nil)
        #expect(tree.calls.contains(.menuBar(7))) // forgotten: walked
        #expect(!tree.calls.contains(.title(toggle)))
        tree.setAnswering(true, pid: 7)
        #expect(read(finder) == MenuToggle(title: "Pause", isEnabled: true)) // found again
        tree.clearCalls()
        #expect(read(finder) == MenuToggle(title: "Pause", isEnabled: true))
        #expect(tree.calls == [.title(toggle), .enabled(toggle)]) // remembered again
    }

    @Test("a remembered item whose enabled state can't be read is looked up again")
    func unreadableEnabledWalksAgain() {
        let (finder, tree, toggle) = finder()
        _ = read(finder)
        tree.setEnabled(nil, of: toggle)
        tree.clearCalls()
        #expect(read(finder) == MenuToggle(title: "Pause", isEnabled: nil)) // the walk's read, as before
        #expect(tree.calls.contains(.menuBar(7)))
    }

    @Test("a remembered item whose title is no longer Play or Pause is looked up again")
    func otherTitleWalksAgain() {
        let (finder, tree, toggle) = finder()
        _ = read(finder)
        tree.setTitle("Shuffle", of: toggle)
        tree.clearCalls()
        #expect(read(finder) == MenuToggle(title: "Shuffle", isEnabled: true)) // the item found, whatever it says
        #expect(tree.calls.contains(.menuBar(7)))
    }

    @Test("another process (the app relaunched) is looked up again")
    func otherProcessWalksAgain() {
        let (finder, tree, _) = finder()
        _ = read(finder)
        let toggle = tree.setMenuBar(pid: 8, [Self.playback])[0][0]
        tree.setTitle("Play", of: toggle)
        tree.clearCalls()
        #expect(read(finder, pid: 8) == MenuToggle(title: "Play", isEnabled: true))
        #expect(tree.calls.first == .menuBar(8))
    }

    @Test("pressing looks the item up afresh, presses the one found and remembers it: the next read reads only that item")
    func pressLooksUpAfresh() {
        let (finder, tree, old) = finder()
        _ = read(finder)
        let toggle = tree.setMenuBar(pid: 7, [Self.file, Self.playback])[1][0]
        tree.clearCalls()
        #expect(finder.pressToggle(pid: 7))
        #expect(tree.calls.first == .menuBar(7) && tree.calls.last == .press(toggle) && !tree.calls.contains(.press(old)))
        tree.clearCalls()
        #expect(read(finder) == MenuToggle(title: "Pause", isEnabled: true))
        #expect(tree.calls == [.title(toggle), .enabled(toggle)])
    }

    @Test("a walk that finds no menu forgets the item it remembered: the next read starts at the menu bar")
    func missForgets() {
        let (finder, tree, _) = finder()
        _ = read(finder)
        tree.removeMenuBar(pid: 7)
        #expect(!finder.pressToggle(pid: 7))
        tree.clearCalls()
        #expect(read(finder) == nil)
        #expect(tree.calls == [.menuBar(7)])
    }

    @Test("the menu with ⌘← and ⌘→ is found first; else one on Space with ← and → under other modifiers; else none, each time it's asked")
    func whichMenu() {
        let spaceMenu = [Item("Play", key: 49, modifiers: 8), Item("Next", key: 124, modifiers: 1), Item("Previous", key: 123, modifiers: 1)]
        let tree = CountingMenuTree()
        let finder = MenuToggleFinder(tree: tree)
        tree.setMenuBar(pid: 1, [spaceMenu, Self.playback])
        #expect(finder.toggle(pid: 1, isPlayPause: Self.words.contains)?.title == "Pause")
        tree.setMenuBar(pid: 2, [Self.file, spaceMenu])
        #expect(finder.toggle(pid: 2, isPlayPause: Self.words.contains)?.title == "Play")
        tree.setMenuBar(pid: 3, [Self.file])
        #expect(finder.toggle(pid: 3, isPlayPause: Self.words.contains) == nil)
        tree.clearCalls()
        #expect(finder.toggle(pid: 3, isPlayPause: Self.words.contains) == nil)
        #expect(tree.calls.first == .menuBar(3))
    }

    @Test("a Play/Pause item another process vends (a remote view) is never read or pressed (X-2 of 1.4.12's review)")
    func otherProcessItemNotPressed() {
        let (finder, tree, toggle) = finder()
        tree.setOwner(99, of: toggle)
        #expect(read(finder) == nil)
        #expect(!finder.pressToggle(pid: 7))
        #expect(!tree.calls.contains(.press(toggle)))
        #expect(!tree.calls.contains(.title(toggle)))
    }
}
