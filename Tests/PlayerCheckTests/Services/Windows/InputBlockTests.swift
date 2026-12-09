import CoreGraphics
import Foundation
import Testing
@testable import PlayerCheck

/// What a stop says to the system's keyboard state as the tool ends.
@Suite("playercheck: the input block", .readOnlyRun)
struct InputBlockTests {
    @Test("a stop during a desktop shortcut says no modifier is held: a flags change with no flags, marked as the tool's (K4b-1 of 11-27)")
    func modifiersReleased() throws {
        let event = try #require(InputBlock.modifiersReleased())
        #expect(event.type == .flagsChanged)
        #expect(event.flags.intersection([.maskControl, .maskAlternate, .maskShift, .maskCommand, .maskSecondaryFn]).isEmpty)
        #expect(event.getIntegerValueField(.eventSourceUserData) == InputBlock.marker)
    }

    @Test("a stop while a drag holds the button lets it go where the pointer is: a left mouse up with no modifiers, marked as the tool's; none when no button is held, between a drag's grips too (K4-2 of the 2026-12-08 check; diff review F4)")
    func dragRelease() throws {
        let block = InputBlock()
        let point = CGPoint(x: 120, y: 80)
        #expect(block.dragRelease(at: point) == nil)
        block.dragging = true
        #expect(block.dragRelease(at: point) == nil)
        block.holdsButton = true
        let event = try #require(block.dragRelease(at: point))
        #expect(event.type == .leftMouseUp)
        #expect(event.location == point)
        #expect(event.getIntegerValueField(.mouseEventButtonNumber) == 0)
        #expect(event.flags.intersection([.maskControl, .maskAlternate, .maskShift, .maskCommand, .maskSecondaryFn]).isEmpty)
        #expect(event.getIntegerValueField(.eventSourceUserData) == InputBlock.marker)
        block.holdsButton = false
        #expect(block.dragRelease(at: point) == nil)
    }

    @Test("a drag's mouse event is posted under the posting lock, the button marked held from just before its down to just after its up, in that same hold (C-4 of the 1.4.14 review)")
    func postingMarksTheButton() {
        let block = InputBlock()
        var posted: [CGEventType] = []
        block.posting(.leftMouseDown) {
            #expect(!InputBlock.mousePosting.try())
            #expect(block.holdsButton)
            posted.append(.leftMouseDown)
        }
        #expect(block.holdsButton)
        block.posting(.leftMouseDragged) { posted.append(.leftMouseDragged) }
        #expect(block.holdsButton)
        block.posting(.leftMouseUp) {
            #expect(!InputBlock.mousePosting.try())
            #expect(block.holdsButton)
            posted.append(.leftMouseUp)
        }
        #expect(!block.holdsButton)
        #expect(posted == [.leftMouseDown, .leftMouseDragged, .leftMouseUp])
        #expect(InputBlock.mousePosting.try())
        InputBlock.mousePosting.unlock()
    }
}
