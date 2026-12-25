import Testing
@testable import PlayerCheck

/// What a run of the press test makes of how it ended (`PressTestRun`).
@Suite("playercheck: the press test's run", .readOnlyRun)
struct PressTestRunTests {
    @Test("an app that stopped as its window went ends the check early, though no trial was left to notice it; one that plays on, or that the last trial left paused and played again, doesn't (P-1 of 1.4.21's review)",
          arguments: [
              (missed: true, stopped: true, leftPaused: false, playsAgain: true, early: true),
              (missed: true, stopped: true, leftPaused: false, playsAgain: false, early: true),
              (missed: true, stopped: true, leftPaused: true, playsAgain: false, early: true),
              (missed: true, stopped: true, leftPaused: true, playsAgain: true, early: false),
              (missed: true, stopped: false, leftPaused: false, playsAgain: true, early: false),
              (missed: true, stopped: false, leftPaused: false, playsAgain: false, early: true),
              (missed: false, stopped: true, leftPaused: true, playsAgain: false, early: false),
          ])
    func stoppedWithItsWindow(_ run: (missed: Bool, stopped: Bool, leftPaused: Bool, playsAgain: Bool, early: Bool)) {
        #expect(PressTestRun.stoppedUnseen(missedStates: run.missed, stopped: run.stopped, leftPaused: run.leftPaused, playsAgain: run.playsAgain) == run.early)
    }

    @Test("a moment's silence as the check ends isn't a stop: it still plays once a look within a few seconds finds it playing; one that never does has stopped (P-1 of 1.4.22's review)",
          arguments: [(silentLooks: 0, plays: true), (silentLooks: 2, plays: true), (silentLooks: .max, plays: false)])
    @MainActor func silentForAMoment(_ run: (silentLooks: Int, plays: Bool)) {
        var looks = 0
        let plays = playsOn(1, seconds: run.plays ? 60 : 0.3) { _ in
            looks += 1
            return looks > run.silentLooks
        }
        #expect(plays == run.plays)
        #expect(run.plays ? looks == run.silentLooks + 1 : looks > 1)
    }
}
