import AppKit
import Testing
@testable import AutoHushApp
import AutoHushTestSupport

/// What has the keyboard in a window, as its keys read it (`WindowKeyPress`).
@Suite("WindowKeyPress", .application)
@MainActor
struct WindowKeyPressTests {
    /// ↓ in `window`, with macOS's keyboard navigation setting `fullKeyboardAccess`.
    private func down(in window: NSWindow, fullKeyboardAccess: Bool = false) throws -> WindowKeyPress {
        try #require(WindowKeyPress(125, flags: [], windowNumber: window.windowNumber, in: window,
                                    fullKeyboardAccess: { fullKeyboardAccess }))
    }

    @Test("only text that takes what's typed is a field; text that can only be selected (a value in Diagnostics or About) is not (K3b-6)")
    func onlyEditableTextIsAField() throws {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.titled, .closable],
                              backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let content = try #require(window.contentView)
        let field = NSTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 20))
        let selectable = NSTextView(frame: NSRect(x: 0, y: 40, width: 200, height: 20))
        selectable.isEditable = false
        content.addSubview(field)
        content.addSubview(selectable)
        #expect(window.makeFirstResponder(field))
        #expect(try down(in: window).focus == .textField)
        #expect(window.makeFirstResponder(selectable))
        #expect(try down(in: window).focus == .none)
        #expect(try down(in: window, fullKeyboardAccess: true).focus == .control)
    }

    @Test("a field taking the keyboard lets go of the keys' highlight; text that can only be selected, only when a click put it there (C-7 of 1.4.13's review)")
    func whatLetsGoOfTheHighlight() {
        let field = NSTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 20))
        let selectable = NSTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 20))
        selectable.isEditable = false
        #expect(WindowKeyPress.letsGoOfHighlight(field, during: nil))
        #expect(WindowKeyPress.letsGoOfHighlight(field, during: .keyDown))
        #expect(!WindowKeyPress.letsGoOfHighlight(selectable, during: nil))
        #expect(!WindowKeyPress.letsGoOfHighlight(selectable, during: .keyDown))
        for click in [NSEvent.EventType.leftMouseDown, .rightMouseDown, .otherMouseDown] {
            #expect(WindowKeyPress.letsGoOfHighlight(selectable, during: click))
        }
        #expect(!WindowKeyPress.letsGoOfHighlight(NSView(), during: .leftMouseDown))
        #expect(!WindowKeyPress.letsGoOfHighlight(nil, during: .leftMouseDown))
    }
}
