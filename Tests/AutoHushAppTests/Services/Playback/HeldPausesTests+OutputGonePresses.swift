import Foundation
import Testing
@testable import AutoHushKit
import AutoHushTestSupport
@testable import AutoHushApp

extension HeldPausesTests {
    @Test("a held one whose real pause is pressed as the output went away is taken back so, and not handed over at a quit until its answer is in, though still held (R-1, R-2 of 1.4.12's review)")
    func outputGoneCheckHeld() throws {
        let held = HeldPauses()
        let token = UUID()
        _ = held.choose(streamer, leaving: viewer, current: FakeMonitoring(), token: token, holdsPause: true,
                        pauseHold: PauseHold(mute: .tap(whileQuiet: false)))
        #expect(held.handedOverBundleIDs == ["org.example.viewer"])
        _ = held.takes(.pauseHold(PauseHold(mute: .tap(whileQuiet: false), outputGone: true)), from: token)
        #expect(held.bundleIDs == ["org.example.viewer"])
        #expect(held.handedOverBundleIDs.isEmpty)
        _ = held.choose(viewer, leaving: streamer, current: nil, token: UUID(), holdsPause: false) // parked
        #expect(try #require(held.takesBack("org.example.viewer")).pauseHold.outputGone)
    }

    @Test("what held a pause whose real pause is pressed as the output went away stops (its start failed): the next start takes it back so, its press answered again, found paused the user's (R3 of the 1.4.12 fixes' review)")
    func outputGoneCheckLeftByStop() throws {
        let held = HeldPauses()
        let token = UUID()
        _ = held.choose(streamer, leaving: viewer, current: FakeMonitoring(), token: token, holdsPause: true)
        _ = held.takes(.pauseHold(PauseHold(mute: .tap(whileQuiet: false), call: true, outputGone: true)), from: token)
        _ = held.choose(viewer, leaving: streamer, current: nil, token: UUID(), holdsPause: false) // parked
        held.endParked()
        let takeBack = try #require(held.takesBack("org.example.viewer"))
        #expect(takeBack.heldBy == nil)
        #expect(takeBack.pauseHold == PauseHold(call: true, outputGone: true)) // its mute lifted with it
    }

    @Test("an output-gone press begun by the parked one after a start read its hold: the new monitoring, having taken the pause over, presses it again as it's handed over; not when it took nothing over, nor when it knew already (R4 of the 1.4.12 fixes' review)",
          arguments: [(tookOver: true, knew: false, again: true), (tookOver: false, knew: false, again: false),
                      (tookOver: true, knew: true, again: false)])
    func outputGoneWhileHandedOver(_ run: (tookOver: Bool, knew: Bool, again: Bool)) throws {
        let held = HeldPauses()
        let token = UUID()
        _ = held.choose(streamer, leaving: viewer, current: FakeMonitoring(), token: token, holdsPause: true,
                        pauseHold: PauseHold(mute: .tap(whileQuiet: false), outputGone: run.knew))
        _ = held.choose(viewer, leaving: streamer, current: nil, token: UUID(), holdsPause: false) // parked
        let takeBack = try #require(held.takesBack("org.example.viewer"))
        #expect(takeBack.pauseHold.outputGone == run.knew)
        _ = held.takes(.pauseHold(PauseHold(mute: .tap(whileQuiet: false), outputGone: true)), from: token)
        _ = held.takes(.pauseHold(PauseHold()), from: token) // answered, took: its pause the user's
        _ = held.takes(.holdsPause(false), from: token)
        #expect(held.handOver(takeBack, tookOver: run.tookOver, to: viewer) == run.again)
    }

    @Test("an output-gone press seen during one take-back's hand-over, answered before the take-back begun anew read its hold: not pressed again as that one hands it over (R2-1 of the 1.4.12 fixes' review)")
    func outputGoneSeenThenTakenBackAnew() throws {
        let held = HeldPauses()
        let token = UUID()
        _ = held.choose(streamer, leaving: viewer, current: FakeMonitoring(), token: token, holdsPause: true,
                        pauseHold: PauseHold(mute: .tap(whileQuiet: false)))
        _ = held.choose(viewer, leaving: streamer, current: nil, token: UUID(), holdsPause: false) // parked
        _ = try #require(held.takesBack("org.example.viewer"))
        _ = held.takes(.pauseHold(PauseHold(mute: .tap(whileQuiet: false), outputGone: true)), from: token)
        #expect(held.restartsTakeBack(viewer)) // a start begun anew: parked again
        _ = held.takes(.pauseHold(PauseHold(mute: .tap(whileQuiet: false), kept: true)), from: token) // refused: kept
        let again = try #require(held.takesBack("org.example.viewer"))
        #expect(again.pauseHold == PauseHold(mute: .tap(whileQuiet: false), kept: true))
        #expect(!held.handOver(again, tookOver: true, to: viewer))
    }

    @Test("two take-backs of one player, the first one's parked monitoring, or the second's, pressing its pause as the output went away after its own take-back read its hold: the second's monitoring presses it again, from its read if seen before it, else as it hands over first (R3-1, R4-1 of the 1.4.12 fixes' review)",
          arguments: [(byFirst: true, beforeSecondRead: true), (byFirst: true, beforeSecondRead: false),
                      (byFirst: false, beforeSecondRead: false)])
    func outputGoneSeenByEarlierTakeBack(_ seen: (byFirst: Bool, beforeSecondRead: Bool)) throws {
        let held = HeldPauses()
        let old = FakeMonitoring(), oldToken = UUID()
        held.keep(old, token: oldToken, player: viewer)
        _ = held.choose(viewer, leaving: streamer, current: nil, token: UUID(), holdsPause: false)
        let first = try #require(held.takesBack("org.example.viewer"))
        let taking = FakeMonitoring(), takingToken = UUID()
        _ = held.choose(viewer, leaving: viewer, current: taking, token: takingToken, holdsPause: true)
        let by = seen.byFirst ? oldToken : takingToken
        if seen.beforeSecondRead { _ = held.takes(Self.pressed, from: by) }
        let second = try #require(held.takesBack("org.example.viewer"))
        #expect(second.pauseHold.outputGone == seen.beforeSecondRead)
        if !seen.beforeSecondRead { _ = held.takes(Self.pressed, from: by) }
        #expect(held.handOver(second, tookOver: true, to: viewer) == !seen.beforeSecondRead)
        #expect(old.handOverStops == 1)
        #expect(!held.handOver(first, tookOver: false, to: viewer))
    }

    @Test("a pause taken back twice, the second time for another object of its app (checked again), what the first take-back's start handed over pressing it as the output went away after the first read its hold: the second's monitoring presses it again, from its read if seen before it, else as it hands over (R4-1 of the 1.4.12 fixes' review)",
          arguments: [true, false])
    func outputGoneSeenTakenBackByAnotherObject(seenBeforeSecondRead: Bool) throws {
        let held = HeldPauses()
        let old = FakeMonitoring(), oldToken = UUID()
        held.keep(old, token: oldToken, player: viewer)
        _ = held.choose(viewer, leaving: streamer, current: nil, token: UUID(), holdsPause: false)
        let first = try #require(held.takesBack("org.example.viewer"))
        let checkedAgain = MockMusicPlayer(bundleID: "org.example.viewer", name: "Viewer")
        _ = held.choose(checkedAgain, leaving: viewer, current: FakeMonitoring(), token: UUID(), holdsPause: true)
        if seenBeforeSecondRead { _ = held.takes(Self.pressed, from: oldToken) }
        let second = try #require(held.takesBack("org.example.viewer"))
        #expect(second.pauseHold.outputGone == seenBeforeSecondRead)
        if !seenBeforeSecondRead { _ = held.takes(Self.pressed, from: oldToken) }
        #expect(held.handOver(second, tookOver: true, to: checkedAgain) == !seenBeforeSecondRead)
        #expect(!held.handOver(first, tookOver: false, to: viewer)) // its press taken
    }

    @Test("a pause taken back, then again as its permission was lost, what the first start handed over pressing it as the output went away; the second start failing (what held it stopped) and the first's new monitoring stopped: the next start takes it back so, pressed again (R4-1 of the 1.4.12 fixes' review)",
          arguments: [true, false])
    func outputGoneSeenCarriedPastStop(firstHandedOverBefore: Bool) throws {
        let held = HeldPauses()
        let old = FakeMonitoring(), oldToken = UUID()
        held.keep(old, token: oldToken, player: viewer)
        _ = held.choose(viewer, leaving: streamer, current: nil, token: UUID(), holdsPause: false)
        let first = try #require(held.takesBack("org.example.viewer"))
        _ = held.choose(viewer, leaving: viewer, current: FakeMonitoring(), token: UUID(), holdsPause: true)
        _ = held.takes(Self.pressed, from: oldToken)
        held.endParked() // the second start's access check failed
        if firstHandedOverBefore { #expect(!held.handOver(first, tookOver: false, to: viewer)) } // carried
        let next = try #require(held.takesBack("org.example.viewer"))
        #expect(next.heldBy == nil)
        #expect(next.pauseHold.outputGone)
        if !firstHandedOverBefore { #expect(!held.handOver(first, tookOver: false, to: viewer)) } // taken already
    }

    @Test("a press a take-back took from an earlier one's monitoring, its start begun anew (the player opened, Try Again) before handing over: the next take-back takes it, pressed again (R5-1 of the 1.4.12 fixes' review)")
    func outputGoneTakenThenTakenBackAnew() throws {
        let held = HeldPauses()
        let old = FakeMonitoring(), oldToken = UUID()
        held.keep(old, token: oldToken, player: viewer)
        _ = held.choose(viewer, leaving: streamer, current: nil, token: UUID(), holdsPause: false)
        let first = try #require(held.takesBack("org.example.viewer"))
        let checkedAgain = MockMusicPlayer(bundleID: "org.example.viewer", name: "Viewer")
        _ = held.choose(checkedAgain, leaving: viewer, current: FakeMonitoring(), token: UUID(), holdsPause: true)
        _ = held.takes(Self.pressed, from: oldToken)
        #expect(try #require(held.takesBack("org.example.viewer")).pauseHold.outputGone) // taken
        held.restartsTakeBack(checkedAgain) // that start begun anew: what held it parked again
        #expect(try #require(held.takesBack("org.example.viewer")).pauseHold.outputGone)
        #expect(!held.handOver(first, tookOver: true, to: viewer)) // taken already
    }

    @Test("a press a take-back took from an earlier one's monitoring, another player chosen before its start handed over: the monitoring kept again presses it, as the earlier start hands its pause on to it, or at once if it has (R5-1 of the 1.4.12 fixes' review)",
          arguments: [true, false])
    func outputGoneTakenThenKeptAgain(earlierHandedOverFirst: Bool) throws {
        let held = HeldPauses()
        let old = FakeMonitoring(), oldToken = UUID()
        held.keep(old, token: oldToken, player: viewer)
        _ = held.choose(viewer, leaving: streamer, current: nil, token: UUID(), holdsPause: false)
        let first = try #require(held.takesBack("org.example.viewer"))
        let checkedAgain = MockMusicPlayer(bundleID: "org.example.viewer", name: "Viewer")
        let taking = FakeMonitoring()
        _ = held.choose(checkedAgain, leaving: viewer, current: taking, token: UUID(), holdsPause: true)
        _ = held.takes(Self.pressed, from: oldToken)
        #expect(try #require(held.takesBack("org.example.viewer")).pauseHold.outputGone) // taken
        if earlierHandedOverFirst { #expect(!held.handOver(first, tookOver: true, to: viewer)) }
        _ = held.choose(library, leaving: checkedAgain, current: FakeMonitoring(), token: UUID(), holdsPause: false)
        #expect(held.keeps(taking))
        if earlierHandedOverFirst {
            #expect(taking.outputGoneHandOvers == 1) // at once
            #expect(taking.resumesHeldAtOutputGone == [true]) // before its resumes are let go (R7-1)
        } else {
            #expect(taking.outputGoneHandOvers == 0)
            #expect(held.handOver(first, tookOver: true, to: viewer)) // its start hands its pause on to it
        }
    }

    @Test("a press a take-back took from an earlier one's monitoring, its start begun anew (the player opened, Try Again), then another player chosen: the monitoring parked again, kept again, presses it, as the earlier start hands its pause on to it, or at once if it has (R6-1 of the 1.4.12 fixes' review)",
          arguments: [true, false])
    func outputGoneTakenRestartedThenKeptAgain(earlierHandedOverFirst: Bool) throws {
        let held = HeldPauses()
        let old = FakeMonitoring(), oldToken = UUID()
        held.keep(old, token: oldToken, player: viewer)
        _ = held.choose(viewer, leaving: streamer, current: nil, token: UUID(), holdsPause: false)
        let first = try #require(held.takesBack("org.example.viewer"))
        let checkedAgain = MockMusicPlayer(bundleID: "org.example.viewer", name: "Viewer")
        let taking = FakeMonitoring()
        _ = held.choose(checkedAgain, leaving: viewer, current: taking, token: UUID(), holdsPause: true)
        _ = held.takes(Self.pressed, from: oldToken)
        #expect(try #require(held.takesBack("org.example.viewer")).pauseHold.outputGone) // taken
        if earlierHandedOverFirst { #expect(!held.handOver(first, tookOver: true, to: viewer)) }
        held.restartsTakeBack(checkedAgain) // that start begun anew: what held it parked again
        _ = held.choose(library, leaving: checkedAgain, current: FakeMonitoring(), token: UUID(), holdsPause: false)
        #expect(held.keeps(taking))
        if earlierHandedOverFirst {
            #expect(taking.outputGoneHandOvers == 1) // at once
            #expect(taking.resumesHeldAtOutputGone == [true]) // before its resumes are let go (R7-1)
        } else {
            #expect(taking.outputGoneHandOvers == 0)
            #expect(held.handOver(first, tookOver: true, to: viewer)) // its start hands its pause on to it
        }
    }

    @Test("a press a take-back took from an earlier one's monitoring, its new monitoring taking nothing over: carried to the player's next take-back while one is under way (R5-1 of the 1.4.12 fixes' review)")
    func outputGoneTakenNotTakenOverCarried() throws {
        let held = HeldPauses()
        let old = FakeMonitoring(), oldToken = UUID()
        held.keep(old, token: oldToken, player: viewer)
        _ = held.choose(viewer, leaving: streamer, current: nil, token: UUID(), holdsPause: false)
        _ = try #require(held.takesBack("org.example.viewer")) // the first, still handing over
        let checkedAgain = MockMusicPlayer(bundleID: "org.example.viewer", name: "Viewer")
        _ = held.choose(checkedAgain, leaving: viewer, current: FakeMonitoring(), token: UUID(), holdsPause: true)
        _ = held.takes(Self.pressed, from: oldToken)
        let second = try #require(held.takesBack("org.example.viewer"))
        #expect(second.pauseHold.outputGone) // taken
        #expect(!held.handOver(second, tookOver: false, to: checkedAgain)) // carried
        _ = held.choose(viewer, leaving: checkedAgain, current: FakeMonitoring(), token: UUID(), holdsPause: true)
        #expect(try #require(held.takesBack("org.example.viewer")).pauseHold.outputGone)
    }

    @Test("a press carried for a player's next take-back is let go of once none is pending: another pause of it, taken back later, isn't pressed again (R4-1 of the 1.4.12 fixes' review)")
    func outputGoneCarriedLetGo() throws {
        let held = HeldPauses()
        let old = FakeMonitoring(), oldToken = UUID()
        held.keep(old, token: oldToken, player: viewer)
        _ = held.choose(viewer, leaving: streamer, current: nil, token: UUID(), holdsPause: false)
        let first = try #require(held.takesBack("org.example.viewer"))
        _ = held.choose(viewer, leaving: viewer, current: FakeMonitoring(), token: UUID(), holdsPause: true)
        _ = held.takes(Self.pressed, from: oldToken)
        held.endParked()
        held.handOver(first, tookOver: false, to: viewer) // carried
        #expect(held.takesBack("com.example.library") == nil) // another player's start: that take-back given up
        held.keep(FakeMonitoring(), token: UUID(), player: viewer) // a later pause of it
        _ = held.choose(viewer, leaving: library, current: nil, token: UUID(), holdsPause: false)
        #expect(try #require(held.takesBack("org.example.viewer")).pauseHold.outputGone == false)
    }

    @Test("a taken-back pause pressed as the output went away by what held it, after the take-back read its hold, is told as such a press under way, for that player only, until its start's monitoring has it, a check's end told meanwhile included (R3-3 of the 1.4.12 fixes' review)")
    func outputGonePressUnderWayWhileHandingOver() throws {
        let held = HeldPauses()
        let token = UUID()
        _ = held.choose(streamer, leaving: viewer, current: FakeMonitoring(), token: token, holdsPause: true,
                        pauseHold: PauseHold(mute: .tap(whileQuiet: false)))
        _ = held.choose(viewer, leaving: streamer, current: nil, token: UUID(), holdsPause: false) // parked
        let takeBack = try #require(held.takesBack("org.example.viewer"))
        #expect(!held.outputGonePressUnderWay(for: "org.example.viewer"))
        _ = held.takes(Self.pressed, from: token)
        #expect(held.outputGonePressUnderWay(for: "org.example.viewer"))
        #expect(!held.outputGonePressUnderWay(for: "com.example.streamer"))
        _ = held.takes(.pauseHold(PauseHold()), from: token) // answered: not pressed again yet
        #expect(held.outputGonePressUnderWay(for: "org.example.viewer"))
        #expect(held.handOver(takeBack, tookOver: true, to: viewer))
        #expect(!held.outputGonePressUnderWay(for: "org.example.viewer"))
    }

    @Test("a taken-back pause pressed as the output went away after the take-back read its hold, another player chosen as its start's monitoring holds it: kept for it, that pause isn't handed over at a quit until the press that start makes as it hands over has told its end (R3-3 of the 1.4.12 fixes' review)")
    func outputGoneSeenThenOtherChosen() throws {
        let held = HeldPauses()
        let old = FakeMonitoring(), oldToken = UUID()
        held.keep(old, token: oldToken, player: viewer)
        _ = held.choose(viewer, leaving: streamer, current: nil, token: UUID(), holdsPause: false)
        let first = try #require(held.takesBack("org.example.viewer"))
        _ = held.takes(Self.pressed, from: oldToken) // after its read
        let taking = FakeMonitoring()
        _ = held.choose(library, leaving: viewer, current: taking, token: UUID(), holdsPause: true) // kept for its pause (F1)
        #expect(held.keeps(taking))
        #expect(held.handedOverBundleIDs.isEmpty)
        #expect(held.handOver(first, tookOver: true, to: viewer))
        taking.outputGoneWhileHandedOver() // as the session presses
        #expect(held.handedOverBundleIDs.isEmpty) // its end not told
        taking.endOutputGonePress()
        #expect(held.handedOverBundleIDs == ["org.example.viewer"])
    }

    @Test("a press as the output went away queued to the monitoring a start handed a pause on to, which is parked as its player is chosen again before its arbiter had it: told as under way, and the next start, whose read hasn't it, presses it again as it stops that one, rather than losing it (R3-3 of the 1.4.12 fixes' review)")
    func outputGonePressQueuedThenParked() throws {
        let held = HeldPauses()
        let old = FakeMonitoring(), oldToken = UUID()
        held.keep(old, token: oldToken, player: viewer)
        _ = held.choose(viewer, leaving: streamer, current: nil, token: UUID(), holdsPause: false)
        let first = try #require(held.takesBack("org.example.viewer"))
        _ = held.takes(Self.pressed, from: oldToken) // after its read
        let taking = FakeMonitoring()
        #expect(held.handOver(first, tookOver: true, to: viewer))
        taking.outputGoneWhileHandedOver() // as the session presses: queued, its arbiter not there yet
        _ = held.choose(viewer, leaving: viewer, current: taking, token: UUID(), holdsPause: true,
                        pauseHold: PauseHold(mute: .tap(whileQuiet: false))) // parked
        #expect(held.outputGonePressUnderWay(for: "org.example.viewer"))
        let second = try #require(held.takesBack("org.example.viewer"))
        #expect(!second.pauseHold.outputGone) // not in its read
        #expect(held.handOver(second, tookOver: true, to: viewer)) // lost as that one stops: pressed again
        #expect(taking.handOverStops == 1)
    }

    @Test("a press a take-back took from an earlier one's monitoring, given back to the monitoring kept again as another player is chosen: its pause isn't handed over at a quit until that press has told its end, pressed at once or left to the earlier start; left so, its resumes are held till that start has handed over, then go as set last, with or without a press (R8-1, R8-2 of the 1.4.12 fixes' review)",
          arguments: [(earlierHandedOverFirst: true, earlierTookOver: true), (earlierHandedOverFirst: false, earlierTookOver: true),
                      (earlierHandedOverFirst: false, earlierTookOver: false)])
    func outputGoneGivenBackNotHandedOver(_ run: (earlierHandedOverFirst: Bool, earlierTookOver: Bool)) throws {
        let held = HeldPauses()
        let old = FakeMonitoring(), oldToken = UUID()
        held.keep(old, token: oldToken, player: viewer)
        _ = held.choose(viewer, leaving: streamer, current: nil, token: UUID(), holdsPause: false)
        let first = try #require(held.takesBack("org.example.viewer"))
        let checkedAgain = MockMusicPlayer(bundleID: "org.example.viewer", name: "Viewer")
        let taking = FakeMonitoring()
        _ = held.choose(checkedAgain, leaving: viewer, current: taking, token: UUID(), holdsPause: true)
        _ = held.takes(Self.pressed, from: oldToken)
        #expect(try #require(held.takesBack("org.example.viewer")).pauseHold.outputGone) // taken
        if run.earlierHandedOverFirst { #expect(!held.handOver(first, tookOver: true, to: viewer)) }
        _ = held.choose(library, leaving: checkedAgain, current: FakeMonitoring(), token: UUID(), holdsPause: false)
        #expect(held.keeps(taking))
        #expect(held.handedOverBundleIDs.isEmpty)
        if !run.earlierHandedOverFirst {
            #expect(taking.resumesHeld.last == true) // held till the earlier start has handed over (R8-1)
            held.holdResumes(true)
            held.holdResumes(false)
            #expect(taking.resumesHeld.last == true) // the session's setting stored, not sent
            #expect(held.handOver(first, tookOver: run.earlierTookOver, to: viewer) == run.earlierTookOver)
            if run.earlierTookOver { taking.outputGoneWhileHandedOver() } // as the session presses
            held.afterHandOver(of: "org.example.viewer")
            #expect(taking.resumesHeld.last == false) // as set last, also with no press
        }
        if run.earlierTookOver {
            #expect(taking.resumesHeldAtOutputGone == [true]) // before its resumes are let go (R7-1)
            #expect(held.handedOverBundleIDs.isEmpty) // its end not told
            taking.endOutputGonePress()
        }
        #expect(held.handedOverBundleIDs == ["org.example.viewer"])
    }

    @Test("a press seen by a take-back's parked monitoring after a later take-back read its hold, that later one's monitoring kept again as another player is chosen, by the loop or parked again: its resumes held, and its pause not handed over at a quit, till the earlier start has pressed it and that press has told its end (R8-1, R8-2 of the 1.4.12 fixes' review)",
          arguments: [true, false])
    func outputGoneAwaitedThenKeptAgain(parkedAgain: Bool) throws {
        let held = HeldPauses()
        let old = FakeMonitoring(), oldToken = UUID()
        held.keep(old, token: oldToken, player: viewer)
        _ = held.choose(viewer, leaving: streamer, current: nil, token: UUID(), holdsPause: false)
        let first = try #require(held.takesBack("org.example.viewer"))
        let taking = FakeMonitoring()
        _ = held.choose(viewer, leaving: viewer, current: taking, token: UUID(), holdsPause: true) // taking parked
        if !parkedAgain { #expect(try #require(held.takesBack("org.example.viewer")).pauseHold.outputGone == false) }
        _ = held.takes(Self.pressed, from: oldToken) // after the latest read: no give-back
        _ = held.choose(library, leaving: viewer, current: FakeMonitoring(), token: UUID(), holdsPause: false)
        #expect(held.keeps(taking))
        #expect(held.handedOverBundleIDs.isEmpty)
        #expect(taking.resumesHeld.last == true)
        #expect(held.handOver(first, tookOver: true, to: viewer))
        taking.outputGoneWhileHandedOver() // as the session presses
        held.afterHandOver(of: "org.example.viewer")
        #expect(taking.resumesHeldAtOutputGone == [true] && taking.resumesHeld.last == false)
        #expect(held.handedOverBundleIDs.isEmpty) // its end not told
        taking.endOutputGonePress()
        #expect(held.handedOverBundleIDs == ["org.example.viewer"])
    }

    @Test("a press a take-back took from an earlier one's monitoring, its own player chosen again before its start handed over: what held it, kept again and parked again at once, its resumes never let go, doesn't press it, at once or as the earlier start hands its pause on to it; the next take-back takes it, pressed once (R6-2 of the 1.4.12 fixes' review)",
          arguments: [true, false])
    func outputGoneTakenThenChosenAgain(earlierHandedOverFirst: Bool) throws {
        let held = HeldPauses()
        let old = FakeMonitoring(), oldToken = UUID()
        held.keep(old, token: oldToken, player: viewer)
        _ = held.choose(viewer, leaving: streamer, current: nil, token: UUID(), holdsPause: false)
        let first = try #require(held.takesBack("org.example.viewer"))
        let checkedAgain = MockMusicPlayer(bundleID: "org.example.viewer", name: "Viewer")
        let taking = FakeMonitoring()
        _ = held.choose(checkedAgain, leaving: viewer, current: taking, token: UUID(), holdsPause: true)
        _ = held.takes(Self.pressed, from: oldToken)
        #expect(try #require(held.takesBack("org.example.viewer")).pauseHold.outputGone) // taken
        if earlierHandedOverFirst { #expect(!held.handOver(first, tookOver: true, to: viewer)) }
        // Chosen again as that start's new monitoring starts, holding nothing yet: that start gives up.
        _ = held.choose(checkedAgain, leaving: checkedAgain, current: FakeMonitoring(), token: UUID(), holdsPause: false)
        #expect(held.parks(taking))
        #expect(!taking.resumesHeld.contains(false)) // nothing resumes it before the press (R7-1)
        if !earlierHandedOverFirst { #expect(!held.handOver(first, tookOver: true, to: viewer)) }
        #expect(taking.outputGoneHandOvers == 0)
        let next = try #require(held.takesBack("org.example.viewer"))
        #expect(next.pauseHold.outputGone) // carried: its monitoring presses it
        #expect(!held.handOver(next, tookOver: true, to: checkedAgain)) // once
        #expect(!taking.keptMutesShown.contains(false)) // its kept mute not lifted meanwhile (A3)
    }

    @Test("an output-gone press under way as a take-back read its hold, told again by what held it as its mute or call changes (a call, its end): in that read, not one begun since, so a later take-back of the player doesn't press it again (R6-3 of the 1.4.12 fixes' review)",
          arguments: [PauseHold(mute: .tap(whileQuiet: false), call: true, outputGone: true), PauseHold(outputGone: true)])
    func outputGoneInReadToldAgain(toldAgain: PauseHold) throws {
        let held = HeldPauses()
        let old = FakeMonitoring(), oldToken = UUID()
        held.keep(old, token: oldToken, player: viewer)
        _ = held.takes(Self.pressed, from: oldToken) // under way
        _ = held.choose(viewer, leaving: streamer, current: nil, token: UUID(), holdsPause: false) // parked
        #expect(try #require(held.takesBack("org.example.viewer")).pauseHold.outputGone) // in its read
        _ = held.takes(.pauseHold(toldAgain), from: oldToken)
        // Its start's new monitoring, its own press refused (kept), taken back as its player is chosen again.
        _ = held.choose(viewer, leaving: viewer, current: FakeMonitoring(), token: UUID(), holdsPause: true,
                        pauseHold: PauseHold(mute: .tap(whileQuiet: false), kept: true))
        #expect(try #require(held.takesBack("org.example.viewer")).pauseHold.outputGone == false)
    }

    @Test("a press carried for a player's next take-back, or seen by a monitoring an earlier start of it still hands over, goes with the parked one's pause as that ends (played, or found none to take over): a later pause of the player, taken back before that start hands over, isn't pressed as the output went away (R7-3 of the 1.4.12 fixes' review)",
          arguments: [true, false], [true, false])
    func outputGoneGoesWithParkedPause(carried: Bool, dropped: Bool) throws {
        let held = HeldPauses()
        let old = FakeMonitoring(), oldToken = UUID()
        held.keep(old, token: oldToken, player: viewer)
        _ = held.choose(viewer, leaving: streamer, current: nil, token: UUID(), holdsPause: false)
        _ = try #require(held.takesBack("org.example.viewer")) // its start still hands over
        let taking = FakeMonitoring(), takingToken = UUID()
        _ = held.choose(viewer, leaving: viewer, current: taking, token: takingToken, holdsPause: true) // parked
        _ = held.takes(Self.pressed, from: oldToken) // seen
        if carried {
            #expect(try #require(held.takesBack("org.example.viewer")).pauseHold.outputGone) // taken
            held.restartsTakeBack(viewer) // that start begun anew: carried, parked again
        }
        if dropped { held.drop(takingToken) } else { _ = held.takes(.holdsPause(false), from: takingToken) }
        #expect(taking.stops == 1) // its pause over: nothing taken back
        // A later pause of the player, its next start's monitoring's, taken back as it's chosen again.
        _ = held.choose(viewer, leaving: viewer, current: FakeMonitoring(), token: UUID(), holdsPause: true)
        #expect(try #require(held.takesBack("org.example.viewer")).pauseHold.outputGone == false)
    }

    @Test("a take-back that took a press as the output went away, its pause over before its start ends (played, the user's; found none to take over), that start begun anew or ending without taking it over: the press goes with that pause, a later pause of the player, taken back before an earlier start hands over, isn't pressed as the output went away (R7-3's path and its sibling in handOver)",
          arguments: [true, false], [true, false])
    func outputGoneGoesWithTakenBackPauseOver(restarted: Bool, dropped: Bool) throws {
        let held = HeldPauses()
        let old = FakeMonitoring(), oldToken = UUID()
        held.keep(old, token: oldToken, player: viewer)
        _ = held.choose(viewer, leaving: streamer, current: nil, token: UUID(), holdsPause: false)
        _ = try #require(held.takesBack("org.example.viewer")) // its start still hands over
        let taking = FakeMonitoring(), takingToken = UUID()
        _ = held.choose(viewer, leaving: viewer, current: taking, token: takingToken, holdsPause: true) // parked
        _ = held.takes(Self.pressed, from: oldToken) // seen
        let takeBack = try #require(held.takesBack("org.example.viewer"))
        #expect(takeBack.pauseHold.outputGone) // taken
        if dropped { held.drop(takingToken) } else { _ = held.takes(.holdsPause(false), from: takingToken) }
        if restarted {
            #expect(!held.restartsTakeBack(viewer)) // its pause over: stopped
        } else {
            #expect(!held.handOver(takeBack, tookOver: false, to: viewer))
        }
        #expect(taking.stops == 1)
        // A later pause of the player, its next start's monitoring's, taken back as it's chosen again.
        _ = held.choose(viewer, leaving: viewer, current: FakeMonitoring(), token: UUID(), holdsPause: true)
        #expect(try #require(held.takesBack("org.example.viewer")).pauseHold.outputGone == false)
    }
}
