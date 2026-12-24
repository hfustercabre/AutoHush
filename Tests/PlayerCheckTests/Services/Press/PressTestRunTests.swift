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
}
