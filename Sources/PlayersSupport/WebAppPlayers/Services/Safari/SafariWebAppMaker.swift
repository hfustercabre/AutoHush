import AppKit
import ApplicationServices
import AutoHushKit

/// Makes a Safari web app from an address, the way a person does: it opens
/// the website in Safari and, once the user says to add it, opens Safari's
/// own File → Add to Dock, where the user can rename the web app and clicks
/// Add (or Cancel: then it waits for Add to Dock again), and closes the tab
/// it opened. Nothing else is created or changed; macOS has no other way to
/// make one.
///
/// Safari makes the web app from the page it shows, so the site itself must
/// show first: a site can ask something first on another of its hosts
/// (YouTube's cookie page on consent.youtube.com, in the EU), and a web app
/// made from that page would open that page, named after it. Until the site
/// shows, it waits for the user to answer there; then the user adds it.
///
/// A website that already has a web app isn't added again: that one is
/// used, and nothing is opened in Safari. Cancelling stops it (Safari's
/// dialog is cancelled too) and takes away what it left: the tab it
/// opened, and a web app Safari made all the same (Add was clicked just
/// before), quit and moved to the Trash (the user, 2026-10-22). A failed
/// add takes away its tab too.
package final class SafariWebAppMaker: WebAppMaking {
    /// Once Safari's dialog closes, how long the new web app may take to
    /// appear (as long as after AutoHush's own Add before); none by then,
    /// the dialog was closed with Cancel. One that comes later still is
    /// taken at the next Add to Dock.
    static let appearTimeout: TimeInterval = 20
    static let pollInterval: TimeInterval = 0.25
    /// While another site asks something first, how often Safari's page is
    /// looked at again.
    static let siteCheckInterval: TimeInterval = 1

    private let safari: any SafariDriving
    private let webApps: @Sendable () -> [SafariWebApp]
    private let sameSite: @Sendable (SafariWebApp, URL) -> Bool
    private let isSealed: @Sendable (URL) -> Bool
    private let checkAnswers: @Sendable (URL) async throws -> Void
    /// Quits a web app this add made after it was cancelled, and moves it to the Trash.
    private let discard: @Sendable (SafariWebApp) -> Void
    private let sleep: @Sendable (TimeInterval) async -> Void
    /// Seconds on a clock the Mac's time setting doesn't move (`Uptime`):
    /// the waits for the new web app are timed on it (P-2 of the 1.4.15
    /// review).
    private let clock: @Sendable () -> TimeInterval
    private let logger = AutoHushLogger(category: "WebAppPlayer")

    /// `webApps` lists the web apps installed now (looked at afresh);
    /// `sameSite` tells whether one opens the site at an address (another
    /// country's site of the same service counts).
    package init(
        safari: any SafariDriving = SafariUI(),
        webApps: @escaping @Sendable () -> [SafariWebApp] = { SafariWebAppFinder().webApps() },
        sameSite: @escaping @Sendable (SafariWebApp, URL) -> Bool = { $0.opens($1) },
        isSealed: @escaping @Sendable (URL) -> Bool = { SafariWebApp.isSealed(at: $0) },
        checkAnswers: @escaping @Sendable (URL) async throws -> Void = { try await WebAddress.checkAnswers($0) },
        discard: @escaping @Sendable (SafariWebApp) -> Void = { SafariWebAppMaker.quitAndTrash($0) },
        sleep: @escaping @Sendable (TimeInterval) async -> Void = { try? await Task.sleep(for: .seconds($0)) },
        clock: @escaping @Sendable () -> TimeInterval = { Uptime.now() }
    ) {
        self.safari = safari
        self.webApps = webApps
        self.sameSite = sameSite
        self.isSealed = isSealed
        self.checkAnswers = checkAnswers
        self.discard = discard
        self.sleep = sleep
        self.clock = clock
    }

    /// Throws `CancellationError` once cancelled before Add. Off the
    /// caller's actor: between its steps it lists the web apps on the disk,
    /// checks their signatures and registers the new one, which all block.
    @concurrent
    package func makeWebApp(from address: String,
                            onStep: @escaping @Sendable (WebAppMakingStep) -> Void,
                            confirmAdd: @escaping @Sendable () async -> Bool) async throws -> MadeWebApp {
        guard let url = WebAddress.url(from: address) else { throw WebAppMakingError.notAWebAddress }
        try await checkAnswers(url)
        try Task.checkCancellation()
        onStep(.checked)

        if let existing = webApps().first(where: { sameSite($0, url) }) {
            let made = MadeWebApp(bundleID: existing.bundleID, name: existing.name, url: existing.url, alreadyThere: true)
            onStep(.made(made))
            return made
        }
        guard await safari.isTrusted(prompt: true) else { throw WebAppMakingError.accessibilityDenied }

        let before = Set(webApps().map(\.bundleID))
        try Task.checkCancellation()
        // The tab in front before: never closed for this add, though it may
        // show the same site (the user's own; the diff review's R6).
        let usersTab = await safari.frontTab()
        guard await safari.open(url) else { throw WebAppMakingError.browserFailed("Safari couldn't open \(url.absoluteString)") }
        guard let tab = await safari.waitForPage() else {
            // Cancelled or failed while the page loaded: the tab opened for it
            // goes too, so a try again doesn't leave another (K4-3 of 11-11).
            await takeAway(url, since: before, tab: nil, sparing: usersTab, waitsForApp: false)
            if Task.isCancelled { throw CancellationError() }
            throw WebAppMakingError.browserFailed("the page didn't load in Safari")
        }
        // The tab to close once added, or cancelled: the one opened, also
        // once a site that asked something first shows in it (a page loading
        // keeps the tab the same, `SafariTab`; alone in its window it has no
        // tab button in Safari's Separate tab layout, so there it's left
        // open, never the wrong one closed: P-2 of 1.4.3's review, the
        // user's call). Never a tab of the user's,
        // gone to meanwhile (W-3 and F2 of 1.4.2's review). A site that answers in
        // another tab (a sign-in window) leaves both open: closing one AutoHush
        // can't tell from the user's is worse (the diff review's R2).
        let addedTab = tab
        // Add clicked in Safari's dialog: a web app may come even once cancelled.
        var addClicked = false
        do {
            try Task.checkCancellation()
            onStep(.opened)
            return try await add(url, since: before, tab: addedTab, sparing: usersTab, addClicked: &addClicked,
                                 onStep: onStep, confirmAdd: confirmAdd)
        } catch is CancellationError {
            await takeAway(url, since: before, tab: addedTab, sparing: usersTab, waitsForApp: addClicked)
            throw CancellationError()
        } catch {
            // Failed (Add to Dock not available): its tab goes; a web app an
            // earlier Add makes late is still taken at the next try.
            await takeAway(url, since: before, tab: addedTab, sparing: usersTab, waitsForApp: false)
            throw error
        }
    }

    /// From the page loaded in Safari: Add to Dock, once the site itself
    /// shows and the user clicked, until a new web app comes.
    private func add(_ url: URL, since before: Set<String>, tab addedTab: SafariTab, sparing usersTab: SafariTab?,
                     addClicked: inout Bool,
                     onStep: @escaping @Sendable (WebAppMakingStep) -> Void,
                     confirmAdd: @escaping @Sendable () async -> Bool) async throws -> MadeWebApp {
        let site = url.host() ?? url.absoluteString
        var asking: String?
        while true {
            if let shown = await safari.frontPageURL(), !WebAddress.isSameSite(shown, as: url) {
                let host = shown.host() ?? shown.absoluteString
                if asking != host {
                    asking = host
                    logger.notice("Safari shows another site first: waiting for the user to answer it")
                    onStep(.siteAsks(shown: host, site: site))
                }
                await sleep(Self.siteCheckInterval)
                try Task.checkCancellation()
                continue
            }
            asking = nil
            onStep(.readyToAdd(site: site))
            guard await confirmAdd() else { throw CancellationError() }
            try Task.checkCancellation()
            // Added after all, later than AutoHush waited for it.
            if let made = await newWebApp(of: url, since: before, tab: addedTab, sparing: usersTab, onStep: onStep) { return made }
            // The user may have gone elsewhere since.
            if let shown = await safari.frontPageURL(), !WebAddress.isSameSite(shown, as: url) { continue }
            onStep(.adding)
            let added = await safari.addToDock(url, dialogShown: { onStep(.dialog(frame: $0)) })
            onStep(.dialog(frame: nil))
            switch added {
            case .unavailable:
                try Task.checkCancellation()
                throw WebAppMakingError.browserFailed("Safari's Add to Dock wasn't available")
            case .cancelled:
                throw CancellationError()
            case .closed:
                addClicked = true
                // Cancelled as it closed: what Add made is taken away, never
                // returned (K4a-1 of 11-27).
                try Task.checkCancellation()
            }
            // Added, the new web app comes; closed with Cancel, none does.
            let deadline = clock() + Self.appearTimeout
            while clock() < deadline {
                if let made = await newWebApp(of: url, since: before, tab: addedTab, sparing: usersTab, onStep: onStep) { return made }
                await sleep(Self.pollInterval)
                try Task.checkCancellation()
            }
            logger.notice("Safari’s Add to Dock closed without a new web app: waiting for Add to Dock again")
            onStep(.notAdded)
        }
    }

    /// What a cancelled add of `url` leaves goes: its tab (`nil`: not known
    /// yet, the page still loading: the tab in front, if it shows the site),
    /// then, when Add was clicked in Safari's dialog, the web app Safari
    /// makes all the same for that site (as long as `appearTimeout`), quit
    /// and moved to the Trash: never one of another site, made meanwhile
    /// (`isOfSite`).
    /// Off the cancelled task, so its waits aren't cut short.
    private func takeAway(_ url: URL, since before: Set<String>, tab: SafariTab?, sparing usersTab: SafariTab?,
                          waitsForApp: Bool) async {
        let (safari, webApps, sameSite, isSealed, discard, sleep, clock, logger)
            = (safari, webApps, sameSite, isSealed, discard, sleep, clock, logger)
        await Task.detached {
            if let tab {
                // Never the user's own (Safari may have left it in front, P-4).
                if !tab.isSame(as: usersTab) { await safari.closeTab(tab) }
            } else if let shown = await safari.frontPageURL(), WebAddress.isSameSite(shown, as: url),
                      // Nor one that may be it: the user's, read alone in its
                      // window, can't be told from this add's tab opened there
                      // once its page changed; both left open (C-5 of 1.4.4's review).
                      let front = await safari.frontTab(), usersTab?.mayBe(front) != true {
                await safari.closeTab(front)
            }
            guard waitsForApp else { return }
            let deadline = clock() + Self.appearTimeout
            while clock() < deadline {
                // Once Safari is done with it (sealed), so nothing of it is left behind.
                if let app = webApps().first(where: {
                    !before.contains($0.bundleID) && Self.isOfSite($0, url, unread: false, sameSite: sameSite)
                }), isSealed(app.url) {
                    logger.notice("A web app made by a cancelled add: quit and moved to the Trash")
                    discard(app)
                    return
                }
                await sleep(Self.pollInterval)
            }
        }.value
    }

    /// Whether `app`, new since an add of `url` began, is that add's: its
    /// start page is the site as the add judged the page it added
    /// (`WebAddress.isSameSite`: a part of the site, or another country's,
    /// counts), or `sameSite` says so (a tested service's other sites).
    /// Never another site's, which the user may add to the Dock meanwhile.
    /// One whose start page can't be read counts as `unread` says: taken as
    /// the add's, but never moved to the Trash.
    static func isOfSite(_ app: SafariWebApp, _ url: URL, unread: Bool, sameSite: (SafariWebApp, URL) -> Bool) -> Bool {
        if sameSite(app, url) { return true }
        guard let start = app.startURL else { return unread }
        return WebAddress.isSameSite(start, as: url)
    }

    /// Quits `app` if it runs, and moves it to the Trash (never deleted).
    package static func quitAndTrash(_ app: SafariWebApp) {
        for running in NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID) { running.terminate() }
        do {
            try FileManager.default.trashItem(at: app.url, resultingItemURL: nil)
        } catch {
            AutoHushLogger(category: "WebAppPlayer").error("A cancelled add’s web app couldn’t be moved to the Trash: \(error)")
        }
    }

    /// The web app Safari made for `url`'s site since `before` (`isOfSite`),
    /// once it's complete: Safari seals it last, and it can't be opened
    /// before. Then it's registered (Launch Services learns of it only
    /// later, and opening it by its bundle ID needs it) and AutoHush's
    /// Safari tab closed.
    private func newWebApp(of url: URL, since before: Set<String>, tab: SafariTab, sparing usersTab: SafariTab?,
                           onStep: @Sendable (WebAppMakingStep) -> Void) async -> MadeWebApp? {
        let new = webApps().first { !before.contains($0.bundleID) && Self.isOfSite($0, url, unread: true, sameSite: sameSite) }
        guard let app = new, isSealed(app.url) else { return nil }
        LSRegisterURL(app.url as CFURL, true)
        if !tab.isSame(as: usersTab) { await safari.closeTab(tab) }
        logger.notice("Added a web app in Safari")
        let made = MadeWebApp(bundleID: app.bundleID, name: app.name, url: app.url, alreadyThere: false)
        onStep(.made(made))
        return made
    }
}
