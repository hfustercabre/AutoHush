import CoreGraphics
import Testing
@testable import PlayerCheck

/// What a stop says to the system's keyboard state as the tool ends.
@Suite("playercheck: the input block")
struct InputBlockTests {
    @Test("a stop during a desktop shortcut says no modifier is held: a flags change with no flags, marked as the tool's (K4b-1 of 11-27)")
    func modifiersReleased() throws {
        let event = try #require(InputBlock.modifiersReleased())
        #expect(event.type == .flagsChanged)
        #expect(event.flags.intersection([.maskControl, .maskAlternate, .maskShift, .maskCommand, .maskSecondaryFn]).isEmpty)
        #expect(event.getIntegerValueField(.eventSourceUserData) == InputBlock.marker)
    }
}
