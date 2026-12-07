import CoreGraphics
import Foundation
import Testing
@testable import AutoHushApp
import AutoHushTestSupport

/// The menu's highlight: reading order, the arrow keys wrapping, dimmed
/// controls skipped, the pointer moving it, pressing and adjusting.
@Suite("KeyHighlight", .waitsTimeLimit)
@MainActor
struct KeyHighlightTests {
    /// A control at `x`, `y` (44 × 22), counting its presses and adjustments.
    private func control(_ keyboard: KeyHighlight, _ x: CGFloat, _ y: CGFloat, enabled: Bool = true,
                         log: CallLog? = nil, name: String = "", adjusts: Bool = false) -> UUID {
        let id = UUID()
        keyboard.register(id, .init(frame: CGRect(x: x, y: y, width: 44, height: 22), isEnabled: enabled,
                                    press: { log?.calls.append("press \(name)") },
                                    adjust: adjusts ? { log?.calls.append("adjust \(name) \($0)") } : nil))
        return id
    }

    /// Its controls in reading order.
    private func order(_ keyboard: KeyHighlight) -> [UUID] { keyboard.rows.flatMap { $0 } }

    @Test("reading order: row by row from the top, a row being what's within 6 pt of its top (7 starts another), each left to right")
    func readingOrder() {
        let keyboard = KeyHighlight()
        let quit = control(keyboard, 260, 600)
        let settings = control(keyboard, 10, 606) // the same row as Quit: 6 pt under its top
        let below = control(keyboard, 0, 607) // 7 pt under that row's top: a row of its own
        let autoPause = control(keyboard, 280, 20)
        let fifteen = control(keyboard, 70, 101)
        let five = control(keyboard, 10, 100)
        #expect(keyboard.rows == [[autoPause], [five, fifteen], [settings, quit], [below]])
    }

    @Test("the keys go part by part: rows a scrolling middle hides come before the buttons pinned under it, whatever their frames")
    func parts() {
        let keyboard = KeyHighlight()
        let card = UUID(), hidden = UUID(), button = UUID()
        keyboard.register(button, .init(frame: CGRect(x: 0, y: 600, width: 80, height: 40), band: .bottom))
        // Scrolled out of view under the buttons, and in their row by its top.
        keyboard.register(hidden, .init(frame: CGRect(x: 0, y: 603, width: 300, height: 30)))
        keyboard.register(card, .init(frame: CGRect(x: 0, y: 10, width: 300, height: 80), band: .top))
        #expect(keyboard.rows == [[card], [hidden], [button]])
    }

    @Test("↓ and ↑ go through every enabled control, wrapping at the ends; from nothing, ↓ is the first and ↑ the last")
    func moving() {
        let keyboard = KeyHighlight()
        let first = control(keyboard, 0, 0)
        _ = control(keyboard, 0, 50, enabled: false)
        let last = control(keyboard, 0, 100)
        keyboard.move(-1)
        #expect(keyboard.highlighted == last)
        keyboard.clear()
        keyboard.move(1)
        #expect(keyboard.highlighted == first)
        #expect(keyboard.revealed == first)
        keyboard.move(1) // the dimmed one is skipped
        #expect(keyboard.highlighted == last)
        keyboard.move(1)
        #expect(keyboard.highlighted == first)
        keyboard.move(-1)
        #expect(keyboard.highlighted == last)
        keyboard.clear()
        #expect(keyboard.highlighted == nil && keyboard.revealed == nil)
    }

    @Test("a control registered again with no frame reported takes the one it had as it left; a frame told meanwhile wins (K3b-4)")
    func frameKeptWhileRemoved() {
        let keyboard = KeyHighlight()
        let row = UUID(), other = UUID()
        let frame = CGRect(x: 0, y: 120, width: 300, height: 30)
        for id in [row, other] {
            _ = keyboard.light(id) // as its view draws it
            keyboard.register(id, .init())
            keyboard.update(id, frame: frame)
            keyboard.remove(id)
        }
        keyboard.register(row, .init()) // shown again where it was: SwiftUI tells no frame
        #expect(keyboard.controls[row]?.frame == frame)
        let moved = CGRect(x: 0, y: 300, width: 300, height: 30)
        keyboard.update(other, frame: moved) // told before it registers
        keyboard.register(other, .init())
        #expect(keyboard.controls[other]?.frame == moved)
    }

    @Test("a frame told while a control was gone still wins over the one it left with once the highlight is cleared; with none told, the one it left with stays (R5 of the 11-28 fixes' review, K3b-4)")
    func frameToldWhileRemovedOutlivesClear() {
        let keyboard = KeyHighlight()
        let row = UUID(), other = UUID()
        let left = CGRect(x: 0, y: 120, width: 300, height: 30)
        for id in [row, other] {
            _ = keyboard.light(id) // as its view draws it
            keyboard.register(id, .init())
            keyboard.update(id, frame: left)
            keyboard.remove(id)
        }
        let moved = CGRect(x: 0, y: 300, width: 300, height: 30)
        keyboard.update(row, frame: moved) // told before it registers again
        keyboard.clear() // the menu opens, or a search takes the keyboard
        keyboard.register(row, .init()) // SwiftUI tells no frame
        #expect(keyboard.controls[row]?.frame == moved)
        keyboard.register(other, .init())
        #expect(keyboard.controls[other]?.frame == left)
    }

    @Test("each key's arrival asks again to scroll it into view, on the control lit already too; the pointer's never does (K3b-3)")
    func revealAsksAgain() {
        let keyboard = KeyHighlight()
        let first = control(keyboard, 0, 0)
        let last = control(keyboard, 0, 100)
        keyboard.jump(.first)
        let asked = keyboard.reveal
        #expect(asked?.id == first)
        keyboard.jump(.first) // Home again: the same control, asked again
        #expect(keyboard.reveal?.id == first && keyboard.reveal != asked)
        let again = keyboard.reveal
        keyboard.hover(last, true) // the pointer: nothing to scroll
        #expect(keyboard.highlighted == last && keyboard.reveal == again)
        keyboard.clear()
        #expect(keyboard.reveal == nil)
        keyboard.jump(.first) // after a clear, never the same request as one before
        #expect(keyboard.reveal?.id == first && keyboard.reveal != asked && keyboard.reveal != again)
    }

    @Test("↓ and ↑ go row by row: from a row of one to a row's first, from a row of several to the nearest; ← and → move along a row, stopping at its ends")
    func rows() throws {
        let keyboard = MenuLikeRows.make()
        keyboard.k.move(1)
        #expect(keyboard.k.highlighted == keyboard.title)
        keyboard.k.move(1) // into the durations: the first
        #expect(keyboard.k.highlighted == keyboard.chips[0])
        try #require(keyboard.k.moveInRow(1))
        try #require(keyboard.k.moveInRow(1))
        #expect(keyboard.k.highlighted == keyboard.chips[2])
        keyboard.k.move(1) // under them, the toolbar: the nearest
        #expect(keyboard.k.highlighted == keyboard.toolbar[2])
        try #require(keyboard.k.moveInRow(-1))
        try #require(keyboard.k.moveInRow(-1))
        #expect(!keyboard.k.moveInRow(-1)) // the row's start
        keyboard.k.move(1) // wraps to the top
        #expect(keyboard.k.highlighted == keyboard.title)
        #expect(!keyboard.k.moveInRow(1)) // a row of one
    }

    @Test("Tab's step stops at every enabled control in reading order, a row's one after the other, wrapping; from nothing, forward is the first and back the last")
    func steps() {
        let keyboard = KeyHighlight()
        let title = control(keyboard, 0, 0)
        let five = control(keyboard, 0, 50), fifteen = control(keyboard, 60, 50)
        _ = control(keyboard, 120, 50, enabled: false)
        let quit = control(keyboard, 0, 100)
        keyboard.step(-1)
        #expect(keyboard.highlighted == quit)
        keyboard.clear()
        var seen: [UUID?] = []
        for _ in 0..<5 { keyboard.step(1); seen.append(keyboard.highlighted) }
        #expect(seen == [title, five, fifteen, quit, title])
        #expect(keyboard.revealed == title) // scrolled to, as the arrows' moves
        keyboard.step(-1)
        #expect(keyboard.highlighted == quit)
        keyboard.step(-1)
        #expect(keyboard.highlighted == fifteen) // ↑ would go to the row's nearest, the first
        for id in [title, five, fifteen, quit] { keyboard.remove(id) }
        keyboard.step(1) // nothing to stop at
        #expect(keyboard.highlighted == nil)
    }

    @Test("not wrapping, Tab's step says it's at the end and moves nothing, for the window to go on elsewhere; stepIn lights the first or last stop, wherever the highlight was")
    func stepsWithoutWrapping() {
        let keyboard = KeyHighlight()
        let title = control(keyboard, 0, 0)
        let five = control(keyboard, 0, 50), fifteen = control(keyboard, 60, 50)
        #expect(keyboard.step(1, wraps: false)) // from nothing: the first
        #expect(keyboard.highlighted == title)
        #expect(!keyboard.step(-1, wraps: false)) // the start: nothing moved
        #expect(keyboard.highlighted == title)
        #expect(keyboard.step(1, wraps: false) && keyboard.step(1, wraps: false))
        #expect(keyboard.highlighted == fifteen)
        #expect(!keyboard.step(1, wraps: false))
        #expect(keyboard.highlighted == fifteen)
        #expect(keyboard.stepIn(1))
        #expect(keyboard.highlighted == title)
        #expect(keyboard.stepIn(-1))
        #expect(keyboard.highlighted == fifteen)
        keyboard.readsRightToLeft = { true } // the last row's right end comes first, so its left end is last
        #expect(keyboard.stepIn(-1))
        #expect(keyboard.highlighted == five)
        for id in [title, five, fifteen] { keyboard.remove(id) }
        #expect(!keyboard.step(1, wraps: false) && !keyboard.stepIn(1)) // nothing to stop at
    }

    @Test("while nothing is highlighted, ↓, ↑ and Tab go on from the control with the keyboard's focus, not from the top (W9); once it lets go, from the top again")
    func movesOnFromTheFocus() {
        let keyboard = KeyHighlight()
        let first = control(keyboard, 0, 0)
        let second = control(keyboard, 0, 50), beside = control(keyboard, 60, 50)
        let last = control(keyboard, 0, 100)
        keyboard.focus(second, true) // a click, or the window's own focus (Add an App's step)
        keyboard.move(1)
        #expect(keyboard.highlighted == last)
        keyboard.clear() // the focus is still there
        keyboard.step(1)
        #expect(keyboard.highlighted == beside)
        keyboard.clear()
        keyboard.move(-1)
        #expect(keyboard.highlighted == first)
        keyboard.clear()
        keyboard.focus(second, false)
        keyboard.step(1)
        #expect(keyboard.highlighted == first)
        keyboard.clear()
        keyboard.focus(last, true)
        keyboard.remove(last) // gone: its focus with it
        keyboard.move(1)
        #expect(keyboard.highlighted == first)
    }

    @Test("Right to left (Arabic, Hebrew), Tab goes along a row from its right end; ← and → keep their sides")
    func stepsRightToLeft() {
        let keyboard = KeyHighlight()
        keyboard.readsRightToLeft = { true }
        let title = control(keyboard, 0, 0)
        let left = control(keyboard, 0, 50), right = control(keyboard, 60, 50)
        let quit = control(keyboard, 0, 100)
        var seen: [UUID?] = []
        for _ in 0..<5 { keyboard.step(1); seen.append(keyboard.highlighted) }
        #expect(seen == [title, right, left, quit, title])
        keyboard.step(-1)
        keyboard.step(-1)
        #expect(keyboard.highlighted == left)
        // ← and → are the sides they point at, as left to right (where ↓ lands: `arrowsLandOnReadingFirst`).
        #expect(keyboard.moveInRow(1))
        #expect(keyboard.highlighted == right)
        #expect(!keyboard.moveInRow(1))
    }

    @Test("where the arrows land in a row of several with none lined up (↓ ↑ from nothing, Home, End, Page Down and Up from nothing, ↓ from a row of one, out of a field, a side window's first row) is the row's first as it reads, as Tab's: its left end, right to left its right end (app-models-6); ← and → keep their sides",
          arguments: [false, true])
    func arrowsLandOnReadingFirst(rightToLeft: Bool) async {
        let keyboard = KeyHighlight()
        keyboard.readsRightToLeft = { rightToLeft }
        let topLeft = control(keyboard, 0, 0), topRight = control(keyboard, 60, 0)
        let middle = control(keyboard, 0, 50)
        let bottomLeft = control(keyboard, 0, 100), bottomRight = control(keyboard, 60, 100)
        let (top, bottom) = rightToLeft ? (topRight, bottomRight) : (topLeft, bottomLeft)
        var seen: [UUID?] = []
        for land in [{ keyboard.move(1) }, { keyboard.move(-1) }, { keyboard.jump(.first) }, { keyboard.jump(.last) },
                     { keyboard.jump(.pageDown) }, { keyboard.jump(.pageUp) }, { keyboard.highlightFirst(below: 80) }] {
            keyboard.clear()
            land()
            seen.append(keyboard.highlighted)
        }
        #expect(seen == [top, bottom, top, bottom, top, bottom, bottom])
        keyboard.clear()
        keyboard.move(1)
        keyboard.move(1) // a row of one
        #expect(keyboard.highlighted == middle)
        keyboard.move(1) // from it into a row of several
        #expect(keyboard.highlighted == bottom)
        keyboard.move(1) // round, from a row of several: the nearest, as before
        #expect(keyboard.highlighted == top)
        // ← and → go the way they point, from either end.
        #expect(!keyboard.moveInRow(rightToLeft ? 1 : -1))
        #expect(keyboard.moveInRow(rightToLeft ? -1 : 1))
        #expect(keyboard.highlighted == (rightToLeft ? topLeft : topRight))
        keyboard.clear()
        keyboard.highlightFirstWhenReady() // a side window just opened by the arrow
        await TestWait.until { keyboard.highlighted != nil }
        #expect(keyboard.highlighted == top)
    }

    @Test("Home and End go to the first and last row, without wrapping further; from nothing, Page Down is the first row and Page Up the last")
    func homeAndEnd() {
        let keyboard = KeyHighlight()
        let first = control(keyboard, 0, 0)
        _ = control(keyboard, 0, 30)
        let last = control(keyboard, 0, 60)
        _ = control(keyboard, 0, 90, enabled: false) // dimmed: skipped
        keyboard.jump(.last)
        #expect(keyboard.highlighted == last && keyboard.revealed == last)
        keyboard.jump(.last)
        #expect(keyboard.highlighted == last)
        keyboard.jump(.first)
        #expect(keyboard.highlighted == first)
        keyboard.clear()
        keyboard.jump(.pageDown)
        #expect(keyboard.highlighted == first)
        keyboard.clear()
        keyboard.jump(.pageUp)
        #expect(keyboard.highlighted == last)
    }

    @Test("Page Down and Up go about a page (the rows that fit in `pageHeight` from where the highlight's row starts), at least a row, stopping at the ends; a row of several keeps the nearest")
    func pages() {
        let keyboard = KeyHighlight()
        keyboard.pageHeight = 100
        // Rows 22 pt tall every 30 pt: 0, 30, 60, 90, 120, 150, 180.
        let ids = (0..<7).map { control(keyboard, 0, CGFloat($0) * 30) }
        let right = control(keyboard, 200, 60) // beside the third
        keyboard.jump(.first)
        keyboard.jump(.pageDown) // 60 + 22 fits in 100 from 0, 90 + 22 doesn't
        #expect(keyboard.highlighted == ids[2])
        keyboard.jump(.pageDown) // 120 + 22 - 60 = 82 fits, 150's 112 doesn't
        #expect(keyboard.highlighted == ids[4])
        keyboard.jump(.pageDown)
        #expect(keyboard.highlighted == ids[6]) // the last: no wrapping
        keyboard.jump(.pageDown)
        #expect(keyboard.highlighted == ids[6])
        keyboard.jump(.pageUp) // 180 + 22 - 120 = 82 fits, 90 doesn't
        #expect(keyboard.highlighted == ids[4])
        keyboard.pageHeight = 10 // a page smaller than a row: still a row on
        keyboard.jump(.pageUp)
        #expect(keyboard.highlighted == ids[3])
        keyboard.jump(.pageUp)
        #expect(keyboard.highlighted == ids[2]) // a row of two, from one: its first
        _ = keyboard.moveInRow(1)
        #expect(keyboard.highlighted == right)
        keyboard.jump(.pageDown) // from a row of several: the nearest
        #expect(keyboard.highlighted == ids[3])
        keyboard.pageHeight = nil // all shows: a page is the whole part
        keyboard.jump(.pageUp)
        #expect(keyboard.highlighted == ids[0])
    }

    @Test("Page Down and Up stay in their part (the menu's list) until its end, then step into the next part (its buttons) or the previous one (its card)")
    func pagesByPart() {
        let keyboard = KeyHighlight()
        keyboard.pageHeight = 1000
        let card = UUID(), button = UUID()
        keyboard.register(card, .init(frame: CGRect(x: 0, y: 0, width: 300, height: 80), band: .top))
        let rows = (0..<3).map { index in
            let id = UUID()
            keyboard.register(id, .init(frame: CGRect(x: 0, y: 100 + CGFloat(index) * 30, width: 300, height: 22)))
            return id
        }
        keyboard.register(button, .init(frame: CGRect(x: 0, y: 200, width: 80, height: 22), band: .bottom))
        keyboard.jump(.first)
        #expect(keyboard.highlighted == card)
        keyboard.jump(.pageDown) // the card's part ends: into the list
        #expect(keyboard.highlighted == rows[0])
        keyboard.jump(.pageDown) // the list's end, not the buttons
        #expect(keyboard.highlighted == rows[2])
        keyboard.jump(.pageDown)
        #expect(keyboard.highlighted == button)
        keyboard.jump(.pageUp)
        #expect(keyboard.highlighted == rows[2])
        keyboard.jump(.pageUp)
        #expect(keyboard.highlighted == rows[0])
        keyboard.jump(.pageUp)
        #expect(keyboard.highlighted == card)
    }

    @Test("a key moving the highlight onto a control counts as its arrival (VoiceOver's cursor goes there); the pointer's doesn't")
    func arrivals() {
        let keyboard = KeyHighlight()
        let first = control(keyboard, 0, 0), second = control(keyboard, 0, 50)
        keyboard.move(1)
        keyboard.jump(.last)
        keyboard.jump(.first)
        #expect(keyboard.light(first).arrivals == 2 && keyboard.light(second).arrivals == 1)
        keyboard.hover(second, true)
        #expect(keyboard.highlighted == second && keyboard.light(second).arrivals == 1)
    }

    @Test("Zoom is told where the control a key moved to is on the screen, once it's scrolled into view; the pointer's moves aren't")
    func zoomFollows() async {
        let keyboard = KeyHighlight()
        let first = control(keyboard, 0, 0)
        let told = Locked<[CGRect]>([])
        keyboard.screenFrame = { $0.offsetBy(dx: 1000, dy: 500) }
        keyboard.zoom = { rect in told.withLock { $0.append(rect) } }
        keyboard.move(1)
        #expect(told.value.isEmpty) // not before the reveal's scroll
        keyboard.update(first, frame: CGRect(x: 0, y: 10, width: 44, height: 22)) // scrolled
        await TestWait.until { !told.value.isEmpty }
        #expect(told.value == [CGRect(x: 1000, y: 510, width: 44, height: 22)])
        keyboard.clear()
        let second = control(keyboard, 0, 40)
        keyboard.hover(first, true)
        keyboard.move(1) // a key's move after the pointer's: told once it's scrolled into view
        await TestWait.until { told.value.count > 1 }
        // The pointer's move, though it came first, never was.
        #expect(told.value == [CGRect(x: 1000, y: 510, width: 44, height: 22), CGRect(x: 1000, y: 540, width: 44, height: 22)])
        #expect(keyboard.highlighted == second)
    }

    @Test("a side window opened by → lights its first row once its rows have come and been placed, waiting for frames that come after them")
    func firstWhenReady() async {
        let keyboard = KeyHighlight()
        keyboard.highlightFirstWhenReady()
        let second = UUID(), first = UUID()
        // Registered before they're placed, as rows appearing in the same update.
        keyboard.register(second, .init())
        keyboard.register(first, .init())
        await Task.yield()
        #expect(keyboard.highlighted == nil) // not placed yet: not lit at random
        keyboard.update(second, frame: CGRect(x: 0, y: 40, width: 100, height: 20))
        keyboard.update(first, frame: CGRect(x: 0, y: 0, width: 100, height: 20))
        await TestWait.until { keyboard.highlighted != nil }
        #expect(keyboard.highlighted == first)
    }

    @Test("lighting the first control once they've come waits past the controls only Tab stops on (Settings' Back and Forward, there all along) for one the arrows stop on (diff-app-2)")
    func firstWhenReadyPastTabOnly() async throws {
        let keyboard = KeyHighlight()
        keyboard.register(UUID(), .init(frame: CGRect(x: 0, y: -40, width: 30, height: 22), press: {}, tabOnly: true))
        keyboard.highlightFirstWhenReady()
        try await Task.sleep(for: .milliseconds(100)) // turns of the run loop before the page's rows come
        #expect(keyboard.highlighted == nil)
        let row = control(keyboard, 0, 0)
        await TestWait.until { keyboard.highlighted != nil }
        #expect(keyboard.highlighted == row)
    }

    @Test("the pointer moves the highlight onto a control and takes it away as it leaves, never scrolling")
    func pointer() {
        let keyboard = KeyHighlight()
        let first = control(keyboard, 0, 0)
        let second = control(keyboard, 0, 50)
        keyboard.hover(second, true)
        #expect(keyboard.highlighted == second)
        #expect(keyboard.revealed == nil)
        keyboard.move(-1) // the keys go on from where the pointer is
        #expect(keyboard.highlighted == first)
        keyboard.hover(second, false) // no longer the highlighted one: nothing changes
        #expect(keyboard.highlighted == first)
        keyboard.hover(first, false)
        #expect(keyboard.highlighted == nil)
    }

    @Test("a control inside another (the card's Change Player row in the card) takes the highlight while the pointer is on it, whichever is told first, and gives it back to the one around it as the pointer leaves it")
    func nestedHover() {
        let keyboard = KeyHighlight()
        let card = UUID(), row = UUID()
        keyboard.register(card, .init(frame: CGRect(x: 0, y: 0, width: 330, height: 140)))
        keyboard.register(row, .init(frame: CGRect(x: 12, y: 104, width: 306, height: 28)))
        keyboard.hover(card, true)
        #expect(keyboard.highlighted == card)
        keyboard.hover(row, true)
        #expect(keyboard.highlighted == row)
        keyboard.hover(row, false) // up onto the rest of the card
        #expect(keyboard.highlighted == card)

        // Into the row from outside the card: told in either order, the row's.
        keyboard.hover(card, false)
        #expect(keyboard.highlighted == nil)
        keyboard.hover(row, true)
        keyboard.hover(card, true)
        #expect(keyboard.highlighted == row)
        // Out of both, in either order: nothing.
        keyboard.hover(card, false)
        #expect(keyboard.highlighted == row)
        keyboard.hover(row, false)
        #expect(keyboard.highlighted == nil)
    }

    @Test("Return or Space presses the highlighted control, ← and → adjust it if it takes them; with none, nothing")
    func pressing() {
        let keyboard = KeyHighlight()
        let log = CallLog()
        let slider = control(keyboard, 0, 0, log: log, name: "slider", adjusts: true)
        let button = control(keyboard, 0, 50, log: log, name: "button")
        #expect(!keyboard.press())
        #expect(!keyboard.adjust(1))
        keyboard.hover(slider, true)
        #expect(keyboard.press())
        #expect(keyboard.adjust(-1))
        keyboard.hover(button, true)
        #expect(!keyboard.adjust(1))
        #expect(keyboard.press())
        #expect(log.calls == ["press slider", "adjust slider -1", "press button"])
    }

    @Test("a control dimmed or gone loses the highlight; a frame that came before it registered is kept")
    func changes() {
        let keyboard = KeyHighlight()
        let id = UUID()
        keyboard.update(id, frame: CGRect(x: 0, y: 30, width: 10, height: 10))
        keyboard.register(id, .init(press: {}, opensSide: true))
        let above = control(keyboard, 0, 0)
        #expect(order(keyboard) == [above, id])
        keyboard.hover(id, true)
        #expect(keyboard.highlightedOpensSide)
        keyboard.update(id, isEnabled: false)
        #expect(keyboard.highlighted == nil)
        #expect(order(keyboard) == [above])
        keyboard.update(id, isEnabled: true)
        keyboard.hover(id, true)
        keyboard.remove(id)
        #expect(keyboard.highlighted == nil)
        #expect(order(keyboard) == [above])
        keyboard.update(id, frame: CGRect(x: 0, y: 60, width: 10, height: 10)) // a frame after it went
        #expect(order(keyboard) == [above]) // makes up no control
    }

    @Test("a highlighted control dimmed or gone under the pointer gives the highlight to the one around it (the card's Try Again in the card), so Return presses that and ↓ goes on from it")
    func changesUnderPointer() {
        let keyboard = KeyHighlight()
        let card = UUID(), button = UUID()
        keyboard.register(card, .init(frame: CGRect(x: 0, y: 0, width: 330, height: 140)))
        keyboard.register(button, .init(frame: CGRect(x: 12, y: 104, width: 80, height: 22)))
        keyboard.hover(card, true)
        keyboard.hover(button, true)
        #expect(keyboard.highlighted == button)
        keyboard.update(button, isEnabled: false) // dimmed, the pointer still on it
        #expect(keyboard.highlighted == card && keyboard.light(card).isOn)
        keyboard.update(button, isEnabled: true)
        keyboard.hover(button, true)
        #expect(keyboard.highlighted == button)
        keyboard.remove(button) // gone from under the pointer
        #expect(keyboard.highlighted == card && keyboard.light(card).isOn)
        keyboard.hover(card, false)
        #expect(keyboard.highlighted == nil)
    }

    @Test("each control's own light follows the highlight, so a move redraws the two it concerns")
    func lights() {
        let keyboard = KeyHighlight()
        let first = control(keyboard, 0, 0), second = control(keyboard, 0, 50)
        let (one, two) = (keyboard.light(first), keyboard.light(second))
        keyboard.move(1)
        #expect(one.isOn && !two.isOn)
        keyboard.move(1)
        #expect(!one.isOn && two.isOn)
        keyboard.clear()
        #expect(!one.isOn && !two.isOn)
        keyboard.hover(first, true)
        #expect(keyboard.light(first) === one && one.isOn) // the same, kept while it's there
    }

    @Test("a press from the keys that removes its control (Restore Defaults) can leave the highlight on its card's first usable row, scrolled to")
    func pressMovesToGroupsFirst() async {
        let keyboard = KeyHighlight()
        let card = UUID(), other = UUID()
        let above = UUID(), dimmed = UUID(), firstUsable = UUID(), button = UUID()
        keyboard.register(above, .init(frame: CGRect(x: 0, y: 0, width: 300, height: 22), group: other))
        keyboard.register(dimmed, .init(frame: CGRect(x: 0, y: 50, width: 300, height: 22), group: card, isEnabled: false))
        keyboard.register(firstUsable, .init(frame: CGRect(x: 0, y: 80, width: 300, height: 22), group: card))
        let pressing = Locked<Bool?>(nil)
        keyboard.register(button, .init(frame: CGRect(x: 200, y: 120, width: 80, height: 22), group: card, press: {
            pressing.withLock { $0 = keyboard.isPressing }
            keyboard.highlightFirst(in: card)
        }))
        keyboard.move(-1) // the button, last
        #expect(keyboard.highlighted == button)
        keyboard.press()
        keyboard.remove(button) // gone once pressed
        #expect(pressing.value == true)
        #expect(!keyboard.isPressing)
        await TestWait.until { keyboard.highlighted == firstUsable }
        #expect(keyboard.highlighted == firstUsable)
        #expect(keyboard.revealed == firstUsable)
    }

    @Test("from a control that shows a reason, the next move goes by the order as the keys came onto it: its caption moving Change… under it never sends ↓ back (N2)")
    func orderKeptWhileAReasonShows() {
        let keyboard = KeyHighlight()
        // Settings → General: Change… at the right, Reopen under the status line, Auto-Pause under the card.
        let change = control(keyboard, 400, 30)
        let reopen = UUID()
        keyboard.register(reopen, .init(frame: CGRect(x: 70, y: 45, width: 80, height: 22), explains: true))
        let autoPause = control(keyboard, 0, 120)
        keyboard.move(1)
        keyboard.move(1)
        #expect(keyboard.highlighted == reopen)
        // Its caption shows under it: the card grows, and Change…, centered in it, goes below Reopen's top.
        keyboard.update(change, frame: CGRect(x: 400, y: 52, width: 44, height: 22))
        #expect(keyboard.rows == [[reopen], [change], [autoPause]]) // the order now
        keyboard.move(1)
        #expect(keyboard.highlighted == autoPause) // not back to Change…
        keyboard.update(change, frame: CGRect(x: 400, y: 30, width: 44, height: 22)) // the caption gone
        keyboard.move(-1)
        #expect(keyboard.highlighted == reopen)
        keyboard.update(change, frame: CGRect(x: 400, y: 52, width: 44, height: 22))
        keyboard.move(-1)
        #expect(keyboard.highlighted == change) // up, as it came
    }

    @Test("the order kept from a control that shows a reason is dropped once a control comes or goes, and the pointer's highlight never keeps one (N2)")
    func keptOrderDropped() {
        let keyboard = KeyHighlight()
        let first = control(keyboard, 0, 0)
        let explaining = UUID()
        keyboard.register(explaining, .init(frame: CGRect(x: 0, y: 40, width: 44, height: 22), explains: true))
        keyboard.move(1)
        keyboard.move(1)
        #expect(keyboard.highlighted == explaining)
        let added = control(keyboard, 0, 60) // a row that came under it
        keyboard.move(1)
        #expect(keyboard.highlighted == added)
        keyboard.move(-1)
        #expect(keyboard.highlighted == explaining)
        keyboard.hover(explaining, true) // the pointer onto it: the order now
        keyboard.update(added, frame: CGRect(x: 0, y: 20, width: 44, height: 22))
        keyboard.move(1)
        #expect(keyboard.highlighted == first) // round to the first; by the order kept, it was `added`
    }

    @Test("out of a field that takes no highlight, the first row under it lights up, not one beside it; with none under it, the first row (N4)")
    func firstBelow() {
        let keyboard = KeyHighlight()
        let sortBy = control(keyboard, 300, 4) // beside the search field (0…22)
        let firstApp = control(keyboard, 0, 40)
        _ = control(keyboard, 0, 80)
        keyboard.highlightFirst(below: 22)
        #expect(keyboard.highlighted == firstApp && keyboard.light(firstApp).byKeys)
        keyboard.clear()
        keyboard.highlightFirst(below: 500)
        #expect(keyboard.highlighted == sortBy)
    }

    @Test("a control only Tab stops on (a search's ✕): Tab and Shift-Tab reach it in reading order, ↑ ↓, Home, End and ← → go past it as before; from it, ↓ and ↑ go on to the next control that way, and Page Down to the next (R3)")
    func tabOnly() {
        let keyboard = KeyHighlight()
        let clear = UUID()
        keyboard.register(clear, .init(frame: CGRect(x: 200, y: 0, width: 24, height: 24), press: {}, tabOnly: true))
        let sortBy = control(keyboard, 300, 2) // beside it, in its row
        let first = control(keyboard, 0, 40)
        let last = control(keyboard, 0, 80)
        keyboard.step(1)
        #expect(keyboard.highlighted == clear) // Tab: the first in reading order
        keyboard.step(1)
        #expect(keyboard.highlighted == sortBy)
        keyboard.step(-1)
        #expect(keyboard.highlighted == clear)
        keyboard.move(1) // ↓ from it: the next control the arrows stop on
        #expect(keyboard.highlighted == sortBy)
        keyboard.step(-1)
        keyboard.move(-1) // ↑ from it: round to the last
        #expect(keyboard.highlighted == last)
        keyboard.clear()
        keyboard.move(1) // ↓ from nothing: the first the arrows stop on, as before
        #expect(keyboard.highlighted == sortBy)
        #expect(!keyboard.moveInRow(-1)) // ← from Sort by: nothing to its left for the arrows
        keyboard.move(-1)
        #expect(keyboard.highlighted == last) // ↑ round, past it
        keyboard.jump(.first)
        #expect(keyboard.highlighted == sortBy) // Home
        keyboard.step(-1)
        keyboard.jump(.pageDown)
        #expect(keyboard.highlighted == sortBy) // Page Down from it: the next
        keyboard.step(-1)
        keyboard.jump(.pageUp)
        #expect(keyboard.highlighted == clear) // Page Up from it: none before, it stays
        keyboard.clear()
        keyboard.highlightFirst(below: 30)
        #expect(keyboard.highlighted == first)
    }

    @Test("with nothing highlighted, ↓ and ↑ go on from a control only Tab stops on that has the keyboard's focus, to the next the arrows stop on that way, not from the top or the bottom (R5)")
    func arrowsFromFocusedTabOnly() {
        let keyboard = KeyHighlight()
        let top = control(keyboard, 0, 0)
        let clear = UUID()
        keyboard.register(clear, .init(frame: CGRect(x: 0, y: 40, width: 24, height: 24), press: {}, tabOnly: true))
        let below = control(keyboard, 0, 80)
        _ = control(keyboard, 0, 120)
        keyboard.focus(clear, true)
        keyboard.move(1)
        #expect(keyboard.highlighted == below)
        keyboard.clear()
        keyboard.move(-1)
        #expect(keyboard.highlighted == top)
    }

    @Test("the pointer never takes a list that's one stop (the logs' entries): nothing lit, the focus's tint kept, Return and Space left to it; the keys still stop on it (R2)")
    func pointerSkipsScrollStop() {
        let keyboard = KeyHighlight()
        let save = control(keyboard, 0, 300)
        let list = UUID()
        keyboard.register(list, .init(frame: CGRect(x: 0, y: 0, width: 300, height: 200), scroll: { _ in true }))
        keyboard.focus(save, true) // a click's focus on Save…
        keyboard.hover(list, true)
        #expect(keyboard.highlighted == nil && !keyboard.hidesFocus)
        keyboard.hover(save, true)
        #expect(keyboard.highlighted == save)
        keyboard.hover(save, false) // back onto the list around it
        #expect(keyboard.highlighted == nil)
        keyboard.move(-1)
        #expect(keyboard.highlighted == list) // the keys' stop, as before
    }

    @Test("a list that's one stop scrolls with ↑ and ↓ while it's highlighted, until its end (the logs' entries, R6)")
    func scrolling() {
        let keyboard = KeyHighlight()
        let log = CallLog()
        let list = UUID()
        var atEnd = false
        keyboard.register(list, .init(frame: CGRect(x: 0, y: 0, width: 300, height: 200), scroll: { step in
            log.calls.append("scroll \(step)")
            return !atEnd
        }))
        #expect(!keyboard.scroll(1)) // nothing highlighted
        keyboard.move(1)
        #expect(keyboard.scroll(1) && keyboard.scroll(-1))
        atEnd = true
        #expect(!keyboard.scroll(1))
        #expect(log.calls == ["scroll 1", "scroll -1", "scroll 1"])
    }

    @Test("a control gone and shown again keeps the Light its view still observes: the keys light it, out until then (K3-2 of 11-11)")
    func lightKeptThroughRemoval() {
        let keyboard = KeyHighlight()
        let row = control(keyboard, 0, 0)
        let light = keyboard.light(row) // what its view read as it was drawn
        keyboard.move(1)
        #expect(light.isOn && light.byKeys)
        keyboard.remove(row) // its window closed
        #expect(keyboard.highlighted == nil && !light.isOn && !light.byKeys)
        // Shown again, its body not drawn anew: the same id registers.
        keyboard.register(row, .init(frame: CGRect(x: 0, y: 0, width: 44, height: 22)))
        keyboard.move(1)
        #expect(keyboard.light(row) === light)
        #expect(light.isOn && light.byKeys)
    }

    @Test("the lights kept for controls gone stay within bounds as views come and go with new ids (the diff review's R3)")
    func keptLightsBounded() {
        let keyboard = KeyHighlight()
        for index in 0..<(KeyHighlight.keptLights * 2) {
            let row = control(keyboard, 0, CGFloat(index))
            _ = keyboard.light(row)
            keyboard.remove(row)
        }
        #expect(keyboard.lightCount <= KeyHighlight.keptLights + 1)
    }

    @Test("past the bound, a window just closed keeps its controls' lights, to show again; the oldest gone ones are let go (C-1 of 1.4.2's review)")
    func closedWindowKeepsItsLightsPastTheBound() {
        let keyboard = KeyHighlight()
        let stale = (0..<KeyHighlight.keptLights).map { index in
            let row = control(keyboard, 0, CGFloat(index))
            _ = keyboard.light(row)
            return row
        }
        stale.forEach(keyboard.remove)
        let row = control(keyboard, 0, 1000)
        let light = keyboard.light(row)
        keyboard.move(1)
        keyboard.remove(row) // its window closed
        keyboard.register(row, .init(frame: CGRect(x: 0, y: 1000, width: 44, height: 22))) // shown again
        keyboard.move(1)
        #expect(keyboard.light(row) === light && light.isOn)
        #expect(keyboard.lightCount <= KeyHighlight.keptLights + 1)
    }
}
