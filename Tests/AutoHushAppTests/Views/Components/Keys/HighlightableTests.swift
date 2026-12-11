import AppKit
import SwiftUI
import Testing
@testable import AutoHushApp
import AutoHushTestSupport

/// The frames the keys' controls tell their highlight (`Highlightable`),
/// in a scrolled list of their own.
@Suite("Highlightable", .application, .waitsTimeLimit)
@MainActor
struct HighlightableTests {
    /// `count` rows 30 pt tall in a window that shows 10 of them, made
    /// lazily, as a grouped Form makes its rows.
    private func rows(_ keyboard: KeyHighlight, count: Int) async throws -> (NSWindow, NSScrollView) {
        func row(_ index: Int) -> some View {
            Text(verbatim: "Row \(index)").frame(maxWidth: .infinity, minHeight: 30).modifier(Highlightable(press: {}))
        }
        let content = ScrollViewReader { scroller in
            ScrollView {
                LazyVStack(spacing: 0) { ForEach(0..<count, id: \.self, content: row) }
            }
            .revealsKeyHighlight(with: scroller, animated: false)
        }.environment(keyboard)
        let window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 300, height: 300), styleMask: [.titled],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: content)
        window.orderFront(nil)
        func scrollView(in view: NSView) -> NSScrollView? {
            view as? NSScrollView ?? view.subviews.lazy.compactMap(scrollView).first
        }
        await TestWait.until { window.contentView.flatMap(scrollView) != nil }
        return (window, try #require(window.contentView.flatMap(scrollView)))
    }

    private func scroll(_ scroll: NSScrollView, toBottom: Bool) {
        let end = max(0, (scroll.documentView?.frame.height ?? 0) - scroll.contentView.bounds.height)
        let flipped = scroll.documentView?.isFlipped ?? true
        scroll.contentView.scroll(to: NSPoint(x: 0, y: toBottom == flipped ? end : 0))
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    @Test("rows of a lazy list scrolled out and back where they were keep their frames, though SwiftUI tells none again (K3b-4)")
    func lazyRowsKeepFrames() async throws {
        let keyboard = KeyHighlight()
        keyboard.followsPointer = false
        let (window, scroll) = try await rows(keyboard, count: 300)
        defer { window.close() }
        await TestWait.until { keyboard.controls.count > 3 && !keyboard.controls.values.contains { $0.frame == .zero } }
        let shown = keyboard.controls.mapValues(\.frame)
        let top = try #require(shown.min { $0.value.minY < $1.value.minY })
        self.scroll(scroll, toBottom: true)
        await TestWait.until { keyboard.controls[top.key] == nil } // out of sight: gone
        self.scroll(scroll, toBottom: false)
        // Back where it was: a slow runner may take a while (10 yields
        // weren't enough on macOS 15's CI, 2026-12-11).
        await TestWait.until(otherwise: { "\(String(describing: keyboard.controls[top.key]?.frame))" }) {
            keyboard.controls[top.key]?.frame == top.value
        }
        #expect(!keyboard.controls.values.contains { $0.frame == .zero })
    }
}
