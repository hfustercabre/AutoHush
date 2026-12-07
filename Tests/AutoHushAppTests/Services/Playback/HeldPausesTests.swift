import Foundation
import Testing
@testable import AutoHushKit
import AutoHushTestSupport
@testable import AutoHushApp

@Suite("HeldPauses", .waitsTimeLimit)
@MainActor
struct HeldPausesTests {
    private let viewer = MockMusicPlayer(bundleID: "org.example.viewer", name: "Viewer")
    private let streamer = MockMusicPlayer(bundleID: "com.example.streamer", name: "Streamer")
    private let radio = MockMusicPlayer(bundleID: "com.example.radio", name: "Radio")
    private let library = MockMusicPlayer(bundleID: "com.example.library", name: "Library")

    @Test("a held pause's monitoring runs on while its player is paused by it, and stops once it plays again")
    func stopsOncePlaying() async {
        let held = HeldPauses()
        let monitoring = FakeMonitoring()
        let token = UUID()
        #expect(held.choose(streamer, leaving: viewer, current: monitoring, token: token,
                            holdsPause: true)) // kept: left running
        #expect(held.bundleIDs == ["org.example.viewer"])

        #expect(held.takes(.playback(.pausedByMonitor), from: token)) // still holding it
        #expect(held.takes(.detection(.audioLevel), from: token))
        #expect(monitoring.stops == 0 && held.bundleIDs == ["org.example.viewer"]) // not ending: it would stop only later

        #expect(held.takes(.playback(.musicPlaying), from: token)) // the other apps stopped: it plays again
        #expect(held.takes(.holdsPause(false), from: token))
        await TestWait.until { monitoring.stops == 1 }
        #expect(monitoring.stops == 1 && held.isEmpty)
        #expect(!held.takes(.playback(.musicPlaying), from: token)) // no longer kept
    }

    @Test("a held pause's monitoring shows no kept mute: its player isn't chosen, so a mute it would keep with no app playing is lifted instead (D2)")
    func heldShowsNoKeptMute() {
        let held = HeldPauses()
        let leaving = FakeMonitoring(), handedOver = FakeMonitoring()
        _ = held.choose(streamer, leaving: viewer, current: leaving, token: UUID(), holdsPause: true)
        held.keep(handedOver, token: UUID(), player: radio, awaitingTakeOver: true)
        #expect(leaving.keptMutesShown == [false])
        #expect(handedOver.keptMutesShown == [false])
    }

    @Test("a held pause's monitoring stops only once its player has faded back in, which stopping would cut short")
    func stopsAfterFadeIn() async {
        let held = HeldPauses()
        let monitoring = FakeMonitoring()
        let token = UUID()
        held.keep(monitoring, token: token, player: viewer)
        monitoring.beginResume() // the other apps stopped: it plays, fading in
        #expect(held.takes(.holdsPause(false), from: token))
        await TestWait.until { monitoring.isWaitingForResume } // it stops only once that wait is over
        #expect(monitoring.stops == 0 && !held.isEmpty)
        #expect(held.bundleIDs.isEmpty) // its pause is over: not handed over at a quit
        #expect(held.takes(.playback(.musicPlaying), from: token)) // still its own

        monitoring.endResume()
        await TestWait.until { monitoring.stops == 1 }
        #expect(monitoring.stops == 1 && held.isEmpty)
    }

    @Test("a held pause that is ending pauses nothing more, whatever Auto-Pause is set to meanwhile")
    func endingPausesNothing() async {
        let held = HeldPauses()
        let monitoring = FakeMonitoring()
        let token = UUID()
        held.keep(monitoring, token: token, player: viewer)
        held.setAutoPauseEnabled(true)
        #expect(monitoring.autoPause == true)
        monitoring.beginResume() // the other apps stopped: it plays, fading in
        _ = held.takes(.holdsPause(false), from: token)
        // An app starting now would have it pause a player that isn't chosen.
        #expect(monitoring.autoPause == false)
        held.setAutoPauseEnabled(true) // the user turns Auto-Pause on meanwhile
        #expect(monitoring.autoPause == false)

        monitoring.endResume()
        await TestWait.until { monitoring.stops == 1 }
        #expect(monitoring.stops == 1 && held.isEmpty)
    }

    @Test("a player chosen again while it fades back in is taken back at once, and its monitoring stopped once: nothing is parked")
    func takenBackWhileFadingIn() async {
        let held = HeldPauses()
        let monitoring = FakeMonitoring()
        let token = UUID()
        held.keep(monitoring, token: token, player: viewer)
        monitoring.beginResume()
        _ = held.takes(.holdsPause(false), from: token)
        #expect(!held.choose(viewer, leaving: streamer, current: nil, token: UUID(), holdsPause: false))
        #expect(monitoring.stops == 1 && held.isEmpty)
        #expect(held.takesBack("org.example.viewer")?.heldBy == nil) // only a real pause to take back, if any

        monitoring.endResume()
        await TestWait.until { monitoring.resumeWaitsOver == 1 }
        #expect(monitoring.stops == 1)
    }

    @Test("not holding a pause, the monitoring left isn't kept")
    func notKeptWithoutPause() {
        let held = HeldPauses()
        #expect(!held.choose(streamer, leaving: viewer, current: FakeMonitoring(), token: UUID(), holdsPause: false))
        #expect(held.isEmpty)
    }

    @Test("monitoring started for a handed-over pause ignores the state it first finds, until it has taken the pause over")
    func awaitingTakeOver() async {
        let held = HeldPauses()
        let monitoring = FakeMonitoring()
        let token = UUID()
        held.keep(monitoring, token: token, player: viewer, awaitingTakeOver: true)
        #expect(held.takes(.playback(.musicIdle), from: token)) // its first look: paused, not by it yet
        #expect(monitoring.stops == 0 && held.bundleIDs == ["org.example.viewer"])
        #expect(held.takes(.playback(.pausedByMonitor), from: token)) // taken over
        _ = held.takes(.holdsPause(false), from: token) // then played again
        await TestWait.until { monitoring.stops == 1 }
        #expect(monitoring.stops == 1 && held.isEmpty)

        // Nothing to take over (played or quit meanwhile): dropped.
        let other = FakeMonitoring()
        let otherToken = UUID()
        held.keep(other, token: otherToken, player: viewer, awaitingTakeOver: true)
        held.drop(otherToken)
        #expect(other.stops == 1 && held.isEmpty)
    }

    @Test("monitoring taking a handed-over pause over with no app found yet ends once that pause is over, though it's never shown as paused by AutoHush (G-1 of 11-27)")
    func awaitingTakeOverShownIdle() async {
        let held = HeldPauses()
        let monitoring = FakeMonitoring()
        let token = UUID()
        held.keep(monitoring, token: token, player: viewer, awaitingTakeOver: true)
        _ = held.takes(.playback(.musicIdle), from: token) // its first look: paused,
        _ = held.takes(.holdsPause(false), from: token) // not by it yet
        _ = held.takes(.playback(.musicIdle), from: token) // taken over, no app found yet: shown idle
        _ = held.takes(.holdsPause(true), from: token)
        _ = held.takes(.playback(.musicIdle), from: token) // shown again meanwhile: still its pause
        #expect(monitoring.stops == 0 && held.bundleIDs == ["org.example.viewer"])
        _ = held.takes(.playback(.musicPlaying), from: token) // no app turned up: resumed
        _ = held.takes(.holdsPause(false), from: token)
        await TestWait.until { monitoring.stops == 1 }
        #expect(held.isEmpty)
    }

    @Test("monitoring taking a handed-over pause over counts from its start's answer that it took it over, whatever it said before (G-1 of 11-27)")
    func awaitingTakeOverEndsAtTookOver() async {
        let held = HeldPauses()
        let monitoring = FakeMonitoring()
        let token = UUID()
        held.keep(monitoring, token: token, player: viewer, awaitingTakeOver: true)
        _ = held.takes(.holdsPause(false), from: token) // its first look: paused, not by it yet
        #expect(monitoring.stops == 0)
        held.tookOver(token)
        _ = held.takes(.holdsPause(false), from: token) // resumed: its pause is over
        await TestWait.until { monitoring.stops == 1 }
        #expect(held.isEmpty)
    }

    @Test("the user taking the player over stops it too; a state shown meanwhile doesn't, its pause still held")
    func stopsWhenTakenOver() async {
        let held = HeldPauses()
        let monitoring = FakeMonitoring()
        let token = UUID()
        held.keep(monitoring, token: token, player: viewer)
        _ = held.takes(.playback(.unknown), from: token)
        _ = held.takes(.playback(.musicIdle), from: token) // no app plays: its resume waits
        #expect(monitoring.stops == 0 && held.bundleIDs == ["org.example.viewer"])
        _ = held.takes(.playback(.musicIdle), from: token) // the user stopped or quit it
        _ = held.takes(.holdsPause(false), from: token)
        await TestWait.until { monitoring.stops == 1 }
    }

    @Test("what AntiDot learns in a held pause's monitoring goes to the app; the current monitoring's updates aren't taken")
    func learnedAssertionsAndCurrent() {
        let held = HeldPauses()
        let token = UUID()
        held.keep(FakeMonitoring(), token: token, player: viewer)
        #expect(!held.takes(.learnedAssertions("com.example.video", AnnouncedAssertions()), from: token))
        #expect(!held.takes(.playback(.musicPlaying), from: UUID()))
    }

    @Test("a player chosen again is taken back by its next monitoring only, once, the one that held it parked till then; another player chosen before that start holds its pause again as before, its resumes as the session's (R5 of 11-27's bug hunt)")
    func takeBack() throws {
        let held = HeldPauses()
        let holding = FakeMonitoring()
        _ = held.choose(streamer, leaving: viewer, current: holding, token: UUID(), holdsPause: true)
        #expect(!held.choose(viewer, leaving: streamer, current: nil, token: UUID(), holdsPause: false))
        // Parked, its resumes held: its pause stays until the new one has it.
        #expect(holding.stops == 0 && holding.resumesHeld == [true])
        #expect(held.bundleIDs.isEmpty && !held.isEmpty)
        let takeBack = try #require(held.takesBack("org.example.viewer"))
        #expect(held.takesBack("org.example.viewer") == nil) // once
        #expect(holding.stops == 0) // until the start is over
        held.handOver(takeBack, tookOver: true, to: viewer)
        #expect(holding.handOverStops == 1 && holding.stops == 0 && held.isEmpty)
        held.handOver(takeBack, tookOver: true, to: viewer) // once
        #expect(holding.handOverStops == 1)

        // Taken back twice before its start (the first one's left still
        // shown as holding a pause): what's parked stays for that start.
        let twice = FakeMonitoring()
        _ = held.choose(streamer, leaving: viewer, current: twice, token: UUID(), holdsPause: true)
        _ = held.choose(viewer, leaving: streamer, current: nil, token: UUID(), holdsPause: false)
        _ = held.choose(viewer, leaving: viewer, current: nil, token: UUID(), holdsPause: true)
        #expect(twice.stops == 0)
        held.handOver(try #require(held.takesBack("org.example.viewer")), tookOver: true, to: viewer)
        #expect(twice.handOverStops == 1 && twice.stops == 0)

        // Taken back, but another player is chosen before its start: what
        // held the pause holds it again, as before it was taken back.
        let again = FakeMonitoring()
        _ = held.choose(streamer, leaving: viewer, current: again, token: UUID(), holdsPause: true)
        _ = held.choose(viewer, leaving: streamer, current: nil, token: UUID(), holdsPause: false)
        #expect(!held.choose(library, leaving: viewer, current: nil, token: UUID(), holdsPause: false, resumesHeld: false))
        #expect(again.stops == 0 && again.resumesHeld == [true, false])
        #expect(held.bundleIDs == ["org.example.viewer"])
        #expect(held.takesBack("com.example.library") == nil)
        #expect(again.stops == 0 && held.takesBack("org.example.viewer") == nil)
        // Chosen again later, it's taken back again.
        let resumesHeld = FakeMonitoring()
        _ = held.choose(streamer, leaving: viewer, current: resumesHeld, token: UUID(), holdsPause: true)
        _ = held.choose(viewer, leaving: streamer, current: nil, token: UUID(), holdsPause: false)
        _ = held.choose(library, leaving: viewer, current: nil, token: UUID(), holdsPause: false, resumesHeld: true)
        #expect(resumesHeld.resumesHeld == [true, true] && resumesHeld.stops == 0)
        _ = held.choose(viewer, leaving: library, current: nil, token: UUID(), holdsPause: false)
        #expect(held.bundleIDs.isEmpty && resumesHeld.stops == 0)
        held.handOver(try #require(held.takesBack("org.example.viewer")), tookOver: true, to: viewer)
        #expect(resumesHeld.handOverStops == 1)
    }

    @Test("the start that took the pause back didn't take it over: what held it stops as before, its mutes lifted")
    func takeBackNotTakenOver() throws {
        let held = HeldPauses()
        let holding = FakeMonitoring()
        _ = held.choose(streamer, leaving: viewer, current: holding, token: UUID(), holdsPause: true)
        _ = held.choose(viewer, leaving: streamer, current: nil, token: UUID(), holdsPause: false)
        held.handOver(try #require(held.takesBack("org.example.viewer")), tookOver: false, to: viewer)
        #expect(holding.stops == 1 && holding.handOverStops == 0)
    }

    @Test("a held one muted in place of its pause by its tap is taken back as such, as it last said")
    func takeBackMutedInstead() throws {
        let held = HeldPauses()
        let token = UUID()
        _ = held.choose(streamer, leaving: viewer, current: FakeMonitoring(), token: token, holdsPause: true, pauseHold: PauseHold(mute: .tap(whileQuiet: false)))
        _ = held.takes(.pauseHold(PauseHold()), from: token) // paused for real since
        _ = held.takes(.pauseHold(PauseHold(mute: .tap(whileQuiet: false))), from: token) // muted again: an app started
        _ = held.choose(viewer, leaving: streamer, current: nil, token: UUID(), holdsPause: false)
        let takeBack = try #require(held.takesBack("org.example.viewer"))
        #expect(takeBack.pauseHold.isMutedByTap)
        #expect(takeBack.heldBy.map { PlayerSession.isSame($0, viewer) } == true)

        _ = held.choose(streamer, leaving: viewer, current: FakeMonitoring(), token: token, holdsPause: true)
        _ = held.choose(viewer, leaving: streamer, current: nil, token: UUID(), holdsPause: false)
        #expect(held.takesBack("org.example.viewer")?.pauseHold.isMutedByTap == false)
    }

    @Test("a held one whose mute was kept in place of a kept pause is taken back as kept, as it last said (K1a-1 of 11-27)")
    func takeBackKeptMute() throws {
        let held = HeldPauses()
        let token = UUID()
        _ = held.choose(streamer, leaving: viewer, current: FakeMonitoring(), token: token, holdsPause: true, pauseHold: PauseHold(mute: .tap(whileQuiet: false)))
        _ = held.takes(.pauseHold(PauseHold(mute: .tap(whileQuiet: false), kept: true)), from: token) // no app plays: its pause kept, its real pause refused
        _ = held.choose(viewer, leaving: streamer, current: nil, token: UUID(), holdsPause: false)
        #expect(try #require(held.takesBack("org.example.viewer")).pauseHold.kept)

        // The one held now, its app checked again: kept as the session says.
        let checkedAgain = MockMusicPlayer(bundleID: "org.example.viewer", name: "Viewer")
        _ = held.choose(checkedAgain, leaving: viewer, current: FakeMonitoring(), token: UUID(), holdsPause: true,
                        pauseHold: PauseHold(mute: .tap(whileQuiet: false), kept: true))
        #expect(try #require(held.takesBack("org.example.viewer")).pauseHold.kept)
    }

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

    @Test("a held one a call came into is taken back so, as it last said or as the session said, also once what held it stopped (its access check failed: a real pause); handed over at a quit so too (C-1 of 1.4.7's review)")
    func takeBackAfterCall() throws {
        let held = HeldPauses()
        let token = UUID()
        _ = held.choose(streamer, leaving: viewer, current: FakeMonitoring(), token: token, holdsPause: true)
        #expect(held.handedOverAfterCalls.isEmpty)
        _ = held.takes(.pauseHold(PauseHold(call: true)), from: token) // a call came into its pause
        #expect(held.handedOverAfterCalls == ["org.example.viewer"])
        _ = held.choose(viewer, leaving: streamer, current: nil, token: UUID(), holdsPause: false) // parked
        #expect(try #require(held.takesBack("org.example.viewer")).pauseHold.call)

        // The one held now (its permission lost), as the session says; its
        // start fails, what held it stops, and the next start takes it back.
        _ = held.choose(viewer, leaving: viewer, current: FakeMonitoring(), token: UUID(), holdsPause: true,
                        pauseHold: PauseHold(call: true))
        held.endParked()
        #expect(try #require(held.takesBack("org.example.viewer")).pauseHold.call)

        // A call noted while parked counts; none, nothing.
        let parkedToken = UUID()
        _ = held.choose(viewer, leaving: viewer, current: FakeMonitoring(), token: parkedToken, holdsPause: true)
        _ = held.takes(.pauseHold(PauseHold(call: true)), from: parkedToken)
        #expect(try #require(held.takesBack("org.example.viewer")).pauseHold.call)
        _ = held.choose(viewer, leaving: viewer, current: FakeMonitoring(), token: UUID(), holdsPause: true)
        held.endParked()
        #expect(try #require(held.takesBack("org.example.viewer")).pauseHold.call == false)
    }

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
        #expect(replaced.stops == 1)

        let asleep = parked()
        held.stopAll()
        #expect(asleep.stops == 1 && held.isEmpty)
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
        #expect(current.stops == 1)
        await TestWait.until { await old.releases == 1 }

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

    @Test("Auto-Pause, the ignored apps and the detection method reach held monitoring, the detection method parked ones too; keeping a player again stops its earlier monitoring")
    func settingsAndReplacing() {
        let held = HeldPauses()
        let first = FakeMonitoring()
        held.keep(first, token: UUID(), player: viewer)
        held.setAutoPauseEnabled(false)
        held.setIgnoredSources(["com.example.video"])
        held.setDetectionMethod(.playbackSignals)
        #expect(first.autoPause == false && first.ignored == ["com.example.video"])
        #expect(first.detectionMethods == [.playbackSignals])

        let second = FakeMonitoring()
        held.keep(second, token: UUID(), player: viewer)
        #expect(first.stops == 1 && held.bundleIDs == ["org.example.viewer"])

        let parked = FakeMonitoring()
        _ = held.choose(streamer, leaving: streamer, current: parked, token: UUID(), holdsPause: true)
        held.setAutoPauseEnabled(true)
        held.setDetectionMethod(.audioLevels) // AntiDot mode off: no tap is left behind either way
        #expect(parked.autoPause == nil && parked.detectionMethods == [.audioLevels])
    }

    @Test("later timings and switches reach held monitoring, each for its own player: Resume playback turned off meanwhile keeps its pause (K1-7)")
    func configurationFollows() {
        let held = HeldPauses()
        let viewerMonitoring = FakeMonitoring()
        let libraryMonitoring = FakeMonitoring()
        held.keep(viewerMonitoring, token: UUID(), player: viewer)
        held.keep(libraryMonitoring, token: UUID(), player: library)
        var configuration = AppConfiguration(timings: TimingSettings(resumesPlayback: false))
        configuration.musicPlayerBundleID = "com.example.chosen"
        held.setConfiguration(configuration)

        #expect(viewerMonitoring.configurations.map(\.resumesPlayback) == [false])
        #expect(libraryMonitoring.configurations.map(\.resumesPlayback) == [false])
        // Its own player's audio still never counts as another app playing.
        #expect(viewerMonitoring.configurations.map(\.musicPlayerBundleID) == ["org.example.viewer"])
        #expect(libraryMonitoring.configurations.map(\.musicPlayerBundleID) == ["com.example.library"])
    }

    @Test("sleep forgets them all; quitting stops each with its volume back")
    func sleepAndQuit() async {
        let held = HeldPauses()
        let viewerMonitoring = FakeMonitoring()
        let streamerMonitoring = FakeMonitoring()
        held.keep(viewerMonitoring, token: UUID(), player: viewer)
        held.keep(streamerMonitoring, token: UUID(), player: streamer)
        held.stopAll()
        #expect(viewerMonitoring.stops == 1 && streamerMonitoring.stops == 1 && held.isEmpty)

        let fading = FakeMonitoring()
        held.keep(fading, token: UUID(), player: viewer)
        await held.stopAndRestoreAll()
        #expect(fading.restoredStops == 1 && held.isEmpty)
    }

    @Test("a held pause taken back, then another player chosen while the start that took it starts its new monitoring on the same player object: that one stops handing the pause back to the one kept again, so a mute of the player's own isn't lifted; on another object of its app, or with that pause over, it's left to the session's next start, as before (P-1 of 1.4.11's review)")
    func choiceWhileHandingOverHandsBack() throws {
        let held = HeldPauses()
        let old = FakeMonitoring()
        held.keep(old, token: UUID(), player: viewer)
        _ = held.choose(viewer, leaving: streamer, current: nil, token: UUID(), holdsPause: false)
        _ = try #require(held.takesBack("org.example.viewer"))
        let taking = FakeMonitoring()
        #expect(held.choose(library, leaving: viewer, current: taking, token: UUID(), holdsPause: false)) // let go of: stopped here
        #expect(taking.handOverStops == 1 && taking.stops == 0)
        #expect(held.keeps(old) && !old.isStopped)

        // Another object of its app (checked again): a mute of its own is its own to lift.
        let checked = HeldPauses()
        let older = FakeMonitoring()
        checked.keep(older, token: UUID(), player: viewer)
        let checkedAgain = MockMusicPlayer(bundleID: "org.example.viewer", name: "Viewer")
        _ = checked.choose(checkedAgain, leaving: streamer, current: nil, token: UUID(), holdsPause: false)
        _ = try #require(checked.takesBack("org.example.viewer"))
        let other = FakeMonitoring()
        #expect(!checked.choose(library, leaving: checkedAgain, current: other, token: UUID(), holdsPause: false))
        #expect(!other.isStopped && checked.keeps(older))

        // Its pause over meanwhile: nothing kept again, the new one stopped as before.
        let over = HeldPauses()
        let played = FakeMonitoring()
        let playedToken = UUID()
        over.keep(played, token: playedToken, player: viewer)
        _ = over.choose(viewer, leaving: streamer, current: nil, token: UUID(), holdsPause: false)
        _ = try #require(over.takesBack("org.example.viewer"))
        _ = over.takes(.holdsPause(false), from: playedToken)
        let starting = FakeMonitoring()
        #expect(!over.choose(library, leaving: viewer, current: starting, token: UUID(), holdsPause: false))
        #expect(!starting.isStopped && played.stops == 1)
    }

    @Test("a monitoring a start took, whose new one holds the pause now and is parked as that player is chosen again, isn't kept again beside it when another player, or the same, is chosen before the next start takes it: the first start hands it over to that one (C-3 of 1.4.11's review)")
    func takenBackThenParkedAgain() throws {
        for chosen in [library, viewer] {
            let held = HeldPauses()
            let old = FakeMonitoring()
            held.keep(old, token: UUID(), player: viewer)
            _ = held.choose(viewer, leaving: streamer, current: nil, token: UUID(), holdsPause: false)
            let first = try #require(held.takesBack("org.example.viewer"))
            // Its new monitoring holds the pause (R2-1's AntiDot-toggle wait) as the same player is chosen again: parked.
            let taking = FakeMonitoring()
            #expect(held.choose(viewer, leaving: viewer, current: taking, token: UUID(), holdsPause: true))
            // The next start has reset the state; during its access check `chosen` is chosen.
            _ = held.choose(chosen, leaving: viewer, current: nil, token: UUID(), holdsPause: false)
            #expect(old.stops == 0 && taking.stops == 0)
            #expect(held.keeps(taking) || held.parks(taking))
            #expect(!held.keeps(old))
            held.handOver(first, tookOver: true, to: viewer)
            #expect(old.handOverStops == 1 && old.stops == 0 && taking.stops == 0)
        }
    }

    @Test("two starts took one player's pause back in turn, the second from the first one's new monitoring, which held it (R2-1's AntiDot-toggle wait): another player chosen keeps the latest again, which the first hands its pause over to; the second start handing over first hands over the first one's too (R2-2 of 1.4.11's review)")
    func twoTakeBacksOfOnePlayer() throws {
        // Whichever order the take-backs are looked at in (a dictionary's).
        for _ in 0..<20 {
            let held = HeldPauses()
            let old = FakeMonitoring()
            held.keep(old, token: UUID(), player: viewer)
            _ = held.choose(viewer, leaving: streamer, current: nil, token: UUID(), holdsPause: false)
            let first = try #require(held.takesBack("org.example.viewer"))
            let taking = FakeMonitoring()
            _ = held.choose(viewer, leaving: viewer, current: taking, token: UUID(), holdsPause: true)
            let second = try #require(held.takesBack("org.example.viewer"))
            _ = held.choose(library, leaving: viewer, current: FakeMonitoring(), token: UUID(), holdsPause: false)
            #expect(held.keeps(taking) && !held.keeps(old))
            #expect(old.stops == 0 && taking.stops == 0)
            held.handOver(second, tookOver: false, to: viewer) // its new monitoring stopped by the next start
            held.handOver(first, tookOver: true, to: viewer) // its new one kept: runs on
            #expect(old.handOverStops == 1 && old.stops == 0 && taking.stops == 0)
            #expect(held.bundleIDs == ["org.example.viewer"])
        }

        // The second start hands over before the first: the first one's goes with it.
        let held = HeldPauses()
        let old = FakeMonitoring()
        held.keep(old, token: UUID(), player: viewer)
        _ = held.choose(viewer, leaving: streamer, current: nil, token: UUID(), holdsPause: false)
        let first = try #require(held.takesBack("org.example.viewer"))
        let taking = FakeMonitoring()
        _ = held.choose(viewer, leaving: viewer, current: taking, token: UUID(), holdsPause: true)
        let second = try #require(held.takesBack("org.example.viewer"))
        #expect(!held.handOver(second, tookOver: true, to: viewer)) // no press seen: nothing pressed again
        #expect(taking.handOverStops == 1 && old.handOverStops == 1 && old.stops == 0)
        held.handOver(first, tookOver: false, to: viewer) // its new monitoring stopped as it handed the pause on
        #expect(old.handOverStops == 1 && old.stops == 0 && held.isEmpty)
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

    private static let pressed = MonitoringStatusUpdate.pauseHold(PauseHold(mute: .tap(whileQuiet: false), outputGone: true))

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

    @Test("a take-back's monitoring, its own player chosen again before that start's new monitoring holds the pause: kept again and parked again at once, its kept mute isn't told it has nothing to show it with, which would lift it as it stands (A3 of the 1.4.12 fixes' review, round 2)")
    func chosenAgainKeptMuteStaysShown() throws {
        let held = HeldPauses()
        let taking = FakeMonitoring()
        // Its app checked again: what holds its kept mute is parked for the next start.
        _ = held.choose(viewer, leaving: viewer, current: taking, token: UUID(), holdsPause: true,
                        pauseHold: PauseHold(mute: .tap(whileQuiet: false), kept: true))
        _ = try #require(held.takesBack("org.example.viewer"))
        _ = held.choose(viewer, leaving: viewer, current: FakeMonitoring(), token: UUID(), holdsPause: false)
        #expect(held.parks(taking))
        #expect(taking.keptMutesShown.isEmpty)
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
