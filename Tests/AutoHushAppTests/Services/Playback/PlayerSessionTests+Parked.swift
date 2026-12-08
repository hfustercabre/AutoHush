import Foundation
import Testing
@testable import AutoHushApp
@testable import AutoHushKit
import AutoHushTestSupport

extension PlayerSessionTests {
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
}
