import Foundation
import Testing
@testable import AutoHushKit
import AutoHushTestSupport

extension PlaybackArbiterTests {
    // MARK: - A pause pressed as the pause it's for ends

    /// How a pause ends while its player is pressed for it, and what more
    /// happens before that press takes.
    enum CrossedBy: String, CaseIterable, CustomTestStringConvertible {
        case appsStop, autoPauseOff, unmute
        // The music is to stay paused.
        case outputGone, sleep, shutdown, usersInput

        var testDescription: String { rawValue }
        /// The music plays again after it.
        var playsAgain: Bool { [.appsStop, .autoPauseOff, .unmute].contains(self) }
    }

    /// Ends the pause of `arbiter`, whose press is under way, as `crossing` says.
    private func end(_ arbiter: PlaybackArbiter, by crossing: CrossedBy, userInput: Locked<Bool>) async {
        switch crossing {
        case .autoPauseOff: await arbiter.setAutoPauseEnabled(false)
        case .unmute: await arbiter.unmuteInstead()
        default: await arbiter.handleSourceChange(sourceID: "org.example.viewer", isPlaying: false, heardSince: nil)
        }
        await TestWait.until { await !arbiter.pausedByUs } // it read playing: only unmuted, or skipped
        switch crossing {
        case .outputGone: // its press waits for this one
            Task { await arbiter.handleOutputDisconnected() }
            await TestWait.until { await arbiter.outputGonePresses.asked == 2 }
        case .sleep: await arbiter.setAsleep(true)
        case .shutdown: await arbiter.shutdown()
        case .usersInput: userInput.value = true
        case .appsStop, .autoPauseOff, .unmute: break
        }
    }

    /// Runs `body` in the next press of the player's pause, before it takes.
    private func inNextPause(of player: MockMusicPlayer, _ body: @escaping @Sendable () async -> Void) async {
        let ran = Locked(false)
        await player.setBeforePause {
            guard !ran.withLock({ was in defer { was = true }; return was }) else { return }
            await body()
        }
    }

    @Test("muted, its pause pressed quietly as that pause ends on a read that it plays: the press takes after, so it's played again, but not once the output went away, the Mac sleeps, AutoHush stops, or the user pressed something in it (K1a-2 of 12-23)",
          arguments: CrossedBy.allCases)
    func quietPressCrossesPausesEnd(_ crossing: CrossedBy) async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), userInput = Locked(false)
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        let arbiter = await mutedForAnotherApp(player, clock: clock, userPlayed: userInput, mute: mute, published: published,
                                               configuration: configuration, scheduler: scheduler)
        await inNextPause(of: player) { await end(arbiter, by: crossing, userInput: userInput) }
        await nextLook(scheduler, arbiter, clock: clock) // still heard: its pause pressed
        await arbiter.waitForResume()
        await arbiter.waitUntilIdle()
        #expect(await player.quietPauses == 1)
        #expect(await player.playCallCount == (crossing.playsAgain ? 1 : 0))
        #expect(await player.state == (crossing.playsAgain ? .playing : .paused))
        #expect(await !arbiter.pausedByUs)
        #expect(mute.unmuteCount == 1)
        #expect(await arbiter.resumesOutputGone.isEmpty) // that play is over: a later disconnect isn't its
        if crossing.playsAgain { #expect(published.state == .musicPlaying) }
    }

    @Test("in AntiDot mode, paused again as it started by itself, the apps stopping during that press, which takes after: played again, but not once the output went away, the Mac sleeps, AutoHush stops, or the user pressed something in it (K1a-6 of 12-23)",
          arguments: CrossedBy.allCases.filter { $0 != .unmute })
    func pressAgainCrossesPausesEnd(_ crossing: CrossedBy) async {
        let player = MockMusicPlayer(), clock = ManualClock(), published = LastPublished(), userInput = Locked(false)
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        let arbiter = await pausedForAnotherApp(player, clock: clock, userPlayed: userInput, hearing: Hearing(.unknown), mute: nil,
                                                published: published, configuration: configuration, tapsAllowed: Locked(false))
        await inNextPause(of: player) { await end(arbiter, by: crossing, userInput: userInput) }
        await reportsPlaying(player, arbiter, clock: clock) // by itself: paused again
        await arbiter.waitForResume()
        await arbiter.waitUntilIdle()
        #expect(await player.playCallCount == (crossing.playsAgain ? 1 : 0))
        #expect(await player.state == (crossing.playsAgain ? .playing : .paused))
        #expect(await !arbiter.pausedByUs)
        if crossing.playsAgain { #expect(published.state == .musicPlaying) }
    }

    @Test("that press taking just as another app starts, whose check finds the player paused already: it's AutoHush's pause for that app, resumed once it stops (K1a-2 of 12-23)")
    func crossingPressHeldForNextApp() async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler()
        let arbiter = await mutedForAnotherApp(player, clock: clock, mute: mute, published: published, scheduler: scheduler)
        await inNextPause(of: player) {
            await end(arbiter, by: .appsStop, userInput: Locked(false))
            await player.setState(.paused) // it takes
            await arbiter.sourceChanged("com.example.streamer", playing: true)
        }
        await nextLook(scheduler, arbiter, clock: clock)
        #expect(await arbiter.pausedByUs)
        #expect(await player.playCallCount == 0)
        #expect(published.state == .pausedByMonitor)
        #expect(scheduler.scheduledDelays.last == PlaybackArbiter.restartWatchDelay) // looked at, as any pause held
        await arbiter.sourceChanged("com.example.streamer", playing: false)
        await TestWait.until { await player.playCallCount == 1 }
        await arbiter.waitForResume()
        #expect(await player.state == .playing)
    }

    @Test("that press taking as a call's app plays, with Stay paused after calls on: the pause held for it notes the call, and stays once it ends (the fixes' diff review, core-1)")
    func crossingPressHeldForCall() async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), scheduler = ManualDebounceScheduler()
        let call = "com.example.streamer"
        var configuration = AppConfiguration.testing
        configuration.staysPausedAfterCalls = true
        let arbiter = await mutedForAnotherApp(player, clock: clock, mute: mute, published: LastPublished(), configuration: configuration,
                                               scheduler: scheduler)
        await inNextPause(of: player) {
            await end(arbiter, by: .appsStop, userInput: Locked(false))
            await player.setState(.paused) // it takes
            await arbiter.handleCallChange(sourceID: call, inCall: true) // told before its start, as the audio monitor does
            await arbiter.sourceChanged(call, playing: true)
        }
        await nextLook(scheduler, arbiter, clock: clock)
        #expect(await arbiter.pausedByUs)
        #expect(await arbiter.pause.call)
        await arbiter.handleCallChange(sourceID: call, inCall: false)
        await arbiter.sourceChanged(call, playing: false)
        await arbiter.waitForResume()
        #expect(await player.playCallCount == 0)
        #expect(await player.state == .paused)
    }

    @Test("that press undone but the play refused: AutoHush's pause again, its play tried once more, with the apps stopped, or one still playing and Auto-Pause off (K1a-2 of 12-23)",
          arguments: [CrossedBy.appsStop, .autoPauseOff])
    func crossingPressPlayRefused(_ crossing: CrossedBy) async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler()
        let arbiter = await mutedForAnotherApp(player, clock: clock, mute: mute, published: published, scheduler: scheduler)
        await player.setFailPlay(MusicPlayerError.playerCommandFailed(.pressFailed))
        await inNextPause(of: player) { await end(arbiter, by: crossing, userInput: Locked(false)) }
        await nextLook(scheduler, arbiter, clock: clock)
        #expect(await arbiter.pausedByUs)
        if crossing == .autoPauseOff { #expect(published.state == .pausedByMonitor) } // shown so only beside an app
        #expect(scheduler.scheduledDelays.last == PlaybackArbiter.resumeRetryDelay)
        await player.setFailPlay(nil)
        await scheduler.completeLast()
        await arbiter.waitUntilIdle()
        await arbiter.waitForResume()
        #expect(await player.state == .playing)
        #expect(await !arbiter.pausedByUs)
    }

    @Test("a kept mute whose real pause is pressed as another player is chosen, taking once that mute ended: played again (K1a-2 of 12-23)")
    func unshownKeptMutePressTakesLate() async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), scheduler = ManualDebounceScheduler()
        let arbiter = await keptMute(player, clock: clock, mute: mute, published: LastPublished(), scheduler: scheduler)
        await player.setFailPause(nil)
        await inNextPause(of: player) { await arbiter.setKeptMuteShown(false) }
        await nextLook(scheduler, arbiter, clock: clock)
        await arbiter.waitForResume()
        #expect(await player.quietPauses == 1)
        #expect(await player.playCallCount == 1)
        #expect(await player.state == .playing)
        #expect(await !arbiter.pausedByUs)
    }

    @Test("a held player's monitoring waits for that press, and the play after it, before it stops (`waitForResume`; K1a-2 of 12-23)")
    func resumeWaitCoversCrossingPress() async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), ended = Gate(), takes = Gate()
        let arbiter = await mutedForAnotherApp(player, clock: clock, mute: mute, published: published, scheduler: scheduler)
        await inNextPause(of: player) {
            await end(arbiter, by: .appsStop, userInput: Locked(false))
            await ended.open()
            await takes.wait()
        }
        let look = Task { await nextLook(scheduler, arbiter, clock: clock) }
        await ended.wait()
        let waited = Task { await arbiter.waitForResume(); return await player.playCallCount }
        await Task.yield()
        await takes.open()
        #expect(await waited.value == 1)
        await look.value
    }

    @Test("muted, its pause pressed as that pause ends: paused more than 2 s after that press, it may have ignored it and the user have paused it since with a media key: left paused; within 2 s, played again (C-1 of 1.4.20's review)",
          arguments: [(2.0, true), (2.1, false)])
    func latePressLeftPausedOnceDoubtful(_ took: TimeInterval, playsAgain: Bool) async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler()
        let arbiter = await mutedForAnotherApp(player, clock: clock, mute: mute, published: published, scheduler: scheduler)
        await inNextPause(of: player) {
            await end(arbiter, by: .appsStop, userInput: Locked(false))
            clock.advance(by: took)
        }
        await nextLook(scheduler, arbiter, clock: clock)
        await arbiter.waitForResume()
        #expect(await player.playCallCount == (playsAgain ? 1 : 0))
        #expect(await player.state == (playsAgain ? .playing : .paused))
        #expect(await !arbiter.pausedByUs)
        #expect(mute.unmuteCount == 1)
    }

    @Test("that press taking before the resume reads it, which plays it: paused with a media key as it plays, the press's end doesn't play it again (C-1 of 1.4.20's review)")
    func pressEndsAfterResumesOwnPlay() async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler()
        let arbiter = await mutedForAnotherApp(player, clock: clock, mute: mute, published: published, scheduler: scheduler)
        await inNextPause(of: player) {
            await player.setState(.paused) // it takes, not told yet
            await arbiter.handleSourceChange(sourceID: "org.example.viewer", isPlaying: false, heardSince: nil)
            await TestWait.until { await player.playCallCount == 1 }
            await TestWait.until { await arbiter.resumeTask == nil }
        } // the user's media key: paused as it returns
        await nextLook(scheduler, arbiter, clock: clock)
        await arbiter.waitForResume()
        #expect(await player.playCallCount == 1)
        #expect(await player.state == .paused)
        #expect(await !arbiter.pausedByUs)
    }
}
