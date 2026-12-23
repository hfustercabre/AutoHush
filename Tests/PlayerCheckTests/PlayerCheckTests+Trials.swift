import Foundation
import AutoHushKit
import Testing
@testable import PlayerCheck
import CheckedPlayers
import PlayerCheckKit

extension PlayerCheckTests {
    @Test("why a trial failed: what its press said, else what the trial saw; why no Now Playing row was the app's")
    func whyItFailed() {
        #expect(whyFailed(.menu, in: .covered, .pausedOnly) == "it paused, but didn't play again")
        #expect(whyFailed(.menu, in: .covered, .didNotPause) == "pressing it changed nothing")
        trialProblem = "no button to press"
        defer { trialProblem = nil }
        #expect(whyFailed(.menu, in: .visible, .didNotPause) == "no button to press")
        #expect(noRowProblem(rows: 0, mine: 0) == "the panel showed no rows")
        #expect(noRowProblem(rows: 3, mine: 2, showing: "Pause").hasPrefix("2 of the panel's rows with Pause show Calculator's song"))
    }

    @Test("the wait for it to play ends once its process is gone: opened again, it's another one (K4b-3 of 12-23)", .timeLimit(.minutes(1)))
    @MainActor func waitEndsWithTheApp() {
        let start = SteadyClock.now()
        #expect(!waitUntilPlaying(.max - 1, seconds: 20)) // no process has this number
        #expect(SteadyClock.now().timeIntervalSince(start) < 10)
    }

    @Test("a check whose app quit ends as failed, not as a stop nor as done; one whose app runs goes on (K4b-3 of 12-23)", .timeLimit(.minutes(1)))
    func endsWithTheApp() async {
        await #expect(processExitsWith: .exitCode(CheckExitStatus.failed)) {
            await MainActor.run {
                endIfAppQuit(getpid()) // it runs: nothing ends
                guard !stopState.isPuttingBack else { return }
                endIfAppQuit(.max - 1) // no process has this number
            }
        }
    }

    @Test("a trial: paused and played again, it works; not paused, the press is undone; a play that took late, only when pressed again, or not at all works only half; a track that ended meanwhile says so")
    func trialVerdicts() {
        let playing = Look(state: .playing, sounding: true), paused = Look(state: .paused, sounding: false)
        let stopped = Look(state: .stopped, sounding: false)
        /// A trial on `looks`, what the app shows at each look or wait in turn.
        func run(_ looks: [Look], sends: Bool = true) -> (result: TrialResult, undone: Bool, problem: String?, ended: Bool) {
            trialProblem = nil
            var shown = looks, undone = false
            func next() -> Look { shown.count > 1 ? shown.removeFirst() : shown[0] }
            let result = trial("a test", pid: 1, pause: { _ in sends }, play: { _ in true }, undo: { undone = true },
                               reading: TrialReading(look: { _, _ in next() }, waitFor: { _, _, _, _ in next() }))
            return (result, undone, trialProblem, trialTrackEnded)
        }
        #expect(run([playing, paused, playing]).result == .worked)
        let notPaused = run([playing, playing])
        #expect(notPaused.result == .didNotPause && notPaused.undone)
        #expect(run([playing], sends: false).result == .didNotPause)
        let late = run([playing, paused, paused, playing]) // played again only by the next look
        #expect(late.result == .pausedOnly && late.problem?.contains("only after more than 4 s") == true)
        let twice = run([playing, paused, paused, paused, playing])
        #expect(twice.result == .pausedOnly && twice.problem?.contains("only when pressed a second time") == true)
        let neither = run([playing, paused, paused, paused, paused])
        #expect(neither.result == .pausedOnly && neither.problem == nil && !neither.ended)
        let ended = run([playing, paused, stopped])
        #expect(ended.result == .pausedOnly && ended.ended)
    }

    @Test("a panel trial's undo leaves the reason its pause gave: a row that no longer shows Play, or no item found when pressed back, isn't why the trial failed; with no row pressed, nothing is")
    func panelUndoKeepsReason() {
        defer {
            panelRowText = nil
            panelProblem = nil
        }
        panelRowText = "a row"
        var pressed = false
        for (own, undone) in [(nil, "the row pressed before (row 1 of 2) no longer shows Play"),
                              ("its row's Pause didn't take the press", noPanelItem)] as [(String?, String)] {
            panelProblem = own
            pressed = false
            undoPanelPress {
                pressed = true
                panelProblem = undone
                return false
            }
            #expect(pressed && panelProblem == own)
        }
        panelRowText = nil
        pressed = false
        undoPanelPress { pressed = true; return true }
        #expect(!pressed)
    }

    @Test("a play that brings it back before the next trial keeps that trial's reason: the page's button that wasn't found then isn't why the next way failed")
    func playAgainKeepsReason() {
        defer { trialProblem = nil }
        let paused = Look(state: .paused, sounding: false), playing = Look(state: .playing, sounding: true)
        trialProblem = nil
        var played: [String] = []
        let plays: [(title: String, play: () -> Bool)] = [
            ("its page's button", {
                played.append("page")
                trialProblem = "its page didn't show" // as `pressPage` says it
                return false
            }),
            ("its menu", { played.append("menu"); return true }),
        ]
        let again = playedAgain(by: plays, pid: 1, look: { _ in paused },
                                reading: TrialReading(look: { _, _ in playing }, waitFor: { _, _, _, _ in playing }))
        #expect(again && played == ["page", "menu"])
        #expect(trialProblem == nil)
    }
}
