import ApplicationServices
import AutoHushKit
import Foundation
import Testing
@testable import PlayerCheck
import CheckedPlayers
import PlayerCheckKit

extension PlayerCheckTests {
    @Test("a switch set back is said as it was: off, or on for one found on")
    func switchesSetBack() {
        #expect(switchBackLine(manualAccessibility, foundOn: false, stuck: false) == "(Electron's switch set back to off, as it was.)")
        #expect(switchBackLine(enhancedUserInterface, foundOn: true, stuck: false) == "(VoiceOver's switch set back to on, as it was.)")
        #expect(switchBackLine(enhancedUserInterface, foundOn: true, stuck: true) == "(Couldn't set VoiceOver's switch back to on.)")
        #expect(switchBackLine(manualAccessibility, foundOn: false, stuck: true) == "(Couldn't set Electron's switch back to off.)")
    }

    @Test("the switches a stop or an end couldn't set back make one line in the run's log, their names only; none, no line (X-3 of 1.4.10's review)")
    func stuckSwitchesLogged() {
        #expect(stuckSwitchesLine([]) == nil)
        #expect(stuckSwitchesLine([manualAccessibility], foundOn: { _ in false }) == "(Couldn't set Electron's switch back to off.)")
        #expect(stuckSwitchesLine([manualAccessibility, enhancedUserInterface], foundOn: { $0 == enhancedUserInterface })
            == "(Couldn't set Electron's switch back to off.) (Couldn't set VoiceOver's switch back to on.)")
    }

    @Test("with its windows closed, a way's one run is its line's, saying so, and the window states it wasn't tested in follow under it")
    func windowsClosedSummary() throws {
        let note = TestScope.windowStatesNote
        defer {
            TestResults.byState = [:]
            TestScope.windowStatesNote = note
        }
        #expect(TestScope.windowTest == nil)
        TestScope.windowStatesNote = TestScope.noWindowOpen
        TestResults.byState[.panel] = [(.windowsClosed, .worked, "")]
        let worked = try #require(stateSummary(.panel))
        #expect(worked.mark == .works && worked.suffix == " (with its windows closed)")
        #expect(worked.lines == [CheckReportLine.wayState(.notChecked, "window states", "not tested (no window open)")])
        TestResults.byState[.panel] = [(.windowsClosed, .pausedOnly, "it paused, but didn't play again")]
        #expect(stateSummary(.panel)?.mark == CheckReportLine.WayMark.none)
        #expect(stateSummary(.menu) == nil) // not tried
    }

    @Test("the verdict judges a way by every window state it was tried in, as its line does: it works when it worked in any, though not in the first; else it paused only when it paused in any; with no states, by its only run")
    func overallResult() {
        defer {
            TestResults.first = [:]
            TestResults.byState = [:]
        }
        // Not pressed in view (no button in sight), pressed in the other states (L2, 2026-10-30).
        TestResults.first[.page] = .didNotPause
        TestResults.byState[.page] = [(.visible, .didNotPause, "its page showed no Play/Pause to press"), (.covered, .worked, ""), (.hidden, .worked, "")]
        #expect(TestResults.overall(.page) == .worked)
        TestResults.byState[.page] = [(.visible, .didNotPause, ""), (.covered, .pausedOnly, "it paused, but didn't play again")]
        #expect(TestResults.overall(.page) == .pausedOnly)
        TestResults.byState[.page] = [(.visible, .didNotPause, ""), (.covered, .didNotPause, "")]
        #expect(TestResults.overall(.page) == .didNotPause)
        TestResults.byState = [:]
        TestResults.first[.page] = .worked
        #expect(TestResults.overall(.page) == .worked)
        #expect(TestResults.overall(.menu) == nil) // not tried
    }

    @Test("its menu's item is read as an added app's MenuPlayer reads it: by the common words and the app's own, exactly, so a title AutoHush can't tell says nothing here either; disabled, it's stopped; unreadable, it says nothing")
    func menuStateAsAutoHush() {
        #expect(menuState(title: "Pause", isEnabled: true, ownWords: nil) == .playing)
        #expect(menuState(title: "reproducir", isEnabled: true, ownWords: nil) == .paused)
        #expect(menuState(title: "PAUSE", isEnabled: true, ownWords: nil) == nil)
        #expect(menuState(title: "PLAY", isEnabled: true, ownWords: nil) == nil)
        #expect(menuState(title: "Shuffle", isEnabled: true, ownWords: nil) == nil)
        #expect(menuState(title: "Pause", isEnabled: false, ownWords: nil) == .stopped)
        #expect(menuState(title: "Pause", isEnabled: nil, ownWords: nil) == nil)
    }

    @Test("the verdict judges its script, its menu and the panel by every window state, as the page: one that failed in view but worked in another state works")
    func verdictByEveryState() {
        defer {
            TestResults.first = [:]
            TestResults.byState = [:]
        }
        for way in [Way.script, .menu, .panel] {
            TestResults.first[way] = .didNotPause
            TestResults.byState[way] = [(.visible, .didNotPause, ""), (.covered, .worked, ""), (.hidden, .worked, "")]
        }
        let facts = verdictFacts()
        #expect(facts.scriptResult == .worked && facts.menuResult == .worked && facts.panelResult == .worked)
        TestResults.byState = [:] // with no window states, by its only run
        #expect(verdictFacts().menuResult == .didNotPause)
    }

    @Test("the panel's setup for AutoHush remembers the row the app changed with, not a row a later trial pressed that changed nothing (another app's, maybe)")
    func panelSetupRow() {
        defer {
            panelRowText = nil
            panelRowChangedWith = nil
            saveButton { $0.panelRow = nil }
        }
        panelRowText = "Its song"
        rememberPanelRow() // a trial that paused it with that row
        panelRowText = "Another app's song" // a later trial's press, and its undo, that changed nothing
        #expect(panelSetup == .panel(rememberedRow: "Its song"))
    }

    @Test("a way first tried in a later window state is tried: its line is marked by its trials there, never “not tried” (a page button learned during the first state's panel trial)")
    func wayTriedInLaterStatesOnly() throws {
        let found = page
        defer {
            page = found
            TestResults.first = [:]
            TestResults.byState = [:]
        }
        page = PageCheck(buttons: 3, toggle: FoundButton(element: AXUIElementCreateApplication(90_101), label: "Pause", fromBottom: nil,
                                                          inSight: true, onScreen: true), withControls: true)
        TestResults.first = [:]
        TestResults.byState[.page] = [(.covered, .worked, ""), (.hidden, .worked, "")]
        let lines = try printed { reportWays() }
        let line = try #require(lines.compactMap(CheckReportLine.way(in:)).first { $0.way == .page })
        #expect(line.mark == .works && !line.detail.contains(TestResults.notTried))
    }

    /// The lines `body` printed (`say` prints each line of the report).
    private func printed(_ body: () -> Void) throws -> [String] {
        let url = URL(filePath: testRunFolder).appending(path: "printed-\(UUID().uuidString).txt")
        try FileManager.default.createDirectory(atPath: testRunFolder, withIntermediateDirectories: true)
        #expect(FileManager.default.createFile(atPath: url.path, contents: nil))
        defer { try? FileManager.default.removeItem(at: url) }
        let file = try FileHandle(forWritingTo: url)
        fflush(nil)
        let standardOutput = dup(STDOUT_FILENO)
        dup2(file.fileDescriptor, STDOUT_FILENO)
        body()
        fflush(nil)
        dup2(standardOutput, STDOUT_FILENO)
        close(standardOutput)
        try file.close()
        return try String(contentsOf: url, encoding: .utf8).components(separatedBy: "\n")
    }
}
