import Testing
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
    func lateDialogLook() {
        #expect(SafariUI.lateDialogLook(timedOut: false) == SafariUI.lateDialogWait)
        #expect(SafariUI.lateDialogLook(timedOut: true) > SafariUI.lateDialogLook(timedOut: false))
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

    @Test("the late look presses while its add is the latest; another add started during its wait ends it before another press, and a press under way is told it's no longer the latest (R-1 of the 1.4.14 review; diff review L1)")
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
