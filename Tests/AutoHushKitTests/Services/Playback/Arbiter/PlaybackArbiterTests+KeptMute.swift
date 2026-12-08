import Foundation
import Testing
@testable import AutoHushKit
import AutoHushTestSupport

extension PlaybackArbiterTests {
    /// Muted in place of the pause, its pause kept once the apps stop
    /// (Resume playback off) and its real pause refused: a kept mute (K1-2).
    /// Its sound is unknown from then, as the monitor answers with no app
    /// playing: the player is measured only beside one (F-1).
    func keptMute(_ player: MockMusicPlayer, clock: ManualClock, hearing: Hearing = Hearing(.heard), mute: FakePlayerMute,
                  published: LastPublished, mutedInstead: Locked<[Bool]>? = nil,
                  scheduler: ManualDebounceScheduler, pausesOnDisconnect: Bool = false) async -> PlaybackArbiter {
        var configuration = AppConfiguration.testing
        configuration.resumesPlayback = false
        configuration.pausesOnOutputDisconnect = pausesOnDisconnect
        let arbiter = await mutedForAnotherApp(player, clock: clock, hearing: hearing, mute: mute, published: published,
                                               configuration: configuration, mutedInstead: mutedInstead, scheduler: scheduler)
        await player.setFailPause(MusicPlayerError.playerCommandFailed(.pressFailed))
        hearing.now = .unknown // measured no more once no app plays
        await arbiter.sourceChanged("org.example.viewer", playing: false) // its resume keeps the pause instead
        await arbiter.waitUntilIdle()
        #expect(await arbiter.keptMuteStands)
        return arbiter
    }

    /// The whole hold of a refused output-gone press, from the press: until
    /// its sound could reach the next output (R10-I1).
    var outputGoneHold: TimeInterval { PlaybackArbiter.outputMoveAllowance + AudioMonitor.playerSilenceWindow }

    /// The output going away while a mute stands in for the pause, its real
    /// pause answering at once: refused (`held`), it's held through the
    /// sound's move to the next output (R10-I1), and that hold is ended,
    /// nothing else (the watch's next look stays pending); taken, nothing is
    /// held.
    func disconnectThroughHold(_ arbiter: PlaybackArbiter, held: Bool = true, scheduler: ManualDebounceScheduler,
                               sourceLocation: SourceLocation = #_sourceLocation) async {
        let made = scheduler.scheduledDelays.count, done = Locked(false)
        let disconnect = Task {
            await arbiter.handleOutputDisconnected()
            done.value = true
        }
        guard await endHold(after: made, expecting: held ? outputGoneHold : nil, done: done, scheduler: scheduler,
                            sourceLocation: sourceLocation) else { return }
        await disconnect.value
    }

    /// Ends a refused output-gone press's hold (R10-I1): the one wait made
    /// after the `made`th, `hold` long (from the press, so less by what the
    /// clock moved during it). `nil`: a press that took, nothing held, the
    /// disconnect returns by itself. False, it never ended: the test fails
    /// at the caller's line instead of hanging.
    func endHold(after made: Int, expecting hold: TimeInterval?, done: Locked<Bool>, scheduler: ManualDebounceScheduler,
                 sourceLocation: SourceLocation = #_sourceLocation) async -> Bool {
        guard let hold else {
            await TestWait.until(sourceLocation: sourceLocation) { done.value } // a hold made anyway fails here
            #expect(scheduler.scheduledDelays.count == made, "nothing held", sourceLocation: sourceLocation)
            return done.value
        }
        await TestWait.until(sourceLocation: sourceLocation) { done.value || scheduler.scheduledDelays.count > made }
        #expect(!done.value, "held through the sound's move", sourceLocation: sourceLocation)
        if !done.value {
            #expect(scheduler.scheduledDelays.count == made + 1, "one wait: the hold", sourceLocation: sourceLocation)
            #expect(scheduler.scheduledDelays.dropFirst(made).first.map { abs($0 - hold) < 0.001 } == true,
                    "the hold, from the press until its sound could reach the next output", sourceLocation: sourceLocation)
            await scheduler.completeLast()
        }
        await TestWait.until(sourceLocation: sourceLocation) { done.value }
        return done.value
    }

    /// The next look at a kept mute, once its pause can be pressed again:
    /// as late as the arbiter asked for it (F-5).
    func nextKeptMuteLook(_ scheduler: ManualDebounceScheduler, _ arbiter: PlaybackArbiter, clock: ManualClock) async {
        clock.advance(by: scheduler.scheduledDelays.last ?? PlaybackArbiter.silentRecheckInterval)
        await scheduler.completeNext()
        await arbiter.waitUntilIdle()
    }

    enum KeptMuteResumed: CaseIterable, Sendable {
        case autoPauseOff, checkEnds
    }

    @Test("a kept mute is still shown as Muted, with Unmute, after a resume that keeps it again: Auto-Pause or Turn off for, or Add an App's check ending (C-1)",
          arguments: KeptMuteResumed.allCases)
    func keptMuteShownAfterResume(_ resumed: KeptMuteResumed) async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), mutedInstead = Locked<[Bool]>([])
        let arbiter = await keptMute(player, clock: clock, mute: mute, published: published, mutedInstead: mutedInstead,
                                     scheduler: scheduler)
        switch resumed {
        case .autoPauseOff:
            await arbiter.setAutoPauseEnabled(false)
        case .checkEnds:
            await arbiter.holdResumes(true)
            await arbiter.holdResumes(false)
        }
        await arbiter.waitUntilIdle()
        #expect(published.state == .pausedByMonitor) // no publish of the test's own
        #expect(mutedInstead.value.last == true)
        #expect(mute.unmuteCount == 0)
        #expect(await arbiter.pausedByUs)
        #expect(await player.playCallCount == 0)
    }

    @Test("a kept mute stays when the player doesn't answer as its report is checked: the report may be stale (C-3)")
    func keptMuteIgnoresUncheckedReport() async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler()
        let arbiter = await keptMute(player, clock: clock, mute: mute, published: published, scheduler: scheduler)
        await player.setState(.unknown) // no answer
        await arbiter.handlePlayerStateChange(.paused)
        await arbiter.waitUntilIdle()
        #expect(mute.unmuteCount == 0)
        #expect(await arbiter.pausedByUs)
        #expect(published.state == .pausedByMonitor)
    }

    @Test("muted with a call in the pause, the output going away, its real pause refused: kept muted, the call no longer counts")
    func disconnectForgetsCall() async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler()
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        let arbiter = await mutedForAnotherApp(player, clock: clock, mute: mute, published: published,
                                               configuration: configuration, scheduler: scheduler)
        await arbiter.handleCallChange(sourceID: "org.example.viewer", inCall: true)
        #expect(await arbiter.pause.call)
        await player.setFailPause(MusicPlayerError.playerCommandFailed(.pressFailed))
        await disconnectThroughHold(arbiter, scheduler: scheduler)
        await arbiter.waitUntilIdle()
        #expect(await arbiter.pausedByUs) // kept muted
        #expect(await !arbiter.pause.call)
    }

    @Test("muted, the output going away while an app plays, its real pause refused: once the apps stop it stays muted, shown with Unmute, never resumed on the next output (D1)")
    func disconnectKeptMuteOutlastsApps() async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), mutedInstead = Locked<[Bool]>([])
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true // Resume playback on
        let arbiter = await mutedForAnotherApp(player, clock: clock, mute: mute, published: published,
                                               configuration: configuration, mutedInstead: mutedInstead, scheduler: scheduler)
        await player.setFailPause(MusicPlayerError.playerCommandFailed(.pressFailed))
        await disconnectThroughHold(arbiter, scheduler: scheduler)
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await arbiter.waitUntilIdle()
        #expect(mute.unmuteCount == 0)
        #expect(await arbiter.pausedByUs)
        #expect(await player.playCallCount == 0)
        #expect(published.state == .pausedByMonitor)
        #expect(mutedInstead.value.last == true)

        // Another app plays and stops: still kept, not resumed.
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await arbiter.waitUntilIdle()
        #expect(mute.unmuteCount == 0)
        #expect(await arbiter.keptMuteStands)
        #expect(await player.playCallCount == 0)
    }

    @Test("muted, the output going away while an app plays: if its real pause takes as the apps stop, it's unmuted and left paused, the user's (D1)")
    func disconnectKeptMutePausedAsAppsStop() async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler()
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true // Resume playback on
        let arbiter = await mutedForAnotherApp(player, clock: clock, mute: mute, published: published,
                                               configuration: configuration, scheduler: scheduler)
        await player.setFailPause(MusicPlayerError.playerCommandFailed(.pressFailed))
        await disconnectThroughHold(arbiter, scheduler: scheduler) // refused: kept muted
        await player.setFailPause(nil) // the ad is over: it can be paused now
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await TestWait.until { mute.unmuteCount == 1 }
        await arbiter.waitUntilIdle()
        #expect(await arbiter.pausedByUs == false)
        #expect(await player.state == .paused)
        #expect(await player.playCallCount == 0)
        #expect(published.state != .pausedByMonitor)
    }

    @Test("muted, the output going away, its real pause refused while the Mac's clock steps back or forward (a time sync): held as long as its sound takes to reach the next output, neither as long as the step (R11-1) nor cut short by it (R13-I1)",
          arguments: [-60.0, 60.0])
    func disconnectHoldIgnoresClockStep(step: TimeInterval) async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), firstPress = Locked(true)
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        let arbiter = await mutedForAnotherApp(player, clock: clock, mute: mute, published: published,
                                               configuration: configuration, scheduler: scheduler, steadyUptime: true)
        await player.setFailPause(MusicPlayerError.playerCommandFailed(.pressFailed))
        await player.setBeforePause {
            guard firstPress.value else { return }
            firstPress.value = false
            clock.setWallClock(by: step) // the wall clock stepped during the press
        }
        await disconnectThroughHold(arbiter, scheduler: scheduler) // the whole hold at most
        await arbiter.waitUntilIdle()
        #expect(mute.unmuteCount == 0)
        #expect(await arbiter.mute.outlastsApps) // refused: still muted, its pause kept
    }

    @Test("muted, the output going away while an app plays, its real pause refused at once: held as long as its sound takes to reach the next output, so the watch's look doesn't read the move's gap as its pause; heard there, it stays muted, its pause kept (R10-I1, the user's pick, 2026-12-05)")
    func disconnectRefusedHeldThroughMove() async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let hearing = Hearing(.heard), scheduler = ManualDebounceScheduler()
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        let arbiter = await mutedForAnotherApp(player, clock: clock, hearing: hearing, mute: mute, published: published,
                                               configuration: configuration, scheduler: scheduler)
        await player.setFailPause(MusicPlayerError.playerCommandFailed(.pressFailed)) // refused at once
        hearing.now = .silent // the move's gap, to any look
        let done = Locked(false)
        let disconnect = Task {
            await arbiter.handleOutputDisconnected()
            done.value = true
        }
        let hold = outputGoneHold
        await TestWait.until { done.value || scheduler.scheduledDelays.last.map { abs($0 - hold) < 0.001 } == true }
        #expect(!done.value) // held through the move
        let asked = hearing.timesAsked
        clock.advance(by: PlaybackArbiter.silentRecheckInterval)
        await scheduler.completeNext() // the watch's look, in the gap
        await arbiter.waitUntilIdle()
        #expect(hearing.timesAsked > asked) // it looked, and read silence
        #expect(mute.unmuteCount == 0)
        #expect(await arbiter.mutedInstead)
        hearing.now = .heard // on the next output
        clock.advance(by: hold)
        guard await finishCheck(disconnect, done: done, scheduler: scheduler) else { return }
        await arbiter.waitUntilIdle()
        #expect(mute.unmuteCount == 0)
        #expect(await arbiter.pausedByUs)
        #expect(await arbiter.mute.outlastsApps) // its pause kept, still tried
        #expect(published.state == .pausedByMonitor)
        #expect(await player.playCallCount == 0)
    }

    @Test("muted, the output going away while an app plays and its real pause refused: once it's silent beside the app (its pause took), it's unmuted and left paused, never resumed (D1, C-4)")
    func disconnectKeptMuteSilentBesideApp() async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let hearing = Hearing(.heard), scheduler = ManualDebounceScheduler()
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true // Resume playback on
        let arbiter = await mutedForAnotherApp(player, clock: clock, hearing: hearing, mute: mute, published: published,
                                               configuration: configuration, scheduler: scheduler)
        await player.setFailPause(MusicPlayerError.playerCommandFailed(.pressFailed))
        await disconnectThroughHold(arbiter, scheduler: scheduler) // refused: kept muted
        #expect(await arbiter.mute.outlastsApps)
        hearing.now = .silent // it paused (the ad is over), measured beside the app
        await nextLook(scheduler, arbiter, clock: clock)
        await TestWait.until { mute.unmuteCount == 1 }
        #expect(await arbiter.pausedByUs == false)
        #expect(published.state == .musicIdle)

        hearing.now = .unknown
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await arbiter.waitUntilIdle()
        #expect(await player.playCallCount == 0)
    }

    @Test("muted, the output going away while an app plays, the apps stopping while its real pause is still pressed (an added app's refusal takes seconds): they wait for its answer, so it's never resumed or unmuted on the next output; refused, it stays muted, shown with Unmute; taken, it's unmuted and left paused, the user's (C2-R-2, the user's pick, 2026-12-04)",
          arguments: [true, false])
    func disconnectPressOutlastsAppsStop(refuses: Bool) async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let hearing = Hearing(.heard), scheduler = ManualDebounceScheduler()
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true // Resume playback on
        let arbiter = await mutedForAnotherApp(player, clock: clock, hearing: hearing, mute: mute, published: published,
                                               configuration: configuration, scheduler: scheduler)
        if refuses { await player.setFailPause(MusicPlayerError.playerCommandFailed(.pressFailed)) }
        let press = Gate(), firstPress = Locked(true)
        await player.setBeforePause {
            guard firstPress.value else { return }
            firstPress.value = false
            await press.wait()
        }
        let done = Locked(false)
        let disconnect = Task {
            await arbiter.handleOutputDisconnected()
            done.value = true
        }
        await TestWait.until { await press.waiting == 1 }
        await player.setBeforePause(nil) // no later press is held: a missing first one fails, not hangs
        // The watch's look meanwhile, beside the app still playing, reads the move's gap as silence: it waits too.
        let asked = hearing.timesAsked
        hearing.now = .silent
        clock.advance(by: PlaybackArbiter.silentRecheckInterval)
        await scheduler.completeNext()
        await arbiter.waitUntilIdle()
        #expect(hearing.timesAsked > asked) // it looked
        #expect(mute.unmuteCount == 0)
        #expect(await arbiter.mutedInstead) // still muted in place of the pause, not taken as paused
        hearing.now = .heard
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await arbiter.waitUntilIdle() // its resume ran, and waits for the answer
        #expect(await arbiter.pendingResumeID == nil)
        #expect(mute.unmuteCount == 0)
        #expect(await player.playCallCount == 0)
        await arbiter.publishPlaybackState() // whatever publishes meanwhile
        #expect(published.state == .pausedByMonitor) // still AutoHush's pause, muted
        let made = scheduler.scheduledDelays.count
        await press.open()
        // Refused: held through the move, from the press (the clock moved a look's wait since).
        let hold = refuses ? outputGoneHold - PlaybackArbiter.silentRecheckInterval : nil
        guard await endHold(after: made, expecting: hold, done: done, scheduler: scheduler) else { return }
        await disconnect.value
        await arbiter.waitUntilIdle()
        #expect(await player.playCallCount == 0)
        if refuses {
            #expect(mute.unmuteCount == 0)
            #expect(await arbiter.pausedByUs)
            #expect(await arbiter.mutedInstead)
            #expect(await arbiter.mute.outlastsApps)
            #expect(published.state == .pausedByMonitor) // Muted, with Unmute
        } else {
            await TestWait.until { mute.unmuteCount == 1 }
            #expect(await !arbiter.pausedByUs)
            #expect(await player.state == .paused)
        }
    }

    @Test("a kept mute's look reading the player's state as the output goes away doesn't lift the mute on that answer: the output-gone press's answer decides, refused, it stays muted (C2-R-2, A2)")
    func keptMuteStateReadWaitsForDisconnectPress() async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let hearing = Hearing(.heard), scheduler = ManualDebounceScheduler()
        let arbiter = await keptMute(player, clock: clock, hearing: hearing, mute: mute, published: published,
                                     scheduler: scheduler, pausesOnDisconnect: true) // its presses refused
        let read = Gate(), firstRead = Locked(true)
        await player.setBeforeStateAnswer {
            guard firstRead.value else { return }
            firstRead.value = false
            await read.waitThroughCancel()
        }
        clock.advance(by: scheduler.scheduledDelays.last ?? PlaybackArbiter.silentRecheckInterval)
        await scheduler.completeNext() // the watch's look at the kept mute, reading its state
        await TestWait.until { await read.waiting == 1 }
        let press = Gate(), firstPress = Locked(true)
        await player.setBeforePause {
            guard firstPress.value else { return }
            firstPress.value = false
            await press.waitThroughCancel()
        }
        let done = Locked(false)
        let disconnect = Task {
            await arbiter.handleOutputDisconnected()
            done.value = true
        }
        await TestWait.until { await press.waiting == 1 }
        await player.setState(.paused) // it says it's paused, as it does whatever it does (its presses still refused)
        await read.open()
        await arbiter.waitUntilIdle()
        #expect(mute.unmuteCount == 0) // the mute stands until the press answers
        #expect(await arbiter.mutedInstead)
        let made = scheduler.scheduledDelays.count
        await press.open() // refused: held through the move
        guard await endHold(after: made, expecting: outputGoneHold, done: done, scheduler: scheduler) else { return }
        await disconnect.value
        await arbiter.waitUntilIdle()
        #expect(mute.unmuteCount == 0)
        #expect(await arbiter.keptMuteStands)
        #expect(await player.playCallCount == 0)
    }

    @Test("muted, its pause kept for another reason (Resume playback off), that press still under way as the output goes away: the mute is left to the output-gone press, refused, it stays muted, whether the kept pause's press takes during that one or after it (C2-R-2, R6-1)",
          arguments: [true, false])
    func keptPressLeavesMuteToDisconnectPress(keptReturnsFirst: Bool) async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler()
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        configuration.resumesPlayback = false
        let arbiter = await mutedForAnotherApp(player, clock: clock, mute: mute, published: published,
                                               configuration: configuration, scheduler: scheduler)
        let kept = Gate(), outputGone = Gate(), presses = Locked(0)
        await player.setBeforePause {
            presses.value += 1
            switch presses.value {
            case 1: await kept.waitThroughCancel() // a press that goes on though its task is cancelled (AppleScript)
            case 2: await outputGone.waitThroughCancel()
            default: return
            }
        }
        await arbiter.sourceChanged("org.example.viewer", playing: false) // its pause kept: pressed for real
        await TestWait.until { await kept.waiting == 1 }
        let done = Locked(false)
        let disconnect = Task {
            await arbiter.handleOutputDisconnected()
            done.value = true
        }
        await TestWait.until { await outputGone.waiting == 1 }
        if keptReturnsFirst {
            await kept.open() // the kept pause's press took
            await arbiter.waitUntilIdle()
            #expect(mute.unmuteCount == 0)
            #expect(await arbiter.pausedByUs)
        }
        await player.setFailPause(MusicPlayerError.playerCommandFailed(.pressFailed)) // the output-gone press, refused
        let made = scheduler.scheduledDelays.count
        await outputGone.open() // held through the move
        guard await endHold(after: made, expecting: outputGoneHold, done: done, scheduler: scheduler) else {
            await kept.open()
            return
        }
        await disconnect.value
        if !keptReturnsFirst {
            await player.setFailPause(nil)
            await kept.open() // took, after the output-gone press's answer
        }
        await arbiter.waitUntilIdle()
        #expect(mute.unmuteCount == 0)
        #expect(await arbiter.pausedByUs)
        #expect(await arbiter.mute.outlastsApps)
        #expect(await player.playCallCount == 0)
    }

    @Test("muted while Add an App's check holds resumes, the apps stopping: nothing is pressed while it's held; the check ending keeps its pause (Resume playback off), its refusal shown as Muted and its real pause tried again from then (C-1, C-4)")
    func keptMuteAsCheckEnds() async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let hearing = Hearing(.heard), scheduler = ManualDebounceScheduler(), mutedInstead = Locked<[Bool]>([])
        var configuration = AppConfiguration.testing
        configuration.resumesPlayback = false
        let arbiter = await mutedForAnotherApp(player, clock: clock, hearing: hearing, mute: mute, published: published,
                                               configuration: configuration, mutedInstead: mutedInstead, scheduler: scheduler)
        await player.setFailPause(MusicPlayerError.playerCommandFailed(.pressFailed))
        await arbiter.holdResumes(true)
        hearing.now = .unknown // measured no more once no app plays
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await arbiter.waitUntilIdle()
        let pauses = await player.pauseCallCount, looks = scheduler.scheduledDelays.count
        await nextLook(scheduler, arbiter, clock: clock) // held, no app playing: not looked at
        #expect(await player.pauseCallCount == pauses)
        #expect(scheduler.scheduledDelays.count == looks) // nor looked at again

        await arbiter.holdResumes(false) // the check ends: its pause kept, refused
        await arbiter.waitUntilIdle()
        #expect(published.state == .pausedByMonitor)
        #expect(mutedInstead.value.last == true)
        #expect(await player.pauseCallCount == pauses + 1)
        await nextLook(scheduler, arbiter, clock: clock) // a kept mute: looked at, its pause pressed
        #expect(await player.pauseCallCount == pauses + 2)
        #expect(mute.unmuteCount == 0)
    }

    @Test("a kept mute, not measured with no app playing, has its pause pressed quietly every 2 s (less often while it fails), judged by its own state: once paused, it's unmuted and left paused, never resumed (C-4, F-1)")
    func keptMuteRetriesRealPause() async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let hearing = Hearing(.heard), scheduler = ManualDebounceScheduler(), mutedInstead = Locked<[Bool]>([])
        let arbiter = await keptMute(player, clock: clock, hearing: hearing, mute: mute, published: published,
                                     mutedInstead: mutedInstead, scheduler: scheduler)
        let before = await player.pauseCallCount
        await nextLook(scheduler, arbiter, clock: clock) // not measured, it says it plays: pressed, refused (1)
        #expect(await player.pauseCallCount == before + 1)
        #expect(await player.quietPauses == 1) // by a way that shows nothing
        await nextLook(scheduler, arbiter, clock: clock) // 1 s since: waits 2 s
        #expect(await player.pauseCallCount == before + 1)
        await player.setFailPause(nil) // it can be paused now (the ad is over)
        await nextLook(scheduler, arbiter, clock: clock) // 2 s: pressed, paused
        #expect(await player.pauseCallCount == before + 2)
        #expect(await player.quietPauses == 2)
        #expect(mute.unmuteCount == 0) // until its state says so
        await nextLook(scheduler, arbiter, clock: clock) // 1 s since: not asked yet
        #expect(mute.unmuteCount == 0)

        await nextLook(scheduler, arbiter, clock: clock) // 2 s: it says it's paused
        await TestWait.until { mute.unmuteCount == 1 }
        #expect(await player.pauseCallCount == before + 2) // not pressed again
        #expect(hearing.now == .unknown)
        #expect(await arbiter.pausedByUs == false)
        #expect(published.state == .musicIdle)
        #expect(mutedInstead.value.last == false)

        // Its pause is the user's: an app playing and stopping doesn't resume it.
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await arbiter.waitUntilIdle()
        #expect(await player.playCallCount == 0)
    }

    @Test("a kept mute found stopped as its pause is due is unmuted and left so, the user's, nothing pressed (F-1)")
    func keptMuteFoundStopped() async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler()
        let arbiter = await keptMute(player, clock: clock, mute: mute, published: published, scheduler: scheduler)
        let before = await player.pauseCallCount
        await player.setState(.stopped) // with no report of it
        await nextLook(scheduler, arbiter, clock: clock)
        await TestWait.until { mute.unmuteCount == 1 }
        #expect(await player.pauseCallCount == before)
        #expect(await arbiter.pausedByUs == false)
        #expect(published.state == .musicIdle)
    }

    @Test("a kept mute is looked at only as often as its pause can be pressed: every 2 s, less often while it fails, not every second; every second again once an app plays (F-5)")
    func keptMuteLooksBackOff() async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let hearing = Hearing(.heard), scheduler = ManualDebounceScheduler()
        let arbiter = await keptMute(player, clock: clock, hearing: hearing, mute: mute, published: published,
                                     scheduler: scheduler)
        let before = await player.pauseCallCount
        await nextLook(scheduler, arbiter, clock: clock) // pressed, refused (1)
        #expect(scheduler.scheduledDelays.last == PlaybackArbiter.mutedPauseWait(afterFailures: 1))
        await nextKeptMuteLook(scheduler, arbiter, clock: clock) // pressed, refused (2)
        #expect(await player.pauseCallCount == before + 2)
        #expect(scheduler.scheduledDelays.last == PlaybackArbiter.mutedPauseWait(afterFailures: 2))
        await player.setIgnoredPresses(1) // the next press goes through, but it plays on
        await player.setFailPause(nil)
        await nextKeptMuteLook(scheduler, arbiter, clock: clock) // pressed (3), it plays on
        #expect(await player.pauseCallCount == before + 3)
        #expect(scheduler.scheduledDelays.last == PlaybackArbiter.mutedPauseRetry)
        #expect(mute.unmuteCount == 0)

        // An app plays: looked at every second again, as while muted.
        await player.setFailPause(MusicPlayerError.playerCommandFailed(.pressFailed))
        hearing.now = .heard
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await arbiter.waitUntilIdle()
        #expect(scheduler.scheduledDelays.last == PlaybackArbiter.silentRecheckInterval)
        #expect(await arbiter.mutedInstead)
    }

    @Test("a player not chosen (held paused after the user chose another) keeps no mute with no app playing: unmuted, its pause over, whether it was kept before or after (D2)",
          arguments: [false, true])
    func unshownKeptMuteEnds(keptFirst: Bool) async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler()
        let arbiter: PlaybackArbiter
        if keptFirst {
            arbiter = await keptMute(player, clock: clock, mute: mute, published: published, scheduler: scheduler)
            await arbiter.setKeptMuteShown(false)
        } else {
            var configuration = AppConfiguration.testing
            configuration.resumesPlayback = false
            arbiter = await mutedForAnotherApp(player, clock: clock, mute: mute, published: published,
                                               configuration: configuration, scheduler: scheduler)
            await arbiter.setKeptMuteShown(false)
            await player.setFailPause(MusicPlayerError.playerCommandFailed(.pressFailed))
            await arbiter.sourceChanged("org.example.viewer", playing: false)
        }
        await TestWait.until { mute.unmuteCount == 1 }
        await arbiter.waitUntilIdle()
        #expect(await arbiter.pausedByUs == false)
        #expect(await arbiter.pause.leftToUser)
        #expect(published.state != .pausedByMonitor) // the hold ends
        #expect(await player.playCallCount == 0) // it plays already
    }

    @Test("Unmute pressed while a kept pause's real pause is tried leaves no kept mute behind, which would keep later pauses from being resumed")
    func unmuteDuringKeptPauseLeavesNoFlag() async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler()
        var configuration = AppConfiguration.testing
        configuration.resumesPlayback = false
        let arbiter = await mutedForAnotherApp(player, clock: clock, mute: mute, published: published,
                                               configuration: configuration, scheduler: scheduler)
        await player.setFailPause(MusicPlayerError.playerCommandFailed(.pressFailed))
        // The menu's Unmute lands while the kept pause tries the real one.
        await player.setBeforePause { await arbiter.unmuteInstead() }
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await arbiter.waitUntilIdle()
        await player.setBeforePause(nil)
        #expect(await !arbiter.mute.outlastsApps)
        // The flag would keep every later pause from being resumed
        // (`resumeIfStillPending` keeps a pause it marks).
        #expect(await !arbiter.pausedByUs)
    }

    @Test("a kept mute of a player not chosen any more, while an app plays, stays muted until the last app stops, then it's unmuted and its pause over (F-2)")
    func unshownKeptMuteWaitsForApps() async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let hearing = Hearing(.heard), scheduler = ManualDebounceScheduler()
        let arbiter = await keptMute(player, clock: clock, hearing: hearing, mute: mute, published: published,
                                     scheduler: scheduler)
        hearing.now = .heard // measured beside the video
        await arbiter.sourceChanged("org.example.video", playing: true) // still refused: muted on
        await arbiter.waitUntilIdle()
        await arbiter.setKeptMuteShown(false) // another player chosen
        await arbiter.waitUntilIdle()
        #expect(mute.unmuteCount == 0) // not heard over the video
        #expect(await arbiter.pausedByUs)
        #expect(published.state == .pausedByMonitor)

        hearing.now = .unknown
        await arbiter.sourceChanged("org.example.video", playing: false)
        await TestWait.until { mute.unmuteCount == 1 }
        await arbiter.waitUntilIdle()
        #expect(await arbiter.pausedByUs == false)
        #expect(published.state != .pausedByMonitor) // the hold ends
        #expect(await player.playCallCount == 0)
    }

    @Test("a player held paused, muted, whose output goes away while an app plays and which refuses that pause stays muted until the app stops, then it's unmuted and its pause over (F-2, D1)")
    func unshownDisconnectWaitsForApps() async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let hearing = Hearing(.heard), scheduler = ManualDebounceScheduler()
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true // Resume playback on
        let arbiter = await mutedForAnotherApp(player, clock: clock, hearing: hearing, mute: mute, published: published,
                                               configuration: configuration, scheduler: scheduler)
        await arbiter.setKeptMuteShown(false) // another player chosen: held
        await player.setFailPause(MusicPlayerError.playerCommandFailed(.pressFailed))
        await disconnectThroughHold(arbiter, scheduler: scheduler)
        await arbiter.waitUntilIdle()
        #expect(mute.unmuteCount == 0) // not heard on the speakers
        #expect(await arbiter.pausedByUs)
        #expect(published.state == .pausedByMonitor)

        hearing.now = .unknown
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await TestWait.until { mute.unmuteCount == 1 }
        await arbiter.waitUntilIdle()
        #expect(await arbiter.pausedByUs == false)
        #expect(published.state != .pausedByMonitor) // the hold ends
        #expect(await player.playCallCount == 0)
    }

    @Test("AntiDot mode turned on during a kept mute whose real pause now works: unmuted and left paused, the user's, never resumed (F-3)")
    func keptMuteAntiDotPaused() async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), mutedInstead = Locked<[Bool]>([])
        let arbiter = await keptMute(player, clock: clock, mute: mute, published: published, mutedInstead: mutedInstead,
                                     scheduler: scheduler)
        await player.setFailPause(nil) // the ad is over
        await arbiter.setTapsAllowed(false)
        await arbiter.waitUntilIdle()
        #expect(mute.unmuteCount == 1)
        #expect(await player.state == .paused)
        #expect(await arbiter.pausedByUs == false)
        #expect(published.state == .musicIdle)
        #expect(mutedInstead.value.last == false)

        // An app playing and stopping doesn't resume it.
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await arbiter.waitUntilIdle()
        #expect(await player.playCallCount == 0)
    }

    @Test("Unmute, then a new app's refused pause muting it again, while a kept pause's real pause is tried: the new mute isn't marked kept (F-4)")
    func newMuteDuringKeptPauseNotKept() async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), ran = Locked(false)
        var configuration = AppConfiguration.testing
        configuration.resumesPlayback = false
        let arbiter = await mutedForAnotherApp(player, clock: clock, mute: mute, published: published,
                                               configuration: configuration, scheduler: scheduler)
        await player.setFailPause(MusicPlayerError.playerCommandFailed(.pressFailed))
        // While the kept pause tries the real one: the menu's Unmute, then a
        // new app whose pause is refused too, so it's muted again.
        await player.setBeforePause {
            guard !ran.value else { return }
            ran.value = true
            await arbiter.unmuteInstead()
            await arbiter.sourceChanged("org.example.other", playing: true)
        }
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await arbiter.waitUntilIdle()
        await player.setBeforePause(nil)
        #expect(ran.value)
        #expect(mute.muteCount == 2)
        #expect(await arbiter.mutedInstead) // the new app's mute
        #expect(await arbiter.pausedByUs)
        #expect(await !arbiter.mute.outlastsApps) // not kept: resumed once the apps stop
    }
}
