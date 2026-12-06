import Foundation
import Testing
@testable import AutoHushKit
import AutoHushTestSupport

extension PlaybackArbiterTests {
    // MARK: - Taking back a pause held by a mute

    /// A player AutoHush paused by a mute of its own: a page muted in place
    /// of its pause (`isMutedForPause`), or an app only ever muted (`pausesByMuting`).
    enum OwnMute: String, CaseIterable, Sendable {
        case page, mutedApp

        func player() async -> any MusicPlayer {
            switch self {
            case .page:
                let page = MockMutingMusicPlayer(.webPage(state: .paused))
                await page.setMutedForPause(true)
                return page
            case .mutedApp:
                return MockMusicPlayer(state: .paused, pausesByMuting: true)
            }
        }
    }

    @Test("a page muted in place of its pause is taken over with its mute, which this arbiter lifts as it shuts down")
    func takenOverWithPagesMute() async {
        let page = MockMutingMusicPlayer(.webPage(state: .paused))
        await page.setMutedForPause(true)
        let arbiter = PlaybackArbiter(player: page, configuration: .testing, debounceScheduler: ManualDebounceScheduler())
        #expect(await arbiter.takeOverPause())
        #expect(await arbiter.pause.heldByMute)
        await arbiter.shutdown()
        #expect(await page.releasedMutes == 1)
    }

    @Test("a pause taken over that is the player's own mute is left to it when the player is heard through it as the apps play",
          arguments: OwnMute.allCases)
    func takenOverOwnMuteHeard(_ kind: OwnMute) async {
        let player = await kind.player()
        let arbiter = PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: ManualDebounceScheduler())
        #expect(await arbiter.takeOverPause())
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await arbiter.handlePlayerHeard() // the new monitor hears it through its mute
        #expect(await arbiter.pausedByUs)
    }

    @Test("handing over to a new monitoring of the same player, it leaves the player's own mute to that one, and lifts its own tap's")
    func handingOverLeavesOwnMute() async {
        let page = MockMutingMusicPlayer(.webPage(state: .paused))
        await page.setMutedForPause(true)
        let arbiter = PlaybackArbiter(player: page, configuration: .testing, debounceScheduler: ManualDebounceScheduler())
        #expect(await arbiter.takeOverPause())
        await arbiter.shutdown(handingOver: true)
        #expect(await page.releasedMutes == 0)

        let mute = FakeMute()
        let tapped = PlaybackArbiter(player: MockMusicPlayer(state: .playing), configuration: .testing,
                                     debounceScheduler: ManualDebounceScheduler(), playerMute: mute)
        #expect(await tapped.takeOverPause(pauseHold: PauseHold(mute: .tap(whileQuiet: false))))
        await tapped.shutdown(handingOver: true)
        #expect(mute.unmuteCount == 1)
    }

    @Test("found playing as the monitoring before held its pause by its tap: muted again at once by this one's, in place of the pause, unmuted (not played) at the resume")
    func mutedAgainByTap() async {
        let player = MockMusicPlayer(state: .playing)
        let mute = FakeMute(), scheduler = ManualDebounceScheduler()
        let arbiter = PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: scheduler, playerMute: mute)
        #expect(await arbiter.takeOverPause(pauseHold: PauseHold(mute: .tap(whileQuiet: false))))
        #expect(mute.muteCount == 1)
        #expect(await arbiter.pausedByUs)
        #expect(await arbiter.mutedInstead)
        #expect(await player.pauseCallCount == 0)

        await scheduler.completeNext() // no app found by then
        await TestWait.until { mute.unmuteCount == 1 }
        await arbiter.waitUntilIdle()
        #expect(await player.playCallCount == 0)
        #expect(await !arbiter.pausedByUs)
    }

    @Test("found paused as the monitoring before held its pause by its tap (paused under it): taken over as a pause, with no new mute")
    func pausedUnderTapTakenOver() async {
        let mute = FakeMute()
        let arbiter = PlaybackArbiter(player: MockMusicPlayer(state: .paused), configuration: .testing,
                                      debounceScheduler: ManualDebounceScheduler(), playerMute: mute)
        #expect(await arbiter.takeOverPause(pauseHold: PauseHold(mute: .tap(whileQuiet: false))))
        #expect(mute.muteCount == 0)
        #expect(await !arbiter.mutedInstead)
    }

    @Test("found paused or stopped as the monitoring before held its pause by its tap made while it said so, heard: muted again all the same, unmuted (not played) at the resume (N1 of 11-27)",
          arguments: [PlayerState.paused, .stopped])
    func quietTapMutedAgain(_ state: PlayerState) async {
        let player = MockMusicPlayer(state: state)
        let mute = FakeMute(), scheduler = ManualDebounceScheduler(), whileQuiet = Locked<[Bool]>([])
        let arbiter = PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: scheduler,
                                      onStatusUpdate: pauseHoldChanges(mute: { if $0.isMutedByTap { whileQuiet.append($0.isMutedWhileQuiet) } }),
                                      playerMute: mute)
        #expect(await arbiter.takeOverPause(pauseHold: PauseHold(mute: .tap(whileQuiet: true))))
        #expect(mute.muteCount == 1)
        #expect(await arbiter.mutedInstead)
        #expect(whileQuiet.value.last == true) // so a later take-back mutes it again so too

        await scheduler.completeNext() // no app found by then
        await TestWait.until { mute.unmuteCount == 1 }
        await arbiter.waitUntilIdle()
        #expect(await player.playCallCount == 0)
        #expect(await !arbiter.pausedByUs)
    }

    @Test("not running as the monitoring before held its pause by its tap made while it said it's paused: nothing muted, nothing taken over")
    func quietTapNotRunning() async {
        let mute = FakeMute()
        let arbiter = PlaybackArbiter(player: MockMusicPlayer(state: .notRunning), configuration: .testing,
                                      debounceScheduler: ManualDebounceScheduler(), playerMute: mute)
        #expect(await !arbiter.takeOverPause(pauseHold: PauseHold(mute: .tap(whileQuiet: true))))
        #expect(mute.muteCount == 0)
    }

    @Test("its tap can't mute it (AntiDot mode, no Audio Recording): not taken over, and the apps, once counted, pause it as any")
    func tapRefused() async {
        let mute = FakeMute(works: false)
        let arbiter = PlaybackArbiter(player: MockMusicPlayer(state: .playing), configuration: .testing,
                                      debounceScheduler: ManualDebounceScheduler(), playerMute: mute)
        #expect(await !arbiter.takeOverPause(pauseHold: PauseHold(mute: .tap(whileQuiet: false))))
        #expect(await !arbiter.pausedByUs)
        #expect(await !arbiter.mutedInstead)
    }

    @Test("stopped, or the Mac asleep, while its tap is made: the mute is lifted again, and nothing is taken over", arguments: [false, true])
    func changedWhileMuting(asleep: Bool) async {
        let mute = FakeMute()
        let arbiter = PlaybackArbiter(player: MockMusicPlayer(state: .playing), configuration: .testing,
                                      debounceScheduler: ManualDebounceScheduler(), playerMute: mute)
        mute.whileMuting = { [arbiter] in
            if asleep { await arbiter.setAsleep(true, change: 1) } else { await arbiter.shutdown() }
        }
        #expect(await !arbiter.takeOverPause(pauseHold: PauseHold(mute: .tap(whileQuiet: false))))
        #expect(mute.muteCount == 1 && mute.unmuteCount == 1)
        #expect(await !arbiter.pausedByUs)
    }

    @Test("found playing as another object of the app held its pause by its own mute (checked again): this one's quiet pause mutes it again, taken over as its own mute, left to it when heard")
    func mutedAgainByPlayer() async {
        let player = MockMusicPlayer(state: .playing, pausesByMuting: true)
        let arbiter = PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: ManualDebounceScheduler())
        #expect(await arbiter.takeOverPause(pauseHold: PauseHold(mute: .own)))
        #expect(await player.quietPauses == 1)
        #expect(await arbiter.pausedByUs)
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await arbiter.handlePlayerHeard()
        #expect(await arbiter.pausedByUs)
    }

    @Test("not answering as the monitoring before held its pause by its tap: muted again all the same, a tap muting whatever it says (R3 of 11-27)")
    func unansweredMutedAgainByTap() async {
        let player = MockMusicPlayer(state: .playing)
        await player.setUnansweredStateQueries(1)
        let mute = FakeMute()
        let arbiter = PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: ManualDebounceScheduler(),
                                      playerMute: mute)
        #expect(await arbiter.takeOverPause(pauseHold: PauseHold(mute: .tap(whileQuiet: false))))
        #expect(mute.muteCount == 1)
        #expect(await arbiter.pausedByUs)
        #expect(await arbiter.mutedInstead)
    }

    @Test("found paused or stopped while heard (an ad, its button saying Play) as another object of the app held its pause by its own mute: muted again at once, its pause held by that mute (R1 of 11-27)",
          arguments: [PlayerState.paused, .stopped])
    func adMutedAgain(_ state: PlayerState) async {
        let mock = MockMusicPlayer.webPage(state: state)
        await mock.setPlaysAnyway(true)
        let page = MockMutingMusicPlayer(mock)
        let arbiter = PlaybackArbiter(player: page, configuration: .testing, debounceScheduler: ManualDebounceScheduler())
        #expect(await arbiter.takeOverPause(pauseHold: PauseHold(mute: .own)))
        #expect(await mock.muteIfPlayingAnywayCount == 1)
        #expect(await mock.pauseCallCount == 0)
        #expect(await arbiter.pausedByUs)
        #expect(await arbiter.pause.heldByMute)
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await arbiter.handlePlayerHeard() // heard through its mute: left to it
        #expect(await arbiter.pausedByUs)
        await arbiter.shutdown()
        #expect(await page.releasedMutes == 1)
    }

    @Test("its quiet pause, pressed as it's taken back, takes for real (the ad over); the site starts again by itself as the apps play: paused again, not left to the user (N2 of 11-27)")
    func pressedPauseStartsAgain() async {
        let mock = MockMusicPlayer.webPage(state: .playing)
        let page = MockMutingMusicPlayer(mock)
        let arbiter = PlaybackArbiter(player: page, configuration: .testing, debounceScheduler: ManualDebounceScheduler(),
                                      inputToPlayer: { _ in false })
        #expect(await arbiter.takeOverPause(pauseHold: PauseHold(mute: .own)))
        #expect(await mock.pauseCallCount == 1)
        #expect(await !arbiter.pause.heldByMute) // a real pause, its press this arbiter's
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await mock.setState(.playing) // by itself, not by the user
        await arbiter.handlePlayerStateChange(.playing)
        #expect(await arbiter.pausedByUs)
        #expect(await mock.pauseCallCount == 2)
    }

    @Test("found paused and silent as another object of the app held its pause by its own mute: a real pause, taken over with no mute")
    func silentPauseTakenOver() async {
        let mock = MockMusicPlayer.webPage(state: .paused)
        let page = MockMutingMusicPlayer(mock)
        let arbiter = PlaybackArbiter(player: page, configuration: .testing, debounceScheduler: ManualDebounceScheduler())
        #expect(await arbiter.takeOverPause(pauseHold: PauseHold(mute: .own)))
        #expect(await arbiter.pausedByUs)
        #expect(await !arbiter.pause.heldByMute)
    }

    @Test("stopped, or the Mac asleep, while an ad's page is muted again: its mute is lifted, and nothing is taken over",
          arguments: [false, true])
    func changedWhileAdMuted(asleep: Bool) async {
        let mock = MockMusicPlayer.webPage(state: .paused)
        await mock.setPlaysAnyway(true)
        let page = MockMutingMusicPlayer(mock)
        let arbiter = PlaybackArbiter(player: page, configuration: .testing, debounceScheduler: ManualDebounceScheduler())
        await page.setBeforeMute { [arbiter] in
            if asleep { await arbiter.setAsleep(true, change: 1) } else { await arbiter.shutdown() }
        }
        #expect(await !arbiter.takeOverPause(pauseHold: PauseHold(mute: .own)))
        #expect(await page.releasedMutes == 1)
        #expect(await mock.playCallCount == 0)
        #expect(await !arbiter.pausedByUs)
    }

    /// How a quiet pause that muted the page ends with no pause held.
    enum MutedWithoutPause: String, CaseIterable, Sendable {
        /// Another sign (a script's) says it still plays over its page's mute.
        case readsPlaying
        /// It doesn't answer once pressed (Accessibility lost meanwhile).
        case unanswered
        /// The Mac goes to sleep as it's pressed, and it reads as playing.
        case asleep
    }

    @Test("its quiet pause muted the page, but no pause is held (it reads as playing, doesn't answer, or the Mac slept): that mute is lifted again, nothing played (R4 of 11-27)",
          arguments: MutedWithoutPause.allCases)
    func pageMuteLeftWithoutPause(_ exit: MutedWithoutPause) async {
        let mock = MockMusicPlayer.webPage(state: .playing)
        let page = MockMutingMusicPlayer(mock)
        let arbiter = PlaybackArbiter(player: page, configuration: .testing, debounceScheduler: ManualDebounceScheduler())
        if exit != .unanswered { await mock.setIgnoredPresses(1) }
        await mock.setBeforePause { [page, mock, arbiter] in
            await page.setMutedForPause(true)
            switch exit {
            case .readsPlaying: break
            case .unanswered: await mock.setUnansweredStateQueries(1)
            case .asleep: await arbiter.setAsleep(true, change: 1)
            }
        }
        #expect(await !arbiter.takeOverPause(pauseHold: PauseHold(mute: .own)))
        #expect(await page.releasedMutes == 1)
        #expect(await mock.playCallCount == 0)
        #expect(await !arbiter.pausedByUs)
    }

    @Test("its own mute refused: not taken over")
    func ownMuteRefused() async {
        let player = MockMusicPlayer(state: .playing, pausesByMuting: true,
                                     failPauseWith: MusicPlayerError.playerCommandFailed(.muteUnavailable))
        let arbiter = PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: ManualDebounceScheduler())
        #expect(await !arbiter.takeOverPause(pauseHold: PauseHold(mute: .own)))
        #expect(await !arbiter.pausedByUs)
    }

    @Test("stopped, or the Mac asleep, while its own mute is made: played again (unmuted), as nobody would resume it, and nothing is taken over",
          arguments: [false, true])
    func changedWhileOwnMute(asleep: Bool) async {
        let player = MockMusicPlayer(state: .playing, pausesByMuting: true)
        let arbiter = PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: ManualDebounceScheduler())
        await player.setBeforePause { [arbiter] in
            if asleep { await arbiter.setAsleep(true, change: 1) } else { await arbiter.shutdown() }
        }
        #expect(await !arbiter.takeOverPause(pauseHold: PauseHold(mute: .own)))
        #expect(await player.playCallCount == 1)
        #expect(await player.state == .playing)
        #expect(await !arbiter.pausedByUs)
    }

    @Test("found playing with no mute before: nothing to take over, nothing pressed nor muted")
    func playingWithoutMute() async {
        let player = MockMusicPlayer(state: .playing)
        let mute = FakeMute()
        let arbiter = PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: ManualDebounceScheduler(), playerMute: mute)
        #expect(await !arbiter.takeOverPause())
        #expect(mute.muteCount == 0)
        #expect(await player.pauseCallCount == 0)
    }

    @Test("stopped while it's asked whether its pause is its own mute: not taken over, and a pause it didn't press isn't played")
    func stoppedWhileAskedOwnMute() async {
        let mock = MockMusicPlayer(state: .paused)
        let page = MockMutingMusicPlayer(mock)
        let arbiter = PlaybackArbiter(player: page, configuration: .testing, debounceScheduler: ManualDebounceScheduler())
        await page.setBeforeMutedForPause { [arbiter] in await arbiter.shutdown() }
        #expect(await !arbiter.takeOverPause())
        #expect(await mock.playCallCount == 0)
        #expect(await !arbiter.pausedByUs)
    }

    @Test("the Mac going to sleep while it's asked whether its pause is its own mute: forgotten, as any pause then; one pressed just now is played again",
          arguments: [false, true])
    func asleepWhileAskedOwnMute(pressed: Bool) async {
        let mock = MockMusicPlayer(state: pressed ? .playing : .paused)
        let page = MockMutingMusicPlayer(mock)
        let arbiter = PlaybackArbiter(player: page, configuration: .testing, debounceScheduler: ManualDebounceScheduler())
        await page.setBeforeMutedForPause { [arbiter] in await arbiter.setAsleep(true, change: 1) }
        #expect(await !arbiter.takeOverPause(pauseHold: PauseHold(mute: pressed ? .own : nil)))
        #expect(await !arbiter.pausedByUs)
        #expect(await mock.playCallCount == (pressed ? 1 : 0))
    }

    @Test("muted again by its tap, with Resume playback off and no app found: kept muted, its pause still pressed and the player looked at, as any mute in place of a pause")
    func mutedAgainThenKept() async {
        let player = MockMusicPlayer(state: .playing, failPauseWith: MusicPlayerError.playerCommandFailed(.pressIgnored))
        var configuration = AppConfiguration.testing
        configuration.resumesPlayback = false
        let mute = FakeMute(), scheduler = ManualDebounceScheduler()
        let arbiter = PlaybackArbiter(player: player, configuration: configuration, debounceScheduler: scheduler, playerMute: mute)
        #expect(await arbiter.takeOverPause(pauseHold: PauseHold(mute: .tap(whileQuiet: false))))
        await scheduler.completeNext() // no app found: its pause kept, its real pause refused
        await TestWait.until { scheduler.scheduledDelays.count == 2 } // its look
        await scheduler.completeNext()
        await TestWait.until { mute.relaunchLookCount == 1 }
        await arbiter.waitUntilIdle()
        #expect(await player.quietPauses == 1)
        #expect(mute.unmuteCount == 0)
        #expect(await arbiter.pausedByUs)
    }

    @Test("a mute kept in place of a kept pause (its real pause refused) tells the app it's kept, so a take-back keeps it too")
    func keptMuteToldKept() async {
        let player = MockMusicPlayer(state: .playing, failPauseWith: MusicPlayerError.playerCommandFailed(.pressIgnored))
        var configuration = AppConfiguration.testing
        configuration.resumesPlayback = false
        let mute = FakeMute(), scheduler = ManualDebounceScheduler(), kept = Locked<[Bool]>([])
        let arbiter = PlaybackArbiter(player: player, configuration: configuration, debounceScheduler: scheduler,
                                      onStatusUpdate: pauseHoldChanges(mute: { if $0.isMutedByTap { kept.append($0.kept) } }),
                                      playerMute: mute)
        #expect(await arbiter.takeOverPause(pauseHold: PauseHold(mute: .tap(whileQuiet: false))))
        #expect(kept.value == [false])
        await scheduler.completeNext() // no app found: its pause kept, its real pause refused
        await TestWait.until { kept.value.count == 2 }
        #expect(kept.value.last == true)
    }

    @Test("taken back, a mute kept in place of a kept pause stays kept: never unmuted once no app is found, its real pause still pressed quietly, shown as paused by AutoHush (K1a-1 of 11-27)")
    func keptMuteTakenBackStaysKept() async {
        let player = MockMusicPlayer(state: .playing, failPauseWith: MusicPlayerError.playerCommandFailed(.pressIgnored))
        let mute = FakeMute(), scheduler = ManualDebounceScheduler(), states = Locked<[PlaybackState]>([])
        let arbiter = PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: scheduler,
                                      onStatusUpdate: statuses(playback: { states.append($0) }), playerMute: mute)
        #expect(await arbiter.takeOverPause(pauseHold: PauseHold(mute: .tap(whileQuiet: false), kept: true)))
        #expect(mute.muteCount == 1)
        #expect(await arbiter.keptMuteStands)
        #expect(states.value.last == .pausedByMonitor) // shown as muted, with Unmute

        await scheduler.completeNext() // its look, not a resume
        await arbiter.waitUntilIdle()
        #expect(mute.unmuteCount == 0)
        #expect(await player.playCallCount == 0)
        #expect(await player.quietPauses == 1)
        #expect(await arbiter.keptMuteStands)
    }

    @Test("taken back with nothing to show it (a player not chosen), a mute kept in place of a kept pause ends as there: unmuted, the user's, never resumed (D2, K1a-1 of 11-27)")
    func keptMuteTakenBackUnshown() async {
        let player = MockMusicPlayer(state: .playing, failPauseWith: MusicPlayerError.playerCommandFailed(.pressIgnored))
        let mute = FakeMute()
        let arbiter = PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: ManualDebounceScheduler(),
                                      playerMute: mute)
        await arbiter.setKeptMuteShown(false)
        #expect(await arbiter.takeOverPause(pauseHold: PauseHold(mute: .tap(whileQuiet: false), kept: true)))
        await arbiter.waitUntilIdle()
        #expect(mute.muteCount == 1 && mute.unmuteCount == 1)
        #expect(await !arbiter.pausedByUs)
        #expect(await player.playCallCount == 0)
    }

    @Test("taken back by its tap while the page's own mute holds it too: that mute is this arbiter's to lift (K1a-3 of 11-27)")
    func tapTakeBackOwnsPagesMute() async {
        let page = MockMutingMusicPlayer(MockMusicPlayer(state: .playing))
        await page.setMutedForPause(true)
        let mute = FakeMute()
        let arbiter = PlaybackArbiter(player: page, configuration: .testing, debounceScheduler: ManualDebounceScheduler(),
                                      playerMute: mute)
        #expect(await arbiter.takeOverPause(pauseHold: PauseHold(mute: .tap(whileQuiet: false))))
        #expect(await arbiter.mutedInstead)
        #expect(await arbiter.pause.heldByMute)
        await arbiter.shutdown()
        #expect(await page.releasedMutes == 1)
    }

    @Test("AntiDot mode turned on while a take-back's tap is made: no tap stays, the player paused for real, still AutoHush's pause (K1a-4 of 11-27)")
    func antiDotDuringTakeBackTap() async {
        let player = MockMusicPlayer(state: .playing)
        let mute = FakeMute(), tapsAllowed = Locked(true)
        let arbiter = PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: ManualDebounceScheduler(),
                                      playerMute: mute, tapsAllowed: { tapsAllowed.value })
        mute.whileMuting = { [arbiter] in
            tapsAllowed.value = false
            await arbiter.setTapsAllowed(false)
        }
        #expect(await arbiter.takeOverPause(pauseHold: PauseHold(mute: .tap(whileQuiet: false))))
        #expect(mute.unmuteCount == 1)
        #expect(await !arbiter.mutedInstead)
        #expect(await player.uncoveredPauses == 1)
        #expect(await player.state == .paused)
        #expect(await arbiter.pausedByUs)
    }

    @Test("AntiDot mode turned on while a take-back's tap is made, its real pause refused: the tap is lifted, nothing left shown muted, no pause taken over (K1a-4 of 11-27, R1 of its fixes' review)")
    func antiDotDuringTakeBackTapRefused() async {
        let player = MockMusicPlayer(state: .playing, failPauseWith: MusicPlayerError.playerCommandFailed(.pressIgnored))
        let mute = FakeMute(), tapsAllowed = Locked(true), mutedInstead = Locked<[Bool]>([])
        let arbiter = PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: ManualDebounceScheduler(),
                                      onStatusUpdate: statuses(mutedInstead: { mutedInstead.append($0) }),
                                      playerMute: mute, tapsAllowed: { tapsAllowed.value })
        mute.whileMuting = { [arbiter] in
            tapsAllowed.value = false
            await arbiter.setTapsAllowed(false)
        }
        await arbiter.refreshPlaybackState() // seeded as the monitoring starts (`MonitoringPipeline.start`)
        #expect(await !arbiter.takeOverPause(pauseHold: PauseHold(mute: .tap(whileQuiet: false))))
        await TestWait.until { mute.unmuteCount == 1 }
        #expect(await !arbiter.mutedInstead)
        #expect(await !arbiter.pausedByUs)
        #expect(mutedInstead.value.last == false)
    }

    @Test("AntiDot mode turned on while a take-back's tap is made for a kept pause, the page's own mute holding it too: paused, left the user's, that mute no longer this arbiter's (K1a-4 of 11-27, R1 of its fixes' review)")
    func antiDotDuringKeptTakeBackTap() async {
        let page = MockMutingMusicPlayer(MockMusicPlayer(state: .playing))
        await page.setMutedForPause(true)
        let mute = FakeMute(), tapsAllowed = Locked(true)
        let arbiter = PlaybackArbiter(player: page, configuration: .testing, debounceScheduler: ManualDebounceScheduler(),
                                      playerMute: mute, tapsAllowed: { tapsAllowed.value })
        mute.whileMuting = { [arbiter] in
            tapsAllowed.value = false
            await arbiter.setTapsAllowed(false)
        }
        await arbiter.refreshPlaybackState() // seeded as the monitoring starts
        #expect(await !arbiter.takeOverPause(pauseHold: PauseHold(mute: .tap(whileQuiet: false), kept: true)))
        #expect(mute.unmuteCount == 1)
        #expect(await !arbiter.pausedByUs)
        #expect(await !arbiter.pause.heldByMute)
    }

    @Test("taken back as a mute kept in place of a kept pause, a player found paused is the user's: not taken over, never played (K1a-1 of 11-27, R2 of its fixes' review)")
    func keptMuteTakenBackFoundPaused() async {
        let player = MockMusicPlayer(state: .paused)
        let mute = FakeMute(), scheduler = ManualDebounceScheduler()
        let arbiter = PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: scheduler, playerMute: mute)
        await arbiter.refreshPlaybackState()
        #expect(await !arbiter.takeOverPause(pauseHold: PauseHold(mute: .tap(whileQuiet: false), kept: true)))
        #expect(await !arbiter.pausedByUs)
        #expect(mute.muteCount == 0)
        #expect(scheduler.scheduledDelays.isEmpty) // no resume
        #expect(await player.playCallCount == 0)
    }

    // MARK: - Taken back during an output-gone check (R-1 of 1.4.12's review)

    @Test("taken back while its real pause was pressed as the output went away, found playing (that pause refused): muted again, shown as AutoHush's pause, not resumed meanwhile; that disconnect handled again once the monitoring runs, refused, it's held through the move, then stays muted, its pause kept, never resumed on the next output (R-1 of 1.4.12's review)")
    func takenBackDuringOutputGoneCheckRefused() async {
        let player = MockMusicPlayer(state: .playing, failPauseWith: MusicPlayerError.playerCommandFailed(.pressFailed))
        let clock = ManualClock(), mute = FakeMute(), scheduler = ManualDebounceScheduler()
        let states = Locked<[PlaybackState]>([]), holds = Locked<[PauseHold]>([])
        let arbiter = PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: scheduler,
                                      clock: { clock.now },
                                      onStatusUpdate: { update in
                                          switch update {
                                          case .playback(let state): states.append(state)
                                          case .pauseHold(let hold): holds.append(hold)
                                          default: break
                                          }
                                      },
                                      playerMute: mute)
        #expect(await arbiter.takeOverPause(pauseHold: PauseHold(mute: .tap(whileQuiet: false), outputGone: true)))
        #expect(mute.muteCount == 1)
        #expect(states.value.last == .pausedByMonitor)
        #expect(holds.value.last?.outputGone == true) // not handed over at a quit (R-2)

        await scheduler.completeNext() // the take-over's resume, no app found: it waits for that check
        await arbiter.waitUntilIdle()
        #expect(mute.unmuteCount == 0)

        let made = scheduler.scheduledDelays.count, done = Locked(false)
        let again = Task {
            await arbiter.handleOutputGoneTakenBack()
            done.value = true
        }
        guard await endHold(after: made, expecting: outputGoneHold, done: done, scheduler: scheduler) else { return }
        await again.value
        await arbiter.waitUntilIdle()
        #expect(await player.pauseCallCount == 1)
        #expect(mute.unmuteCount == 0)
        #expect(await arbiter.mute.outlastsApps) // its pause kept, still tried
        #expect(states.value.last == .pausedByMonitor)
        #expect(holds.value.last == PauseHold(mute: .tap(whileQuiet: false), kept: true))
        #expect(await player.playCallCount == 0)
    }

    @Test("taken back while its real pause was pressed as the output went away, found paused (that pause took under its tap): taken over, not resumed meanwhile; that disconnect handled again ends it, the user's, never played on the next output (R-1 of 1.4.12's review)")
    func takenBackDuringOutputGoneCheckTook() async {
        let player = MockMusicPlayer(state: .paused)
        let mute = FakeMute(), scheduler = ManualDebounceScheduler(), holds = Locked<[PauseHold]>([])
        let arbiter = PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: scheduler,
                                      onStatusUpdate: { if case .pauseHold(let hold) = $0 { holds.append(hold) } },
                                      playerMute: mute)
        #expect(await arbiter.takeOverPause(pauseHold: PauseHold(mute: .tap(whileQuiet: false), outputGone: true)))
        #expect(await arbiter.pausedByUs)
        #expect(holds.value.last?.outputGone == true)
        await arbiter.handleOutputGoneTakenBack()
        await scheduler.completeNext() // the take-over's resume, called off
        await arbiter.waitUntilIdle()
        #expect(await !arbiter.pausedByUs)
        #expect(await player.playCallCount == 0)
        #expect(mute.muteCount == 0)
        #expect(holds.value.last?.outputGone == false)
    }

    @Test("taken back while its real pause was pressed as the output went away, muted as it was heard while it said it's paused: muted again; that disconnect handled again, judged by its sound, still heard, it stays muted, its pause kept (R-1 of 1.4.12's review)")
    func takenBackDuringQuietOutputGoneCheck() async {
        let player = MockMusicPlayer(state: .paused)
        let mute = FakeMute()
        let arbiter = PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: ManualDebounceScheduler(),
                                      hearsPlayer: { _ in .heard }, playerMute: mute)
        #expect(await arbiter.takeOverPause(pauseHold: PauseHold(mute: .tap(whileQuiet: true), outputGone: true)))
        #expect(mute.muteCount == 1)
        await arbiter.handleOutputGoneTakenBack()
        await arbiter.waitUntilIdle()
        #expect(mute.unmuteCount == 0)
        #expect(await arbiter.mute.outlastsApps)
        #expect(await player.playCallCount == 0)
    }

    @Test("stopped during an output-gone press its player took: handing its pause over, a page's own mute, the new monitoring's now, isn't told its pause is forgotten; stopped plainly, it is, so a mute the press made doesn't stay (R-4 of 1.4.12's review)",
          arguments: [false, true])
    func stoppedDuringOutputGonePress(handingOver: Bool) async {
        let inner = MockMusicPlayer(state: .playing)
        let page = MockMutingMusicPlayer(inner)
        let arbiter = PlaybackArbiter(player: page, configuration: .testing, debounceScheduler: ManualDebounceScheduler(),
                                      playerMute: FakeMute())
        #expect(await arbiter.takeOverPause(pauseHold: PauseHold(mute: .tap(whileQuiet: false), outputGone: true)))
        await inner.setBeforePause { await arbiter.shutdown(handingOver: handingOver) }
        await arbiter.handleOutputGoneTakenBack()
        #expect(await inner.pauseCallCount == 1)
        #expect(await inner.commandLog.contains("forgetPause") == !handingOver)
        #expect(await page.releasedMutes == 0) // no mute of its own lifted either way
    }

    @Test("taken back during an output-gone check but not running: nothing taken over, and nothing waits for that check")
    func takenBackDuringOutputGoneCheckNotRunning() async {
        let arbiter = PlaybackArbiter(player: MockMusicPlayer(state: .notRunning), configuration: .testing,
                                      debounceScheduler: ManualDebounceScheduler(), playerMute: FakeMute())
        #expect(await !arbiter.takeOverPause(pauseHold: PauseHold(mute: .tap(whileQuiet: true), outputGone: true)))
        #expect(await !arbiter.outputGoneTakenBack)
        #expect(await !arbiter.pauseHold.outputGone)
    }

    @Test("its real pause pressed as the output goes away: the app is told that check is under way from the press, and its end only with its answer (refused: kept), never as neither, so a take-back meanwhile presses it again (R-1 of 1.4.12's review)")
    func outputGoneCheckToldWithAnswer() async {
        let player = MockMusicPlayer(state: .playing, failPauseWith: MusicPlayerError.playerCommandFailed(.pressFailed))
        let clock = ManualClock(), mute = FakeMute(), scheduler = ManualDebounceScheduler(), holds = Locked<[PauseHold]>([])
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        let arbiter = PlaybackArbiter(player: player, configuration: configuration, debounceScheduler: scheduler,
                                      clock: { clock.now },
                                      onStatusUpdate: { if case .pauseHold(let hold) = $0 { holds.append(hold) } },
                                      playerMute: mute)
        #expect(await arbiter.takeOverPause(pauseHold: PauseHold(mute: .tap(whileQuiet: false)))) // muted in place of its pause
        let told = holds.value.count
        await disconnectThroughHold(arbiter, scheduler: scheduler)
        let during = Array(holds.value.dropFirst(told))
        #expect(during.first == PauseHold(mute: .tap(whileQuiet: false), outputGone: true))
        #expect(during.last == PauseHold(mute: .tap(whileQuiet: false), kept: true))
        #expect(!during.contains(PauseHold(mute: .tap(whileQuiet: false)))) // never as neither
    }

    @Test("its real pause pressed as the output goes away and taken: told as a check under way until its end is told, the player's own mute lifted meanwhile, never as a pause AutoHush holds with no check, which a quit would hand over (R1 of the 1.4.12 fixes' review)")
    func outputGoneCheckTookToldWithItsEnd() async {
        let page = MockMutingMusicPlayer(MockMusicPlayer(state: .playing))
        let scheduler = ManualDebounceScheduler(), told = Locked<[String]>([])
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        let arbiter = PlaybackArbiter(player: page, configuration: configuration, debounceScheduler: scheduler,
                                      onStatusUpdate: { told.append(Self.toldHold($0)) }, playerMute: FakeMute())
        await page.setWhileForgetting { told.append("forgetting") }
        #expect(await arbiter.takeOverPause(pauseHold: PauseHold(mute: .tap(whileQuiet: false)))) // muted in place of its pause
        told.value = []
        await disconnectThroughHold(arbiter, held: false, scheduler: scheduler) // its pause took
        Self.expectToldWithItsEnd(told.value)
    }

    @Test("taken back during an output-gone check, found paused: that disconnect handled again is told as a check under way until the pause's end is told, never as a pause AutoHush holds with no check (R2 of the 1.4.12 fixes' review)")
    func outputGoneTakenBackToldWithItsEnd() async {
        let page = MockMutingMusicPlayer(MockMusicPlayer(state: .paused))
        let told = Locked<[String]>([])
        let arbiter = PlaybackArbiter(player: page, configuration: .testing, debounceScheduler: ManualDebounceScheduler(),
                                      onStatusUpdate: { told.append(Self.toldHold($0)) }, playerMute: FakeMute())
        await page.setWhileForgetting { told.append("forgetting") }
        #expect(await arbiter.takeOverPause(pauseHold: PauseHold(outputGone: true)))
        told.value = ["checking"] // as told by the take-over
        await arbiter.handleOutputGoneTakenBack()
        await arbiter.waitUntilIdle()
        Self.expectToldWithItsEnd(told.value)
    }

    @Test("a check begun in the monitoring it was taken back from after the take-back read its hold: pressed again as it's handed over, so taken there, the pause found paused ends, the user's, never resumed (R4 of the 1.4.12 fixes' review)")
    func outputGoneWhileHandedOver() async {
        let player = MockMusicPlayer(state: .paused)
        let scheduler = ManualDebounceScheduler()
        let arbiter = PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: scheduler, playerMute: FakeMute())
        #expect(await arbiter.takeOverPause()) // found paused, its hold read before that check
        await arbiter.handleOutputGoneTakenBack() // nothing to do: not taken back during one
        #expect(await arbiter.pausedByUs)
        await arbiter.handleOutputGoneTakenBack(handedOver: true)
        await scheduler.completeNext() // the take-over's resume, called off
        await arbiter.waitUntilIdle()
        #expect(await !arbiter.pausedByUs)
        #expect(await player.playCallCount == 0)
    }

    @Test("taken back during an output-gone check, a call in that pause, handled again before the take-over's resume came: that resume is called off and the call forgotten, as at the disconnect; refused, it stays muted, its real pause not pressed again by that resume (mutation run of the 1.4.12 fixes)")
    func takenBackDuringOutputGoneCheckResumeCalledOff() async {
        let player = MockMusicPlayer(state: .playing, failPauseWith: MusicPlayerError.playerCommandFailed(.pressFailed))
        let clock = ManualClock(), mute = FakeMute(), scheduler = ManualDebounceScheduler()
        let arbiter = PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: scheduler,
                                      clock: { clock.now }, playerMute: mute)
        #expect(await arbiter.takeOverPause(pauseHold: PauseHold(mute: .tap(whileQuiet: false), call: true, outputGone: true)))
        #expect(await arbiter.pause.call)
        let made = scheduler.scheduledDelays.count, done = Locked(false) // the take-over's resume, pending
        let again = Task {
            await arbiter.handleOutputGoneTakenBack()
            done.value = true
        }
        guard await endHold(after: made, expecting: outputGoneHold, done: done, scheduler: scheduler) else { return }
        await again.value
        #expect(await !arbiter.pause.call)
        await scheduler.completeNext() // the take-over's resume, called off
        await arbiter.waitUntilIdle()
        #expect(await player.pauseCallCount == 1)
        #expect(mute.unmuteCount == 0)
        #expect(await arbiter.mute.outlastsApps)
    }

    @Test("taken back during an output-gone check, its pause over before that disconnect is handled again (forgotten as the Mac sleeps): nothing pressed, and the app told the check is over (mutation run of the 1.4.12 fixes)")
    func takenBackDuringOutputGoneCheckEndedFirst() async {
        let player = MockMusicPlayer(state: .paused), told = Locked<[Bool]>([])
        let arbiter = PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: ManualDebounceScheduler(),
                                      onStatusUpdate: { if case .pauseHold(let hold) = $0 { told.append(hold.outputGone) } },
                                      playerMute: FakeMute())
        #expect(await arbiter.takeOverPause(pauseHold: PauseHold(outputGone: true)))
        await arbiter.setAsleep(true) // its pause forgotten
        await arbiter.waitUntilIdle()
        #expect(await !arbiter.pausedByUs)
        #expect(told.value.last == true) // still waiting for that check
        await arbiter.handleOutputGoneTakenBack()
        #expect(told.value.last == false)
        #expect(await player.pauseCallCount == 0)
    }

    @Test("taken back during an output-gone check, or handed such a press, its mute kept in place of a kept pause through a sleep since (its real pause refused again): that disconnect handled again while the Mac sleeps presses and ends nothing, only lets the check go; awake, that mute is looked at again, its pause pressed then (R6 of the 1.4.12 fixes' review)",
          arguments: [false, true])
    func outputGoneTakenBackWhileAsleep(handedOver: Bool) async {
        let player = MockMusicPlayer(state: .playing, failPauseWith: MusicPlayerError.playerCommandFailed(.pressFailed))
        let mute = FakeMute(), scheduler = ManualDebounceScheduler(), told = Locked<[Bool]>([])
        let arbiter = PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: scheduler,
                                      onStatusUpdate: { if case .pauseHold(let hold) = $0 { told.append(hold.outputGone) } },
                                      playerMute: mute)
        #expect(await arbiter.takeOverPause(pauseHold: PauseHold(mute: .tap(whileQuiet: false), kept: true,
                                                                 outputGone: !handedOver)))
        await arbiter.setAsleep(true) // its real pause refused again: it stays muted (K1-2 of 11-11)
        #expect(await arbiter.keptMuteStands)
        #expect(await player.pauseCallCount == 1)
        await player.setFailPause(nil) // it would take now
        await arbiter.handleOutputGoneTakenBack(handedOver: handedOver)
        #expect(await player.pauseCallCount == 1) // nothing pressed while the Mac sleeps
        #expect(await arbiter.keptMuteStands)
        #expect(mute.unmuteCount == 0)
        #expect(await !arbiter.outputGoneTakenBack)
        #expect(told.value.last == false)

        await arbiter.setAsleep(false)
        await scheduler.completeNext() // the kept mute's look (the take-over's watch), awake
        await arbiter.waitUntilIdle()
        #expect(await player.quietPauses == 1) // pressed now, by a way that shows nothing
    }

    // MARK: - The same disconnect seen twice (R2-2 of 1.4.12's review)

    /// A player muted in place of its pause whose real pause is refused,
    /// with Pause on disconnect, its clock moved by hand.
    private func refusingMutedArbiter(_ player: MockMusicPlayer, clock: ManualClock, mute: FakeMute,
                                      scheduler: ManualDebounceScheduler,
                                      told: Locked<[Bool]> = Locked([])) -> PlaybackArbiter {
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        return PlaybackArbiter(player: player, configuration: configuration, debounceScheduler: scheduler,
                               clock: { clock.now },
                               onStatusUpdate: { if case .pauseHold(let hold) = $0 { told.append(hold.outputGone) } },
                               playerMute: mute)
    }

    /// Runs `handling` (another sign of a disconnect), expecting it to press
    /// nothing, so to hold nothing: one that presses anyway, refused, is
    /// held, which fails here, that hold ended, so nothing hangs.
    private func expectNotPressedAgain(_ handling: @escaping @Sendable () async -> Void, scheduler: ManualDebounceScheduler,
                                       sourceLocation: SourceLocation = #_sourceLocation) async {
        let made = scheduler.scheduledDelays.count, done = Locked(false)
        let task = Task {
            await handling()
            done.value = true
        }
        await TestWait.until(sourceLocation: sourceLocation) { done.value || scheduler.scheduledDelays.count > made }
        #expect(scheduler.scheduledDelays.count == made, "not pressed again, so nothing held", sourceLocation: sourceLocation)
        if !done.value { await scheduler.completeLast() }
        await task.value
    }

    @Test("taken back during an output-gone check, or handed such a press, that disconnect handled again (refused, its mute kept), then its own watcher's sign of the same disconnect within 2 s of that check's end: not pressed again, its mute still kept (R2-2 of 1.4.12's review)",
          arguments: [false, true])
    func sameDisconnectAfterReplayNotPressedAgain(handedOver: Bool) async {
        let player = MockMusicPlayer(state: .playing, failPauseWith: MusicPlayerError.playerCommandFailed(.pressFailed))
        let clock = ManualClock(), mute = FakeMute(), scheduler = ManualDebounceScheduler()
        let arbiter = refusingMutedArbiter(player, clock: clock, mute: mute, scheduler: scheduler)
        #expect(await arbiter.takeOverPause(pauseHold: PauseHold(mute: .tap(whileQuiet: false), outputGone: !handedOver)))
        let made = scheduler.scheduledDelays.count, done = Locked(false)
        let replay = Task {
            await arbiter.handleOutputGoneTakenBack(handedOver: handedOver)
            done.value = true
        }
        guard await endHold(after: made, expecting: outputGoneHold, done: done, scheduler: scheduler) else { return }
        await replay.value
        #expect(await arbiter.mute.outlastsApps) // refused: its pause kept
        #expect(await player.pauseCallCount == 1)

        clock.advance(by: 1)
        await expectNotPressedAgain({ await arbiter.handleOutputDisconnected() }, scheduler: scheduler)
        #expect(await player.pauseCallCount == 1)
        #expect(mute.unmuteCount == 0)
        #expect(await arbiter.mute.outlastsApps)
        #expect(await arbiter.pausedByUs)
    }

    @Test("taken back during an output-gone check, or handed such a press, its own watcher's sign of that disconnect first (refused, its mute kept), then that disconnect handled again within 2 s of that check's end: not pressed again, the check let go of, its mute still kept (R2-2 of 1.4.12's review)",
          arguments: [false, true])
    func replayAfterSameDisconnectNotPressedAgain(handedOver: Bool) async {
        let player = MockMusicPlayer(state: .playing, failPauseWith: MusicPlayerError.playerCommandFailed(.pressFailed))
        let clock = ManualClock(), mute = FakeMute(), scheduler = ManualDebounceScheduler(), told = Locked<[Bool]>([])
        let arbiter = refusingMutedArbiter(player, clock: clock, mute: mute, scheduler: scheduler, told: told)
        #expect(await arbiter.takeOverPause(pauseHold: PauseHold(mute: .tap(whileQuiet: false), outputGone: !handedOver)))
        await disconnectThroughHold(arbiter, scheduler: scheduler) // refused: its pause kept
        #expect(await arbiter.mute.outlastsApps)
        #expect(await player.pauseCallCount == 1)
        #expect(told.value.last == !handedOver) // its take-back's check still told as under way

        clock.advance(by: 1)
        await expectNotPressedAgain({ await arbiter.handleOutputGoneTakenBack(handedOver: handedOver) },
                                    scheduler: scheduler)
        #expect(await player.pauseCallCount == 1)
        #expect(await !arbiter.outputGoneTakenBack)
        #expect(await !arbiter.pauseHold.outputGone)
        #expect(told.value.last == false) // told as no check under way
        #expect(mute.unmuteCount == 0)
        #expect(await arbiter.mute.outlastsApps)
    }

    @Test("a sign of the output going away 2 s or more after the last output-gone check's end is a new disconnect: pressed again; sooner, it isn't (R2-2 of 1.4.12's review)")
    func newDisconnectAfterSameDisconnectWindow() async {
        let player = MockMusicPlayer(state: .playing, failPauseWith: MusicPlayerError.playerCommandFailed(.pressFailed))
        let clock = ManualClock(), mute = FakeMute(), scheduler = ManualDebounceScheduler()
        let arbiter = refusingMutedArbiter(player, clock: clock, mute: mute, scheduler: scheduler)
        #expect(await arbiter.takeOverPause(pauseHold: PauseHold(mute: .tap(whileQuiet: false))))
        await disconnectThroughHold(arbiter, scheduler: scheduler) // refused: its pause kept
        #expect(await player.pauseCallCount == 1)

        clock.advance(by: CoreAudioOutputDisconnectWatcher.sameDisconnect - 0.5)
        await expectNotPressedAgain({ await arbiter.handleOutputDisconnected() }, scheduler: scheduler)
        #expect(await player.pauseCallCount == 1)

        clock.advance(by: 0.5) // 2 s from that check's end
        await disconnectThroughHold(arbiter, scheduler: scheduler) // pressed, refused again: held
        #expect(await player.pauseCallCount == 2)
        #expect(await arbiter.mute.outlastsApps)
    }

    @Test("the clock set back after an output-gone check's end (a time sync): a sign of the output going away more than 2 s before it is a new disconnect, pressed again; within 2 s it still isn't (F3 of the race fixes' review)")
    func newDisconnectAfterClockSetBack() async {
        let player = MockMusicPlayer(state: .playing, failPauseWith: MusicPlayerError.playerCommandFailed(.pressFailed))
        let clock = ManualClock(), mute = FakeMute(), scheduler = ManualDebounceScheduler()
        let arbiter = refusingMutedArbiter(player, clock: clock, mute: mute, scheduler: scheduler)
        #expect(await arbiter.takeOverPause(pauseHold: PauseHold(mute: .tap(whileQuiet: false))))
        await disconnectThroughHold(arbiter, scheduler: scheduler) // refused: its pause kept
        #expect(await player.pauseCallCount == 1)

        clock.advance(by: -1)
        await expectNotPressedAgain({ await arbiter.handleOutputDisconnected() }, scheduler: scheduler)
        #expect(await player.pauseCallCount == 1)

        clock.advance(by: -60)
        await disconnectThroughHold(arbiter, scheduler: scheduler) // pressed, refused again: held
        #expect(await player.pauseCallCount == 2)
        #expect(await arbiter.mute.outlastsApps)
    }

    @Test("a sign of the output going away within 2 s of an output-gone check's end, for another mute (Unmute, then a new app's refused pause muting it again): pressed (R2-2 of 1.4.12's review)")
    func disconnectOfAnotherMuteWithinWindowPressed() async {
        let player = MockMusicPlayer(state: .playing, failPauseWith: MusicPlayerError.playerCommandFailed(.pressFailed))
        let clock = ManualClock(), mute = FakeMute(), scheduler = ManualDebounceScheduler()
        let arbiter = refusingMutedArbiter(player, clock: clock, mute: mute, scheduler: scheduler)
        #expect(await arbiter.takeOverPause(pauseHold: PauseHold(mute: .tap(whileQuiet: false))))
        await disconnectThroughHold(arbiter, scheduler: scheduler) // refused: its pause kept
        let checked = await arbiter.mute.generation
        await arbiter.unmuteInstead()
        await arbiter.sourceChanged("org.example.viewer", playing: true) // refused: muted again
        #expect(mute.muteCount == 2)
        #expect(await arbiter.mutedInstead)
        #expect(await arbiter.mute.generation != checked)
        let pressed = await player.pauseCallCount

        await disconnectThroughHold(arbiter, scheduler: scheduler) // pressed, refused: held
        #expect(await player.pauseCallCount == pressed + 1)
        #expect(await arbiter.mute.outlastsApps)
    }

    @Test("taken back during an output-gone check, AntiDot mode turned on while its tap is made and its real pause refused: nothing taken over, and the app told no check waits (mutation run of the 1.4.12 fixes)")
    func takenBackDuringOutputGoneCheckAntiDotRefused() async {
        let player = MockMusicPlayer(state: .playing, failPauseWith: MusicPlayerError.playerCommandFailed(.pressIgnored))
        let mute = FakeMute(), tapsAllowed = Locked(true), told = Locked<[Bool]>([])
        let arbiter = PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: ManualDebounceScheduler(),
                                      onStatusUpdate: { if case .pauseHold(let hold) = $0 { told.append(hold.outputGone) } },
                                      playerMute: mute, tapsAllowed: { tapsAllowed.value })
        mute.whileMuting = { [arbiter] in
            tapsAllowed.value = false
            await arbiter.setTapsAllowed(false)
        }
        #expect(await !arbiter.takeOverPause(pauseHold: PauseHold(mute: .tap(whileQuiet: false), outputGone: true)))
        #expect(told.value.contains(true)) // told while its pause was held
        #expect(told.value.last == false)
        #expect(await !arbiter.outputGoneTakenBack)
    }

    @Test("taken back during an output-gone check, that disconnect handled again presses its pause only once the monitoring it was taken from, stopped, has ended its press, which that stop doesn't cut short; refused, it's held from its own press: two toggles both read as playing would play it on the next output (R5 of the 1.4.12 fixes' review)")
    func outputGoneTakenBackWaitsForEarlierPress() async {
        let player = MockMusicPlayer(state: .playing, failPauseWith: MusicPlayerError.playerCommandFailed(.pressFailed))
        let clock = ManualClock(), scheduler = ManualDebounceScheduler(), presses = OutputGonePresses()
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        let earlier = PlaybackArbiter(player: player, configuration: configuration, debounceScheduler: ManualDebounceScheduler(),
                                      clock: { clock.now }, playerMute: FakeMute(), outputGonePresses: presses)
        #expect(await earlier.takeOverPause(pauseHold: PauseHold(mute: .tap(whileQuiet: false)))) // muted in place of its pause
        let first = Gate(), calls = Locked(0), overlapped = Locked(false), cancelled = Locked(false)
        await player.setBeforePause {
            guard calls.withLock({ $0 += 1; return $0 }) == 1 else {
                overlapped.value = await first.waiting > 0
                return
            }
            await first.waitThroughCancel() // a press that goes on though its task is cancelled (AppleScript)
            cancelled.value = Task.isCancelled // its check's waits would end at once
        }
        let disconnect = Task { await earlier.handleOutputDisconnected() }
        await TestWait.until { await first.waiting == 1 }
        // Taken back: the new monitoring takes the pause over, then the one it was taken
        // from stops, the task of its press cancelled, as its forwarder is.
        let mute = FakeMute()
        let taking = PlaybackArbiter(player: player, configuration: configuration, debounceScheduler: scheduler,
                                     clock: { clock.now }, playerMute: mute, outputGonePresses: presses)
        #expect(await taking.takeOverPause(pauseHold: PauseHold(mute: .tap(whileQuiet: false), outputGone: true)))
        disconnect.cancel()
        await earlier.shutdown()
        let made = scheduler.scheduledDelays.count, done = Locked(false)
        let again = Task {
            await taking.handleOutputGoneTakenBack()
            done.value = true
        }
        await TestWait.until {
            let asked = await presses.asked
            return asked == 2 || calls.value == 2
        }
        #expect(calls.value == 1) // its turn waits for the earlier press
        clock.advance(by: 1) // that press takes a second more
        await first.open() // refused
        guard await endHold(after: made, expecting: outputGoneHold, done: done, scheduler: scheduler) else { return }
        await again.value
        await disconnect.value
        #expect(await player.pauseCallCount == 2)
        #expect(!overlapped.value)
        #expect(!cancelled.value)
        #expect(mute.unmuteCount == 0)
        #expect(await taking.mute.outlastsApps) // its pause kept, still tried
        #expect(await player.playCallCount == 0)
    }

    /// What the app was told of how the pause is held: "checking" or "not
    /// checking" (`PauseHold.outputGone`), "holds" or "free" (`.holdsPause`).
    private static func toldHold(_ update: MonitoringStatusUpdate) -> String {
        switch update {
        case .pauseHold(let hold): hold.outputGone ? "checking" : "not checking"
        case .holdsPause(let holds): holds ? "holds" : "free"
        default: "other"
        }
    }

    /// From an output-gone check on, the app is told it's under way until
    /// the pause's end ("free"), the player's own mute lifted before, and
    /// only then that it's over.
    private static func expectToldWithItsEnd(_ told: [String], sourceLocation: SourceLocation = #_sourceLocation) {
        let told = told.filter { $0 != "other" }
        guard let end = told.firstIndex(of: "free") else {
            Issue.record("its end told: \(told)", sourceLocation: sourceLocation)
            return
        }
        #expect(told.first == "checking", "\(told)", sourceLocation: sourceLocation)
        #expect(!told[..<end].contains("not checking"), "never as held with no check: \(told)", sourceLocation: sourceLocation)
        #expect(told[..<end].contains("forgetting"), "\(told)", sourceLocation: sourceLocation)
        #expect(told.last == "not checking", "\(told)", sourceLocation: sourceLocation)
    }
}
