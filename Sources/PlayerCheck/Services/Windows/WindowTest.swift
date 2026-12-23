import AppKit
import AutoHushKit
import CheckedPlayers
import PlayerCheckKit

// MARK: - A test's trip through the window states

/// A test's trip through the window states: where the app's window was
/// (put back at the end, or at a stop), the app to come back to before each
/// state's trials (the one running this tool, the Player Check app, else the
/// one in front at the start), and which states can be tested here.
@MainActor final class WindowTest {
    let app: NSRunningApplication
    var pid: pid_t { app.processIdentifier }
    let home: NSRunningApplication?
    let original: WindowState
    private let originalFrame: CGRect
    /// The desktop the test comes back to: the one shown at the start, or,
    /// when that was a full screen app's (the checked app's, in front), the
    /// one its window lands on as it leaves full screen (`normalize`).
    private var homeDesktop: Int?
    /// The desktop its window goes back to: where it was, or, for one
    /// minimized or hidden, where it shows again (read the first time it's
    /// shown: a minimized window has no desktop of its own until then).
    private var ownDesktop: Int?
    private var firstTrip = true
    /// Other apps' windows over it at the start (when it was covered), front
    /// first: raised again at the end.
    private let coverers: [(pid: pid_t, window: Int)]
    /// The home app's window, when it was moved aside for the app's to show, and where it was.
    private var homeWindow: (element: AXUIElement, frame: CGRect)?
    /// The home app's window in front when the test began, brought back each
    /// time: the one the check was started from (AutoHush's Add an App), not
    /// its biggest (Settings, which then covered it).
    private let homeFront: Int?
    private let cover = CoverWindow()
    /// Why each state that can't be tested isn't.
    var untested: [WindowState: String] = [:]
    /// Shows the app's page to Accessibility (its switch on) while its window
    /// is dragged: an Electron app's top bar has buttons Accessibility sees
    /// only then (an account's avatar). Called with false after the drag,
    /// which the press test ignores: it keeps the switch on (2026-11-04).
    var revealPage: ((Bool) -> Void)?
    var states: [WindowState] { WindowState.trip.filter { untested[$0] == nil } }

    init?(app: NSRunningApplication) {
        self.app = app
        let pid = app.processIdentifier
        let parent = NSRunningApplication(processIdentifier: getppid())
        let front = frontAtStart ?? WindowStates.frontPID().flatMap { NSRunningApplication(processIdentifier: $0) }
        let home = parent?.activationPolicy == .regular ? parent : front?.processIdentifier == pid ? nil : front
        self.home = home
        homeFront = home.flatMap { AppWindows.frontWindow(of: $0.processIdentifier) }
        // Read from the home app's desktop: whoever started the app playing
        // may have gone to its desktop for it, and from there its window read
        // as visible, that desktop was taken for home, and the first state
        // was never reached.
        if let home { Self.show(home, window: homeFront) }
        guard let (state, main) = AppWindows.stateAndMain(of: app), let (info, element) = main else { return nil }
        original = state
        originalFrame = element?.frame ?? AppWindows.frame(of: info)
        ownDesktop = state == .fullScreen ? nil : Desktops.of(window: AppWindows.number(of: info))
        coverers = state != .covered ? [] : AppWindows.windowsAbove(info)
            .filter { ![pid, home?.processIdentifier ?? 0, getpid()].contains($0.pid) }
            .map { ($0.pid, $0.window) }
        let desktops = Desktops.all()
        // A full screen app's desktop goes with its window: no other window can be dragged there.
        let shownDesktop = desktops?.current
        homeDesktop = desktops?.spaces.first { $0.id == shownDesktop }?.isFullScreen == true ? nil : shownDesktop
        // Full screen apps' desktops don't count: they go with their window.
        if desktops.map({ $0.spaces.filter { !$0.isFullScreen }.count < 2 }) ?? true {
            let why = desktops == nil ? "macOS's desktops can't be read" : "no other desktop: add one in Mission Control to test it"
            untested[.otherDesktop] = why
            untested[.otherDesktopCovered] = why
        }
        // A window whose green button only zooms (a player's playlist window) can't go full screen:
        // not tried, rather than waited for 6 s (2026-10-29).
        if state != .fullScreen, let element,
           !Self.canGoFullScreen(buttonSubroles: element.children(timeout: 1).map { $0.string(kAXSubroleAttribute) }) {
            untested[.fullScreen] = "its window can't go full screen"
        }
    }

    /// Whether a window can go full screen, by its title bar's buttons: its
    /// green one is a full screen button, or a zoom button only. A window
    /// with neither (a title bar of its own) is tried as before.
    nonisolated static func canGoFullScreen(buttonSubroles: [String?]) -> Bool {
        buttonSubroles.contains(kAXFullScreenButtonSubrole) || !buttonSubroles.contains(kAXZoomButtonSubrole)
    }

    private var element: AXUIElement? { AppWindows.main(of: pid)?.element }

    /// `home` while it still runs: quit meanwhile (AutoHush, during its
    /// check), bringing it forward would open it again (K4b-2 of the
    /// 2026-12-23 full check). Not by `isTerminated`, which changes only as
    /// the main run loop runs.
    nonisolated static func running(_ home: NSRunningApplication?,
                                    stillRuns: (pid_t) -> Bool = NowPlayingReports.stillRuns) -> NSRunningApplication? {
        home.flatMap { stillRuns($0.processIdentifier) ? $0 : nil }
    }

    /// Back to the app the test came from (`show`).
    private func comeHome() {
        guard let home = Self.running(home) else {
            // Started from a shell with the checked app in front, or that app quit: back to the
            // desktop the test started on, or a window moved to another one
            // reads as on screen from there (2026-10-29).
            if let homeDesktop, homeDesktop != Desktops.all()?.current, WindowStates.showDesktop(homeDesktop) {
                Thread.sleep(forTimeInterval: 0.8) // desktops stop sliding
                return log("  back: no app to come back to, so to the desktop it started on; in front: \(WindowStates.frontName)")
            }
            return log("  back: no app to come back to; in front: \(WindowStates.frontName)")
        }
        Self.show(home, window: homeFront)
        log("  back to \(home.localizedName ?? "the app it came from"): in front: \(WindowStates.frontName)")
    }

    /// The app the test came from in front, until its window is on screen.
    /// Brought forward, macOS may leave another desktop shown: from a full
    /// screen app's, or anywhere for Player Check (`open` brought it forward
    /// and stayed on the checked app's desktop, and SkyLight's way can't run on macOS 27:
    /// GetProcessForPID is gone), so its desktop is then shown with
    /// Control-arrow, as a person would, and it's brought forward there.
    private static func show(_ home: NSRunningApplication, window front: Int?) {
        let window = front.flatMap { number in AppWindows.infos(.optionAll).contains { AppWindows.number(of: $0) == number } ? number : nil }
            ?? AppWindows.main(of: home.processIdentifier).map { AppWindows.number(of: $0.info) }
        func shown() -> Bool {
            guard let window else { return true }
            return AppWindows.infos(.optionOnScreenOnly).contains { AppWindows.number(of: $0) == window }
        }
        WindowStates.activate(home, showing: window)
        Thread.sleep(forTimeInterval: 0.8) // desktops stop sliding
        guard !shown(), let window, let there = Desktops.of(window: window), there != Desktops.all()?.current,
              WindowStates.showDesktop(there) else { return }
        WindowStates.activate(home, showing: window)
        Thread.sleep(forTimeInterval: 0.3)
    }

    /// Shown, on this desktop, not minimized or full screen: the start of
    /// every other state.
    private func normalize() -> String? {
        cover.remove()
        let appElement = AXUIElement.application(pid, timeout: 1)
        if appElement.value(kAXHiddenAttribute) as? Bool == true {
            WindowStates.set(appElement, kAXHiddenAttribute, false)
            guard Polling.wait(seconds: 3, every: 0.1, until: { appElement.value(kAXHiddenAttribute) as? Bool != true }) else {
                return "it couldn't be shown again"
            }
        }
        // Out of sight and out of Accessibility's reach (a scriptable player's
        // window on another desktop: no element number answered): its desktop shown
        // first, where its window can be reached; then it's dragged back here
        // as any other. Bringing that app forward didn't show that desktop (some of
        // its hidden windows are on this one), so the desktop is shown with
        // Control-arrow, as a person would.
        if let (info, element) = AppWindows.main(of: pid), element == nil, info[kCGWindowIsOnscreen as String] as? Bool != true,
           let there = Desktops.of(window: AppWindows.number(of: info)), there != Desktops.all()?.current {
            guard WindowStates.showDesktop(there), Polling.wait(seconds: 3, every: 0.1, until: { self.element != nil }) else {
                comeHome()
                return "its window can't be reached, even with its desktop shown"
            }
        }
        guard let element else { return "its window can't be reached" }
        if element.value(kAXMinimizedAttribute) as? Bool == true {
            WindowStates.set(element, kAXMinimizedAttribute, false)
            guard Polling.wait(seconds: 4, every: 0.1, until: { element.value(kAXMinimizedAttribute) as? Bool != true }) else {
                return "it couldn't be unminimized"
            }
            Thread.sleep(forTimeInterval: 0.6)
        }
        if element.value("AXFullScreen") as? Bool == true {
            WindowStates.set(element, "AXFullScreen", false)
            guard Polling.wait(seconds: 6, every: 0.1, until: { element.value("AXFullScreen") as? Bool != true }) else {
                return "it couldn't leave full screen"
            }
            Thread.sleep(forTimeInterval: 1.2)
        }
        let there = AppWindows.main(of: pid).flatMap { Desktops.of(window: AppWindows.number(of: $0.info)) }
        if homeDesktop == nil { homeDesktop = there }
        if firstTrip, original == .minimized || original == .hidden { ownDesktop = there ?? homeDesktop }
        firstTrip = false
        if let homeDesktop, let there, there != homeDesktop {
            guard let from = Desktops.index(of: there), let to = Desktops.index(of: homeDesktop) else {
                return "its window is on another display's desktop"
            }
            guard WindowStates.move(app, desktops: to - from, reveal: revealPage) else { return "its window couldn't be dragged back to this desktop" }
        }
        return nil
    }

    /// Visible: when covered, brought forward, with the home app in front
    /// again; when the home app's window still covers it, that one is moved
    /// aside, put back at the end.
    private func showVisible() -> String? {
        guard let info = AppWindows.main(of: pid)?.info else { return "its window is gone" }
        guard AppWindows.isCovered(info) else { return nil }
        WindowStates.activate(app, showing: AppWindows.number(of: info))
        comeHome()
        guard let again = AppWindows.main(of: pid)?.info, AppWindows.isCovered(again) else { return nil }
        guard let home else { return "it's covered" }
        let homeApp = AXUIElement.application(home.processIdentifier, timeout: 1)
        guard let window = homeApp.element(kAXFocusedWindowAttribute, timeout: 1) ?? homeApp.element(kAXMainWindowAttribute, timeout: 1),
              let frame = window.frame else { return "it's covered" }
        if homeWindow == nil { homeWindow = (window, frame) }
        // Aside towards the side with room, leaving 160 pt of the app's window
        // in view; narrower when the screen is too small.
        let target = AppWindows.frame(of: again)
        let screen = NSScreen.screens.first?.visibleFrame ?? .zero
        var moved = frame
        if target.midX >= frame.midX {
            moved.origin.x = target.maxX - 160 - frame.width
            if moved.minX < screen.minX {
                moved.origin.x = screen.minX
                moved.size.width = max(400, target.maxX - 160 - screen.minX)
            }
        } else {
            moved.origin.x = target.minX + 160
            if moved.maxX > screen.maxX { moved.size.width = max(400, screen.maxX - moved.minX) }
        }
        WindowStates.setFrame(window, moved)
        Thread.sleep(forTimeInterval: 0.5)
        guard let after = AppWindows.main(of: pid)?.info, !AppWindows.isCovered(after) else {
            return "it's covered by \(home.localizedName ?? "the app in front")'s window, which couldn't be moved aside"
        }
        return nil
    }

    /// Puts the app's window in `state`, with the home app in front after;
    /// nil once it reads so, else why it couldn't be.
    func putIn(_ state: WindowState) -> String? {
        if let why = untested[state] { return why }
        let why: String?
        switch state {
        case .visible:
            why = normalize() ?? showVisible()
        case .covered:
            why = normalize() ?? showVisible() ?? coverIt()
        case .otherDesktop:
            why = normalize() ?? toOtherDesktop()
        case .otherDesktopCovered:
            let there = AppWindows.state(of: app) == .otherDesktop
            why = (there ? nil : normalize() ?? toOtherDesktop()) ?? coverOnItsDesktop()
        case .fullScreen:
            why = normalize() ?? setWindow("AXFullScreen", reads: .fullScreen, within: 6)
        case .minimized:
            why = normalize() ?? setWindow(kAXMinimizedAttribute, reads: .minimized, within: 4)
        case .hidden:
            why = normalize() ?? hide()
        case .windowsClosed:
            // Not on the trip: a window the user opened is never closed by the check.
            why = "the check doesn't close its windows"
        }
        if let why { return why }
        comeHome()
        let now = AppWindows.state(of: app)
        // Covered on its desktop by this tool's window, there with it (the
        // window list can't tell covered there: `state(of:)`).
        if state == .otherDesktopCovered, now == .otherDesktop, let number = cover.number,
           let info = AppWindows.main(of: pid)?.info, Desktops.of(window: number) == Desktops.of(window: AppWindows.number(of: info)) {
            return nil
        }
        return now == state ? nil : "it reads as " + (now?.title ?? "having no window")
    }

    private func coverIt() -> String? {
        guard let info = AppWindows.main(of: pid)?.info else { return "its window is gone" }
        cover.show(over: AppWindows.frame(of: info), naming: appName)
        return nil
    }

    /// To the nearest other desktop (the next first), chosen now: a full
    /// screen app's desktop between the two is passed by.
    private func toOtherDesktop() -> String? {
        guard let desktops = Desktops.all(), let here = desktops.spaces.firstIndex(where: { $0.id == desktops.current }) else {
            return "macOS's desktops can't be read"
        }
        let others = desktops.spaces.indices.filter { $0 != here && !desktops.spaces[$0].isFullScreen }
        guard let nearest = others.min(by: { abs($0 - here) < abs($1 - here) || (abs($0 - here) == abs($1 - here) && $0 > $1) }) else {
            return "no other desktop: add one in Mission Control to test it"
        }
        return WindowStates.move(app, desktops: nearest - here, reveal: revealPage) ? nil : "its window couldn't be dragged to another desktop"
    }

    private func coverOnItsDesktop() -> String? {
        guard let info = AppWindows.main(of: pid)?.info else { return "its window is gone" }
        let number = AppWindows.number(of: info)
        // Brought forward there; else that desktop shown with Control-arrow
        // (an app's coming forward didn't show it: `normalize`).
        if !WindowStates.activate(app, showing: number) {
            guard let there = Desktops.of(window: number), WindowStates.showDesktop(there) else { return "its desktop couldn't be shown" }
        }
        Thread.sleep(forTimeInterval: 0.6)
        return coverIt()
    }

    private func setWindow(_ attribute: String, reads state: WindowState, within seconds: Double) -> String? {
        guard let element else { return "its window can't be reached" }
        WindowStates.set(element, attribute, true)
        guard Polling.wait(seconds: seconds, every: 0.1, until: { AppWindows.state(of: app) == state }) else { return "it didn't go \(state.title)" }
        if state == .fullScreen {
            // Its own desktop slides in for about a second: coming home meanwhile
            // leaves that desktop shown (and the menu bar hidden with it).
            let window = AppWindows.main(of: pid).map { AppWindows.number(of: $0.info) }
            Polling.wait(seconds: 3, every: 0.1, until: { window.flatMap(Desktops.of(window:)) == Desktops.all()?.current })
            Thread.sleep(forTimeInterval: 1)
        } else {
            Thread.sleep(forTimeInterval: 0.6)
        }
        return nil
    }

    private func hide() -> String? {
        let appElement = AXUIElement.application(pid, timeout: 1)
        WindowStates.set(appElement, kAXHiddenAttribute, true)
        if !Polling.wait(seconds: 2, every: 0.1, until: { appElement.value(kAXHiddenAttribute) as? Bool == true }) { app.hide() }
        return Polling.wait(seconds: 2, every: 0.1, until: { appElement.value(kAXHiddenAttribute) as? Bool == true }) ? nil : "it couldn't be hidden"
    }

    /// The other apps' windows that covered it, raised again, the back one
    /// first, so the front one ends in front.
    private func coverAgain() {
        for coverer in coverers.reversed() {
            guard let app = NSRunningApplication(processIdentifier: coverer.pid), !app.isTerminated else { continue }
            WindowStates.activate(app, showing: coverer.window)
        }
    }

    /// The log's line once `restore` ended with `problem`, its state read
    /// again: another app's windows that covered it may be behind it now. A
    /// finished check and a stopped one say it the same way (P1, the review
    /// of 2026-10-31).
    func putBackLine(problem: String?) -> String {
        let now = AppWindows.state(of: app)
        return now == original || problem != nil
            ? "  its window put back as it was (\(original.title))" + (problem.map { ", but \($0)" } ?? "")
            : "  its window put back where it was, but it was \(original.title) and it's \(now?.title ?? "gone") now"
    }

    /// Back as it was at the start: its state, place and desktop, the other
    /// apps' windows over it again, the home app's window and the home app in
    /// front. What it couldn't put back, or nil.
    @discardableResult
    func restore() -> String? {
        var problem = normalize()
        if problem == nil, original != .fullScreen, let element { WindowStates.setFrame(element, originalFrame) }
        if problem == nil, original != .fullScreen, let ownDesktop, let homeDesktop, ownDesktop != homeDesktop {
            if let from = Desktops.index(of: homeDesktop), let to = Desktops.index(of: ownDesktop),
               WindowStates.move(app, desktops: to - from, reveal: revealPage) {
            } else {
                problem = "its window couldn't be dragged back to its desktop"
            }
        }
        if problem == nil {
            switch original {
            case .fullScreen: problem = setWindow("AXFullScreen", reads: .fullScreen, within: 6)
            case .minimized: problem = setWindow(kAXMinimizedAttribute, reads: .minimized, within: 4)
            case .hidden: problem = hide()
            case .covered: coverAgain()
            case .visible, .otherDesktop, .otherDesktopCovered, .windowsClosed: break
            }
        }
        if let homeWindow { WindowStates.setFrame(homeWindow.element, homeWindow.frame) }
        if original != .hidden || Self.running(home) != nil { comeHome() }
        stopState.windowBack()
        return problem
    }
}

extension WindowTest {
    /// The window state the test has the app in now: nil outside one (or
    /// before the first). Out of view, a Chromium page's words lag
    /// (`wordsCurrent`).
    static var currentState: WindowState?
}
