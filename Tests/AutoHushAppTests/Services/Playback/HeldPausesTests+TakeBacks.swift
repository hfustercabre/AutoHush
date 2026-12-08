import Foundation
import Testing
@testable import AutoHushKit
import AutoHushTestSupport
@testable import AutoHushApp

extension HeldPausesTests {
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
}
