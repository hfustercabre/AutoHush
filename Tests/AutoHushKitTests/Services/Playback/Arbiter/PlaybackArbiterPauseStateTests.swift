import Foundation
import Testing
@testable import AutoHushKit

/// What each step of the arbiter's `PauseState` keeps and resets.
@Suite("PlaybackArbiter.PauseState")
struct PlaybackArbiterPauseStateTests {
    private let date = Date(timeIntervalSince1970: 1_000)

    @Test("a pause begun is a new one, told apart by its generation; held again, a restart's mute say, it stays the same (C2-REF-2)")
    func generationChangesOnlyAsAPauseBegins() {
        var pause = PlaybackArbiter.PauseState()
        let none = pause.generation
        pause.hold()
        let first = pause.generation
        #expect(first != none)
        pause.hold(at: Date())
        #expect(pause.generation == first) // held again: the same pause
        pause.end()
        #expect(pause.generation == first)
        pause.hold()
        #expect(pause.generation != first) // a newer pause
    }

    @Test("holding it takes it back from the user, keeping its mute and call unless told")
    func holdTakesItFromTheUser() {
        var pause = PlaybackArbiter.PauseState()
        pause.leaveToUser()
        pause.hold(byMute: true, call: true, at: date)
        #expect(pause.held && !pause.leftToUser)
        #expect(pause.heldByMute && pause.call && pause.pausedAt == date)

        pause.hold()
        #expect(pause.heldByMute && pause.call && pause.pausedAt == date) // unchanged
        pause.hold(byMute: false)
        #expect(!pause.heldByMute)
    }

    @Test("a pause pressed is timed, heard afresh and never the user's")
    func pressedIsTimedAfresh() {
        var pause = PlaybackArbiter.PauseState()
        pause.noteHearing(.heard)
        pause.leaveToUser()
        pause.notePressed(at: date)
        #expect(pause.pausedAt == date && pause.hearing == nil && !pause.leftToUser)
        #expect(!pause.held) // pressed isn't held yet (`holdPause`)
    }

    @Test("an earlier pause is forgotten only while none is held")
    func forgetsEarlierOnlyUnheld() {
        var pause = PlaybackArbiter.PauseState()
        pause.keepInPause(at: date)
        #expect(pause.pausedAt == date && pause.hearing == .silent)
        pause.hold()
        pause.forgetEarlier()
        #expect(pause.pausedAt == date && pause.hearing == .silent)

        pause.end()
        pause.forgetEarlier()
        #expect(pause.pausedAt == nil && pause.hearing == nil)
    }

    @Test("the attempt's end clears what it noted, a call only with no pause held")
    func attemptEnds() {
        var pause = PlaybackArbiter.PauseState()
        pause.begin(lowerings: 3)
        pause.noteSlept()
        pause.noteOutputGone()
        pause.noteCall()
        pause.endAttempt()
        #expect(!pause.slept && !pause.outputGone && !pause.call)
        #expect(pause.began == 3) // kept for the resume's leveling

        pause.noteCall()
        pause.hold()
        pause.endAttempt()
        #expect(pause.call)
    }

    @Test("its end leaves it to the user only when told, and the pause over drops its call and mute")
    func endsAndIsOver() {
        var pause = PlaybackArbiter.PauseState()
        pause.hold(byMute: true, call: true, at: date)
        pause.end()
        #expect(!pause.held && !pause.leftToUser)
        #expect(pause.heldByMute && pause.call) // until it's published as over
        pause.notePauseOver()
        #expect(!pause.heldByMute && !pause.call)
        #expect(pause.pausedAt == date) // kept, as before

        pause.hold()
        pause.end(leftToUser: true)
        #expect(pause.leftToUser)
        pause.takeBackFromUser()
        #expect(!pause.leftToUser)
    }

    @Test("its notes set and forget one thing each")
    func notes() {
        var pause = PlaybackArbiter.PauseState()
        pause.noteHeldByMute()
        #expect(pause.heldByMute)
        pause.forgetHeldMute()
        #expect(!pause.heldByMute)
        pause.noteCall()
        pause.forgetCall()
        #expect(!pause.call)
        pause.noteOutputGone()
        #expect(pause.outputGone)
        pause.forgetOutputGone()
        #expect(!pause.outputGone)
    }
}
