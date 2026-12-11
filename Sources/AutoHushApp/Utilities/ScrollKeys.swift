import AppKit

/// A scroll view the keys move where nothing in it takes them (the logs'
/// entries, an update's release notes): ↑ and ↓ about two lines, Page Up
/// and Page Down a page, Home and End to the top and the end (KB7, the
/// a11y audit, 2026-11-06; R5 and R6, the user, 2026-11-10: reach every
/// control).
@MainActor
enum ScrollKeys {
    /// How far ↑ or ↓ goes.
    static let line: CGFloat = 40

    /// Scrolls `scrollView` for `key`; `false` for a key it doesn't take,
    /// or ↑ or ↓ already at that end, so the key can go on.
    @discardableResult static func scroll(_ scrollView: NSScrollView, _ key: HighlightKey) -> Bool {
        scrolled(scrollView, key) != nil
    }

    /// Where `key` takes `scrollView`, from the top, without moving it; `nil`
    /// as `scroll`'s `false`. For a scroll view SwiftUI keeps its own place
    /// in, which a move of its clip view would be undone by (the logs'
    /// entries on macOS 15: R-1 of 1.4.18's diff review, 2026-12-11).
    static func target(_ scrollView: NSScrollView, _ key: HighlightKey) -> CGFloat? {
        guard let document = scrollView.documentView else { return nil }
        let clip = scrollView.contentView
        let visible = clip.documentVisibleRect
        let range = max(0, document.frame.height - visible.height)
        // From the top, whichever way the document's coordinates go.
        let fromTop = document.isFlipped ? visible.minY : range - visible.minY
        let page = max(visible.height - scrollView.verticalPageScroll, visible.height / 2)
        let target: CGFloat
        switch key {
        case .up:
            guard fromTop > 0.5 else { return nil }
            target = fromTop - line
        case .down:
            guard fromTop < range - 0.5 else { return nil }
            target = fromTop + line
        case .pageUp: target = fromTop - page
        case .pageDown: target = fromTop + page
        case .home: target = 0
        case .end: target = range
        default: return nil
        }
        return min(max(target, 0), range)
    }

    /// Scrolls `scrollView` for `key` and says where to, from the top; `nil`
    /// as `scroll`'s `false`.
    private static func scrolled(_ scrollView: NSScrollView, _ key: HighlightKey) -> CGFloat? {
        guard let document = scrollView.documentView, let fromTop = target(scrollView, key) else { return nil }
        let clip = scrollView.contentView
        let range = max(0, document.frame.height - clip.documentVisibleRect.height)
        clip.scroll(to: NSPoint(x: clip.documentVisibleRect.minX, y: document.isFlipped ? fromTop : range - fromTop))
        scrollView.reflectScrolledClipView(clip)
        return fromTop
    }
}
