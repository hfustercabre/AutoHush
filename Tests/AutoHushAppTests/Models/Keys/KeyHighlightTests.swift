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
    func control(_ keyboard: KeyHighlight, _ x: CGFloat, _ y: CGFloat, enabled: Bool = true,
                 log: CallLog? = nil, name: String = "", adjusts: Bool = false) -> UUID {
        let id = UUID()
        keyboard.register(id, .init(frame: CGRect(x: x, y: y, width: 44, height: 22), isEnabled: enabled,
                                    press: { log?.calls.append("press \(name)") },
                                    adjust: adjusts ? { log?.calls.append("adjust \(name) \($0)") } : nil))
        return id
    }

    /// Its controls in reading order.
    private func order(_ keyboard: KeyHighlight) -> [UUID] { keyboard.rows.flatMap { $0 } }

    @Test("a control whose place another takes, before it's told gone, is no stop, nor VoiceOver's, also once the other moves on; told a new place, it is one again (the Sound Sources flake, 2026-12-15; U-1, U-2 of 1.4.19's review)")
    func controlLeftBehind() {
        let keyboard = KeyHighlight()
        keyboard.screenFrame = { $0 }
        let sort = control(keyboard, 0, 0), reverse = control(keyboard, 50, 0), magnifier = control(keyboard, 100, 0)
        #expect(order(keyboard) == [sort, reverse, magnifier])
        // The search opens: the magnifier goes, Reverse order moves into its
        // place, and SwiftUI hasn't told the magnifier gone yet.
        keyboard.update(reverse, frame: CGRect(x: 100, y: 0, width: 44, height: 22))
        #expect(order(keyboard) == [sort, reverse])
        #expect(keyboard.isLeftBehind(magnifier) && !keyboard.isLeftBehind(reverse))
        #expect(keyboard.control(around: CGRect(x: 110, y: 5, width: 20, height: 12)) == reverse) // VoiceOver's cursor
        // The window resized: Reverse order moves on, the magnifier still gone.
        keyboard.update(reverse, frame: CGRect(x: 80, y: 0, width: 44, height: 22))
        #expect(order(keyboard) == [sort, reverse])
        // Told a new place, it was there all along: a stop again.
        keyboard.update(magnifier, frame: CGRect(x: 150, y: 0, width: 44, height: 22))
        #expect(order(keyboard) == [sort, reverse, magnifier])
        // Two not yet placed (no frame) are both stops.
        let a = UUID(), b = UUID()
        keyboard.register(a, .init()); keyboard.register(b, .init())
        #expect(!keyboard.isLeftBehind(a) && !keyboard.isLeftBehind(b))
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
