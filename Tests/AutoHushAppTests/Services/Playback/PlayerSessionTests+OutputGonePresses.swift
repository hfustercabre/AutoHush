import Foundation
import Testing
@testable import AutoHushApp
@testable import AutoHushKit
import AutoHushTestSupport

extension PlayerSessionTests {
    @MainActor
    @Test("taken back while its real pause is pressed as the output went away, not answered yet, it's taken over so: the new monitoring presses it again once it runs (R-1 of 1.4.12's review)")
    func outputGoneCheckTakenBack() async {
        let bench = Bench()
        bench.monitorings.findPauses = true
        let session = await bench.started()
        bench.monitorings.made[0].send(.playback(.pausedByMonitor))
        bench.monitorings.made[0].send(.holdsPause(true))
        bench.monitorings.made[0].send(.pauseHold(PauseHold(mute: .tap(whileQuiet: false), outputGone: true)))
        session.choose(bench.second)
        await TestWait.until { session.state.health == .ready && !bench.monitorings.of(Players.second).isEmpty }
        session.choose(bench.first)
        await TestWait.until { bench.monitorings.of(Players.first).count == 2 && session.state.health == .ready }
        #expect(bench.monitorings.of(Players.first)[1].starts.first?.pauseHold
            == PauseHold(mute: .tap(whileQuiet: false), outputGone: true))
        #expect(bench.monitorings.of(Players.first)[1].outputGoneHandOvers == 0) // pressed again once only
    }

    @MainActor
    @Test("taken back, then its real pause pressed as the output went away by what held it, after the start read its hold: the new monitoring presses it again as it's handed over (R4 of the 1.4.12 fixes' review)")
    func outputGoneWhileHandedOver() async {
        let bench = Bench()
        bench.monitorings.findPauses = true
        let session = await bench.started()
        let first = bench.monitorings.made[0]
        first.send(.playback(.pausedByMonitor))
        first.send(.holdsPause(true))
        first.send(.pauseHold(PauseHold(mute: .tap(whileQuiet: false))))
        session.choose(bench.second)
        await TestWait.until { session.state.health == .ready && !bench.monitorings.of(Players.second).isEmpty }
        bench.monitorings.whileStarting = { started in
            guard started.bundleID == Players.first else { return }
            first.send(.pauseHold(PauseHold(mute: .tap(whileQuiet: false), outputGone: true)))
        }
        session.choose(bench.first)
        await TestWait.until { bench.monitorings.of(Players.first).count == 2 && session.state.health == .ready }
        let taking = bench.monitorings.of(Players.first)[1]
        #expect(taking.starts.first?.pauseHold.outputGone == false)
        #expect(taking.outputGoneHandOvers == 1)
    }

    @MainActor
    @Test("the chosen player's pause, its real pause pressed as the output went away and not answered yet, isn't handed over at a quit (taken, it's the user's; refused, its mute is lifted as AutoHush quits); once answered, it is again (R-2 of 1.4.12's review)")
    func outputGoneCheckNotHandedOver() async {
        let bench = Bench()
        let session = await bench.started()
        let monitoring = bench.monitorings.made[0]
        monitoring.send(.playback(.pausedByMonitor))
        monitoring.send(.holdsPause(true))
        monitoring.send(.pauseHold(PauseHold(mute: .tap(whileQuiet: false), outputGone: true)))
        session.handOverPauses(now: Self.now)
        #expect(bench.preferences.pauseHandover?.holdsChosen != true)
        monitoring.send(.pauseHold(PauseHold(mute: .tap(whileQuiet: false), kept: true))) // refused: kept
        session.handOverPauses(now: Self.now)
        #expect(bench.preferences.pauseHandover?.holdsChosen == true)
    }

    @MainActor
    @Test("taken back, then its real pause pressed as the output went away by what held it, after the start read its hold: the chosen player's pause isn't handed over at a quit, while the new monitoring holds it before its start presses it again, nor once pressed until that press has told its end; refused, it is again (R3-3 of the 1.4.12 fixes' review)")
    func outputGonePressNotHandedOverAtQuit() async {
        let bench = Bench()
        bench.monitorings.findPauses = true
        let session = await bench.started()
        let first = bench.monitorings.made[0]
        let tap = PauseHold(mute: .tap(whileQuiet: false))
        first.send(.playback(.pausedByMonitor))
        first.send(.holdsPause(true))
        first.send(.pauseHold(tap))
        session.choose(bench.second)
        await TestWait.until { session.state.health == .ready && !bench.monitorings.of(Players.second).isEmpty }
        var handedOverWhileStarting: Bool?
        bench.monitorings.whileStarting = { [weak session, bench] started in
            guard started.bundleID == Players.first, let session else { return }
            started.send(.holdsPause(true)) // its pause taken over, published
            first.send(.pauseHold(PauseHold(mute: .tap(whileQuiet: false), outputGone: true))) // after the read
            bench.preferences.pauseHandover = nil
            session.handOverPauses(now: Self.now) // a quit now
            handedOverWhileStarting = bench.preferences.pauseHandover?.holdsChosen
        }
        session.choose(bench.first)
        await TestWait.until { bench.monitorings.of(Players.first).count == 2 && session.state.health == .ready }
        #expect(handedOverWhileStarting == false)
        let taking = bench.monitorings.of(Players.first)[1]
        #expect(taking.outputGoneHandOvers == 1)
        bench.preferences.pauseHandover = nil
        session.handOverPauses(now: Self.now) // its press queued, its end not told
        #expect(bench.preferences.pauseHandover?.holdsChosen != true)
        taking.send(.pauseHold(PauseHold(mute: .tap(whileQuiet: false), kept: true))) // refused: kept
        taking.endOutputGonePress()
        session.handOverPauses(now: Self.now)
        #expect(bench.preferences.pauseHandover?.holdsChosen == true)
    }

    @MainActor
    @Test("a press as the output went away a take-back took from what held its pause, given back to the monitoring kept again as another player is chosen and left to the earlier start that hands that pause on to it: its resumes held till that start has pressed it, then as set, and its pause not handed over at a quit till that press has told its end (R8-1, R8-2 of the 1.4.12 fixes' review)")
    func outputGoneGivenBackAsEarlierStartRuns() async {
        let bench = Bench()
        let session = await bench.holdingFirst()
        let held = bench.monitorings.of(Players.first)[0]
        bench.monitorings.findPauses = true
        let firstStart = ManualSleep(), secondStart = ManualSleep()
        bench.monitorings.whileStarting = { [weak session, bench] monitoring in
            guard monitoring.bundleID == Players.first else { return }
            guard bench.monitorings.of(Players.first).count == 2 else {
                await secondStart.sleep(.zero)
                return
            }
            monitoring.send(.holdsPause(true)) // its pause taken over, published (R2-1's AntiDot-toggle wait)
            held.send(.pauseHold(PauseHold(mute: .tap(whileQuiet: false), outputGone: true))) // after the read
            session?.choose(bench.first) // the second take-back takes that press
            await firstStart.sleep(.zero)
        }
        session.choose(bench.first)
        await TestWait.until { firstStart.sleeping == 1 && secondStart.sleeping == 1 }
        let taking = bench.monitorings.of(Players.first)[1]
        session.choose(bench.second)
        #expect(session.heldPauses.keeps(taking))
        #expect(taking.resumesHeld.last == true) // till the first start has pressed it (R8-1)
        #expect(session.heldPauses.handedOverBundleIDs.isEmpty) // R8-2
        secondStart.timeIsUp()
        firstStart.timeIsUp()
        await TestWait.until { taking.outputGoneHandOvers == 1 }
        await session.waitUntilIdle()
        #expect(taking.resumesHeldAtOutputGone == [true])
        #expect(taking.resumesHeld.last == false) // then as set
        #expect(session.heldPauses.handedOverBundleIDs.isEmpty) // its end not told
        taking.endOutputGonePress()
        #expect(session.heldPauses.handedOverBundleIDs == [Players.first])
    }
}
