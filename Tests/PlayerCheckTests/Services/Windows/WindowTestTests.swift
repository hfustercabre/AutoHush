import AppKit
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

    @Test("the app the test came from is come back to only while it runs: quit meanwhile, it isn't opened again (K4b-2 of 12-23)")
    func homeGone() {
        let home = NSRunningApplication.current
        #expect(WindowTest.running(home, stillRuns: { _ in true }) == home)
        #expect(WindowTest.running(home, stillRuns: { _ in false }) == nil)
        #expect(WindowTest.running(nil, stillRuns: { _ in true }) == nil)
    }
}
