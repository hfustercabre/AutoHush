import Testing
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
}
