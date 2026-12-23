import Foundation
import Testing
@testable import AutoHushKit
import AutoHushTestSupport

extension PlaybackArbiterTests {
    @Test("a mute made just as the other app stops is lifted at once, not left with nothing to lift it")
    func muteAsAppsStopLifted() async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler()
        let arbiter = await pausedForAnotherApp(player, clock: clock, mute: mute, published: published, scheduler: scheduler)
        await player.setState(.playing) // its pause didn't take
        // The app stops while the tap is made, and its resume runs then (it plays: nothing to resume).
        mute.whileMuting = {
            await arbiter.sourceChanged("org.example.viewer", playing: false)
            if let resume = await arbiter.pendingResumeTask { await resume.value }
        }
        await firstLook(scheduler, arbiter, clock: clock)
        #expect(mute.muteCount == 1)
        await TestWait.until { mute.unmuteCount == 1 }
        await arbiter.waitUntilIdle()
        #expect(published.state == .musicPlaying)
    }

    @Test("a player the user stops or quits while its mute is made is theirs: the mute is lifted, not held as AutoHush's pause, and their play is heard, not muted then paused (engine-5)",
          arguments: [PlayerState.stopped, .notRunning])
    func stoppedWhileMutingTheirs(_ stopped: PlayerState) async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), mutedInstead = Locked<[Bool]>([])
        let arbiter = await pausedForAnotherApp(player, clock: clock, mute: mute, published: published,
                                                mutedInstead: mutedInstead, scheduler: scheduler)
        await player.setState(.playing) // its pause didn't take
        // The user stops or quits it while its tap is made.
        mute.whileMuting = {
            await player.setState(stopped)
            await arbiter.handlePlayerStateChange(stopped)
        }
        await firstLook(scheduler, arbiter, clock: clock)
        #expect(mute.muteCount == 1)
        #expect(mute.unmuteCount == 1)
        #expect(await arbiter.pausedByUs == false)
        #expect(await arbiter.pause.leftToUser)
        #expect(mutedInstead.value.isEmpty) // never said Muted
        #expect(published.state == .musicIdle)

        mute.whileMuting = nil
        await player.setState(.playing) // their play
        await arbiter.handlePlayerStateChange(.playing)
        await nextLook(scheduler, arbiter, clock: clock)
        #expect(await player.pauseCallCount == 1) // heard: not muted, then paused
        #expect(mute.muteCount == 1)
    }

    @Test("the other app stops while the mute is made, the pause kept (Resume playback off): paused for real, then unmuted, never heard (an end of the pause that isn't the user's still holds it)")
    func keptWhileMutingPausedForReal() async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler()
        var configuration = AppConfiguration.testing
        configuration.resumesPlayback = false
        let arbiter = await pausedForAnotherApp(player, clock: clock, mute: mute, published: published,
                                                configuration: configuration, scheduler: scheduler)
        await player.setState(.playing) // its pause didn't take
        mute.whileMuting = {
            await arbiter.sourceChanged("org.example.viewer", playing: false)
            if let resume = await arbiter.pendingResumeTask { await resume.value }
        }
        await firstLook(scheduler, arbiter, clock: clock)
        await TestWait.until { mute.unmuteCount == 1 }
        await arbiter.waitUntilIdle()
        #expect(await player.pauseCallCount == 2) // paused for real
        #expect(await player.state == .paused)
        #expect(await player.playCallCount == 0)
    }

    @Test("a mute made just as Auto-Pause is turned off is lifted at once")
    func muteAsAutoPauseOffLifted() async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler()
        let arbiter = await pausedForAnotherApp(player, clock: clock, mute: mute, published: published, scheduler: scheduler)
        await player.setState(.playing) // its pause didn't take
        mute.whileMuting = {
            await arbiter.setAutoPauseEnabled(false)
            if let resume = await arbiter.pendingResumeTask { await resume.value }
        }
        await firstLook(scheduler, arbiter, clock: clock)
        await TestWait.until { mute.unmuteCount == 1 }
    }

    @Test("a mute made just as the Mac falls asleep is lifted at once: no pause is held while it sleeps")
    func muteAsMacSleepsLifted() async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), mutedInstead = Locked<[Bool]>([])
        let arbiter = await pausedForAnotherApp(player, clock: clock, mute: mute, published: published,
                                         mutedInstead: mutedInstead, scheduler: scheduler)
        await player.setState(.playing) // its pause didn't take
        mute.whileMuting = { await arbiter.setAsleep(true) }
        await firstLook(scheduler, arbiter, clock: clock)
        #expect(mute.unmuteCount == 1)
        #expect(mutedInstead.value.isEmpty) // never said Muted
        #expect(await arbiter.pausedByUs == false)
    }

    @Test("a mute made just as AntiDot mode is turned on is lifted at once, the player paused for real: no tap stays in AntiDot mode")
    func muteAsAntiDotOnLifted() async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), taps = Locked(true)
        let arbiter = await pausedForAnotherApp(player, clock: clock, mute: mute, published: published, tapsAllowed: taps,
                                         scheduler: scheduler)
        await player.setState(.playing) // its pause didn't take
        // As the pipeline does: the flag first, then the arbiter told.
        mute.whileMuting = {
            taps.value = false
            await arbiter.setTapsAllowed(false)
        }
        await firstLook(scheduler, arbiter, clock: clock)
        #expect(mute.muteCount == 1)
        #expect(mute.unmuteCount == 1)
        #expect(await player.pauseCallCount == 2) // paused for real
        #expect(await arbiter.mutedInstead == false)
        #expect(published.state == .pausedByMonitor) // still AutoHush's pause
        #expect(scheduler.scheduledDelays.last != PlaybackArbiter.silentRecheckInterval) // not watched in AntiDot mode
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await TestWait.until { await player.playCallCount == 1 }
    }

    @Test("a mute made just as AntiDot mode is turned on and the other app stops: paused for real, unmuted, then resumed")
    func muteAsAntiDotOnAndAppsStopResumed() async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), taps = Locked(true)
        let arbiter = await pausedForAnotherApp(player, clock: clock, mute: mute, published: published, tapsAllowed: taps,
                                         scheduler: scheduler)
        await player.setState(.playing) // its pause didn't take
        mute.whileMuting = {
            taps.value = false
            await arbiter.setTapsAllowed(false)
            await arbiter.sourceChanged("org.example.viewer", playing: false)
            if let resume = await arbiter.pendingResumeTask { await resume.value }
        }
        await firstLook(scheduler, arbiter, clock: clock)
        #expect(mute.unmuteCount == 1)
        await TestWait.until { await player.playCallCount == 1 }
        await arbiter.waitUntilIdle()
        #expect(published.state == .musicPlaying)
        #expect(await arbiter.pause.hearing == .silent) // paused for real, silent (the resume's `pausedUnheard`)
    }

    @Test("muted, a relaunched player whose new process can't be muted plays on, its pause failed")
    func relaunchUnmutable() async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler()
        let arbiter = await mutedForAnotherApp(player, clock: clock, mute: mute, published: published, scheduler: scheduler)
        mute.relaunchMuted = false
        await nextLook(scheduler, arbiter, clock: clock)
        #expect(published.state == .pauseFailed)
        #expect(await player.pauseCallCount == 1) // not pressed
    }

    @Test("muted, a look whose measure ends after the monitoring stopped presses nothing")
    func mutedLookAfterShutdown() async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let hearing = Hearing(.heard), scheduler = ManualDebounceScheduler()
        let arbiter = await mutedForAnotherApp(player, clock: clock, hearing: hearing, mute: mute, published: published, scheduler: scheduler)
        hearing.beforeAnswer = { await arbiter.shutdown() }
        await nextLook(scheduler, arbiter, clock: clock)
        #expect(await player.pauseCallCount == 1)
        #expect(mute.unmuteCount == 1) // by the shutdown
    }

    @Test("muted, a player found paused by the resume (before a look made it a pause) is unmuted before it plays, so its fade-in is heard")
    func mutedFoundPausedUnmutedFirst() async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), playsAtUnmute = Locked<[Int]>([])
        let arbiter = await mutedForAnotherApp(player, clock: clock, mute: mute, published: published, scheduler: scheduler)
        mute.whileUnmuting = { playsAtUnmute.append(await player.playCallCount) }
        await player.setState(.paused)
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await TestWait.until { await player.playCallCount == 1 }
        await arbiter.waitUntilIdle()
        #expect(playsAtUnmute.value == [0])
    }

    @Test("the player started while another app plays is the user's only after input just before: input long before doesn't count")
    func startedLongAfterInputPaused() async {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), published = LastPublished()
        let inputAsked = Locked<[Date]>([])
        let arbiter = PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: ManualDebounceScheduler(),
                                      clock: { clock.now }, onStatusUpdate: statuses(playback: { published.set($0) }),
                                      hearsPlayer: { _ in .heard }, inputToPlayer: { inputAsked.append($0); return false })
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await arbiter.waitForPause()
        clock.advance(by: 20)
        await player.setState(.playing)
        await arbiter.handlePlayerStateChange(.playing)
        #expect(inputAsked.value.last == clock.now.addingTimeInterval(-PlaybackArbiter.playInputWindow))
        await TestWait.until { await player.pauseCallCount == 1 }
    }

    @Test("a player whose pause is a mute of its own (a web page during an ad) isn't watched or muted again: left to its mute")
    func ownMuteLeftAlone() async {
        let mock = MockMusicPlayer(), mute = FakePlayerMute(), scheduler = ManualDebounceScheduler()
        let player = MockMutingMusicPlayer(mock)
        await player.setMutedForPause(true)
        let arbiter = PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: scheduler,
                                      hearsPlayer: { _ in .heard }, inputToPlayer: { _ in false }, playerMute: mute)
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await TestWait.until { await mock.pauseCallCount == 1 }
        await arbiter.waitForPause()
        #expect(!scheduler.scheduledDelays.contains(PlaybackArbiter.restartWatchDelay)) // not watched
        await arbiter.handlePlayerHeard() // heard through its own mute
        #expect(mute.muteCount == 0)
        // Said to play while its page is muted (the ad plays on): the pause stands.
        await mock.setState(.playing)
        await arbiter.handlePlayerStateChange(.playing)
        #expect(await arbiter.pausedByUs)
    }

    @Test("a player whose pause is always a mute (an app added as Mute It Instead) isn't watched or muted again")
    func muteOnlyAppLeftAlone() async {
        let player = MockMusicPlayer(pausesByMuting: true), mute = FakePlayerMute(), scheduler = ManualDebounceScheduler()
        let arbiter = PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: scheduler,
                                      hearsPlayer: { _ in .heard }, inputToPlayer: { _ in false }, playerMute: mute)
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await TestWait.until { await player.pauseCallCount == 1 }
        await arbiter.waitForPause()
        #expect(!scheduler.scheduledDelays.contains(PlaybackArbiter.restartWatchDelay))
        await arbiter.handlePlayerHeard()
        #expect(mute.muteCount == 0)
        #expect(await arbiter.pausedByUs) // heard through its mute: still AutoHush's pause
    }

    @Test("muted, a player the user paused just before (their key or click in it) is theirs: unmuted, not resumed")
    func mutedUserPauseTheirs() async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let hearing = Hearing(.heard), userPlayed = Locked(false), scheduler = ManualDebounceScheduler()
        let arbiter = await mutedForAnotherApp(player, clock: clock, userPlayed: userPlayed, hearing: hearing, mute: mute,
                                        published: published, scheduler: scheduler)
        userPlayed.value = true
        hearing.now = .silent
        await player.setState(.paused)
        await nextLook(scheduler, arbiter, clock: clock)
        #expect(mute.unmuteCount == 1)
        #expect(published.state == .musicIdle)
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await arbiter.waitUntilIdle()
        #expect(await player.playCallCount == 0)
    }

    @Test("muted, the Mac falling asleep pauses the player for real before its mute is lifted, so it wakes paused")
    func mutedSleepPausesFirst() async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), playsAtUnmute = Locked<[Int]>([]), pausesAtUnmute = Locked<[Int]>([])
        let arbiter = await mutedForAnotherApp(player, clock: clock, mute: mute, published: published, scheduler: scheduler)
        mute.whileUnmuting = {
            playsAtUnmute.append(await player.playCallCount)
            pausesAtUnmute.append(await player.pauseCallCount)
        }
        await arbiter.setAsleep(true)
        await TestWait.until { mute.unmuteCount == 1 }
        #expect(pausesAtUnmute.value == [2]) // paused for real before
        #expect(await player.uncoveredPauses == 1) // the mute goes: a player's backups at once
        #expect(await player.state == .paused)
    }

    @Test("muted, a player that refuses its real pause as the Mac sleeps or AntiDot mode turns on is unmuted and plays on: Couldn't pause", arguments: [true, false])
    func mutedRealPauseRefused(sleeps: Bool) async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler()
        let arbiter = await mutedForAnotherApp(player, clock: clock, mute: mute, published: published, scheduler: scheduler)
        await player.setFailPause(MusicPlayerError.playerCommandFailed(.pressFailed))
        if sleeps { await arbiter.setAsleep(true) } else { await arbiter.setTapsAllowed(false) }
        await TestWait.until { mute.unmuteCount == 1 }
        await arbiter.waitUntilIdle()
        #expect(await arbiter.pausedByUs == false)
        #expect(await arbiter.pauseFailure == .playerCommandFailed(.pressFailed))
        if !sleeps { #expect(published.state == .pauseFailed) }
    }

    @Test("muted, a player whose real pause is refused as the output goes away (Pause on disconnect) or the pause is kept (Resume playback off) stays muted, AutoHush's pause; paused, it's unmuted",
          arguments: [(true, true), (true, false), (false, true), (false, false)])
    func keptPauseRefusedStaysMuted(disconnects: Bool, refuses: Bool) async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), mutedInstead = Locked<[Bool]>([])
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = disconnects
        configuration.resumesPlayback = disconnects
        let arbiter = await mutedForAnotherApp(player, clock: clock, mute: mute, published: published,
                                               configuration: configuration, mutedInstead: mutedInstead, scheduler: scheduler)
        if refuses { await player.setFailPause(MusicPlayerError.playerCommandFailed(.pressFailed)) }
        if disconnects {
            await disconnectThroughHold(arbiter, held: refuses, scheduler: scheduler)
        } else {
            await arbiter.sourceChanged("org.example.viewer", playing: false) // its resume keeps the pause instead
        }
        await arbiter.waitUntilIdle()
        if refuses {
            #expect(mute.unmuteCount == 0) // not heard: it plays on behind the mute
            #expect(await arbiter.pausedByUs)
            #expect(published.state == .pausedByMonitor) // the menu says Muted, with Unmute (K1-2)
            #expect(mutedInstead.value.last == true)
        } else {
            await TestWait.until { mute.unmuteCount == 1 }
            #expect(await arbiter.pausedByUs == false)
            #expect(await player.state == .paused)
        }
        #expect(await player.playCallCount == 0)
        // Kept muted when refused: its pause is covered, its backups tried while muted.
        #expect(await player.uncoveredPauses == 0)
    }

    @Test("muted, its pause kept (Resume playback off) and its real pause refused: the Mac sleeping and waking keeps it muted, AutoHush's pause, its pause tried again covered, also while another app plays (K1-2 of 11-11, R1)",
          arguments: [false, true])
    func keptMuteStaysThroughSleep(appPlays: Bool) async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), mutedInstead = Locked<[Bool]>([])
        var configuration = AppConfiguration.testing
        configuration.resumesPlayback = false
        let arbiter = await mutedForAnotherApp(player, clock: clock, mute: mute, published: published,
                                               configuration: configuration, mutedInstead: mutedInstead, scheduler: scheduler)
        await player.setFailPause(MusicPlayerError.playerCommandFailed(.pressFailed))
        await arbiter.sourceChanged("org.example.viewer", playing: false) // its resume keeps the pause instead
        await arbiter.waitUntilIdle()
        if appPlays { // a video starts: muted still, for it too
            await arbiter.sourceChanged("org.example.viewer", playing: true)
            await arbiter.waitUntilIdle()
        }
        let pauses = await player.pauseCallCount
        await arbiter.setAsleep(true)
        await arbiter.waitUntilIdle()
        #expect(await player.pauseCallCount == pauses + 1) // tried again as the Mac sleeps
        // Not looked at while asleep: a watch that ends meanwhile presses nothing.
        for _ in scheduler.scheduledDelays { await scheduler.completeNext() }
        await arbiter.waitUntilIdle()
        #expect(await player.pauseCallCount == pauses + 1)
        let watches = scheduler.scheduledDelays.count
        await arbiter.setAsleep(false)
        await arbiter.waitUntilIdle()
        #expect(scheduler.scheduledDelays.count > watches) // looked at again once awake
        // Not faded out and pressed anew for the app playing: muted already,
        // its looks press it quietly (K1a-10 of 12-23).
        #expect(await player.pauseCallCount == pauses + 1)
        #expect(mute.unmuteCount == 0) // never heard out loud
        #expect(await arbiter.pausedByUs)
        #expect(published.state == .pausedByMonitor) // the menu says Muted, with Unmute
        #expect(mutedInstead.value.last == true)
        #expect(await player.uncoveredPauses == 0)
        #expect(await player.playCallCount == 0)
    }

    @Test("muted, its pause kept (Resume playback off) and its real pause refused: a report that it still plays changes nothing; the user's pause, or it quitting, ends the mute, theirs, and their play is heard (K1-2)",
          arguments: [PlayerState.paused, .notRunning])
    func keptMuteEndsWithUsersPause(_ stopped: PlayerState) async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), mutedInstead = Locked<[Bool]>([])
        var configuration = AppConfiguration.testing
        configuration.resumesPlayback = false
        let arbiter = await mutedForAnotherApp(player, clock: clock, mute: mute, published: published,
                                               configuration: configuration, mutedInstead: mutedInstead, scheduler: scheduler)
        await player.setFailPause(MusicPlayerError.playerCommandFailed(.pressFailed))
        await arbiter.sourceChanged("org.example.viewer", playing: false) // its resume keeps the pause instead
        await arbiter.waitUntilIdle()
        // Its next track, or a stale report while it plays: still muted.
        await arbiter.handlePlayerStateChange(.playing)
        await arbiter.handlePlayerStateChange(.paused)
        #expect(published.state == .pausedByMonitor) // the menu says Muted, with Unmute
        #expect(mute.unmuteCount == 0)
        #expect(await arbiter.pausedByUs)

        await player.setState(stopped) // the user pauses or quits it
        await arbiter.handlePlayerStateChange(stopped)
        await TestWait.until { mute.unmuteCount == 1 }
        #expect(await arbiter.pausedByUs == false)
        #expect(await arbiter.pause.leftToUser)
        #expect(published.state == .musicIdle)
        #expect(mutedInstead.value.last == false)

        await player.setState(.playing) // their play, heard
        await arbiter.handlePlayerStateChange(.playing)
        await arbiter.waitUntilIdle()
        #expect(published.state == .musicPlaying)
        #expect(mute.muteCount == 1)
        #expect(await player.playCallCount == 0)
    }

    @Test("muted while an app still plays: the player's own pause report doesn't end the mute; only a mute kept once no app plays ends that way (K1-2)")
    func pauseReportWhileAppsPlayKeepsMute() async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler()
        let arbiter = await mutedForAnotherApp(player, clock: clock, mute: mute, published: published, scheduler: scheduler)
        await player.setState(.paused)
        await arbiter.handlePlayerStateChange(.paused)
        await arbiter.waitUntilIdle()
        #expect(await arbiter.pausedByUs) // still AutoHush's pause, resumed with the apps
        #expect(await arbiter.pause.leftToUser == false)
        #expect(mute.unmuteCount == 0)
        #expect(published.state == .pausedByMonitor)
    }

    @Test("muted, the output going away while the resume waits (an app that went quiet plays again) calls that resume off: a player refusing its real pause stays muted, not unmuted on the next output (K1-3)")
    func disconnectCallsOffPendingResume() async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), listens = Locked(0), hearing = Hearing(.heard)
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        let arbiter = await mutedForAnotherApp(player, clock: clock, hearing: hearing, mute: mute, published: published,
                                               configuration: configuration,
                                               quietAppPlaysAgain: { listens.withLock { $0 += 1; return $0 == 1 } },
                                               scheduler: scheduler)
        await player.setFailPause(MusicPlayerError.playerCommandFailed(.pressFailed))
        hearing.now = .unknown // measured no more once no app plays
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        let wait = await arbiter.startConfirmation + PlaybackArbiter.takeOverMargin
        await TestWait.until { scheduler.scheduledDelays.contains(wait) } // the resume waits
        let pauses = await player.pauseCallCount - player.quietPauses // the real ones: not the looks' quiet presses
        await disconnectThroughHold(arbiter, scheduler: scheduler)
        for _ in 0..<4 { await scheduler.completeNext() } // the looks', and the resume's, waits over
        await arbiter.waitUntilIdle()
        #expect(mute.unmuteCount == 0)
        #expect(await arbiter.pausedByUs)
        #expect(await player.playCallCount == 0)
        #expect(listens.value == 1) // the resume never looked again
        #expect(await player.pauseCallCount - player.quietPauses == pauses + 1) // its real pause tried once, as the output went: no resume came to try it again
    }
}
