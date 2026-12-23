import AppKit
import AutoHushKit
import CheckedPlayers
import PlayerCheckKit

// MARK: - What the tool changed

/// What this run changed (`Changes`).
let changes = Changes()

/// Sets a switch on the app (a Chromium browser's web app's: on its
/// browser, `switchTarget`); whether it took. An app may answer an error
/// yet take it (CEF and Flutter apps and Chrome answer -25208 to VoiceOver's
/// switch, and read it back as set), or read one back as off while it's on
/// (Electron's): either sign counts.
func setSwitch(_ attribute: String, _ on: Bool, pid: pid_t) -> Bool {
    let app = AXUIElement.application(switchTarget(pid), timeout: 1)
    if on { changes.switchSetOn(attribute) }
    if AXUIElementSetAttributeValue(app, attribute as CFString, on ? kCFBooleanTrue : kCFBooleanFalse) == .success { return true }
    return app.value(attribute) as? Bool == on
}

/// Sets a switch on through `changes` (`Changes.setOnResult`, `wasOn` and
/// `unknownBefore` as it takes them); on when `.taken`. A stop that took
/// the switches while it was set, its own put back done before this set
/// landed, has it put back again here, as the stop puts it back (R6 of the
/// 2026-12-02 fixes' review).
func setSwitchOn(_ attribute: String, wasOn: Bool = false, unknownBefore: Bool = false, pid: pid_t) -> Changes.SetResult {
    changes.setOnResult(attribute, wasOn: wasOn, unknownBefore: unknownBefore, by: { setSwitch(attribute, true, pid: pid) },
                        off: { if !putSwitchBack(attribute, pid: pid) { logStuck([attribute]) } })
}

/// A switch this tool turned on, back as it was: off, or on for one it
/// found on. Whether it went.
func putSwitchBack(_ attribute: String, pid: pid_t) -> Bool {
    setSwitch(attribute, changes.wasFoundOn(attribute), pid: pid)
}

/// Puts the switches this tool turned on back as they were (off, or on for
/// one it found on): those that didn't go.
@discardableResult
func switchesBackOff() -> [String] {
    let pid = changes.appPID
    guard pid > 0 else { return [] }
    return changes.takeSwitchesOn().filter { !putSwitchBack($0, pid: pid) }
}

/// Logs the switches a stop or an end couldn't set back, in the run's log
/// only: a switch left on in another app shows there too, not only at a
/// check's normal end (`reportSwitchesBack`; X-3 of 1.4.10's review).
func logStuck(_ stuck: [String]) {
    if let line = stuckSwitchesLine(stuck) { log(line) }
}

/// One line for the switches that couldn't be set back as they were
/// (`switchBackLine`), their names only; `nil` for none.
func stuckSwitchesLine(_ stuck: [String], foundOn: (String) -> Bool = changes.wasFoundOn) -> String? {
    guard !stuck.isEmpty else { return nil }
    return stuck.map { switchBackLine($0, foundOn: foundOn($0), stuck: true) }.joined(separator: " ")
}

/// Brings an app forward through Launch Services, as `open` does (an app
/// in the background may not activate another itself), waiting for it, for
/// `bringForwardTimeout` at most: a stop waits for it (K4b-3 of 11-27).
func bringForward(_ url: URL) {
    _ = ToolRun(URL(fileURLWithPath: "/usr/bin/open"), [url.path], timeout: bringForwardTimeout).runBlocking()
}
let bringForwardTimeout: TimeInterval = 10
/// How long a stop waits for a switch being set, then put back: six calls
/// to the app of 1 s each at most (`rebuildPage`'s off, then a set on and
/// its put back, each set and read back).
let switchSetTimeout: TimeInterval = 6

// MARK: - Stopping

let stopState = StopState()

/// Records a stop, from any thread: true when the check stops itself at
/// its next step (`StopState.request`); then it ends without that step
/// once `StopState.deadline` has passed, so one that never ends can't hold
/// the stopped check (K4b-3 of 11-27). The step ended, and the stop putting
/// the window back, it waits for that a while (`StopState.putBackAllowance`):
/// ended meanwhile, it left the window moved (R6 of the 11-28 fixes' review).
func requestStop() -> Bool {
    guard stopState.request() else { return false }
    if stopState.setsDeadline() {
        DispatchQueue.global().asyncAfter(deadline: .now() + StopState.deadline) {
            // Its end begun already: that end goes on, this one waits for it.
            if stopState.isEnding { stopNow(CheckExitStatus.stop) }
            if stopState.isPuttingBack {
                if !Polling.wait(seconds: StopState.putBackAllowance, every: 0.1, until: { !stopState.isPuttingBack }) {
                    log("(putting back what the check changed didn't end within \(Int(StopState.putBackAllowance)) s more)")
                }
            } else {
                log("(the step under way didn't end within \(Int(StopState.deadline)) s of the stop)")
            }
            stopNow(CheckExitStatus.stop)
        }
    }
    return true
}

/// Puts back what any thread may put back, then ends at once: `_exit`, as
/// `exit` could wait on the main thread's locks (stdout) from the stop's
/// thread. The window, when away, is put back first by `stopIfRequested`;
/// a drag under way is let go (`InputBlock.releaseDrag`).
/// A switch the main thread is setting meanwhile is put back by that
/// thread once set; the stop waits for it (`switchSetTimeout`; C-3 of
/// 1.4.9's review: it ended first, leaving the switch on). Once: a second
/// caller waits for the first to end the tool (`StopState.beginEnding`).
func stopNow(_ code: Int32) -> Never {
    guard stopState.beginEnding() else {
        Thread.sleep(forTimeInterval: StopState.endingAllowance)
        fflush(nil)
        _exit(code)
    }
    log("(stopped)")
    inputBlock.end()
    // A window held by a drag let go first: it would follow the pointer
    // meanwhile.
    inputBlock.releaseDrag()
    logStuck(switchesBackOff())
    if !changes.waitForSets(timeout: switchSetTimeout) {
        log("(a switch being set didn't finish within \(Int(switchSetTimeout)) s of the switches put back)")
    }
    if let front = changes.frontToRestore?.urlWhileRunning() { bringForward(front) }
    // Now Playing, when a press shows it meanwhile (the user hid it).
    NowPlayingSetting.restoreIfLeft(defaults: nowPlayingRecord)
    nowPlayingReports.stop()
    InputBlock.releaseModifiers()
    fflush(nil)
    _exit(code)
}

/// After a trial, or another step a stop waited for: the stop it held back,
/// said by `line` (by default, after a trial: it played the app again); the
/// app's window put back first, when it's away, and its mute ended, each
/// said as a finished check says it, so its log confirms what the panel
/// says (L6, 2026-10-31).
@MainActor func stopIfRequested(_ line: String? = nil) {
    guard stopState.isRequested else { return }
    // The deadline waits for what follows (`StopState.putBackAllowance`).
    stopState.beginPuttingBack()
    say("  " + (line ?? "stopped: \(appName) was played again first"))
    putBackAndStop(CheckExitStatus.stop)
}

/// The checked app quit (or crashed) during its test, its process `pid`
/// gone: the check ends without a result, what it changed put back, rather
/// than asking for a process that's gone to play, and judging its ways by
/// that (K4b-3 of the 2026-12-23 full check). Opened again meanwhile, it's
/// another process, in a window state of its own: to be checked again.
@MainActor func endIfAppQuit(_ pid: pid_t) {
    guard !NowPlayingReports.stillRuns(pid) else { return }
    stopState.beginPuttingBack()
    log("  \(appName) quit during the check: no result")
    putBackAndStop(CheckExitStatus.failed)
}

/// Ends the test before its end: the app's window put back first, when it's
/// away, then the rest (`stopNow`).
@MainActor private func putBackAndStop(_ status: Int32) -> Never {
    // Input free before the window's state is read again for its line, as
    // when a check finishes (the 1.2.9 review: Stop held it a second more).
    let windowTest = stopState.isWindowAway ? TestScope.windowTest : nil
    let problem = windowTest?.restore() ?? nil
    if inputBlock.end() { say(CheckReportLine.free) }
    if let windowTest { say(windowTest.putBackLine(problem: problem)) }
    unmuteAfterTest("the check stopped")
    stopNow(status)
}

/// Kept for as long as the tool runs.
@MainActor var stopWatches: [any DispatchSourceProtocol] = []

/// A stop: Ctrl-C, Stop (AutoHush's panel, the Player Check app), or whoever
/// ran it ending without a word (its window closed, or it quit by force or
/// crashed). Its output then goes nowhere (and SIGPIPE is ignored), so it
/// stops as for Ctrl-C when its parent ends, rather than going on unwatched.
/// The handlers run on another thread, so they're `@Sendable`: a closure of
/// the main actor's would trap there (Swift 6 checks where it runs).
@MainActor func watchForStops() {
    for stop in [SIGINT, SIGTERM] {
        signal(stop, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: stop, queue: .global())
        source.setEventHandler { @Sendable in
            if requestStop() { return } // the check stops itself
            stopNow(CheckExitStatus.stopped(by: stop))
        }
        source.resume()
        stopWatches.append(source)
    }
    let parent = getppid()
    // Whoever ran it is gone already (this process went to launchd): a test
    // would run on unwatched, with the mouse and keyboard blocked.
    guard parent > 1 else {
        if testing { stopNow(CheckExitStatus.stop) }
        return
    }
    let source = DispatchSource.makeProcessSource(identifier: parent, eventMask: .exit, queue: .global())
    source.setEventHandler { @Sendable in
        if requestStop() { return }
        stopNow(CheckExitStatus.stop)
    }
    source.resume()
    stopWatches.append(source)
    // Gone already, before the watch began: this process went to launchd.
    if getppid() != parent, !requestStop() { stopNow(CheckExitStatus.stop) }
}
