import AppKit
import SwiftUI
import Testing
import AutoHushTestSupport
@testable import AutoHushApp

/// A name's help tag while it's cut short (`truncationHelp`, D-8 of
/// 11-11): read through `CutTextKey`, which the tag and `cutTextHelp` take
/// it from, as help tags show only to an assistive client (T-6 of
/// 2026-11-27's full check).
@MainActor
@Suite("Views: a cut name's help tag")
struct TruncationHelpTests {
    /// `name` on one line in `width` points; what `CutTextKey` says once laid out.
    private func cutText(_ name: String, width: CGFloat, minimumScale: CGFloat = 1) async -> (said: String?, window: NSWindow) {
        let said = Locked<String?>(nil), heard = Locked(false)
        let view = Text(verbatim: name)
            .lineLimit(1)
            .minimumScaleFactor(minimumScale)
            .truncationHelp(name, minimumScale: minimumScale)
            .frame(width: width, alignment: .leading)
            .onPreferenceChange(CutTextKey.self) { value in
                said.withLock { $0 = value }
                heard.withLock { $0 = true }
            }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 100), styleMask: [.titled],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view)
        window.orderFront(nil)
        window.contentView?.layoutSubtreeIfNeeded()
        await TestWait.until { heard.value }
        // Measured, then told again: a few more layouts for the measured answer.
        for _ in 0..<5 {
            window.contentView?.layoutSubtreeIfNeeded()
            try? await Task.sleep(for: .milliseconds(20))
        }
        Self.told[ObjectIdentifier(window)] = said
        return (said.value, window)
    }

    private static var told: [ObjectIdentifier: Locked<String?>] = [:]

    /// What `CutTextKey` says now in `window`'s view.
    private func told(_ window: NSWindow) -> String? {
        window.contentView?.layoutSubtreeIfNeeded()
        return Self.told[ObjectIdentifier(window)]?.value
    }

    @Test("a name cut short gets the whole name as its help tag; one that fits gets none")
    func cutNameHasHelp() async {
        let long = "A Very Long Player Name That Can’t Fit Here"
        let (_, window) = await cutText(long, width: 60)
        defer { window.close() }
        await TestWait.until { told(window) == long }
        #expect(told(window) == long)
        // Measured once the long one is: the short one, measured too, fits.
        let (_, other) = await cutText("Tunes", width: 300)
        defer { other.close() }
        let (_, control) = await cutText(long, width: 60)
        defer { control.close() }
        await TestWait.until { told(control) == long }
        #expect(told(other) == nil)
    }

    @Test("a name that fits once shrunk (its minimum scale) isn't cut: no help tag (the diff review's R4)")
    func shrunkNameHasNoHelp() async {
        let (_, window) = await cutText("Jukebox Radio", width: 70, minimumScale: 0.5)
        defer { window.close() }
        // The same name at full scale, in the same width, is cut: measured
        // once that one reads so.
        let (_, control) = await cutText("Jukebox Radio", width: 70)
        defer { control.close() }
        await TestWait.until { told(control) == "Jukebox Radio" }
        #expect(told(window) == nil)
    }

    @Test("of two cut names in one view, the first one's is told (`CutTextKey.reduce`)")
    func firstCutNameWins() {
        var value: String? = "First"
        CutTextKey.reduce(value: &value) { "Second" }
        #expect(value == "First")
        var none: String?
        CutTextKey.reduce(value: &none) { "Second" }
        #expect(none == "Second")
    }
}
