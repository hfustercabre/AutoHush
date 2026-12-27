import AppKit
import SwiftUI

/// AutoHush's logs, from Settings → Diagnostics' Show Logs…: a window the
/// user resizes (never full screen), which opens where and as big as it
/// was left, the first time centered. It follows new lines while it's open.
@MainActor
final class LogsWindowController: PlacedWindowController, NSWindowDelegate {
    static let minimumSize = NSSize(width: 760, height: 440)
    static let initialSize = NSSize(width: 960, height: 640)
    /// Where macOS keeps the window's place and size between launches (a
    /// new name with the bigger size, so the old, smaller one isn't kept).
    static let frameName = "Logs Window"

    let model: LogsModel
    /// The highlight the keys and the pointer move through its controls and
    /// its entries, as in Settings (R6, the user, 2026-11-10: reach every
    /// control, whatever macOS's keyboard navigation setting): Return
    /// presses the lit control, there being no main button.
    let keys = WindowKeys()
    /// macOS's keyboard navigation setting, read at each key (tests set it).
    var fullKeyboardAccess: @MainActor () -> Bool = { NSApp.isFullKeyboardAccessEnabled }
    /// The keys tied to the window, watched while it's open (read by the
    /// tests, which check it stops at the close: D-5 of the 2026-12-02 check).
    private(set) var keysAttachment: WindowKeysAttachment?
    /// The event under way, as the keyboard moves (tests set it).
    var currentEvent: @MainActor () -> NSEvent.EventType? = { NSApp.currentEvent?.type }
    private var responderWatch: NSKeyValueObservation?
    /// The user holds the scroller, or a trackpad's scroll goes on.
    private var isLiveScrolling = false

    /// The window the entries scroll in, for the view's ↑ and ↓ on them
    /// (`LogsView.scrollEntries`), once there's one.
    @MainActor private final class EntriesWindow {
        weak var window: NSWindow?
    }

    /// `frameName`: where the window's place and size are kept; tests give
    /// each window a name of its own, as Settings' do.
    init(model: LogsModel, frameName: String = LogsWindowController.frameName) {
        self.model = model
        let entriesWindow = EntriesWindow()
        let hosting = NSHostingController(rootView: LogsView(model: model) { step in
            entriesWindow.window.map { Self.scrollEntries(in: $0, step > 0 ? .down : .up, follower: model.follower) } ?? false
        }.environment(keys.highlight))
        hosting.sizingOptions = []
        // As AutoHush's other windows: the title bar part of the window, its title in bold.
        super.init(content: hosting, frameName: frameName, minimumSize: Self.minimumSize, initialSize: Self.initialSize,
                   toolbar: NSToolbar(identifier: "AutoHushLogs"))
        entriesWindow.window = window
        model.follower.stepUp = { pages in
            // Minimized or hidden, SwiftUI may draw nothing, nor go back to
            // the end, until it shows again (L-2 of 1.4.24's review).
            guard let window = entriesWindow.window, window.isVisible,
                  let scrollView = window.contentView.flatMap(Self.entries(in:)),
                  let document = scrollView.documentView, document.frame.height > scrollView.contentView.bounds.height else { return false }
            for _ in 0..<pages { ScrollKeys.scroll(scrollView, .pageUp) }
            return true
        }
        window?.title = Self.title
        window?.delegate = self
        keys.returnPresses = true
        // Its search is one of Tab's stops, as a guiding window's (K3).
        keys.focusSearch = { [weak self] in
            guard let window = self?.window else { return false }
            return window.focusFirstEditableTextField(in: window.contentView)
        }
        // The search taking the keyboard, or a click on an entry's text
        // (on macOS 14 the field editor), lets go of the keys' highlight, as
        // in Settings: Space or Return then press nothing the user isn't
        // looking at (C-3 of 1.4.19's review, C-7 of 1.4.13's).
        responderWatch = window?.observe(\.firstResponder, options: [.new]) { [weak self, keys] window, _ in
            MainActor.assumeIsolated {
                let event = self?.currentEvent()
                if keys.highlight.highlighted != nil, WindowKeyPress.letsGoOfHighlight(window.firstResponder, during: event) {
                    keys.highlight.clear()
                }
            }
        }
        // The wheel, the trackpad and the scroller: the user's scroll, as
        // the keys'. As it starts (it moves a frame later), and as it goes:
        // an old mouse's has no start. As it ends, whether it reached the end.
        for name in [NSScrollView.willStartLiveScrollNotification, NSScrollView.didLiveScrollNotification,
                     NSScrollView.didEndLiveScrollNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(userScrolled), name: name, object: nil)
        }
        // The focus let go, and Zoom follows the keys' highlight (A3).
        if let window {
            keysAttachment = WindowKeysAttachment(keys, to: window) { [weak self] key in
                self?.handleKey(key.keyCode, flags: key.flags, characters: key.characters, windowNumber: key.windowNumber) == true
            }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    static var title: String {
        String(localized: "AutoHush Logs",
               table: "Logs", comment: "Title of the window that shows what AutoHush logged (opened from Settings → Diagnostics), and the name of the file its Save… writes")
    }

    func show() {
        // Shown again while open (or minimized): the search stays.
        if window?.isOpen != true {
            model.open()
            keys.highlight.clear() // nothing lit as it opens
        }
        keysAttachment?.watch()
        placeOnce()
        window?.showInFront()
    }

    /// The user scrolled something: in this window, the entries, no longer
    /// taken to the newest (`NewestFollower`). Left at their end, the
    /// follower is asked for it, as by the End key: AppKit moved them, so
    /// SwiftUI could leave the last ones, or all, undrawn
    /// (`NewestFollower.scrolls`; the scroller's click or drag, 2026-12-26).
    /// Not before the scroll ends, or it would pull at a knob still held;
    /// an old mouse's wheel, with no start or end, as it gets there. The
    /// entries may grow under a knob held there, as their rows are measured:
    /// let go of, it was still left at the end (CI, 2026-12-27).
    @objc private func userScrolled(_ notification: Notification) {
        guard let window, let scrollView = notification.object as? NSScrollView, scrollView.window === window else { return }
        switch notification.name {
        case NSScrollView.willStartLiveScrollNotification: isLiveScrolling = true
        case NSScrollView.didEndLiveScrollNotification: isLiveScrolling = false
        default: break
        }
        if notification.name != NSScrollView.didEndLiveScrollNotification {
            model.follower.letGo()
            model.follower.isLeftAtEnd = notification.name == NSScrollView.didLiveScrollNotification && ScrollKeys.isAtEnd(scrollView)
        }
        // A trackpad's scroll may end once the window closed.
        guard !isLiveScrolling, window.isOpen, model.follower.isLeftAtEnd || ScrollKeys.isAtEnd(scrollView),
              scrollView === window.contentView.flatMap(Self.entries(in:)) else { return }
        _ = model.follower.askForEnd()
    }

    func windowWillClose(_ notification: Notification) {
        isLiveScrolling = false
        model.close() // its keys stop being watched as it closes (`WindowKeysAttachment`)
    }

    /// The window's keys: Page Up and Page Down scroll the entries
    /// (`scrollEntries`), wherever the keyboard is; the others move the
    /// highlight, as `WindowKeys` takes them (`HighlightKey`), not in a
    /// sheet nor while an input method composes (`WindowKeyPress`); in the
    /// search, ↓ and Tab leave it for the first control, Shift-Tab for the
    /// last, and Tab past the last control or Shift-Tab before the first
    /// come back into it (K3, 2026-11-10), as in the other windows; the
    /// rest stays the search's. `false` leaves the key to the window; a
    /// letter typed (`characters`) with nothing focused does nothing,
    /// without AppKit's beep (K3b-2, the full check, 2026-11-27).
    func handleKey(_ keyCode: UInt16, flags: NSEvent.ModifierFlags, characters: String? = nil, windowNumber: Int) -> Bool {
        if scrollEntries(keyCode: keyCode, flags: flags, windowNumber: windowNumber) { return true }
        guard let window, let press = WindowKeyPress(keyCode, flags: flags, windowNumber: windowNumber, in: window,
                                                     fullKeyboardAccess: fullKeyboardAccess) else { return false }
        guard let key = press.key else { return WindowKeys.isTyped(characters, modifiers: flags) && press.focus == .none }
        return keys.handle(key, focus: press.focus)
    }

    /// Page Up and Page Down scroll the entries a page, Home and End to the
    /// oldest and the newest, wherever the keyboard is, the search
    /// included, where they do nothing (KB7, the a11y audit, 2026-11-06:
    /// older entries could be read only with the mouse); not while an input
    /// method composes there, whose keys are its own, as `WindowKeyPress`
    /// leaves them (app-controllers-2, 2026-11-19: Page Down for its next
    /// candidates). `false` leaves the key to the window.
    func scrollEntries(keyCode: UInt16, flags: NSEvent.ModifierFlags, windowNumber: Int) -> Bool {
        guard let window, windowNumber == window.windowNumber, window.attachedSheet == nil,
              (window.firstResponder as? NSTextView)?.hasMarkedText() != true,
              let key = HighlightKey(keyCode: keyCode, modifiers: flags), key.jump != nil else { return false }
        return Self.scrollEntries(in: window, key, follower: model.follower)
    }

    /// The entries scrolled for `key` (`ScrollKeys`), the user's scroll;
    /// `false` at that end. Let go of just before they move, as the
    /// wheel's are, or rows measured as they come into view would take
    /// them back to the newest (L-1 of 1.4.23's review). End asks the
    /// follower, as a new entry does: moved by AppKit alone, SwiftUI could
    /// leave the last entries undrawn (`NewestFollower.scrolls`).
    private static func scrollEntries(in window: NSWindow, _ key: HighlightKey, follower: NewestFollower) -> Bool {
        guard let scrollView = window.contentView.flatMap(entries(in:)) else { return false }
        if key == .end, follower.askForEnd() { return true }
        return ScrollKeys.scroll(scrollView, key) { follower.letGo() }
    }

    /// The entries' scroll view: the window's tallest.
    private static func entries(in view: NSView) -> NSScrollView? {
        var found: [NSScrollView] = []
        func walk(_ view: NSView) {
            if let scroll = view as? NSScrollView { found.append(scroll) }
            view.subviews.forEach(walk)
        }
        walk(view)
        return found.max { $0.frame.height < $1.frame.height }
    }
}
