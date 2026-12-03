import AppKit
import CheckedPlayers
import PlayerCheckKit
import ScriptablePlayers
import WebAppPlayers

// MARK: - Ways to control it

/// One line per way known to control an app, each with a mark
/// (`CheckReportLine.WayMark`): ✓ it paused and played again in the test, in
/// every window state tested; ⚠ in some (the states where it didn't, and
/// why, on the lines under it); ✗ in none, or not there; ? found but not
/// tried (read only, or it didn't play); – not checked. The Player Check app
/// shows this section as a checklist (`CheckReportLine.way(in:)`).
@MainActor func way(_ mark: CheckReportLine.WayMark, _ text: String) { say(CheckReportLine.way(mark, text)) }

/// A way's title (`CheckReportLine.wayTitle`).
func wayTitle(_ key: Way) -> String { CheckReportLine.wayTitle(key) }

/// A way's results in the window states, when the test went through them
/// or found its windows closed: its mark, what its line adds, and a line
/// per state it failed in (only for ⚠: a ✗ failed in all) or that wasn't
/// tested (with its windows closed, one for them all).
@MainActor func stateSummary(_ key: Way) -> (mark: CheckReportLine.WayMark, suffix: String, lines: [String])? {
    guard let results = TestResults.byState[key], !results.isEmpty else { return nil }
    let passed = results.filter { $0.result == .worked }.count
    let mark: CheckReportLine.WayMark = passed == results.count ? .works : passed == 0 ? .none : .some
    guard let windowTest = TestScope.windowTest else {
        let note = CheckReportLine.wayState(.notChecked, CheckReportLine.allWindowStates, "not tested (\(TestScope.windowStatesNote ?? TestScope.noWindowOpen))")
        return (mark, " (with its \(WindowState.windowsClosed.title))", [note])
    }
    let all = WindowState.trip.count
    let suffix = passed == results.count
        ? " (" + (passed == all ? "all \(all) window states" : passed == 1 ? "the one window state tested" : "the \(passed) window states tested") + ")"
        : passed == 0 ? " (in every window state tested)" : ", in \(passed) of \(results.count) window states"
    var lines = mark == .some ? results.filter { $0.result != .worked }.map { CheckReportLine.wayState(.none, $0.state.title, $0.why) } : []
    lines += untestedStates(key, in: windowTest).map { CheckReportLine.wayState(.notChecked, $0.state.title, "not tested (\($0.why))") }
    return (mark, suffix, lines)
}

/// The window states of the trip a way tried in some state wasn't tested in,
/// and why, as its report and the result file say them; none without a trip.
@MainActor func untestedStates(_ key: Way, in windowTest: WindowTest? = TestScope.windowTest) -> [(state: WindowState, why: String)] {
    guard let windowTest, let results = TestResults.byState[key], !results.isEmpty else { return [] }
    return WindowState.trip.filter { state in !results.contains { $0.state == state } }.map { state in
        (state, TestResults.untested[key]?[state] ?? windowTest.untested[state] ?? TestResults.notTried.replacingOccurrences(of: "not tried: ", with: ""))
    }
}

/// A tried way's line: ✓, ⚠ or ✗ over the window states tested (✓ or ✗ by
/// its only run when there were none), `worked` or `failed` saying how it went.
@MainActor func triedWay(_ key: Way, _ title: String, _ result: TrialResult, worked: String, failed: String) {
    if let summary = stateSummary(key) {
        way(summary.mark, "\(title): " + (summary.mark == .none ? failed : worked) + summary.suffix)
        summary.lines.forEach { say($0) }
    } else {
        way(result == .worked ? .works : .none, "\(title): " + (result == .worked ? worked : failed))
        if let windowStatesNote = TestScope.windowStatesNote { say(CheckReportLine.wayState(.notChecked, CheckReportLine.allWindowStates, "not tested (\(windowStatesNote))")) }
    }
}

/// A trial's line: ✓ paused and played again, ✗ it only paused or didn't.
@MainActor func resultLine(_ key: Way, _ title: String, _ result: TrialResult, problem: String? = nil) {
    triedWay(key, title, result, worked: "pressing it paused and played it",
             failed: problem ?? (result == .pausedOnly ? "it paused, but didn't play again" : "pressing it changed nothing"))
}

/// "Ways to Control It": each way judged by every window state it was tried
/// in (`TestResults.overall`), as the verdict and the result file judge it;
/// a page button learned during the first state's panel trial is tried only
/// in the later ones.
@MainActor func reportWays() {
    say()
    say(CheckReportLine.Heading.ways.rawValue)
    if let script = scriptControls() {
        let fits = scripting?.fitsScriptablePlayer == true
        let kind = fits ? ", as the supported scriptable players do"
            : " (\(scripting?.playsDocuments == true ? "on its documents, " : "")in a way of its own, unlike the supported scriptable players)"
        if let result = TestResults.overall(.script) {
            triedWay(.script, wayTitle(.script), result, worked: "“\(script.pause.name)” and “\(script.play.name)” paused and played it\(kind)",
                     failed: result == .pausedOnly ? "“\(script.pause.name)” paused it, but “\(script.play.name)” didn't play it again"
                                                   : scriptProblem ?? "“\(script.pause.name)” didn't pause it")
        } else if let scriptProblem {
            way(.none, "\(wayTitle(.script)): \(scriptProblem)")
        } else if fits {
            way(.notTried, "\(wayTitle(.script)): pause, play and its state, as the supported scriptable players have them (\(TestResults.notTried))")
        } else {
            // The Player Check app offers no AppleScript Play or Pause for
            // this line until a check tried it: it looks for these words.
            way(.notTried, "\(wayTitle(.script)): play or pause commands, but \(CheckReportLine.unlikeScriptablePlayers) have them (\(TestResults.notTried))")
        }
    } else {
        way(.none, "\(wayTitle(.script)): " + (scripting == nil ? "no scripting dictionary" : "a dictionary without play or pause"))
    }
    if running == nil {
        way(.notChecked, "\(wayTitle(.menu)): not checked (it isn't running)")
    } else if !AXIsProcessTrusted() {
        way(.notChecked, "\(wayTitle(.menu)): not checked (no Accessibility permission)")
    } else if let menu {
        let found = "\(wayTitle(.menu)) “\(menu.title)”" + (menu.arrows == FoundMenu.standardArrows ? "" : " (found by its first item on Space, its arrows \(menu.arrows))")
        if let result = TestResults.overall(.menu) {
            resultLine(.menu, found, result)
        } else {
            way(.notTried, "\(found): first item \(shown(menu.toggleTitle)) (\(TestResults.notTried))")
        }
    } else {
        way(.none, "\(wayTitle(.menu)): none with Play/Pause and Previous/Next")
    }
    if let pageNotChecked = TestScope.pageNotChecked {
        way(.notChecked, "\(wayTitle(.page)): not checked (\(pageNotChecked.text))")
    } else if let page {
        let kind = PageState.shownBySwitch.map { "\(wayTitle(.page)), with \(switchName($0)) on" } ?? wayTitle(.page)
        if let toggle = page.toggle {
            let found = "\(kind): " + (learned.map { "\(shown($0.recipe.pauseLabel)) / \(shown($0.recipe.playLabel)), learned as AutoHush learns it" }
                                       ?? shown(toggle.label) + (page.withControls ? "" : ", but no player bar around it"))
            if let result = TestResults.overall(.page) {
                resultLine(.page, found, result)
            } else {
                way(.notTried, "\(found) (\(TestResults.notTried))")
            }
        } else {
            way(.none, "\(kind): " + (page.buttons == 0 ? "no page showed" : "none in sight named Play or Pause"))
        }
    }
    if let result = TestResults.overall(.panel) {
        triedWay(.panel, wayTitle(.panel), result, worked: "pressing its row (\(panelRowSaid ?? "the row")) paused and played it",
                 failed: panelProblem ?? (result == .pausedOnly ? "it paused, but didn't play again" : "pressing its row changed nothing"))
    } else if running == nil {
        way(.notChecked, "\(wayTitle(.panel)): not checked (it isn't running)")
    } else if !canBeNowPlaying {
        way(.none, "\(wayTitle(.panel)): \(panelNotNowPlaying)")
    } else if !AXIsProcessTrusted() {
        way(.notChecked, "\(wayTitle(.panel)): not checked (no Accessibility permission)")
    } else {
        way(.notTried, "\(wayTitle(.panel)): its rows in the menu bar's panel play and pause the apps listed there (\(TestResults.notTried))")
    }
}

// MARK: - Verdict

/// What the verdict judges by.
@MainActor func verdictFacts() -> PlayerKindVerdict.Facts {
    var facts = PlayerKindVerdict.Facts(bundleID: bundleID)
    facts.isSafariWebApp = isWebApp
    facts.webAppBrowser = webAppBrowser
    facts.scripting = scripting
    let stateNotes = notifications?.seen.filter { $0.value.contains("Player State") }.keys.sorted() ?? []
    facts.stateNotification = announcingNotification.map { .announced($0) }
        ?? (!stateNotes.isEmpty ? .seen(stateNotes) : notifications == nil ? .notFollowed : .noneSeen)
    // Each way judged by every window state it was tried in, as its line in
    // "Ways to Control It" and the result file judge it (2026-11-02).
    facts.scriptResult = TestResults.overall(.script)
    facts.scriptStateWrong = scriptStateWrong
    facts.menuResult = TestResults.overall(.menu)
    facts.menuTitle = menu?.title
    facts.isRunning = running != nil
    facts.pageHasPlayPause = page?.toggle != nil
    facts.panelResult = TestResults.overall(.panel)
    return facts
}

@MainActor func reportVerdict() {
    say()
    say(CheckReportLine.Heading.verdict.rawValue)
    PlayerKindVerdict.lines(verdictFacts(), developer: developer).forEach { say($0) }

    // What the page showed: Add an App adds an app whose page's Play/Pause
    // works, pressed there (`PlayerSetup.Way.page`) as a Safari web app's is.
    guard let page else { return }
    let pageWord = isFlutter ? "interface" : "page"
    let its = PageState.shownBySwitch.map { "With \(switchName($0)) on, its \(pageWord)" } ?? "Its \(pageWord)"
    if page.buttons == 0 {
        say(hiddenInterface != nil ? "  No switch showed its \(pageWord): its buttons can't be read that way."
                                   : "  Its page showed no buttons: is the site loaded?")
    } else if let toggle = page.toggle {
        // Judged by every window state, as its line in "Ways to Control It".
        switch TestResults.overall(.page) {
        case .worked?:
            if isWebApp {
                say("  Its page's Play/Pause works.")
            } else {
                say("  \(its)'s Play/Pause works: Add an App can make it a player pressed there,")
                say("  as Safari web apps are, with no fades.")
            }
        case .pausedOnly?:
            say("  \(its)'s Pause works, but its Play didn't bring it back: check by ear.")
        case .didNotPause?:
            say("  \(its) has Play/Pause (\(shown(toggle.label))), but pressing it didn't take: check by ear.")
        case nil:
            say("  \(its) has Play/Pause (\(shown(toggle.label))): confirm by testing it while it plays.")
        }
        if let results = TestResults.byState[.page], let summary = stateSummary(.page), summary.mark == .some {
            let worked = results.filter { $0.result == .worked }.map(\.state.title)
            let failed = results.filter { $0.result != .worked }.map(\.state.title)
            say("  It works with its window " + worked.joined(separator: ", ") + "; not " + failed.joined(separator: ", ") + ".")
            if let browser = webAppBrowser,
               results.contains(where: { $0.result != .worked && [WindowState.minimized, .hidden].contains($0.state) }) {
                say("  \(browser) makes a page pressable only while its window can be seen, and this tool turns its switch on for")
                say("  each press: minimized or hidden, that fails. Turned on while the window was in view and kept on (as a player")
                say("  could keep it), presses take minimized too (a Chrome web app's did).")
            }
            if launchedWithOption == false, results.contains(where: { $0.result != .worked && WindowState.outOfView.contains($0.state) }) {
                say("  Opened with \(LaunchOption.occludedWindows), Chromium keeps its page taking presses while its window is covered")
                say("  or on another desktop: relaunch it with that option (Add an App's Reopen, or the Player Check app's Relaunch)")
                say("  and check again.")
            }
        }
        if !page.withControls {
            say("  But no player's slider is around it: likely a song's own button, not a player bar (is a song loaded,")
            say("  is someone signed in?). Run it again with a song playing.")
        }
    } else {
        say("  \(its) shows \(page.buttons) \(isFlutter ? "pressable items" : "buttons"), but none in sight is named Play or Pause:")
        say("  see them with Accessibility Inspector (in Xcode: Open Developer Tool; its language may not be one this tool")
        say("  knows, its player may be hidden, or its buttons may have no names).")
    }
}

/// The switches this tool turned on, set back as they were; those that
/// said they didn't take too, unsaid (`Changes.takeSwitchesOn`).
@MainActor func reportSwitchesBack() {
    let turnedOn = changes.switchesOn
    let stuck = switchesBackOff()
    guard !turnedOn.isEmpty else { return }
    say()
    for attribute in turnedOn {
        say(switchBackLine(attribute, foundOn: changes.wasFoundOn(attribute), stuck: stuck.contains(attribute)))
    }
}

/// How a switch was set back: off, or on for one found on (`switchesBackOff`).
func switchBackLine(_ attribute: String, foundOn: Bool, stuck: Bool) -> String {
    let was = foundOn ? "on" : "off"
    return stuck ? "(Couldn't set \(switchName(attribute)) back to \(was).)" : "(\(switchName(attribute)) set back to \(was), as it was.)"
}
