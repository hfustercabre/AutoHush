import Foundation
import Testing
@testable import AutoHushKit
import AutoHushTestSupport

extension PlaybackArbiterTests {
    // MARK: - Filtering: excluded sources must not trigger pause

    @Test("the player's own audio and system audio daemons never pause it", arguments: [
        TestPlayer.bundleID,
        "com.apple.coreaudiod",
        "com.apple.audio.SandboxHelper",
        "com.apple.audio.UISoundsServer",
    ])
    func ignoresOwnAndSystemAudio(sourceID: String) async {
        let player = MockMusicPlayer()
        let arbiter = makeArbiter(player: player)

        await arbiter.sourceChanged(sourceID, playing: true)

        #expect(await player.pauseCallCount == 0)
    }

    // MARK: - Pause behaviour

    /// Any other app alike: which apps count is AppConfiguration's (`isMediaSource`).
    @Test("pauses the player when another app starts playing", arguments: [
        "org.example.viewer",
        "com.example.somerandomplayer", // an app AutoHush knows nothing about
    ])
    func pausesForAnotherApp(sourceID: String) async {
        let player = MockMusicPlayer()
        let arbiter = makeArbiter(player: player)

        await arbiter.sourceChanged(sourceID, playing: true)

        #expect(await player.pauseCallCount == 1)
        #expect(await player.state == .paused)
    }

    @Test("does not pause the player when it is already paused")
    func doesNotPauseAlreadyPaused() async {
        let player = MockMusicPlayer(state: .paused)
        let arbiter = makeArbiter(player: player)

        await arbiter.sourceChanged("org.example.viewer", playing: true)

        #expect(await player.pauseCallCount == 0)
    }

    @Test("a player heard while it says it's paused (a web app's ad) is muted, and played again when the other app stops")
    func mutesPlayerHeardWhilePaused() async {
        let player = MockMusicPlayer.webPage(state: .paused)
        await player.setPlaysAnyway(true)
        let arbiter = PlaybackArbiter(player: MockMutingMusicPlayer(player), configuration: .testing,
                                      debounceScheduler: ManualDebounceScheduler())

        await arbiter.sourceChanged("org.example.viewer", playing: true)
        #expect(await player.commandLog == ["mute"])
        #expect(await player.pauseCallCount == 0)

        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await TestWait.until { await player.playCallCount == 1 }
        await arbiter.waitUntilIdle()
        #expect(await player.commandLog == ["mute", "play"])
    }

    @Test("a page muted as it plays an ad, heard through its mute as the apps play: still AutoHush's pause, played (unmuted) once they stop (P1 of 11-27)")
    func adMuteHeardThrough() async {
        let player = MockMusicPlayer.webPage(state: .paused)
        await player.setPlaysAnyway(true)
        let arbiter = PlaybackArbiter(player: MockMutingMusicPlayer(player), configuration: .testing,
                                      debounceScheduler: ManualDebounceScheduler(), inputToPlayer: { _ in false })
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        #expect(await player.commandLog == ["mute"])
        await arbiter.handlePlayerHeard() // the monitor hears it through its mute
        #expect(await arbiter.pausedByUs)

        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await TestWait.until { await player.playCallCount == 1 }
        await arbiter.waitUntilIdle()
        #expect(await player.commandLog == ["mute", "play"])
    }

    @Test("a player muted as it says it's paused, after an earlier pause the user ended, is judged as with no pause before, its mute the pause: heard through it, it's left to it (P1 of 11-27)")
    func mutedWhilePlayingAnywayForgetsEarlierPause() async {
        let player = MockMusicPlayer(), clock = ManualClock(), published = LastPublished()
        let userPlayed = Locked(false), hearing = Hearing(.heard), scheduler = ManualDebounceScheduler()
        let arbiter = PlaybackArbiter(player: MockMutingMusicPlayer(player), configuration: .testing, debounceScheduler: scheduler,
                                      clock: { clock.now }, onStatusUpdate: statuses(playback: { published.set($0) }),
                                      hearsPlayer: { await hearing.answer(since: $0) },
                                      inputToPlayer: { _ in userPlayed.value }, playerMute: FakePlayerMute())
        // AutoHush's pause for Viewer, silent at its first look, then played
        // by the user while Viewer plays: last heard.
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await TestWait.until { await player.pauseCallCount == 1 }
        await arbiter.waitUntilIdle()
        hearing.now = .silent
        await firstLook(scheduler, arbiter, clock: clock)
        userPlayed.value = true
        hearing.now = .heard
        await arbiter.handlePlayerHeard()
        #expect(published.state == .musicPlaying)
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await arbiter.waitUntilIdle()

        // Much later, Movies starts while the player says it's paused yet is heard: muted.
        clock.advance(by: 60)
        await player.overrideState(.paused)
        await player.setPlaysAnyway(true)
        await arbiter.sourceChanged("com.example.movies", playing: true)
        #expect(await player.commandLog.last == "mute")
        #expect(await arbiter.pausedByUs)

        // Heard through its own mute: left to it, still AutoHush's pause,
        // not the user's (P1 of 11-27: taken for theirs, it stayed muted).
        clock.advance(by: 1)
        await arbiter.handlePlayerHeard()
        #expect(await arbiter.pausedByUs)
        #expect(published.state == .pausedByMonitor)
    }

    @Test("a paused player that is silent is left alone, and not played afterwards")
    func leavesSilentPausedPlayer() async {
        let player = MockMusicPlayer(state: .paused)
        let arbiter = PlaybackArbiter(player: MockMutingMusicPlayer(player), configuration: .testing,
                                      debounceScheduler: ManualDebounceScheduler())

        await arbiter.sourceChanged("org.example.viewer", playing: true)
        #expect(await player.muteIfPlayingAnywayCount == 1)
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await arbiter.waitUntilIdle()
        #expect(await player.commandLog.isEmpty)
    }

    @Test("a player that isn't playing on this Mac isn't asked to mute, nor one that can't mute")
    func doesNotMuteRemotePlayer() async {
        let player = MockMusicPlayer(state: .paused)
        await player.setPlaysAnyway(true)
        let plain = makeArbiter(player: player)
        await plain.sourceChanged("org.example.viewer", playing: true)
        #expect(await player.muteIfPlayingAnywayCount == 0)

        let arbiter = PlaybackArbiter(player: MockMutingMusicPlayer(player), configuration: .testing,
                                      debounceScheduler: ManualDebounceScheduler())
        await arbiter.handleLocalPlaybackChange(false)

        await arbiter.sourceChanged("org.example.viewer", playing: true)
        #expect(await player.muteIfPlayingAnywayCount == 0)
        #expect(await player.commandLog.isEmpty)
    }

    @Test("a muting player that doesn't answer, or isn't running, is never asked to mute", arguments: [PlayerState.unknown, .notRunning])
    func doesNotMuteWithoutPausedState(_ found: PlayerState) async {
        let player = MockMusicPlayer(state: found == .unknown ? .paused : found)
        await player.setPlaysAnyway(true) // heard: asked, it would mute
        if found == .unknown { await player.setUnansweredStateQueries(1) }
        let arbiter = PlaybackArbiter(player: MockMutingMusicPlayer(player), configuration: .testing,
                                      debounceScheduler: ManualDebounceScheduler())

        await arbiter.sourceChanged("org.example.viewer", playing: true)

        #expect(await player.muteIfPlayingAnywayCount == 0)
        #expect(await player.commandLog.isEmpty)
    }

    @Test("does not issue duplicate pause calls for repeated start events from the same source")
    func doesNotDuplicatePauseCalls() async {
        let player = MockMusicPlayer()
        let arbiter = makeArbiter(player: player)

        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await arbiter.sourceChanged("org.example.viewer", playing: true)

        #expect(await player.pauseCallCount == 1)
    }

    @Test("a pause that throws is a failed press, unless the player's controls are still being learned (a web app)",
          arguments: [false, true])
    func pauseErrorIsTolerated(stillLearning: Bool) async {
        let player = MockMusicPlayer(failPauseWith: stillLearning ? MusicPlayerError.stillLearning : StubError.failed)
        let states = Locked<[PlaybackState]>([])
        let failures = Locked<[MusicPlayerError?]>([])
        let arbiter = PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: ManualDebounceScheduler(),
                                      onStatusUpdate: statuses(playback: { states.append($0) }, pauseFailure: { failures.append($0) }))

        await arbiter.sourceChanged("org.example.viewer", playing: true)

        #expect(await player.pauseCallCount == 1)
        if stillLearning {
            #expect(failures.value.isEmpty)
            #expect(!states.value.contains(.pauseFailed))
        } else {
            #expect(failures.value == [.playerCommandFailed(.pressFailed)]) // an error of no kind AutoHush knows
            #expect(states.value.last == .pauseFailed)
        }
    }

    @Test("a pause that fails while another app plays says why, until the app stops")
    func failedPauseReported() async {
        let player = MockMusicPlayer(failPauseWith: MusicPlayerError.playerCommandFailed(.buttonDisabled))
        let states = Locked<[PlaybackState]>([])
        let failures = Locked<[MusicPlayerError?]>([])
        let arbiter = PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: ManualDebounceScheduler(),
                                      onStatusUpdate: statuses(playback: { states.append($0) }, pauseFailure: { failures.append($0) }))

        await arbiter.sourceChanged("org.example.viewer", playing: true)
        #expect(states.value.last == .pauseFailed)
        #expect(failures.value == [.playerCommandFailed(.buttonDisabled)])

        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await TestWait.until { states.value.last == .musicPlaying }
        #expect(failures.value == [.playerCommandFailed(.buttonDisabled), nil])
    }

    @Test("a pause that fails after the last app stopped during it says nothing, nor is it muted: there's nothing to pause for any more")
    func failedPauseAfterLastAppStopped() async {
        let player = MockMusicPlayer(failPauseWith: MusicPlayerError.playerCommandFailed(.buttonDisabled))
        await player.setVolumeLevel(60)
        let failures = Locked<[MusicPlayerError?]>([])
        let mute = FakePlayerMute()
        let arbiter = PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: ManualDebounceScheduler(),
                                      fadeSleep: { _ in }, onStatusUpdate: statuses(pauseFailure: { failures.append($0) }),
                                      playerMute: mute)
        await player.setBeforeStateAnswer { [arbiter, player] in
            // The fade-out's check, after the arbiter's: the app stops just before the press.
            guard await player.stateQueryCount == 2 else { return }
            await arbiter.handleSourceChange(sourceID: "org.example.viewer", isPlaying: false)
        }

        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await arbiter.waitUntilIdle()

        #expect(await player.pauseCallCount == 1)
        #expect(failures.value.isEmpty)
        #expect(mute.muteCount == 0)
        #expect(await player.volumeLevel == 60) // its volume set back, no mute to wait for (K1-3 of 11-11)
    }

    @Test("a web app whose controls are still learned, its pause refused after the fade-out, plays on at its volume, not faded down (K1-3 of 11-11)")
    func stillLearningKeepsVolume() async {
        let player = MockMusicPlayer(failPauseWith: MusicPlayerError.stillLearning)
        await player.setVolumeLevel(60)
        let mute = FakePlayerMute()
        let arbiter = PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: ManualDebounceScheduler(),
                                      fadeSleep: { _ in }, playerMute: mute)
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await arbiter.waitUntilIdle()
        #expect(mute.muteCount == 0)
        #expect(await player.volumeLevel == 60)
    }

    @Test("Try Again after a failed pause pauses once more while the app plays; nothing to try once none plays or nothing failed")
    func retryPause() async {
        let player = MockMusicPlayer(failPauseWith: MusicPlayerError.playerCommandFailed(.pressFailed))
        let failures = Locked<[MusicPlayerError?]>([])
        let arbiter = PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: ManualDebounceScheduler(),
                                      onStatusUpdate: statuses(pauseFailure: { failures.append($0) }))

        await arbiter.sourceChanged("org.example.viewer", playing: true)
        #expect(await player.pauseCallCount == 1)
        await arbiter.retryPause() // it fails again: still said
        await arbiter.waitUntilIdle()
        #expect(await player.pauseCallCount == 2)
        #expect(failures.value == [.playerCommandFailed(.pressFailed)])
        await player.setFailPause(nil)
        await arbiter.retryPause() // it works now
        await arbiter.waitUntilIdle()
        #expect(await player.pauseCallCount == 3)
        #expect(failures.value == [.playerCommandFailed(.pressFailed), nil])
        await arbiter.retryPause() // nothing failed
        await arbiter.waitUntilIdle()
        #expect(await player.pauseCallCount == 3)
    }

    @Test("a failed pause that couldn't be muted is over once a later one is muted in its place (Try Again with AntiDot off): nothing failed is said any more")
    func failedPauseOverOnceMuted() async {
        let player = MockMusicPlayer(failPauseWith: MusicPlayerError.playerCommandFailed(.pressFailed))
        let failures = Locked<[MusicPlayerError?]>([]), states = Locked<[PlaybackState]>([])
        let antiDot = Locked(true)
        let mute = FakePlayerMute(allowed: { !antiDot.value })
        let arbiter = PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: ManualDebounceScheduler(),
                                      onStatusUpdate: statuses(playback: { states.append($0) }, pauseFailure: { failures.append($0) }),
                                      playerMute: mute)

        await arbiter.sourceChanged("org.example.viewer", playing: true) // refused, and no mute in AntiDot mode
        await arbiter.waitUntilIdle()
        #expect(failures.value == [.playerCommandFailed(.pressFailed)])
        antiDot.value = false
        await arbiter.retryPause() // refused again, muted in its place
        await arbiter.waitUntilIdle()
        #expect(mute.muteCount == 2)
        #expect(states.value.last == .pausedByMonitor)
        #expect(failures.value == [.playerCommandFailed(.pressFailed), nil])
    }

    @Test("Try Again calls off a look still pending (a silent player's next one): its pause is the one tried, not one more after it")
    func retryPauseCallsOffPendingLook() async {
        let player = MockMusicPlayer(failPauseWith: MusicPlayerError.playerCommandFailed(.pressFailed))
        let hearing = Hearing(.heard), scheduler = ManualDebounceScheduler()
        let arbiter = PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: scheduler,
                                      onStatusUpdate: statuses(), hearsPlayer: { await hearing.answer(since: $0) })

        await arbiter.sourceChanged("org.example.viewer", playing: true) // heard: the pause fails
        await arbiter.waitUntilIdle()
        #expect(await player.pauseCallCount == 1)
        hearing.now = .silent
        await arbiter.sourceChanged("com.apple.Safari", playing: true) // not heard: looked at again later
        await arbiter.waitUntilIdle()
        #expect(await player.pauseCallCount == 1)
        #expect(scheduler.scheduledDelays.last == PlaybackArbiter.silentRecheckInterval)
        hearing.now = .heard
        await arbiter.retryPause() // tried at once, and fails again
        await arbiter.waitUntilIdle()
        #expect(await player.pauseCallCount == 2)
        for _ in scheduler.scheduledDelays { await scheduler.completeNext() } // the look that was pending
        await arbiter.waitUntilIdle()
        #expect(await player.pauseCallCount == 2)
    }

    /// What ends a failed pause, for `failedPauseOver`.
    enum FailedPauseEnd: CaseIterable {
        case laterPauseWorks, userPauses, playsElsewhere, autoPauseOff, macSleeps
    }

    @Test("a failed pause is over once a later one works, the user pauses the music, it plays on another device, Auto-Pause goes off or the Mac sleeps",
          arguments: FailedPauseEnd.allCases)
    func failedPauseOver(end: FailedPauseEnd) async {
        let player = MockMusicPlayer(failPauseWith: MusicPlayerError.playerCommandFailed(.pressFailed))
        let failures = Locked<[MusicPlayerError?]>([])
        let arbiter = PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: ManualDebounceScheduler(),
                                      onStatusUpdate: statuses(pauseFailure: { failures.append($0) }))

        await arbiter.sourceChanged("org.example.viewer", playing: true)
        switch end {
        case .laterPauseWorks:
            await player.setFailPause(nil)
            await arbiter.sourceChanged("com.apple.Safari", playing: true) // a second app: this pause works
            #expect(await player.pauseCallCount == 2)
        case .userPauses: await arbiter.handlePlayerStateChange(.paused)
        case .playsElsewhere: await arbiter.handleLocalPlaybackChange(false)
        case .autoPauseOff: await arbiter.setAutoPauseEnabled(false)
        case .macSleeps: await arbiter.setAsleep(true)
        }
        #expect(failures.value == [.playerCommandFailed(.pressFailed), nil])
    }
}
