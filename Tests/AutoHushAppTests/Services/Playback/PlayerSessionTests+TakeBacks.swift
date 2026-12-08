import Foundation
import Testing
@testable import AutoHushApp
@testable import AutoHushKit
import AutoHushTestSupport

extension PlayerSessionTests {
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
}
