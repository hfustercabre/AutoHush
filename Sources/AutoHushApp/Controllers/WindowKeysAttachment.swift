import AppKit

/// What ties a window's keys (`WindowKeys`) to its window, for the windows
/// whose keys are watched only while they're open (`HostedWindowController`'s
/// and the logs window): the focus let go and Zoom told where the highlight
/// is (A3) from the start, and the keys taken before the focused control
/// (`KeyDownMonitor`) from when the window shows until it closes. What each
/// key does stays the window's (`handle`). Settings keeps its own: its
/// monitor lasts as long as the app.
@MainActor
final class WindowKeysAttachment {
    /// How the keys are watched: the real monitor, but in tests.
    struct Monitor {
        var install: @MainActor (@escaping @MainActor (KeyDownMonitor.Key) -> Bool) -> Any? = { KeyDownMonitor.install($0) }
        var remove: @MainActor (Any) -> Void = { NSEvent.removeMonitor($0) }
    }

    private weak var window: NSWindow?
    private let monitor: Monitor
    /// The window's own handling of a key: whether it took it.
    private let handle: @MainActor (KeyDownMonitor.Key) -> Bool
    private var installed: Any?
    private var closeObserver: (any NSObjectProtocol)?

    /// `keys` let go of the focus in `window`, and its highlight is placed in
    /// the window's content (for Zoom and VoiceOver's cursor).
    init(_ keys: WindowKeys, to window: NSWindow, monitor: Monitor = Monitor(),
         handle: @escaping @MainActor (KeyDownMonitor.Key) -> Bool) {
        self.window = window
        self.monitor = monitor
        self.handle = handle
        keys.dropFocus = { [weak window] in _ = window?.makeFirstResponder(nil) }
        keys.highlight.place { [weak window] in window?.contentView }
    }

    /// Whether its keys are watched now (the window shows).
    var isWatching: Bool { installed != nil }

    /// The window shows: its keys are watched until it closes; shown again
    /// while open, still once.
    func watch() {
        guard installed == nil, let window else { return }
        installed = monitor.install(handle)
        guard installed != nil else { return } // no monitor: nothing to remove at the close
        closeObserver = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window,
                                                               queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.stopWatching() }
        }
    }

    /// The window closed: its keys aren't watched until it shows again.
    func stopWatching() {
        if let installed { monitor.remove(installed) }
        installed = nil
        if let closeObserver { NotificationCenter.default.removeObserver(closeObserver) }
        closeObserver = nil
    }
}
