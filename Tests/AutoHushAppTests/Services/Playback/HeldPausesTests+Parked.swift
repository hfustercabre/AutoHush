import Foundation
import Testing
@testable import AutoHushKit
import AutoHushTestSupport
@testable import AutoHushApp

extension HeldPausesTests {
    @Test("a parked monitoring's mute or pause that ends before the next start is taken back as it is then: paused for real under its tap, no tap; its pause over, nothing (K1a-5 of 11-27)")
    func parkedChangesBeforeTakeBack() throws {
        let held = HeldPauses()
        let token = UUID(), holding = FakeMonitoring()
        _ = held.choose(streamer, leaving: viewer, current: holding, token: token, holdsPause: true,
                        pauseHold: PauseHold(mute: .tap(whileQuiet: true)))
        _ = held.choose(viewer, leaving: streamer, current: nil, token: UUID(), holdsPause: false) // parked
        _ = held.takes(.pauseHold(PauseHold()), from: token) // paused for real under its tap since
        let takeBack = try #require(held.takesBack("org.example.viewer"))
        #expect(!takeBack.pauseHold.isMutedByTap && !takeBack.pauseHold.isMutedWhileQuiet)
        held.handOver(takeBack, tookOver: true, to: viewer)

        // Silent while muted as it said it doesn't play: unmuted, its pause over.
        let current = FakeMonitoring(), currentToken = UUID()
        let checkedAgain = MockMusicPlayer(bundleID: "org.example.viewer", name: "Viewer")
        #expect(held.choose(checkedAgain, leaving: viewer, current: current, token: currentToken, holdsPause: true,
                            pauseHold: PauseHold(mute: .tap(whileQuiet: true))))
        _ = held.takes(.pauseHold(PauseHold()), from: currentToken)
        _ = held.takes(.playback(.musicIdle), from: currentToken)
        _ = held.takes(.holdsPause(false), from: currentToken)
        #expect(current.stops == 1 && held.isEmpty)
        #expect(held.takesBack("org.example.viewer") == nil) // nothing to take back
    }

    @Test("the same app chosen again with a new player (checked again) while its pause is held: the monitoring that holds it is parked until the new one has taken it over, then stops as before, the old player let go of")
    func sameAppChosenAgain() async throws {
        let held = HeldPauses()
        let current = FakeMonitoring()
        let old = MockMusicPlayer(bundleID: "org.example.viewer", name: "Viewer", releasesOnQuit: true)
        let checkedAgain = MockMusicPlayer(bundleID: "org.example.viewer", name: "Viewer", releasesOnQuit: true)
        #expect(held.choose(checkedAgain, leaving: old, current: current, token: UUID(), holdsPause: true)) // left running
        #expect(held.bundleIDs.isEmpty && current.stops == 0)
        #expect(held.releasesOnceParkedStops(old) && !held.releasesOnceParkedStops(checkedAgain))
        let takeBack = try #require(held.takesBack("org.example.viewer"))
        #expect(await old.releases == 0)
        // Another player object: its own mutes are its own to lift.
        held.handOver(takeBack, tookOver: true, to: checkedAgain)
        #expect(current.stops == 1 && current.handOverStops == 0)
        await TestWait.until { await old.releases == 1 }
        #expect(!held.releasesOnceParkedStops(old))

        // Not holding a pause: nothing to take over.
        #expect(!held.choose(checkedAgain, leaving: checkedAgain, current: current, token: UUID(), holdsPause: false))
        #expect(held.takesBack("org.example.viewer") == nil)
    }

    @Test("a parked monitoring no start takes the pause from stops as before: its access check failed, a newer take-back, sleep; quitting stops it with its volume back and lets go of its player")
    func parkedEnds() async throws {
        let held = HeldPauses()
        func parked(_ leaving: any MusicPlayer = MockMusicPlayer(bundleID: "org.example.viewer", name: "Viewer")) -> FakeMonitoring {
            let monitoring = FakeMonitoring()
            _ = held.choose(MockMusicPlayer(bundleID: "org.example.viewer", name: "Viewer", releasesOnQuit: true), leaving: leaving,
                            current: monitoring, token: UUID(), holdsPause: true)
            return monitoring
        }
        let failed = parked()
        held.endParked()
        #expect(failed.stops == 1 && held.isEmpty)
        #expect(held.takesBack("org.example.viewer") != nil) // a real pause is still taken back

        // Another take-back before its start: it holds its pause again, kept
        // (R5 of 11-27's bug hunt), until its pause is over.
        let replaced = parked()
        _ = held.choose(streamer, leaving: library, current: FakeMonitoring(), token: UUID(), holdsPause: true)
        _ = held.choose(library, leaving: streamer, current: nil, token: UUID(), holdsPause: false)
        #expect(replaced.stops == 0 && held.bundleIDs == ["org.example.viewer"])
        _ = held.takesBack("com.example.library")
        held.stopAll()
        await TestWait.until { replaced.sleepStops == 1 }

        let asleep = parked()
        held.stopAll()
        #expect(held.isEmpty)
        await TestWait.until { asleep.sleepStops == 1 } // told of the sleep first (K1a-4 of 12-23)
        #expect(asleep.stops == 0)
        let starting = parked()
        let takeBack = try #require(held.takesBack("org.example.viewer"))
        held.stopAll() // while its start runs: that start finds nothing to hand over
        held.handOver(takeBack, tookOver: true, to: viewer)
        #expect(starting.stops == 1 && starting.handOverStops == 0)

        let old = MockMusicPlayer(bundleID: "org.example.viewer", name: "Viewer", releasesOnQuit: true)
        let quitting = parked(old)
        await held.stopAndRestoreAll()
        #expect(quitting.restoredStops == 1 && held.isEmpty)
        #expect(await old.releases == 1)
    }

    @Test("the same app checked again and chosen, then another player before its start: the old player's monitoring holds the pause again, and the old player is let go of once that one stops, not before (R5 of 11-27's bug hunt)")
    func sameAppThenAnother() async {
        let held = HeldPauses()
        let current = FakeMonitoring()
        let old = MockMusicPlayer(bundleID: "org.example.viewer", name: "Viewer", releasesOnQuit: true)
        let checkedAgain = MockMusicPlayer(bundleID: "org.example.viewer", name: "Viewer", releasesOnQuit: true)
        #expect(held.choose(checkedAgain, leaving: old, current: current, token: UUID(), holdsPause: true))
        _ = held.choose(streamer, leaving: checkedAgain, current: nil, token: UUID(), holdsPause: false)
        #expect(held.bundleIDs == ["org.example.viewer"] && current.stops == 0)
        #expect(!held.releasesOnceParkedStops(old))
        #expect(await old.releases == 0)
        held.stopAll()
        await TestWait.until { await old.releases == 1 }
        #expect(current.sleepStops == 1)

        // Quitting: its volume back, then the old player let go of.
        let quitting = FakeMonitoring()
        let older = MockMusicPlayer(bundleID: "org.example.viewer", name: "Viewer", releasesOnQuit: true)
        _ = held.choose(checkedAgain, leaving: older, current: quitting, token: UUID(), holdsPause: true)
        _ = held.choose(streamer, leaving: checkedAgain, current: nil, token: UUID(), holdsPause: false)
        await held.stopAndRestoreAll()
        #expect(quitting.restoredStops == 1)
        #expect(await older.releases == 1)
    }

    @Test("a held pause taken back, then any player chosen while the start that took it starts its new monitoring: what held it holds it again, that start's hand-over finding nothing; the same player chosen, it's taken back again; the new monitoring holding the pause, kept for it, it's handed over as before, also once that player is chosen again (F1 of the R5 fix's review)")
    func choiceWhileHandingOver() throws {
        let held = HeldPauses()
        let old = FakeMonitoring()
        let token = UUID()
        held.keep(old, token: token, player: viewer)
        _ = held.choose(viewer, leaving: streamer, current: nil, token: UUID(), holdsPause: false)
        let takeBack = try #require(held.takesBack("org.example.viewer"))
        held.setAutoPauseEnabled(false)
        _ = held.choose(library, leaving: viewer, current: FakeMonitoring(), token: UUID(), holdsPause: false)
        #expect(held.bundleIDs == ["org.example.viewer"] && old.autoPause == false)
        held.handOver(takeBack, tookOver: false, to: viewer)
        #expect(old.stops == 0 && old.handOverStops == 0 && held.bundleIDs == ["org.example.viewer"])

        // The same player chosen again meanwhile: taken back again by the next start.
        _ = held.choose(viewer, leaving: library, current: nil, token: UUID(), holdsPause: false)
        let again = try #require(held.takesBack("org.example.viewer"))
        _ = held.choose(viewer, leaving: viewer, current: FakeMonitoring(), token: UUID(), holdsPause: false)
        held.handOver(again, tookOver: false, to: viewer)
        #expect(old.stops == 0)
        let third = try #require(held.takesBack("org.example.viewer"))
        #expect(third.heldBy.map { PlayerSession.isSame($0, viewer) } == true)

        // The new one holds it, kept as another is chosen: handed over to it.
        let taking = FakeMonitoring()
        _ = held.choose(library, leaving: viewer, current: taking, token: UUID(), holdsPause: true)
        #expect(held.keeps(taking))
        // Chosen again before that start's hand-over: the one holding it
        // now is taken back, not the one before it.
        _ = held.choose(viewer, leaving: library, current: nil, token: UUID(), holdsPause: false)
        #expect(taking.stops == 0 && !held.keeps(old) && held.bundleIDs.isEmpty)
        held.handOver(third, tookOver: true, to: viewer)
        #expect(old.handOverStops == 1)
        #expect(held.takesBack("org.example.viewer")?.heldBy != nil)
    }

    @Test("a monitoring a start took is followed until its hand-over: its pause over (played, or dropped), another player chosen stops it rather than keeping it, unless it paused its player again since; how its pause is held, and its take-over, carried when kept again (C-1/R-1 of 1.4.11's review)")
    func handingOverFollowed() async throws {
        for ending in ["played", "dropped"] {
            let held = HeldPauses()
            let old = FakeMonitoring()
            let token = UUID()
            // Dropped: one taking a pause handed over at launch (`startHeldPauses`).
            held.keep(old, token: token, player: viewer, awaitingTakeOver: ending == "dropped")
            _ = held.choose(viewer, leaving: streamer, current: nil, token: UUID(), holdsPause: false)
            let takeBack = try #require(held.takesBack("org.example.viewer"))
            if ending == "played" { #expect(held.takes(.holdsPause(false), from: token)) } else { held.drop(token) }
            #expect(old.stops == 0) // its start's hand-over stops it
            _ = held.choose(library, leaving: viewer, current: FakeMonitoring(), token: UUID(), holdsPause: false)
            #expect(old.stops == 1 && held.bundleIDs.isEmpty)
            held.handOver(takeBack, tookOver: false, to: viewer)
            #expect(old.stops == 1 && held.isEmpty)
        }

        // Played, then paused again by it (another app started): kept again.
        let again = HeldPauses()
        let pausing = FakeMonitoring()
        let pausingToken = UUID()
        again.keep(pausing, token: pausingToken, player: viewer)
        _ = again.choose(viewer, leaving: streamer, current: nil, token: UUID(), holdsPause: false)
        _ = try #require(again.takesBack("org.example.viewer"))
        _ = again.takes(.holdsPause(false), from: pausingToken)
        _ = again.takes(.holdsPause(true), from: pausingToken)
        _ = again.choose(library, leaving: viewer, current: FakeMonitoring(), token: UUID(), holdsPause: false)
        #expect(again.bundleIDs == ["org.example.viewer"] && pausing.stops == 0)
        // Dropped (it found none to take over), then pausing its player: kept again too.
        let dropped = HeldPauses()
        let late = FakeMonitoring()
        let lateToken = UUID()
        dropped.keep(late, token: lateToken, player: viewer, awaitingTakeOver: true)
        _ = dropped.choose(viewer, leaving: streamer, current: nil, token: UUID(), holdsPause: false)
        _ = try #require(dropped.takesBack("org.example.viewer"))
        dropped.drop(lateToken)
        _ = dropped.takes(.playback(.pausedByMonitor), from: lateToken)
        _ = dropped.takes(.holdsPause(true), from: lateToken)
        _ = dropped.choose(library, leaving: viewer, current: FakeMonitoring(), token: UUID(), holdsPause: false)
        #expect(dropped.bundleIDs == ["org.example.viewer"] && late.stops == 0)

        // A call came into its pause meanwhile: kept again as such.
        let held = HeldPauses()
        let old = FakeMonitoring()
        let token = UUID()
        held.keep(old, token: token, player: viewer)
        _ = held.choose(viewer, leaving: streamer, current: nil, token: UUID(), holdsPause: false)
        _ = try #require(held.takesBack("org.example.viewer"))
        #expect(held.takes(.pauseHold(PauseHold(call: true)), from: token))
        #expect(!held.takes(.learnedAssertions("com.example.video", AnnouncedAssertions()), from: token)) // the app's, as before
        _ = held.choose(library, leaving: viewer, current: FakeMonitoring(), token: UUID(), holdsPause: false)
        #expect(held.handedOverAfterCalls == ["org.example.viewer"] && old.stops == 0)

        // Awaiting a handed-over pause's take-over: early reports don't end
        // it; took over while handed on, its reports count once kept again.
        for took in [false, true] {
            let awaiting = HeldPauses()
            let handed = FakeMonitoring()
            let handedToken = UUID()
            awaiting.keep(handed, token: handedToken, player: viewer, awaitingTakeOver: true)
            _ = awaiting.choose(viewer, leaving: streamer, current: nil, token: UUID(), holdsPause: false)
            _ = try #require(awaiting.takesBack("org.example.viewer"))
            if took { awaiting.tookOver(handedToken) }
            _ = awaiting.takes(.holdsPause(false), from: handedToken)
            _ = awaiting.choose(library, leaving: viewer, current: FakeMonitoring(), token: UUID(), holdsPause: false)
            #expect(awaiting.bundleIDs == (took ? [] : ["org.example.viewer"]))
            #expect(handed.stops == (took ? 1 : 0))
        }
    }

    @Test("a parked one kept again takes the settings it missed while parked, and still awaits its take-over as when it was parked; parked, an early report doesn't end it, and found with nothing to take over it stops, nothing taken back (R1, R2 of the R5 fix's review)")
    func keptAgainCatchesUp() async {
        let held = HeldPauses()
        let monitoring = FakeMonitoring()
        let token = UUID()
        held.keep(monitoring, token: token, player: viewer, awaitingTakeOver: true) // a handed-over pause
        _ = held.choose(viewer, leaving: streamer, current: nil, token: UUID(), holdsPause: false)
        #expect(held.takes(.holdsPause(false), from: token)) // its first look, before it took the pause over
        #expect(monitoring.stops == 0)
        held.setAutoPauseEnabled(false)
        held.setIgnoredSources(["com.example.video"])
        held.setConfiguration(AppConfiguration())
        #expect(monitoring.autoPause == nil && monitoring.configurations.isEmpty) // parked: not given them
        _ = held.choose(library, leaving: viewer, current: nil, token: UUID(), holdsPause: false)
        #expect(held.bundleIDs == ["org.example.viewer"] && monitoring.stops == 0)
        #expect(monitoring.autoPause == false && monitoring.ignored == ["com.example.video"])
        #expect(monitoring.configurations.last?.musicPlayerBundleID == "org.example.viewer")
        // Kept again, still awaiting its take-over: its early reports don't count.
        #expect(held.takes(.playback(.musicIdle), from: token))
        #expect(monitoring.stops == 0 && held.bundleIDs == ["org.example.viewer"])
        held.tookOver(token)
        _ = held.takes(.holdsPause(false), from: token)
        await TestWait.until { monitoring.stops == 1 }

        // Parked, it finds nothing to take over: it stops, nothing taken back.
        let empty = FakeMonitoring()
        let emptyToken = UUID()
        held.keep(empty, token: emptyToken, player: viewer, awaitingTakeOver: true)
        _ = held.choose(viewer, leaving: streamer, current: nil, token: UUID(), holdsPause: false)
        held.drop(emptyToken)
        #expect(empty.stops == 1 && held.isEmpty)
        #expect(held.takesBack("org.example.viewer") == nil)

        // Parked, it took the pause over: kept again, its reports count.
        let taking = FakeMonitoring()
        let takingToken = UUID()
        held.keep(taking, token: takingToken, player: viewer, awaitingTakeOver: true)
        _ = held.choose(viewer, leaving: streamer, current: nil, token: UUID(), holdsPause: false)
        held.tookOver(takingToken)
        _ = held.choose(library, leaving: viewer, current: nil, token: UUID(), holdsPause: false)
        _ = held.takes(.holdsPause(false), from: takingToken)
        await TestWait.until { taking.stops == 1 }
    }
}
