import CoreGraphics
import Foundation
import Testing
@testable import AutoHushApp
import AutoHushTestSupport

extension KeyHighlightTests {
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
}
