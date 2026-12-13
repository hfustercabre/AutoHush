import Foundation
import ApplicationServices
import Testing
import AutoHushKit
import AutoHushTestSupport
@testable import WebAppPlayers

@Suite("SafariUI")
struct SafariUITests {
    @Test("closing a tab presses Close Tab, Close Window only for a window's only tab (Close Tab off, no other tab), and nothing when Close Tab is off in a window of several tabs (C-3 of 1.4.3's review)",
          arguments: [(true as Bool?, true, SafariUI.ClosingPress.closeTab as SafariUI.ClosingPress?), (true, false, .closeTab),
                      (nil, true, .closeTab), (false, false, .closeWindow), (false, true, nil)])
    func closingPress(_ closeTabEnabled: Bool?, _ otherTabs: Bool, _ press: SafariUI.ClosingPress?) {
        #expect(SafariUI.closingPress(closeTabEnabled: closeTabEnabled, otherTabs: otherTabs) == press)
    }

    @Test("a window may hold other tabs with two or more tab buttons, and when its tab bar couldn't be read; not without a tab bar or with one button (Compact's only tab) (I2 of 1.4.3's diff review)",
          arguments: [(SafariUI.TabBar.absent, false), (.tabs(1), false), (.tabs(2), true), (.tabs(9), true), (.unreadable, true)])
    func mayHoldOtherTabs(_ bar: SafariUI.TabBar, _ others: Bool) {
        #expect(bar.mayHoldOtherTabs == others)
    }

    @Test("the open dialog counts as closed only after three misses in a row with Safari answering; a look Safari didn't answer, or one finding it, never closes it (checked-webapps-5)",
          arguments: [([SafariUI.DialogLook.absent, .absent, .absent], true), ([.absent], false), ([.absent, .absent], false),
                      ([.absent, .absent, .shown, .absent, .absent], false), ([.unreadable, .unreadable, .unreadable, .unreadable], false),
                      ([.absent, .unreadable, .absent, .unreadable, .absent], true)])
    func dialogWatch(_ looks: [SafariUI.DialogLook], _ closed: Bool) {
        var watch = SafariUI.DialogWatch()
        let closes = looks.map { watch.closes(after: $0) }
        #expect(closes.last == closed)
        #expect(!closes.dropLast().contains(true))
    }

    @Test("a dialog that may still come is looked for (and cancelled) after a cancel, and after the timeout too, longer then, as Safari was slow already (K4-1 of the 2026-12-08 check)")
    func lateDialogSpan() {
        #expect(SafariUI.lateDialogSpan(timedOut: false) == SafariUI.lateDialogWait)
        #expect(SafariUI.lateDialogSpan(timedOut: true) > SafariUI.lateDialogSpan(timedOut: false))
    }

    @Test("cancelled while the dialog is watched: cancelled once its Cancel was pressed; with no Cancel left to press, it had closed (Add may have been clicked), so a web app is looked for (K4a-1 of 11-27)",
          arguments: [(true, AddToDockResult.cancelled), (false, .closed)])
    func cancelResult(_ cancelFound: Bool, _ result: AddToDockResult) {
        #expect(SafariUI.cancelResult(cancelFound: cancelFound) == result)
    }
}

/// The adds' count is the process's: these tests run one after another.
@Suite("SafariUI: an add's late look", .serialized)
struct SafariLateLookTests {
    @Test("an add's late look for its dialog stops once another add starts: that one's dialog isn't cancelled (R-1 of the 1.4.14 review)")
    func lateLookStopsForANewAdd() {
        let first = SafariUI.startAdd()
        #expect(SafariUI.isLatestAdd(first))
        let second = SafariUI.startAdd()
        #expect(!SafariUI.isLatestAdd(first))
        #expect(SafariUI.isLatestAdd(second))
    }

    @Test("the late look presses while its add is the latest; another add started during its wait ends it before another press, and a press under way is told it's no longer the latest (R-1 of the 1.4.14 review; L1 of the 1.4.14 fixes' diff review)")
    func lateLookLoop() async {
        let presses = Locked(0)
        let add = SafariUI.startAdd()
        let pressed = await SafariUI.lookForLateDialog(for: 5, add: add, press: { stillLatest in
            #expect(stillLatest())
            presses.withLock { $0 += 1 }
            return false
        }, wait: { _ in _ = SafariUI.startAdd() })
        #expect(!pressed)
        #expect(presses.value == 1)

        let next = SafariUI.startAdd()
        let refused = await SafariUI.lookForLateDialog(for: 5, add: next, press: { stillLatest in
            _ = SafariUI.startAdd() // another add starts as this one presses
            return stillLatest()
        }, wait: { _ in })
        #expect(!refused)

        let last = SafariUI.startAdd()
        #expect(await SafariUI.lookForLateDialog(for: 5, add: last, press: { _ in true }, wait: { _ in }))
    }
}

/// An element of a made-up Safari window, for `SafariUI.tabBar`.
private final class Node: TabBarNode {
    let role: String?, subrole: String?, children: [Node]
    /// Reads Safari doesn't answer (busy).
    let roleFails: Bool, childrenFail: Bool

    init(_ role: String?, subrole: String? = nil, roleFails: Bool = false, childrenFail: Bool = false, _ children: [Node] = []) {
        self.role = role
        self.subrole = subrole
        self.roleFails = roleFails
        self.childrenFail = childrenFail
        self.children = children
    }

    static func tab() -> Node { Node("AXRadioButton", subrole: "AXTabButton") }

    func readString(_ attribute: String) throws(AXReadFailed) -> String? {
        if attribute == kAXRoleAttribute { if roleFails { throw AXReadFailed() }; return role }
        return attribute == kAXSubroleAttribute ? subrole : nil
    }

    func readChildren(timeout: Float) throws(AXReadFailed) -> [Node] {
        if childrenFail { throw AXReadFailed() }
        return children
    }
}

@Suite("SafariUI: reading the tab bar (T-5 of 2026-11-27's full check)")
struct SafariTabBarTests {
    @Test("the tab bar's group, as measured on macOS 27 (an AXOpaqueProviderGroup, Compact) and 14.4 (an AXGroup, Separate): its tab buttons counted")
    func tabsCounted() {
        let compact = Node("AXWindow", [Node("AXGroup", [Node("AXGroup", [Node("AXOpaqueProviderGroup", [.tab(), .tab(), .tab()])])])])
        #expect(SafariUI.tabBar(in: compact).bar == .tabs(3))
        #expect(SafariUI.tabBar(in: compact).buttons.count == 3)
        let separate = Node("AXWindow", [Node("AXGroup", [.tab(), .tab()])])
        #expect(SafariUI.tabBar(in: separate).bar == .tabs(2))
    }

    @Test("a window of one tab in the Separate layout has no tab bar; nothing is looked for inside the page")
    func noTabBar() {
        let page = Node("AXWebArea", [Node("AXGroup", [.tab(), .tab()])]) // a page's own tabs
        let window = Node("AXWindow", [Node("AXGroup", [Node("AXScrollArea", [page])])])
        #expect(SafariUI.tabBar(in: window).bar == .absent)
        #expect(!SafariUI.TabBar.absent.mayHoldOtherTabs)
    }

    @Test("a read Safari didn't answer on the way, a role or children, makes the bar unreadable, never absent: the window may hold other tabs (D3, I2 of 1.4.3's reviews)")
    func unreadable() {
        let busyRole = Node("AXWindow", [Node(nil, roleFails: true)])
        #expect(SafariUI.tabBar(in: busyRole).bar == .unreadable)
        let busyChildren = Node("AXWindow", [Node("AXGroup", childrenFail: true)])
        #expect(SafariUI.tabBar(in: busyChildren).bar == .unreadable)
        let busyWindow = Node("AXWindow", childrenFail: true)
        #expect(SafariUI.tabBar(in: busyWindow).bar == .unreadable)
        #expect(SafariUI.TabBar.unreadable.mayHoldOtherTabs)
    }

    @Test("a busy branch doesn't hide a tab bar found in another: found, it counts")
    func foundDespiteBusyBranch() {
        let window = Node("AXWindow", [Node("AXGroup", childrenFail: true), Node("AXGroup", [.tab(), .tab()])])
        #expect(SafariUI.tabBar(in: window).bar == .tabs(2))
    }

    @Test("only the first group with tab buttons counts, never another selected tab button elsewhere (C-4 of 1.4.3's review); none deeper than looked for")
    func firstGroupOnly() {
        let window = Node("AXWindow", [Node("AXGroup", [.tab()]), Node("AXGroup", [.tab(), .tab(), .tab()])])
        #expect(SafariUI.tabBar(in: window).bar == .tabs(1))
        // The group read at level 5 under the window (4 measured, one more),
        // not at 6.
        func windowWithGroup(at level: Int) -> Node {
            var element = Node("AXGroup", [.tab(), .tab()])
            for _ in 1..<level { element = Node("AXSplitGroup", [element]) }
            return Node("AXWindow", [element])
        }
        #expect(SafariUI.tabBar(in: windowWithGroup(at: 5)).bar == .tabs(2))
        #expect(SafariUI.tabBar(in: windowWithGroup(at: 6)).bar == .absent)
    }
}

@Suite("SafariUI: an add already cancelled")
struct SafariCancelledAddTests {
    @Test("an add whose task is cancelled already ends as cancelled (R-1 of the 1.4.15 review)")
    func cancelledAddDoesNothing() async throws {
        let url = try #require(URL(string: "https://example.com"))
        let result = await Task { () -> AddToDockResult in
            withUnsafeCurrentTask { $0?.cancel() }
            return await SafariUI().addToDock(url, dialogShown: { _ in })
        }.value
        #expect(result == .cancelled)
    }
}
