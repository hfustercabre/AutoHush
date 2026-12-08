import ApplicationServices
import Testing
@testable import PlayerCheck

/// What a window test may try (`WindowTest`).
@Suite("playercheck: a window test", .readOnlyRun)
struct WindowTestTests {
    @Test("a window whose green button only zooms can't go full screen; one with a full screen button, or neither, is tried")
    func fullScreenByButtons() {
        #expect(!WindowTest.canGoFullScreen(buttonSubroles: [kAXCloseButtonSubrole, kAXZoomButtonSubrole, kAXMinimizeButtonSubrole, nil]))
        #expect(WindowTest.canGoFullScreen(buttonSubroles: [kAXCloseButtonSubrole, kAXFullScreenButtonSubrole, kAXMinimizeButtonSubrole]))
        #expect(WindowTest.canGoFullScreen(buttonSubroles: [nil, nil]))
    }
}
