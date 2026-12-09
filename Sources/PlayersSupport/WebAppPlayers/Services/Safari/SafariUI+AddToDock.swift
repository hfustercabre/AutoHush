import AppKit
import ApplicationServices
import AutoHushKit
import os

extension SafariUI {
    package func addToDock(_ url: URL, dialogShown: @escaping @Sendable (CGRect) -> Void) async -> AddToDockResult {
        // Cancelled already, Safari isn't even brought to the front (R-1 of
        // the 1.4.15 review).
        guard !Task.isCancelled else { return .cancelled }
        guard NSRunningApplication.running(Self.bundleID) != nil else {
            logger.error("Add to Dock: Safari isn’t running")
            return .unavailable
        }
        // The user's click on Add to Dock put AutoHush in front: Safari shows
        // its dialog only while it's the active app, and its menu is looked
        // up afresh once it is.
        await Self.bringSafariToFront()
        // Cancelled meanwhile, nothing is pressed: no dialog to cancel (R1 of
        // the 2026-12-09 fixes' diff review).
        guard !Task.isCancelled else { return .cancelled }
        // From here on, a late look left by an earlier add stops: a dialog
        // shown now is this add's (R-1 of the 1.4.14 review).
        let add = Self.startAdd()
        let pressed = await Self.queue.run { () -> AXError? in
            guard let app = Self.safariElement(), let item = Self.addToDockItem(in: app) else { return nil }
            return AXUIElementPerformAction(item, kAXPressAction as CFString)
        }
        guard let pressed else {
            logger.error("Add to Dock: Safari’s menu item wasn’t found")
            return .unavailable
        }
        guard pressed == .success else {
            logger.error("Add to Dock: pressing Safari’s menu item failed (\(pressed.rawValue, privacy: .public))")
            return .unavailable
        }
        // The dialog, once it shows, with its address set back to the one
        // typed if the page moved.
        // Timed on a clock the Mac's time setting doesn't move (C-2 of the
        // 1.4.14 review).
        let deadline = ContinuousClock.now + .seconds(Self.dialogTimeout)
        var shows = false
        // Cancelled meanwhile, it stops looking (a sleep then returns at
        // once): a dialog shown by then is cancelled below.
        while !shows, ContinuousClock.now < deadline, !Task.isCancelled {
            shows = await Self.queue.run { () -> Bool in
                guard let app = Self.safariElement(), Self.find("AddToDockFormAddButton", in: app) != nil else { return false }
                if let field = Self.find("AddToDockFormURLTextField", in: app) {
                    let shown = field.string(kAXValueAttribute).flatMap(URL.init(string:))
                    if shown.flatMap({ $0.host() }).map(WebAddress.siteHost) != url.host().map(WebAddress.siteHost) {
                        AXUIElementSetAttributeValue(field, kAXValueAttribute as CFString, url.absoluteString as CFString)
                    }
                }
                return true
            }
            if !shows { try? await Task.sleep(for: .milliseconds(200)) }
        }
        guard shows || !Task.isCancelled else {
            // Its menu item was pressed: a dialog that still comes soon after
            // is this one's, cancelled rather than left open unwatched (R4 of
            // 11-19's diff review).
            let cancelled = await Self.cancelLateDialog(for: Self.lateDialogLook(timedOut: false), add: add)
            logger.notice("Add to Dock cancelled before Safari’s dialog came\(cancelled ? "; it came then, and was cancelled" : "", privacy: .public)")
            return .cancelled
        }
        guard shows else {
            // Pressed too, its dialog may still come: cancelled then, not
            // left open over the tab AutoHush closes (K4-1 of the 2026-12-08
            // check).
            let cancelled = await Self.cancelLateDialog(for: Self.lateDialogLook(timedOut: true), add: add)
            logger.error("Add to Dock: Safari’s dialog didn’t come within \(Int(Self.dialogTimeout), privacy: .public) s\(cancelled ? "; it came then, and was cancelled" : "", privacy: .public)")
            return .unavailable
        }
        // Where it shows, so AutoHush's window can move off it.
        if let frame = await Self.queue.run({ () -> CGRect? in
            guard let app = Self.safariElement(), let button = Self.find("AddToDockFormAddButton", in: app) else { return nil }
            return Self.sheet(around: button)?.frame
        }) {
            dialogShown(frame)
        }
        // The user names the web app and clicks Add (or Cancel) there.
        var watch = DialogWatch()
        while !Task.isCancelled {
            let look = await Self.queue.run { () -> DialogLook in
                guard let app = Self.safariElement() else { return .absent }
                if Self.find("AddToDockFormAddButton", in: app) != nil { return .shown }
                // Not found: only a miss if Safari answers at all.
                return (try? app.readChildren(timeout: Self.timeout)) == nil ? .unreadable : .absent
            }
            guard !watch.closes(after: look) else { return .closed }
            try? await Task.sleep(for: .seconds(Self.dialogCheckInterval))
        }
        let cancelFound = await Self.queue.run { () -> Bool in
            guard let app = Self.safariElement(), let button = Self.find("AddToDockFormCancelButton", in: app) else { return false }
            AXUIElementPerformAction(button, kAXPressAction as CFString)
            return true
        }
        let result = Self.cancelResult(cancelFound: cancelFound)
        logger.notice("Add to Dock cancelled\(result == .closed ? " once Safari’s dialog had closed" : "", privacy: .public)")
        return result
    }

    /// How long a dialog that may still come is looked for, once AutoHush
    /// stopped waiting for it: a cancel's `lateDialogWait`; after the
    /// timeout, Safari slow already, `lateDialogAfterTimeoutWait`.
    static func lateDialogLook(timedOut: Bool) -> TimeInterval {
        timedOut ? lateDialogAfterTimeoutWait : lateDialogWait
    }

    /// After a cancel or the timeout before the dialog came: looks for it
    /// for `span`, without a cancelled task's sleeps (which return at once),
    /// and presses its Cancel if one shows. Any Add to Dock dialog then is
    /// this one's, whatever address it shows (the page may have moved),
    /// until another add starts (`add` no longer the latest: R-1 of the
    /// 1.4.14 review; the user can start one at once after a cancel). Bound
    /// by time, not by a count of looks: a Safari that doesn't answer makes
    /// each look take seconds (the 2026-12-08 check's fixes, diff review
    /// F1); timed on a clock the Mac's time setting doesn't move (C-2 of
    /// the 1.4.14 review). Whether it did.
    private static func cancelLateDialog(for span: TimeInterval, add: Int) async -> Bool {
        await lookForLateDialog(for: span, add: add) { stillLatest in
            await queue.run { () -> Bool in
                // Checked again here, where the press is: another add may
                // have started during the wait.
                guard stillLatest(), let app = safariElement(),
                      let cancel = find("AddToDockFormCancelButton", in: app) else { return false }
                return AXUIElementPerformAction(cancel, kAXPressAction as CFString) == .success
            }
        }
    }

    /// `cancelLateDialog`'s looks: `press` (given whether `add` is still the
    /// latest, to check where it presses) every 0.2 s (`wait`) until it
    /// pressed, `span` is over, or another add started. Whether it pressed.
    static func lookForLateDialog(for span: TimeInterval, add: Int,
                                  press: @Sendable (_ stillLatest: @escaping @Sendable () -> Bool) async -> Bool,
                                  wait: @Sendable (TimeInterval) async -> Void = { await wait(seconds: $0) }) async -> Bool {
        let deadline = ContinuousClock.now + .seconds(span)
        while isLatestAdd(add) {
            if await press({ isLatestAdd(add) }) { return true }
            guard ContinuousClock.now + .milliseconds(200) < deadline else { return false }
            await wait(0.2)
        }
        return false
    }

    /// Adds to the Dock started in this process, the last one's number.
    private static let adds = OSAllocatedUnfairLock(initialState: 0)

    /// A new add starts: its number, which makes an earlier one's late look
    /// stop (`isLatestAdd`).
    static func startAdd() -> Int {
        adds.withLock { count in
            count += 1
            return count
        }
    }

    /// Whether no add started after `add`.
    static func isLatestAdd(_ add: Int) -> Bool {
        adds.withLock { $0 == add }
    }

    /// A wait a cancelled task can't cut short.
    private static func wait(seconds: TimeInterval) async {
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            DispatchQueue.global().asyncAfter(deadline: .now() + seconds) { done.resume() }
        }
    }

    /// Makes Safari the active app, and waits a moment for it to be.
    @MainActor
    private static func bringSafariToFront() async {
        guard let safari = NSRunningApplication.running(bundleID), !safari.isActive else { return }
        safari.activate()
        // On a clock the Mac's time setting doesn't move; cancelled, it stops
        // at once rather than spin (a cancelled sleep returns at once; L2 of
        // the 1.4.14 fixes' diff review).
        let deadline = ContinuousClock.now + .seconds(2)
        while !safari.isActive, ContinuousClock.now < deadline, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(100))
        }
        try? await Task.sleep(for: .milliseconds(300))
    }

    /// One look at the open dialog: there, not found, or Safari didn't answer.
    enum DialogLook: Equatable { case shown, absent, unreadable }

    /// Whether the dialog closed, from the looks at it: only once Safari
    /// answered without it `missesToClose` times, no look finding it in
    /// between. A look Safari didn't answer (busy) counts for nothing
    /// (checked-webapps-5 of 2026-11-19's bug hunt), nor does a single miss.
    struct DialogWatch {
        static let missesToClose = 3
        private var misses = 0

        mutating func closes(after look: DialogLook) -> Bool {
            switch look {
            case .shown: misses = 0
            case .unreadable: break
            case .absent: misses += 1
            }
            return misses >= Self.missesToClose
        }
    }

    /// Cancelled while the dialog was watched: cancelled when its Cancel
    /// was found and pressed; with none to press, it had closed before the
    /// watch said so (`DialogWatch` waits for several looks; Safari may not
    /// answer while it makes the web app), maybe with Add: closed, so the
    /// web app that may come is taken away (K4a-1 of 11-27). Closed with
    /// Cancel, or still open with Safari not answering, no web app comes,
    /// and looking for one for a while does no harm.
    static func cancelResult(cancelFound: Bool) -> AddToDockResult {
        cancelFound ? .cancelled : .closed
    }

    /// File → Add to Dock…, by either name Safari gives it.
    static func addToDockItem(in app: AXUIElement) -> AXUIElement? {
        menuItem("AddToDock", in: app) ?? menuItem("generateWebAppForCurrentPage:", in: app)
    }

    /// The sheet `element` is in: the dialog.
    private static func sheet(around element: AXUIElement) -> AXUIElement? {
        var node = element
        for _ in 0..<parentDepth {
            guard let parent = node.element(kAXParentAttribute, timeout: timeout) else { return nil }
            if parent.string(kAXRoleAttribute) == "AXSheet" { return parent }
            node = parent
        }
        return nil
    }
}
