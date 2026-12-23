import AppKit
import SwiftUI
import Testing
@testable import AutoHushApp
import AutoHushTestSupport

/// Settings → About's Updates, its controls as the keys reach them.
@Suite("UpdatesCard", .application, .waitsTimeLimit)
@MainActor
struct UpdatesCardTests {
    @Test("Check Now is dimmed while an update installs, for the keys too (K2-3)")
    func checkNowWhileInstalling() async throws {
        let actions = FakeAppActions(), updates = FakeUpdateCommands()
        let keyboard = KeyHighlight()
        keyboard.followsPointer = false
        let window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 500, height: 500), styleMask: [.titled],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: UpdatesCard(model: .forTests(actions: actions, updates: updates)).environment(keyboard))
        window.orderFront(nil)
        defer { window.close() }
        func dimmed() -> Set<UUID> { Set(keyboard.controls.filter { !$0.value.isEnabled }.keys) }
        await TestWait.until { keyboard.controls.count > 3 && !keyboard.controls.values.contains { $0.frame == .zero } }
        let before = dimmed()

        updates.isInstalling = true
        await TestWait.until { dimmed() != before }
        let row = try #require(dimmed().subtracting(before).first)
        #expect(dimmed().subtracting(before).count == 1)
        keyboard.highlight(row)
        #expect(!keyboard.press() && updates.log.calls.isEmpty)

        updates.isInstalling = false // given up: it checks again
        await TestWait.until { dimmed() == before }
        keyboard.highlight(row)
        #expect(keyboard.press() && updates.log.calls == ["checkUpdates"])
    }
}
