import Foundation
import Testing
@testable import AutoHushApp
@testable import AutoHushKit
import AutoHushTestSupport

extension PlayerSessionTests {
    // MARK: - Held pauses and the hand-over

    @MainActor
    @Test("choosing another player while AutoHush holds the music paused keeps that pause; chosen again, it's taken back, its monitoring running on until the new one's start is over")
    func heldPause() async {
        let bench = Bench()
        let session = await bench.holdingFirst()
        let held = bench.monitorings.of(Players.first)[0]
        #expect(!held.isStopped) // runs on to end its pause
        #expect(session.isHoldingPause)

        session.choose(bench.first)
        #expect(!held.isStopped && held.resumesHeld == [true]) // parked: its pause stays until the new one has it
        await TestWait.until { bench.monitorings.of(Players.first).count == 2 }
        await TestWait.until { session.state.health == .ready }
        #expect(bench.monitorings.of(Players.first)[1].starts.map(\.takingOverPause) == [true])
        #expect(held.stops == 1 && held.handOverStops == 0) // the new one found no pause to take over
    }

    @MainActor
    @Test("taken back, a pause held by AutoHush's tap is muted again by the new monitoring, and the one that held it hands it over once that took it")
    func heldMuteTakenBack() async {
        let bench = Bench()
        bench.monitorings.findPauses = true
        let session = await bench.started()
        bench.monitorings.made[0].send(.playback(.pausedByMonitor))
        bench.monitorings.made[0].send(.pauseHold(PauseHold(mute: .tap(whileQuiet: false))))
        session.choose(bench.second)
        await TestWait.until { session.state.health == .ready && !bench.monitorings.of(Players.second).isEmpty }
        let held = bench.monitorings.of(Players.first)[0]
        session.choose(bench.first)
        await TestWait.until { bench.monitorings.of(Players.first).count == 2 && session.state.health == .ready }
        let start = bench.monitorings.of(Players.first)[1].starts.first
        #expect(start?.takingOverPause == true && start?.pauseHold.mute == .tap(whileQuiet: false))
        #expect(held.handOverStops == 1 && held.stops == 0)
    }

    @MainActor
    @Test("taken back, a mute kept in place of a kept pause is muted again as kept, never resumed (K1a-1 of 11-27)")
    func keptMuteTakenBack() async {
        let bench = Bench()
        bench.monitorings.findPauses = true
        let session = await bench.started()
        bench.monitorings.made[0].send(.playback(.pausedByMonitor))
        bench.monitorings.made[0].send(.holdsPause(true))
        bench.monitorings.made[0].send(.pauseHold(PauseHold(mute: .tap(whileQuiet: false), kept: true)))
        session.choose(bench.second)
        await TestWait.until { session.state.health == .ready && !bench.monitorings.of(Players.second).isEmpty }
        session.choose(bench.first)
        await TestWait.until { bench.monitorings.of(Players.first).count == 2 && session.state.health == .ready }
        #expect(bench.monitorings.of(Players.first)[1].starts.first?.pauseHold == PauseHold(mute: .tap(whileQuiet: false), kept: true))
    }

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

    @MainActor
    @Test("taken back, a pause a call came into is taken over as such, so Stay paused after calls still keeps it after the call (C-1 of 1.4.7's review)")
    func pauseAfterCallTakenBack() async {
        let bench = Bench()
        bench.monitorings.findPauses = true
        let session = await bench.started()
        bench.monitorings.made[0].send(.playback(.pausedByMonitor))
        bench.monitorings.made[0].send(.holdsPause(true))
        bench.monitorings.made[0].send(.pauseHold(PauseHold(call: true)))
        session.choose(bench.second)
        await TestWait.until { session.state.health == .ready && !bench.monitorings.of(Players.second).isEmpty }
        #expect(bench.monitorings.of(Players.second)[0].starts.first?.pauseHold.call == false) // not its pause
        session.choose(bench.first)
        await TestWait.until { bench.monitorings.of(Players.first).count == 2 && session.state.health == .ready }
        let start = bench.monitorings.of(Players.first)[1].starts.first
        #expect(start?.takingOverPause == true && start?.pauseHold.call == true)
    }

    @MainActor
    @Test("a pause the chosen player's monitoring holds while no app is counted yet (taken over or back, its resume waiting) counts as held: handed over at a quit, kept as another is chosen (G-2 of 11-27)")
    func pauseHeldShownIdle() async {
        let bench = Bench()
        let session = await bench.started()
        let monitoring = bench.monitorings.made[0]
        monitoring.send(.playback(.musicIdle))
        monitoring.send(.holdsPause(true))
        #expect(session.isHoldingPause)
        session.handOverPauses(now: Self.now)
        #expect(bench.preferences.pauseHandover?.holdsChosen == true)
        session.choose(bench.second)
        #expect(!monitoring.isStopped) // kept, running on to end its pause
        #expect(session.heldPauses.bundleIDs == [Players.first])
        await TestWait.until { session.state.health == .ready }
    }

    /// The case R2 covers: resumes held (Add an App's check), the only time
    /// a pause taken over is shown before the apps are counted
    /// (`PlaybackArbiter.mapPlaybackState`), so a player chosen then keeps
    /// the monitoring that took it (N3 of 11-27). Otherwise that one isn't
    /// kept, and the one that held the pause holds it again
    /// (`otherChosenWhileTakingBack`).
    @MainActor
    @Test("another player chosen, resumes held, as the monitoring taking a pause back has just taken it over: that one, kept for its pause, still has it handed over (R2 of 11-27)")
    func otherChosenAsPauseTakenBack() async {
        let bench = Bench()
        bench.monitorings.findPauses = true
        let session = await bench.holdingFirst()
        let held = bench.monitorings.of(Players.first)[0]
        session.holdResumes(true)
        bench.monitorings.whileStarting = { [weak session, bench] monitoring in
            guard monitoring.bundleID == Players.first else { return }
            #expect(monitoring.setup?.resumesHeld == true)
            monitoring.send(.playback(.pausedByMonitor)) // its pause taken over, shown with resumes held
            session?.choose(bench.second)
        }
        session.choose(bench.first)
        await TestWait.until { bench.monitorings.of(Players.second).count == 2 && session.state.health == .ready }
        await session.waitUntilIdle()
        let takenBack = bench.monitorings.of(Players.first)[1]
        #expect(!takenBack.isStopped) // runs on to end its pause
        #expect(held.handOverStops == 1 && held.stops == 0)
    }

    @MainActor
    @Test("the same player chosen again as the monitoring taking its pause back has just taken it over: that one, parked for the next start, still has it handed over (L1 of the F1 fix's review)")
    func sameChosenAsPauseTakenBack() async {
        let bench = Bench()
        bench.monitorings.findPauses = true
        let session = await bench.holdingFirst()
        let held = bench.monitorings.of(Players.first)[0]
        session.holdResumes(true)
        bench.monitorings.whileStarting = { [weak session, bench] monitoring in
            guard monitoring.bundleID == Players.first, bench.monitorings.of(Players.first).count == 2 else { return }
            monitoring.send(.playback(.pausedByMonitor)) // its pause taken over, shown with resumes held
            session?.choose(bench.first)
        }
        session.choose(bench.first)
        await TestWait.until { bench.monitorings.of(Players.first).count == 3 && session.state.health == .ready }
        await session.waitUntilIdle()
        #expect(held.handOverStops == 1 && held.stops == 0)
        #expect(bench.monitorings.of(Players.first)[1].handOverStops == 1) // and from it to the third
    }

    @MainActor
    @Test("an app only ever muted, checked again while AutoHush holds its pause: muted again by the new one only while the one before still mutes it, not once the user played it (R6 of 11-27)",
          arguments: [true, false])
    func mutedAppCheckedAgain(stillMuted: Bool) async {
        let bench = Bench()
        let muted = MockMusicPlayer(bundleID: Players.first, name: "First", state: .paused, pausesByMuting: true)
        let session = bench.makeSession(muted)
        session.launch()
        await TestWait.until { session.state.health == .ready }
        bench.monitorings.made[0].send(.playback(.pausedByMonitor))
        if !stillMuted { await muted.setState(.playing) } // its mute lifted as the user played it
        session.choose(MockMusicPlayer(bundleID: Players.first, name: "First", pausesByMuting: true))
        await TestWait.until { bench.monitorings.of(Players.first).count == 2 && session.state.health == .ready }
        let start = bench.monitorings.of(Players.first)[1].starts.first
        #expect(start?.takingOverPause == true)
        #expect(start?.pauseHold.mute == (stillMuted ? .own : nil))
    }

    @MainActor
    @Test("taken back, a pause is held as it was, every part of it: by the tap's mute, kept, a call in it; or by the player's own mute, a call in it")
    func pauseHoldTakenBackWhole() async {
        let bench = Bench()
        bench.monitorings.findPauses = true
        let session = await bench.started()
        let whole = PauseHold(mute: .tap(whileQuiet: false), kept: true, call: true)
        bench.monitorings.made[0].send(.playback(.pausedByMonitor))
        bench.monitorings.made[0].send(.holdsPause(true))
        bench.monitorings.made[0].send(.pauseHold(whole))
        session.choose(bench.second)
        await TestWait.until { session.state.health == .ready && !bench.monitorings.of(Players.second).isEmpty }
        session.choose(bench.first)
        await TestWait.until { bench.monitorings.of(Players.first).count == 2 && session.state.health == .ready }
        #expect(bench.monitorings.of(Players.first)[1].starts.first?.pauseHold == whole)

        // Its own mute, checked again: the call comes with it.
        let ownBench = Bench()
        let muted = MockMusicPlayer(bundleID: Players.first, name: "First", state: .paused, pausesByMuting: true)
        let ownSession = ownBench.makeSession(muted)
        ownSession.launch()
        await TestWait.until { ownSession.state.health == .ready }
        ownBench.monitorings.made[0].send(.playback(.pausedByMonitor))
        ownBench.monitorings.made[0].send(.pauseHold(PauseHold(call: true)))
        ownSession.choose(MockMusicPlayer(bundleID: Players.first, name: "First", pausesByMuting: true))
        await TestWait.until { ownBench.monitorings.of(Players.first).count == 2 && ownSession.state.health == .ready }
        #expect(ownBench.monitorings.of(Players.first)[1].starts.first?.pauseHold == PauseHold(mute: .own, call: true))
    }

    @MainActor
    @Test("the chosen app chosen again with a new player (checked again) while AutoHush holds its pause: the new monitoring takes it over")
    func pauseHeldOverSameAppChosenAgain() async {
        let bench = Bench()
        let session = await bench.started()
        bench.monitorings.made[0].send(.playback(.pausedByMonitor))
        session.choose(MockMusicPlayer(bundleID: Players.first, name: "First"))
        await TestWait.until { bench.monitorings.of(Players.first).count == 2 }
        await TestWait.until { session.state.health == .ready }
        #expect(bench.monitorings.of(Players.first)[0].isStopped)
        #expect(bench.monitorings.of(Players.first)[1].starts.map(\.takingOverPause) == [true])
    }

    @MainActor
    @Test("a permission taken away while AutoHush holds the pause: the start once it's back takes the pause over (app-services-1)")
    func pauseKeptThroughLostPermission() async {
        let bench = Bench()
        let session = await bench.started()
        bench.monitorings.made[0].send(.playback(.pausedByMonitor))
        await bench.first.setFailVerify(MusicPlayerError.accessibilityPermissionDenied)
        session.checkAccess()
        await TestWait.until { session.state.health == .needsPermission(.accessibility(player: "First")) }
        #expect(bench.monitorings.made[0].isStopped) // a real pause stays as it is
        await bench.first.setFailVerify(nil) // given back: the next try starts
        await TestWait.until { session.state.health == .ready && bench.monitorings.made.count == 2 }
        #expect(bench.monitorings.made[1].starts.map(\.takingOverPause) == [true])
    }

    @MainActor
    @Test("a permission taken away while AutoHush holds a pause a call came into: the start once it's back takes it over as such (C-1 of 1.4.7's review)")
    func pauseAfterCallKeptThroughLostPermission() async {
        let bench = Bench()
        let session = await bench.started()
        bench.monitorings.made[0].send(.playback(.pausedByMonitor))
        bench.monitorings.made[0].send(.pauseHold(PauseHold(call: true)))
        await bench.first.setFailVerify(MusicPlayerError.accessibilityPermissionDenied)
        session.checkAccess()
        await TestWait.until { session.state.health == .needsPermission(.accessibility(player: "First")) }
        #expect(bench.monitorings.made[0].isStopped) // a real pause stays as it is
        await bench.first.setFailVerify(nil) // given back: the next try starts
        await TestWait.until { session.state.health == .ready && bench.monitorings.made.count == 2 }
        let start = bench.monitorings.made[1].starts.first
        #expect(start?.takingOverPause == true && start?.pauseHold.call == true)
    }

    @MainActor
    @Test("a player held paused, chosen again just as the start for the one chosen before ends its access check, takes its pause back: that start gives up")
    func takenBackDuringOtherStart() async throws {
        let bench = Bench()
        let session = await bench.holdingFirst()
        let checking = ManualSleep(), checked = Locked(false)
        await bench.second.setBeforeVerify { await checking.sleep(.zero); checked.value = true }
        session.retry() // the second starts again, held at its access check
        await TestWait.until { checking.durations.count == 1 }
        checking.timeIsUp()
        // Its check ends, and its start waits for the main actor, held here
        // until the first is chosen again (through the synchronous `choose`,
        // so no sleep is needed for the order). Bounded: a hook that never
        // ends fails here instead of hanging the run (T-3 of 11-11).
        let deadline = TestWait.deadline
        while !checked.value, Date() < deadline { usleep(1_000) }
        try #require(checked.value)
        session.choose(bench.first)
        await session.waitUntilIdle()
        await TestWait.until { session.state.health == .ready }
        #expect(bench.monitorings.of(Players.second).count == 1) // none made for the second's start
        #expect(bench.monitorings.of(Players.first).count == 2)
        #expect(bench.monitorings.of(Players.first)[1].starts.map(\.takingOverPause) == [true])
    }

    @MainActor
    @Test("a player held paused, chosen again, then another player chosen before its start has checked its access: what held its pause holds it again, not stopped by the next start (R5 of 11-27's bug hunt)")
    func otherChosenBeforeTakeBack() async {
        let bench = Bench()
        let session = await bench.holdingFirst()
        let held = bench.monitorings.of(Players.first)[0]
        let checking = ManualSleep()
        await bench.first.setBeforeVerify { await checking.sleep(.zero) }
        session.choose(bench.first) // its start waits at its access check
        await TestWait.until { checking.durations.count == 1 }
        #expect(session.heldPauses.bundleIDs.isEmpty) // taken back, parked
        session.choose(bench.second)
        #expect(session.heldPauses.bundleIDs == [Players.first])
        checking.timeIsUp()
        await session.waitUntilIdle()
        await TestWait.until { session.state.health == .ready }
        #expect(!held.isStopped && held.handOverStops == 0)
        #expect(session.heldPauses.bundleIDs == [Players.first])
        #expect(bench.monitorings.of(Players.first).count == 1) // the first's start gave up
        #expect(bench.monitorings.of(Players.second).last?.starts.map(\.takingOverPause) == [false])
    }

    @MainActor
    @Test("a player held paused, chosen again, then another player chosen after its access check, while its new monitoring starts: what held its pause holds it again, not stopped by that start's hand-over (F1 of the R5 fix's review)")
    func otherChosenWhileTakingBack() async {
        let bench = Bench()
        let session = await bench.holdingFirst()
        let held = bench.monitorings.of(Players.first)[0]
        let starting = ManualSleep()
        bench.monitorings.whileStarting = { monitoring in
            guard monitoring.bundleID == Players.first else { return }
            await starting.sleep(.zero)
        }
        session.choose(bench.first) // its new monitoring's start waits
        await TestWait.until { starting.durations.count == 1 }
        #expect(session.heldPauses.bundleIDs.isEmpty) // taken back, handed to that start
        session.choose(bench.second)
        #expect(session.heldPauses.bundleIDs == [Players.first])
        starting.timeIsUp()
        await session.waitUntilIdle()
        await TestWait.until { session.state.health == .ready }
        #expect(!held.isStopped && held.handOverStops == 0)
        #expect(session.heldPauses.bundleIDs == [Players.first])
        #expect(bench.monitorings.of(Players.second).last?.starts.map(\.takingOverPause) == [false])
    }

    @MainActor
    @Test("a player held paused, chosen again, then another player chosen while its new monitoring starts: that one, on the same player object, stops handing the pause back to the one kept again, so a mute of the player's own isn't lifted (P-1 of 1.4.11's review)")
    func otherChosenWhileTakingBackHandsBack() async {
        let bench = Bench()
        let session = await bench.holdingFirst()
        let held = bench.monitorings.of(Players.first)[0]
        let starting = ManualSleep()
        bench.monitorings.whileStarting = { monitoring in
            guard monitoring.bundleID == Players.first else { return }
            await starting.sleep(.zero)
        }
        session.choose(bench.first) // its new monitoring's start waits
        await TestWait.until { starting.durations.count == 1 }
        let taking = bench.monitorings.of(Players.first)[1]
        session.choose(bench.second)
        #expect(taking.handOverStops == 1 && taking.stops == 0) // stopped at once, its mute left to the kept one
        starting.timeIsUp()
        await session.waitUntilIdle()
        await TestWait.until { session.state.health == .ready }
        #expect(taking.handOverStops == 1 && taking.stops == 0) // not stopped again by the next start
        #expect(!held.isStopped && session.heldPauses.keeps(held))
    }

    @MainActor
    @Test("the same player chosen again as the monitoring taking its pause back holds it, and the next start hands that one's pause on before the first start ends: what held the pause first hands it over too, its mutes not lifted (R2-2 of 1.4.11's review)")
    func takenBackAgainHandedOnFirst() async {
        let bench = Bench()
        bench.monitorings.findPauses = true
        let session = await bench.holdingFirst()
        let held = bench.monitorings.of(Players.first)[0]
        bench.monitorings.whileStarting = { [weak session, bench] monitoring in
            guard monitoring.bundleID == Players.first, bench.monitorings.of(Players.first).count == 2 else { return }
            monitoring.send(.holdsPause(true)) // its pause taken over, published (R2-1's AntiDot-toggle wait)
            session?.choose(bench.first)
            await TestWait.until { monitoring.handOverStops == 1 } // the next start handed it on first
        }
        session.choose(bench.first)
        await TestWait.until { bench.monitorings.of(Players.first).count == 3 && session.state.health == .ready }
        await session.waitUntilIdle()
        #expect(bench.monitorings.of(Players.first)[1].handOverStops == 1)
        #expect(held.handOverStops == 1 && held.stops == 0)
    }

    @MainActor
    @Test("the player taking its pause back started again while its new monitoring starts (its app reported opened): the later start takes that pause back from what held it, which hands it over then, not stopped with its mutes lifted by the first start (R2-3 of 1.4.11's review)")
    func startedAgainWhileTakingBack() async {
        let bench = Bench()
        bench.monitorings.findPauses = true
        let session = await bench.holdingFirst()
        let held = bench.monitorings.of(Players.first)[0]
        bench.monitorings.whileStarting = { [weak session, bench] monitoring in
            guard monitoring.bundleID == Players.first, bench.monitorings.of(Players.first).count == 2 else { return }
            session?.playerLaunched(Players.first)
            await TestWait.until { monitoring.isStopped } // that start tore this one down
        }
        session.choose(bench.first)
        await TestWait.until { bench.monitorings.of(Players.first).count == 3 && session.state.health == .ready }
        await session.waitUntilIdle()
        #expect(bench.monitorings.of(Players.first)[2].starts.map(\.takingOverPause) == [true])
        #expect(held.handOverStops == 1 && held.stops == 0)
        // The torn-down one handed it back: a mute of the player's own stays (R23-1 of the fix's diff review).
        #expect(bench.monitorings.of(Players.first)[1].handOverStops == 1 && bench.monitorings.of(Players.first)[1].stops == 0)
    }

    @MainActor
    @Test("Try Again on the card of a held player's failed start while the automatic retry's start takes its real pause back: the later start takes that pause back, not left to the user (R2-3 of 1.4.11's review)")
    func triedAgainWhileTakingBackRealPause() async {
        let bench = Bench()
        bench.monitorings.findPauses = true
        let session = await bench.holdingFirst()
        let held = bench.monitorings.of(Players.first)[0]
        await bench.first.setFailVerify(MusicPlayerError.playerNotResponding)
        session.choose(bench.first)
        await TestWait.until { held.isStopped && session.state.health != .starting }
        bench.monitorings.whileStarting = { [weak session, bench] monitoring in
            guard monitoring.bundleID == Players.first, bench.monitorings.of(Players.first).count == 2 else { return }
            session?.retry() // Try Again on the card
            await TestWait.until { monitoring.isStopped } // that start tore this one down
        }
        await bench.first.setFailVerify(nil) // the retry timer's next start gets through
        await TestWait.until { bench.monitorings.of(Players.first).count == 3 && session.state.health == .ready }
        await session.waitUntilIdle()
        #expect(bench.monitorings.of(Players.first)[1].starts.map(\.takingOverPause) == [true])
        #expect(bench.monitorings.of(Players.first)[2].starts.map(\.takingOverPause) == [true])
    }

    @MainActor
    @Test("a held pause ends once its player plays again: its monitoring stops")
    func heldPauseEnds() async {
        let bench = Bench()
        let session = await bench.holdingFirst()
        let held = bench.monitorings.of(Players.first)[0]
        held.send(.activeSources([Self.viewer])) // its own: not the session's state
        #expect(session.state.activeSources.isEmpty)
        held.send(.playback(.musicPlaying))
        held.send(.holdsPause(false))
        await TestWait.until { held.isStopped }
        #expect(!session.isHoldingPause)
    }

    @MainActor
    @Test("a pause handed over by the AutoHush before is taken over once, and only when recent")
    func pauseHandover() async {
        let bench = Bench()
        // Handed over after launch, as a copy that quits for this one does.
        bench.preferences.pauseHandover = PauseHandover(at: Self.now.addingTimeInterval(-5), player: nil)
        let session = await bench.started()
        #expect(bench.monitorings.made[0].starts.map(\.takingOverPause) == [true])
        #expect(bench.preferences.pauseHandover == nil) // read once

        bench.preferences.pauseHandover = PauseHandover(at: Self.now, player: nil)
        session.retry() // only the first monitoring takes one over
        await TestWait.until { bench.monitorings.made.count == 2 }
        await TestWait.until { session.state.health == .ready }
        #expect(bench.monitorings.made[1].starts.map(\.takingOverPause) == [false])

        let stale = Bench()
        stale.preferences.pauseHandover = PauseHandover(
            at: Self.now.addingTimeInterval(-(PlayerSession.pauseHandoverMaxAge + 1)), player: nil
        )
        _ = await stale.started()
        #expect(stale.monitorings.made[0].starts.map(\.takingOverPause) == [false])

        let none = Bench()
        _ = await none.started()
        #expect(none.monitorings.made[0].starts.map(\.takingOverPause) == [false])
    }

    @MainActor
    @Test("a start asked for before launch (the player opened, Try Again, another chosen) waits for it: then it starts, taking the pause handed over")
    func startWaitsForLaunch() async {
        let bench = Bench()
        let session = bench.makeSession(bench.second)
        // While the copies opened before it quit, handing their pause over.
        session.playerLaunched(Players.second)
        session.retry()
        session.choose(bench.first)
        await session.waitUntilIdle()
        #expect(bench.monitorings.made.isEmpty)
        #expect(await bench.first.verifyCallCount == 0)

        bench.preferences.pauseHandover = PauseHandover(at: Self.now, player: Players.first)
        session.launch()
        await TestWait.until { session.state.health == .ready }
        #expect(bench.monitorings.made.map(\.bundleID) == [Players.first])
        #expect(bench.monitorings.made[0].starts.map(\.takingOverPause) == [true])
    }

    @MainActor
    @Test("a pause handed over for another player than the one chosen now isn't taken over")
    func pauseHandoverForAnotherPlayer() async {
        let other = Bench()
        // The player was changed outside the app meanwhile.
        other.preferences.pauseHandover = PauseHandover(at: Self.now.addingTimeInterval(-5), player: Players.second)
        _ = await other.started()
        #expect(other.monitorings.made[0].starts.map(\.takingOverPause) == [false])
        #expect(other.preferences.pauseHandover == nil)

        let same = Bench()
        same.preferences.pauseHandover = PauseHandover(at: Self.now.addingTimeInterval(-5), player: Players.first)
        _ = await same.started()
        #expect(same.monitorings.made[0].starts.map(\.takingOverPause) == [true])
    }

    @MainActor
    @Test("quitting while holding a pause hands it over for the chosen player, and stops monitoring with the volume back")
    func pauseHandedOverOnQuit() async {
        let bench = Bench()
        let session = await bench.started()
        let monitoring = bench.monitorings.made[0]
        monitoring.send(.playback(.pausedByMonitor))

        let stopping = session.quit()
        #expect(bench.preferences.pauseHandover?.player == Players.first)
        #expect(bench.preferences.pauseHandover?.holdsChosen == true)
        await stopping?.value
        #expect(monitoring.restoredStops == 1)
    }

    @MainActor
    @Test("quitting hands over which pauses a call came into, the chosen player's and held ones'; the next AutoHush takes each over as such (C-1 of 1.4.7's review)")
    func pauseAfterCallHandedOver() async {
        let bench = Bench()
        let session = await bench.holdingFirst()
        bench.monitorings.of(Players.first)[0].send(.pauseHold(PauseHold(call: true))) // the held one's
        let chosen = bench.monitorings.of(Players.second)[0]
        chosen.send(.playback(.pausedByMonitor))
        _ = session.quit()
        #expect(bench.preferences.pauseHandover?.calls == [Players.first])
        let both = Bench()
        let session2 = await both.holdingFirst()
        let chosen2 = both.monitorings.of(Players.second)[0]
        chosen2.send(.playback(.pausedByMonitor))
        chosen2.send(.pauseHold(PauseHold(call: true)))
        _ = session2.quit()
        #expect(both.preferences.pauseHandover?.calls == [Players.second])

        // The next one: the chosen player's own pause, and a held one's.
        let next = Bench()
        next.monitorings.findPauses = true
        next.preferences.pauseHandover = PauseHandover(at: Self.now.addingTimeInterval(-5), player: Players.first,
                                                       held: [Players.second], calls: [Players.first, Players.second])
        let nextSession = await next.started()
        await TestWait.until { next.monitorings.of(Players.second).first?.starts.isEmpty == false }
        #expect(next.monitorings.of(Players.first)[0].starts.first?.pauseHold.call == true)
        #expect(next.monitorings.of(Players.second)[0].starts.first?.pauseHold.call == true)

        // Quit again before the held one's take-over ends: its call is
        // handed over again (F1 of the fix's review).
        _ = nextSession.quit()
        #expect(next.preferences.pauseHandover?.calls.contains(Players.second) == true)

        let noCall = Bench() // 1.4.6 and earlier: no calls said
        noCall.preferences.pauseHandover = PauseHandover(at: Self.now.addingTimeInterval(-5), player: Players.first)
        _ = await noCall.started()
        #expect(noCall.monitorings.made[0].starts.first.map { $0.takingOverPause && !$0.pauseHold.call } == true)
    }

    @MainActor
    @Test("with nothing running, quitting hands nothing over and doesn't wait")
    func quitWithNothingRunning() {
        let bench = Bench()
        let session = bench.makeSession(bench.first)
        #expect(session.quit() == nil)
        #expect(bench.preferences.pauseHandover == nil)
    }

    @MainActor
    @Test("a start under way as AutoHush quits gives up, and nothing starts after: no monitoring outlives the quit")
    func quitDuringStart() async {
        let bench = Bench()
        let checking = ManualSleep() // holds the start at its access check
        await bench.first.setBeforeVerify { await checking.sleep(.zero) }
        let session = bench.makeSession(bench.first)
        session.launch()
        await TestWait.until { checking.durations.count == 1 }

        #expect(session.quit() == nil) // nothing runs yet
        checking.timeIsUp()
        session.retry()
        session.playerLaunched(Players.first)
        await session.waitUntilIdle()
        #expect(bench.monitorings.made.isEmpty)
        #expect(await bench.first.verifyCallCount == 1)
    }

    @MainActor
    @Test("quitting with players held paused hands those over too, with or without the chosen one's pause")
    func heldPausesHandedOverOnQuit() async {
        let bench = Bench()
        let session = await bench.holdingFirst()
        let stopping = session.quit()
        #expect(bench.preferences.pauseHandover?.held == [Players.first])
        #expect(bench.preferences.pauseHandover?.holdsChosen == false)
        await stopping?.value
        #expect(bench.monitorings.of(Players.first)[0].restoredStops == 1)

        let both = Bench()
        let session2 = await both.holdingFirst()
        both.monitorings.of(Players.second)[0].send(.playback(.pausedByMonitor)) // the chosen one paused too
        _ = session2.quit()
        #expect(both.preferences.pauseHandover?.player == Players.second)
        #expect(both.preferences.pauseHandover?.holdsChosen == true)
        #expect(both.preferences.pauseHandover?.held == [Players.first])
    }

    @MainActor
    @Test("players held paused when the AutoHush before quit are handed over: the others' monitoring starts at launch, the chosen one takes its own back")
    func heldPausesHandedOverOnLaunch() async {
        let bench = Bench()
        bench.monitorings.findPauses = true
        bench.preferences.pauseHandover = PauseHandover(at: Self.now.addingTimeInterval(-5), player: nil,
                                                        holdsChosen: false, held: [Players.second])
        _ = await bench.started()
        await TestWait.until { !bench.monitorings.of(Players.second).isEmpty }
        let held = bench.monitorings.of(Players.second)[0]
        await TestWait.until { !held.starts.isEmpty }
        #expect(held.starts.map(\.takingOverPause) == [true])
        #expect(!held.isStopped) // it found its pause: it runs on
        #expect(bench.monitorings.of(Players.first)[0].starts.map(\.takingOverPause) == [false]) // the chosen one wasn't paused

        let back = Bench()
        back.monitorings.findPauses = true
        back.preferences.pauseHandover = PauseHandover(at: Self.now.addingTimeInterval(-5), player: nil,
                                                       holdsChosen: false, held: [Players.first, Players.second])
        _ = await back.started()
        #expect(back.monitorings.of(Players.second).count == 1)
        #expect(back.monitorings.of(Players.first)[0].starts.map(\.takingOverPause) == [true]) // chosen again since: its own pause back

        let gone = Bench() // played or quit meanwhile: nothing to end
        gone.preferences.pauseHandover = PauseHandover(at: Self.now.addingTimeInterval(-5), player: nil,
                                                       holdsChosen: false, held: [Players.second])
        _ = await gone.started()
        await TestWait.until { gone.monitorings.of(Players.second).first?.isStopped == true }
        #expect(gone.monitorings.of(Players.second)[0].isStopped)

        let stale = Bench()
        stale.preferences.pauseHandover = PauseHandover(at: Self.now.addingTimeInterval(-(PlayerSession.pauseHandoverMaxAge + 1)),
                                                        player: nil, holdsChosen: false, held: [Players.second])
        _ = await stale.started()
        #expect(stale.monitorings.of(Players.second).isEmpty)
    }
}
