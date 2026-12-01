import AppKit
import Testing
@testable import AutoHushApp
import AutoHushTestSupport

/// A window's keys tied to it (`WindowKeysAttachment`): watched once from
/// when it shows until it closes, again when it shows again; the focus let
/// go in that window; each key handed to the window's own handling.
@Suite("Window keys attachment", .application)
@MainActor
final class WindowKeysAttachmentTests {
    var installed: [@MainActor (KeyDownMonitor.Key) -> Bool] = []
    var removed = 0

    private func makeWindow() -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.titled, .closable],
                              backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        return window
    }

    /// The window closes, as AppKit tells it (a test's window, never shown,
    /// closes only once).
    private func closes(_ window: NSWindow) {
        NotificationCenter.default.post(name: NSWindow.willCloseNotification, object: window)
    }

    private func attach(_ keys: WindowKeys, to window: NSWindow,
                        handle: @escaping @MainActor (KeyDownMonitor.Key) -> Bool = { _ in false }) -> WindowKeysAttachment {
        WindowKeysAttachment(keys, to: window, monitor: .init(
            install: { [weak self] handler in
                self?.installed.append(handler)
                return NSObject()
            },
            remove: { [weak self] _ in self?.removed += 1 }), handle: handle)
    }

    @Test("watched once while it shows, however often shown; no longer once it closes; again when it shows again")
    func watchedWhileOpen() {
        let window = makeWindow()
        let attachment = attach(WindowKeys(), to: window)
        #expect(!attachment.isWatching && installed.isEmpty) // made, not shown yet
        attachment.watch()
        attachment.watch() // shown again while open
        #expect(attachment.isWatching && installed.count == 1)

        closes(window)
        #expect(!attachment.isWatching && removed == 1)
        attachment.stopWatching() // nothing left to remove
        #expect(removed == 1)

        attachment.watch()
        #expect(attachment.isWatching && installed.count == 2)
        closes(window)
        #expect(removed == 2)
    }

    @Test("each key goes to the window's own handling, which says whether it took it")
    func keysHandedToTheWindow() throws {
        let window = makeWindow()
        var got: [UInt16] = []
        let attachment = attach(WindowKeys(), to: window) { key in
            got.append(key.keyCode)
            return key.keyCode == 125
        }
        attachment.watch()
        let handler = try #require(installed.first)
        let down = KeyDownMonitor.Key(keyCode: 125, flags: [], characters: nil, windowNumber: window.windowNumber, hasWindow: true)
        let left = KeyDownMonitor.Key(keyCode: 123, flags: [], characters: nil, windowNumber: window.windowNumber, hasWindow: true)
        #expect(handler(down))
        #expect(!handler(left))
        #expect(got == [125, 123])
        attachment.stopWatching()
    }

    @Test("the keys let go of the focus in its window")
    func dropsFocus() {
        let window = makeWindow()
        let field = NSTextField(frame: NSRect(x: 10, y: 10, width: 120, height: 22))
        window.contentView?.addSubview(field)
        let keys = WindowKeys()
        let attachment = attach(keys, to: window)
        window.makeFirstResponder(field)
        #expect(window.firstResponder !== window)
        keys.dropFocus()
        #expect(window.firstResponder === window)
        _ = attachment
    }
}
