import Foundation
import Testing
import AutoHushKit
@testable import PlayerCheckKit

@Suite("StopState")
struct StopStateTests {
    @Test("a stop ends the check at once, unless a trial runs or the app's window is away, when the check stops itself; once a stop came, nothing moves")
    func answers() {
        let idle = StopState()
        #expect(!idle.isRequested && idle.since == nil)
        #expect(!idle.request()) // at once
        #expect(idle.isRequested && idle.since != nil)
        #expect(!idle.beginMoving() && !idle.isWindowAway)

        let trial = StopState()
        trial.setInTrial(true)
        #expect(trial.request()) // after the trial, which plays the app again
        trial.setInTrial(false)
        #expect(!trial.request())

        let moving = StopState()
        #expect(moving.beginMoving() && moving.isWindowAway)
        #expect(moving.request()) // after the window is back
        let first = moving.since
        #expect(moving.request() && moving.since == first) // the first stop's time is kept
        moving.windowBack()
        #expect(!moving.isWindowAway && !moving.request())
    }

    @Test("a stop's time is SteadyClock's, as the input block's watchdog reads it (P-2 of the 1.4.17 review)")
    func stopTimeOnSteadyClock() throws {
        let stop = StopState()
        SteadyClock.$testShift.withValue({ 86_400 }) { _ = stop.request() } // a day ahead of the wall clock
        let since = try #require(stop.since)
        #expect(abs(since.timeIntervalSinceNow - 86_400) < 60)
    }

    @Test("a press test with no window trip holds a stop between its trials, so the app a trial left paused is played again first; once it ends, a stop ends the check at once")
    func holdsWithoutWindowTrip() {
        let test = StopState()
        test.setHolding(true)
        #expect(test.request()) // the check stops itself, once the app plays again
        #expect(!test.isWindowAway) // nothing to put back
        test.setHolding(false)
        #expect(!test.request())
    }

    @Test("a stop the check is to stop itself for sets its deadline once, so a step that never ends can't hold it; nothing before a stop came (K4b-3 of 11-27)")
    func deadlineOnce() {
        let state = StopState()
        #expect(!state.setsDeadline()) // no stop yet
        state.setInTrial(true)
        #expect(state.request())
        #expect(state.setsDeadline())
        #expect(state.request() && !state.setsDeadline()) // a second stop: the first one's deadline stands
        #expect(StopState.deadline > 0 && StopState.deadline <= 60)
    }

    @Test("the deadline waits a while for the window the stop is putting back, so it isn't left moved; not once the tool's end began, which runs once and is told as begun, so the deadline then says nothing of a step under way (R6 of the 11-28 fixes' review, C-5 of 1.4.13's)")
    func deadlineWaitsForPutBack() {
        let state = StopState()
        state.setInTrial(true)
        #expect(state.request())
        #expect(!state.isPuttingBack) // the step under way: the deadline ends the tool
        state.beginPuttingBack()
        #expect(state.isPuttingBack) // the deadline waits
        #expect(!state.isEnding)
        #expect(state.beginEnding())
        #expect(!state.isPuttingBack) // the end began: nothing left to wait for
        #expect(state.isEnding) // the deadline then only waits for it, saying nothing (C-5 of 1.4.13's review)
        #expect(!state.beginEnding()) // a second caller leaves the end to the first
        #expect(state.isEnding)
        // Done waiting well before AutoHush ends a check still running 90 s
        // after its Stop, leaving the tool's own end time.
        #expect(StopState.putBackAllowance > 0 && StopState.deadline + StopState.putBackAllowance <= 70)
        #expect(StopState.endingAllowance > 16) // a set under way (6 s) and the app in front (10 s)
    }
}
