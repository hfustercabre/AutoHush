import AppKit
import AutoHushKit
import CheckedPlayers
import PlayerCheckKit
import WebAppPlayers

/// One run of the press test (`runPressTest`): each way to control it,
/// tried in each window state, and what its trials share as they go (the
/// state they run in, the ways' plays, whether it still plays). Its window
/// is put back as it was at the end.
@MainActor final class PressTestRun {
    private let pid: pid_t
    /// Its AppleScript play and pause (`scriptControls`), when it has them.
    private let script: (pause: ScriptCommand, play: ScriptCommand, toggles: Bool)?
    /// The window state the trials run in, and whether it's the first
    /// tested (learning the page's button and the volume check happen there).
    private var state: WindowState?
    private var firstState = true
    /// Whether the trial's pause pressed the player's own button (learned,
    /// or with a player's slider around it), so a pause that didn't take
    /// was the site's refusal, not a wrong button.
    private var pressedPlayersPause = false
    /// The page's switch stays on through every window state, as AutoHush
    /// keeps it from its first look, so the check judges the page as
    /// AutoHush will press it (2026-11-04): turned off before the window
    /// left sight and on again out of sight, an Electron player's page wasn't built
    /// minimized or hidden, and no press reached it. Put back as it was
    /// found at the end. Only a switch this tool may turn off: Electron's,
    /// or one it turned on.
    private let pressSwitch: String?
    /// Left on by the check (the page was readable already): on again at the end.
    private let pressSwitchLeftOn: Bool
    private let panelReachable: Bool
    /// Each way's play, to play it again quietly when a way left it paused.
    private var plays: [(way: Way, title: String, play: () -> Bool)] = []
    /// Whether a trial has run (before the first, whoever runs the check
    /// starts it), and the way whose trial ran last (its play was pressed
    /// twice already).
    private var trialRan = false
    private var lastWay: Way?
    /// Whether the last trial left it paused (its play didn't take), or the
    /// user did as asked, and whether window states were missed since the
    /// last trial, their window out of reach: `ready`, which notices that it
    /// stopped, isn't asked then.
    private var leftPaused = false
    private var missedStates = false
    // Each way needs it playing: whoever runs the tool is asked to start
    // it before the first, and whenever a way leaves it stopped and it
    // can't be played again otherwise.
    private var going = true

    init(running: NSRunningApplication, script: (pause: ScriptCommand, play: ScriptCommand, toggles: Bool)?) {
        self.script = script
        let pid = running.processIdentifier
        self.pid = pid
        let pressSwitch = PageState.shownBySwitch.flatMap { $0 == manualAccessibility || changes.switchesOn.contains($0) ? $0 : nil }
        self.pressSwitch = pressSwitch
        pressSwitchLeftOn = pressSwitch.map(changes.wasFoundOn) ?? false
        panelReachable = canBeNowPlaying && AXIsProcessTrusted()
        if let script { plays.append((.script, "AppleScript", { sendScript(script.play) })) }
        if menu != nil { plays.append((.menu, "its menu", { pressMenuToggle(pid: pid) })) }
        plays.append((.page, "its page's button", { [unowned self] in
            guard page?.toggle != nil else { return false }
            return self.pressPage(pausing: false)
        }))
        if panelReachable { plays.append((.panel, "the Now Playing panel", { pressInPanel(pid: pid, pausing: false) })) }
    }

    private func pressPage(pausing: Bool) -> Bool {
        guard let button = pageButtonToPress(pid: pid, pausing: pausing) else {
            let shown = !(pageButtons(pid: pid) ?? []).isEmpty
            say("    " + (shown ? "no button in sight to press" : "its page didn't show"))
            trialProblem = shown ? "its page showed no Play/Pause to press"
                : "its page didn't show" + (PageState.shownBySwitch.map { " with \(switchName($0)) on" } ?? "")
            return false
        }
        var why: String?
        guard pressPageButton(button, pausing: pausing, why: &why) else {
            if let why { say("    \(why)") }
            trialProblem = why
            return false
        }
        // One rule with what a press learns from: a button found afresh in
        // the player bar counts too (K4-2 of 11-11).
        if pausing { pressedPlayersPause = isPlayersButton(button.element) }
        return true
    }

    /// Whether a way worked in this window state (with no window, in the one run).
    private func workedHere(_ way: Way) -> Bool {
        guard let state else { return TestResults.first[way] == .worked }
        return TestResults.byState[way]?.contains { $0.state == state && $0.result == .worked } == true
    }

    /// A way that left it paused, or a track that ended: before anyone is
    /// asked, in any state, it's played again by a way that worked in this
    /// state, else by the others: AppleScript, its menu, then the panel, a
    /// last resort as it shows on screen. Each only while it doesn't play (a
    /// toggle would pause it), judged by the surest sign it shows.
    private func playAgain() -> Bool {
        let here = plays.filter { workedHere($0.way) }
        let others = plays.filter { play in
            [.script, .menu, .panel].contains(play.way) && play.way != lastWay && !here.contains { $0.way == play.way }
        }
        return playedAgain(by: (here + others).map { ($0.title, $0.play) }, pid: pid)
    }

    /// A stop held back by a trial, a window move, or, with no window trip,
    /// the test itself (from its first trial: `StopState.setHolding`), said
    /// as it is: before any trial, its window put back; after one, the app
    /// played again first when the trial left it paused (a play that failed
    /// twice), as the check starts it from where it was and ends there.
    private func stopIfRequestedHere() {
        guard stopState.isRequested else { return }
        guard trialRan else { return stopIfRequested("stopped: its window is put back") }
        stopIfRequested(playingAgain() ? nil : "stopped: \(appName) didn't play again")
    }

    /// After the last trial, or a stop after one: played again when a trial
    /// left it paused; whether it plays. Nobody is asked: the check is ending.
    private func playingAgain() -> Bool {
        guard !isPlaying(pid) else { return true }
        return going && playAgain()
    }

    private func ready() -> Bool {
        guard going else { return false }
        endIfAppQuit(pid)
        if trialRan, !isPlaying(pid), playAgain() {
            if firstState { noteLearningPlaying(pid: pid) }
            return true
        }
        going = waitUntilPlaying(pid)
        stopIfRequested(going ? nil : "stopped while waiting for \(appName) to play")
        endIfAppQuit(pid)
        if !going {
            TestResults.notTried = "not tried: it didn't play"
            TestResults.endedEarly = true
            say("  stopped: \(appName) didn't play within 2 minutes")
        } else if firstState {
            // Its page while it plays, to learn its Play/Pause from the first pause.
            noteLearningPlaying(pid: pid)
        }
        return going
    }

    private func record(_ way: Way, _ result: TrialResult) {
        if firstState { TestResults.first[way] = result }
        if let state { TestResults.byState[way, default: []].append((state, result, whyFailed(way, in: state, result))) }
        trialProblem = nil
        // Its play may have taken late, or its track ended twice: neither left it paused.
        trialEnded(way, leftPaused: result == .pausedOnly && !trialTrackEnded && !isPlaying(pid))
    }

    private func trialEnded(_ way: Way, leftPaused: Bool = false) {
        trialRan = true
        lastWay = way
        self.leftPaused = leftPaused
        missedStates = false
    }

    /// A trial whose track ended meanwhile (`trialTrackEnded`) is run
    /// again once it plays (`ready`): it said nothing about the way. Ended
    /// twice, it fails saying so.
    private func trialAgainIfEnded(_ way: Way, _ run: () -> TrialResult) -> TrialResult {
        // With no window trip, nothing else holds a stop between trials (the
        // window being away does on a trip): from the first trial on, a stop
        // waits for the app to be played again (`stopIfRequestedHere`).
        if TestScope.windowTest == nil { stopState.setHolding(true) }
        let result = run()
        guard trialTrackEnded else { return result }
        trialEnded(way)
        say("    its track ended during the trial: once more, once it plays")
        guard ready() else {
            trialProblem = "its track ended during the trial, and it didn't play again"
            return result
        }
        trialProblem = nil
        let again = run()
        if trialTrackEnded { trialProblem = "its track ended during the trial, twice: play a longer one and check again" }
        return again
    }

    /// Whether the check ended early with no trial left to notice it: the
    /// app stopped, and the window states left were missed, as its window
    /// went too (P-1 of 1.4.21's review). One the last trial left paused
    /// counts only if it doesn't play again. A window that goes while the
    /// app plays on isn't an early end (T1, the user's pick, 2026-12-24).
    nonisolated static func stoppedUnseen(missedStates: Bool, stopped: Bool, leftPaused: Bool, playsAgain: Bool) -> Bool {
        missedStates && (!playsAgain || stopped && !leftPaused)
    }

    /// Each window state in turn (with its windows closed, that state's one
    /// run, as it is; with no window states, one run as it is), each way
    /// tried there; then its window put back, and a page switch that was
    /// found on turned on again.
    func run() {
        let states: [WindowState?] = TestScope.windowTest.map { $0.states } ?? [TestScope.windowsClosed ? .windowsClosed : nil]
        for (index, next) in states.enumerated() where going {
            stopIfRequestedHere()
            endIfAppQuit(pid)
            state = next
            if let next {
                say(CheckReportLine.windowState(index + 1, of: states.count, next))
            }
            if let next, let windowTest = TestScope.windowTest {
                stopState.setInTrial(true)
                let why = windowTest.putIn(next)
                stopState.setInTrial(false)
                stopIfRequestedHere()
                endIfAppQuit(pid) // else each state left would read as its window out of reach
                if let why {
                    say("\(CheckReportLine.notTested): \(why)")
                    windowTest.untested[next] = why
                    missedStates = true
                    continue
                }
            }
            WindowTest.currentState = next
            trialProblem = nil
            if let script, scriptProblem == nil, ready() {
                // A toggle is sent for the pause only while it plays, and again to play.
                record(.script, trialAgainIfEnded(.script) {
                    trial(CheckReportLine.trial(.script, detail: "\(script.pause.name), \(script.play.name)"), pid: pid,
                          pause: { _ in sendScript(script.pause) }, play: { _ in sendScript(script.play) },
                          whilePaused: firstState ? { [self] in checkVolume(); learnPageButton(pid: pid) } : nil)
                })
                stopIfRequestedHere()
                Polling.runLoop(for: 1)
            }
            if menu != nil, ready() {
                record(.menu, trialAgainIfEnded(.menu) {
                    trial(CheckReportLine.trial(.menu), pid: pid,
                          pause: { _ in pressMenuToggle(pid: pid) }, play: { _ in pressMenuToggle(pid: pid) },
                          whilePaused: firstState ? { [self] in learnPageButton(pid: pid) } : nil)
                })
                stopIfRequestedHere()
                Polling.runLoop(for: 1)
            }
            // No other way paused it and no button is named Play or Pause: as
            // AutoHush asks ("It's Paused"), whoever runs the check pauses it, and
            // the button whose words changed is learned.
            let pausedByAnother = [TestResults.first[.script], TestResults.first[.menu]].contains { $0 == .worked || $0 == .pausedOnly }
            if firstState, learned == nil, !pausedByAnother, page?.toggle == nil, page?.buttons ?? 0 > 0, ready() {
                if !learner.hasPlayed {
                    // Its page is out of sight, where its words can't be learned: nobody is asked.
                    learnPageButton(pid: pid)
                } else {
                    say(CheckReportLine.waitingToPause(appName, minutes: 2))
                    inputBlock.pause()
                    Polling.wait(seconds: 120, every: 0.5, runLoop: true, until: { !isPlaying(pid) || stopState.isRequested })
                    inputBlock.resume()
                    stopIfRequested("stopped while waiting for \(appName) to be paused")
                    endIfAppQuit(pid)
                    if !isPlaying(pid) {
                        say("  it paused: learning")
                        leftPaused = true // as asked: not a stop of its own
                        learnPageButton(pid: pid)
                    } else {
                        say("  it didn't pause within 2 minutes: its page's Play/Pause isn't learned")
                    }
                }
            }
            if page?.toggle != nil, ready() {
                let result = trialAgainIfEnded(.page) {
                    pressedPlayersPause = false
                    return trial(CheckReportLine.trial(.page, learned: learned != nil), pid: pid,
                                 pause: { _ in pressPage(pausing: true) },
                                 play: { _ in pressPage(pausing: false) },
                                 whilePaused: firstState ? { [self] in learnPageButton(pid: pid) } : nil)
                }
                if result == .didNotPause, pressedPlayersPause, (state ?? .visible) == .visible {
                    say("    a pause its page refuses: AutoHush would mute it instead")
                }
                record(.page, result)
                stopIfRequestedHere()
                Polling.runLoop(for: 1)
            }
            if !canBeNowPlaying {
                if firstState { say("  the Now Playing panel: not pressed: \(notNowPlaying)") }
            } else if !AXIsProcessTrusted() {
                if firstState { say("  the Now Playing panel: not pressed: \(noPanelItem)") }
            } else if ready() {
                let result = trialAgainIfEnded(.panel) {
                    panelProblem = nil
                    return trial(CheckReportLine.trial(.panel), pid: pid, pause: { pressInPanel(pid: pid, pausing: true, heard: $0) },
                                 play: { pressInPanel(pid: pid, pausing: false, choice: .lastElseApp, heard: $0) },
                                 undo: { [self] in undoPanelPress { pressInPanel(pid: pid, pausing: false, choice: .lastOnly) } },
                                 whilePaused: firstState ? { [self] in learnPageButton(pid: pid) } : nil)
                }
                if let panelProblem {
                    say("    \(panelProblem)")
                    // Its own reason, unless its play took only when pressed once more.
                    trialProblem = trialProblem ?? panelProblem
                }
                // It paused with that row: its own, for later presses.
                if result != .didNotPause { rememberPanelRow() }
                if let state, !firstState, result == .didNotPause, panelProblem == noPanelItem {
                    // Not found in this state only: the panel wasn't tried here.
                    TestResults.untested[.panel, default: [:]][state] = "its item wasn't found in the menu bar then"
                    say("    not counted: the panel isn't tested in this state")
                    trialProblem = nil
                    trialEnded(.panel)
                } else {
                    record(.panel, result)
                }
                stopIfRequestedHere()
            }
            firstState = false
        }
        endIfAppQuit(pid)
        // The last trial's play may have failed (`.pausedOnly`): played again
        // before its window goes back, so the check ends where the app was
        // (`playAgain` says by which way). Whether it had stopped is read
        // before; found playing then, it isn't looked at again.
        let missedLast = going && missedStates
        let stopped = missedLast && !(leftPaused ? isPlaying(pid) : playsOn(pid))
        let playsAgain = !trialRan || missedLast && !stopped || playingAgain()
        if !playsAgain { say("  it didn't play again") }
        if Self.stoppedUnseen(missedStates: missedLast, stopped: stopped, leftPaused: leftPaused, playsAgain: playsAgain) {
            TestResults.endedEarly = true
            say("  \(appName) stopped playing: the window states left weren't tested")
        }
        WindowTest.currentState = nil
        if TestScope.windowTest == nil {
            // The stop held since the first trial, now that it plays again.
            stopState.setHolding(false)
            stopIfRequested(playsAgain ? nil : "stopped: \(appName) didn't play again")
        }
        if let windowTest = TestScope.windowTest {
            stopState.setInTrial(true)
            let problem = windowTest.restore()
            stopState.setInTrial(false)
            WindowTest.currentState = nil
            if inputBlock.end() { say(CheckReportLine.free) }
            say(windowTest.putBackLine(problem: problem))
            stopIfRequested()
        }
        if pressSwitchLeftOn, let pressSwitch, setSwitch(pressSwitch, true, pid: pid) {
            changes.noteOff(pressSwitch)
        }
        if let seen = notifications?.seen, !seen.isEmpty {
            for (name, keys) in seen.sorted(by: { $0.key < $1.key }) {
                say("  notification: \(name)" + (keys.isEmpty ? "" : " [\(keys.sorted().joined(separator: ", "))]"))
            }
        } else {
            say("  notifications: none under the usual names (\(bundleID).\(stateNotificationSuffixes[0]), …)")
        }
    }
}

/// Plays it again with the first of `plays` that takes, each only while it
/// doesn't play (judged by the surest sign it shows); whether it plays. What
/// went wrong with a play (its page's button not found…) isn't the next
/// trial's reason: `trialProblem` stays as it was.
@MainActor func playedAgain(by plays: [(title: String, play: () -> Bool)], pid: pid_t,
                            look: @MainActor (pid_t) -> Look = { PlayerCheck.lookForSign($0) }, reading: TrialReading = .live) -> Bool {
    let problem = trialProblem
    defer { trialProblem = problem }
    for play in plays {
        let before = look(pid)
        let sign = Sign(before: before)
        guard !sign.playing(before) else { return true }
        guard play.play() else { continue }
        let after = reading.waitFor(4, pid, sign.byLevel, sign.playing)
        if sign.playing(after) {
            say("    played again by \(play.title)")
            return true
        }
    }
    return false
}
