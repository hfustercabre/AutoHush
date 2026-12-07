import Foundation
import Testing
@testable import AutoHushKit
import AutoHushTestSupport

extension PlaybackArbiterTests {
    @Test("heard while it says it's paused, as another app plays, the player is muted a moment later, past a pause's tail; when the apps stop it's only unmuted, never played")
    func heardWhileSayingPausedMuted() async {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), mute = FakeMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), hearing = Hearing(.heard)
        let arbiter = PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: scheduler,
                                      clock: { clock.now }, onStatusUpdate: statuses(playback: { published.set($0) }),
                                      hearsPlayer: { await hearing.answer(since: $0) },
                                      inputToPlayer: { _ in false }, playerMute: mute)
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await arbiter.waitForPause()
        #expect(mute.muteCount == 0) // heard just now: looked at again first
        #expect(scheduler.scheduledDelays.last == PlaybackArbiter.silentRecheckInterval)
        clock.advance(by: PlaybackArbiter.silentRecheckInterval)
        await scheduler.completeNext()
        await arbiter.waitForPause()
        await arbiter.waitUntilIdle()
        #expect(mute.muteCount == 1)
        #expect(await player.pauseCallCount == 0) // it says it's paused: nothing pressed for that
        #expect(published.state == .pausedByMonitor)
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await TestWait.until { mute.unmuteCount == 1 }
        await arbiter.waitUntilIdle()
        #expect(await player.playCallCount == 0)
    }

    @Test("muted while it says it's paused, the app is told so in one update, muted in place of the pause and while quiet: a choice between two updates kept it not quiet (T3 of 11-27)")
    func quietMuteToldOnce() async {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), mute = FakeMute()
        let scheduler = ManualDebounceScheduler(), hearing = Hearing(.heard), told = Locked<[[Bool]]>([])
        let arbiter = PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: scheduler,
                                      clock: { clock.now },
                                      onStatusUpdate: pauseHoldChanges(mute: { told.append([$0.isMutedByTap, $0.isMutedWhileQuiet]) }),
                                      hearsPlayer: { await hearing.answer(since: $0) },
                                      inputToPlayer: { _ in false }, playerMute: mute)
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        clock.advance(by: PlaybackArbiter.silentRecheckInterval)
        await scheduler.completeNext()
        await arbiter.waitForPause()
        await arbiter.waitUntilIdle()
        #expect(mute.muteCount == 1)
        #expect(told.value == [[true, true]])
    }

    @Test("a player the user started as the apps play, then muted after a sleep while it said it's paused, is AutoHush's again: silent, and started again by itself while they play, it's paused (its earlier start was no longer the user's)")
    func quietMuteAfterWakeNotTheUsers() async {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), mute = FakeMute()
        let scheduler = ManualDebounceScheduler(), hearing = Hearing(.silent), input = Locked(false)
        let arbiter = PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: scheduler,
                                      clock: { clock.now }, hearsPlayer: { await hearing.answer(since: $0) },
                                      inputToPlayer: { _ in input.value }, playerMute: mute)
        await arbiter.sourceChanged("org.example.viewer", playing: true) // paused and silent: nothing to do
        input.value = true // the user plays it: theirs
        await player.setState(.playing)
        await arbiter.handlePlayerStateChange(.playing)
        await arbiter.waitUntilIdle()
        #expect(await player.pauseCallCount == 0)
        input.value = false

        // It says it's paused, but is heard; the Mac sleeps and wakes: muted.
        clock.advance(by: 10)
        await player.setState(.paused)
        await arbiter.handlePlayerStateChange(.paused)
        hearing.now = .heard
        await arbiter.setAsleep(true)
        await arbiter.setAsleep(false)
        await arbiter.waitForPause()
        clock.advance(by: PlaybackArbiter.silentRecheckInterval)
        await scheduler.completeNext()
        await arbiter.waitForPause()
        await arbiter.waitUntilIdle()
        #expect(mute.muteCount == 1)
        hearing.now = .silent
        await nextLook(scheduler, arbiter, clock: clock) // only unmuted: that pause is over
        await TestWait.until { mute.unmuteCount == 1 }
        #expect(await !arbiter.pausedByUs)

        // It starts again by itself, the app still playing: paused.
        clock.advance(by: 10)
        hearing.now = .heard
        await player.setState(.playing)
        await arbiter.handlePlayerStateChange(.playing)
        await arbiter.waitForPause()
        #expect(await player.pauseCallCount == 1)
    }

    /// Heard while it says it's paused, as another app plays: muted a moment
    /// later, past a pause's tail (`mutesHeardWhileQuiet`), with Pause on
    /// disconnect on (and Resume playback off, if `resumes` is false). Its
    /// holds are told to `holds`. `muting`: a player that taps its own sound
    /// (`MockMutingMusicPlayer`), so its `forgetPause` is logged.
    func mutedWhileQuietForDisconnect(_ player: MockMusicPlayer, clock: ManualClock, hearing: Hearing, mute: FakeMute,
                                      published: LastPublished, holds: Locked<[PauseHold]>,
                                      scheduler: ManualDebounceScheduler, resumes: Bool = true,
                                      muting: Bool = false, steadyUptime: Bool = false) async -> PlaybackArbiter {
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        configuration.resumesPlayback = resumes
        let playback = statuses(playback: { published.set($0) }), told = pauseHoldChanges(mute: { holds.append($0) })
        let controlled: any MusicPlayer = muting ? MockMutingMusicPlayer(player) : player
        let uptime: (@Sendable () -> TimeInterval)? = steadyUptime ? { @Sendable in clock.uptime } : nil
        let arbiter = PlaybackArbiter(player: controlled, configuration: configuration, debounceScheduler: scheduler,
                                      clock: { clock.now }, uptime: uptime,
                                      onStatusUpdate: { playback($0); told($0) },
                                      hearsPlayer: { await hearing.answer(since: $0) },
                                      inputToPlayer: { _ in false }, playerMute: mute)
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await arbiter.waitForPause()
        clock.advance(by: PlaybackArbiter.silentRecheckInterval)
        await scheduler.completeNext()
        await arbiter.waitForPause()
        await arbiter.waitUntilIdle()
        #expect(mute.muteCount == 1)
        #expect(holds.value.last?.isMutedWhileQuiet == true)
        return arbiter
    }

    /// Ends each wait the output-gone check makes until `disconnect` is
    /// over. A check that never ends fails the test here, at the caller's
    /// line, instead of hanging the run: `disconnect` waits on a wait only
    /// `completeNext` ends, and a test past its time limit is waited for
    /// (T-H1 of round 9).
    func finishCheck(_ disconnect: Task<Void, Never>, done: Locked<Bool>, scheduler: ManualDebounceScheduler,
                     sourceLocation: SourceLocation = #_sourceLocation) async -> Bool {
        let deadline = ContinuousClock.now + TestWait.limit
        while !done.value {
            guard !Task.isCancelled, ContinuousClock.now < deadline else {
                TestWait.timedOut(at: sourceLocation, state: "the output-gone check never ended")
                return false
            }
            await scheduler.completeNext()
            await Task.yield()
        }
        await disconnect.value
        return true
    }

    @Test("muted while it said it's paused, the output going away as an app plays: its real pause, gone through, is judged by its sound from 1.5 s after the press (its sound reaches the next output about 1 s after it moves); still heard, it's refused: it stays muted, shown as Muted with Unmute, its pause kept and still tried (C-2 of 1.4.4's review, the user's pick, 2026-12-04)")
    func quietMuteHeardAfterDisconnectStaysMuted() async {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), mute = FakeMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), hearing = Hearing(.heard), holds = Locked<[PauseHold]>([])
        let arbiter = await mutedWhileQuietForDisconnect(player, clock: clock, hearing: hearing, mute: mute,
                                                         published: published, holds: holds, scheduler: scheduler)
        clock.advance(by: 5)
        await arbiter.handleOutputDisconnected()
        await arbiter.waitUntilIdle()
        #expect(await player.pauseCallCount == 1) // its real pause, pressed
        // Its sound counted from the press, once it has had time to reach the next output.
        #expect(hearing.since.last == .some(clock.now.addingTimeInterval(PlaybackArbiter.outputMoveAllowance)))
        #expect(mute.unmuteCount == 0)
        #expect(await arbiter.pausedByUs)
        #expect(await arbiter.mute.outlastsApps)
        #expect(published.state == .pausedByMonitor)
        #expect(holds.value.last == PauseHold(mute: .tap(whileQuiet: true), kept: true)) // Muted, with Unmute
        #expect(await player.playCallCount == 0)
        #expect(await arbiter.pausedAsOutputWentAt == nil) // heard: no pause of AutoHush's as the output went (D4)

        // The verdict given, the watch looks at it again: silent at last, it's unmuted.
        hearing.now = .silent
        clock.advance(by: PlaybackArbiter.silentRecheckInterval)
        await scheduler.completeNext()
        await TestWait.until { mute.unmuteCount == 1 }
        #expect(mute.unmuteCount == 1)
        #expect(await player.playCallCount == 0)
    }

    @Test("its real pause refused as the output goes away, as an app plays: held as long as its sound would be judged, so the watch's look doesn't read the move's gap as its pause; it stays muted, its pause kept (C2-REF-1)")
    func quietMuteRefusedAtDisconnectHeldThroughGap() async {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), mute = FakeMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), hearing = Hearing(.heard), holds = Locked<[PauseHold]>([])
        let arbiter = await mutedWhileQuietForDisconnect(player, clock: clock, hearing: hearing, mute: mute,
                                                         published: published, holds: holds, scheduler: scheduler)
        #expect(await arbiter.restartWatch != nil) // the muted player's watch, a second apart
        clock.advance(by: 5)
        await player.setFailPause(StubError.failed) // its real pause, refused
        hearing.now = .silent // the move's gap, to any look
        let done = Locked(false)
        let disconnect = Task {
            await arbiter.handleOutputDisconnected()
            done.value = true
        }
        let wait = PlaybackArbiter.outputMoveAllowance + AudioMonitor.playerSilenceWindow
        await TestWait.until { done.value || scheduler.scheduledDelays.last.map { abs($0 - wait) < 0.001 } == true }
        #expect(!done.value) // held through the gap
        let asked = hearing.timesAsked
        await scheduler.completeNext() // the watch's look, in the gap
        await arbiter.waitUntilIdle()
        #expect(hearing.timesAsked > asked) // it looked, and read silence
        #expect(mute.unmuteCount == 0)
        hearing.now = .heard // on the next output
        clock.advance(by: wait)
        guard await finishCheck(disconnect, done: done, scheduler: scheduler) else { return }
        await arbiter.waitUntilIdle()
        #expect(mute.unmuteCount == 0)
        #expect(await arbiter.pausedByUs)
        #expect(await arbiter.mute.outlastsApps)
    }

    @Test("that sound not measured long enough since then yet is waited for, then judged: heard, the pause is refused, still muted (C-2 of 1.4.4's review)")
    func quietMuteMeasuredAfterDisconnect() async {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), mute = FakeMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), hearing = Hearing(.heard), holds = Locked<[PauseHold]>([])
        let arbiter = await mutedWhileQuietForDisconnect(player, clock: clock, hearing: hearing, mute: mute,
                                                         published: published, holds: holds, scheduler: scheduler)
        hearing.now = .measuring(remaining: 0.9)
        let done = Locked(false)
        let disconnect = Task {
            await arbiter.handleOutputDisconnected()
            done.value = true
        }
        await TestWait.until { done.value || scheduler.scheduledDelays.last == 0.9 }
        hearing.now = .heard
        clock.advance(by: 0.9)
        guard await finishCheck(disconnect, done: done, scheduler: scheduler) else { return } // the look that was pending, then the wait
        await arbiter.waitUntilIdle()
        #expect(mute.unmuteCount == 0)
        #expect(await arbiter.mute.outlastsApps)
        #expect(holds.value.last == PauseHold(mute: .tap(whileQuiet: true), kept: true))
    }

    @Test("muted while it said it's paused, the output going away as an app plays: silent from 1.5 s after the press, or not measured (AntiDot mode), its real pause took, as before: unmuted, its pause over, the user's (C-2 of 1.4.4's review)",
          arguments: [PlayerHearing.silent, .unknown])
    func quietMuteSilentAfterDisconnectUnmuted(_ after: PlayerHearing) async {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), mute = FakeMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), hearing = Hearing(.heard), holds = Locked<[PauseHold]>([])
        let arbiter = await mutedWhileQuietForDisconnect(player, clock: clock, hearing: hearing, mute: mute,
                                                         published: published, holds: holds, scheduler: scheduler)
        clock.advance(by: 5)
        hearing.now = after
        let done = Locked(false)
        let disconnect = Task {
            await arbiter.handleOutputDisconnected()
            done.value = true
        }
        // Not taken before its sound can be judged: from the allowance, a silence window long (F1 of round 5).
        let wait = PlaybackArbiter.outputMoveAllowance + AudioMonitor.playerSilenceWindow
        await TestWait.until { done.value || scheduler.scheduledDelays.last.map { abs($0 - wait) < 0.001 } == true }
        #expect(!done.value) // waiting, not judged yet
        #expect(mute.unmuteCount == 0)
        clock.advance(by: wait)
        guard await finishCheck(disconnect, done: done, scheduler: scheduler) else { return }
        await TestWait.until { mute.unmuteCount == 1 }
        await arbiter.waitUntilIdle()
        #expect(mute.unmuteCount == 1)
        #expect(await player.pauseCallCount == 1)
        #expect(await !arbiter.pausedByUs)
        #expect(holds.value.last == PauseHold())
        #expect(await arbiter.playerState == .paused) // shown paused, not playing (N-1)
        #expect(published.state == .musicIdle)
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await arbiter.waitUntilIdle()
        #expect(await player.playCallCount == 0)
    }

    @Test("silent or not measured before its sound can be judged (an output off for a look, the app beside it untapped as the output moves), it's waited for: heard then, its pause is refused, still muted (F1 of round 5)",
          arguments: [PlayerHearing.silent, .unknown])
    func quietMuteEarlySilenceAfterDisconnectWaited(_ early: PlayerHearing) async {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), mute = FakeMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), hearing = Hearing(.heard), holds = Locked<[PauseHold]>([])
        let arbiter = await mutedWhileQuietForDisconnect(player, clock: clock, hearing: hearing, mute: mute,
                                                         published: published, holds: holds, scheduler: scheduler)
        clock.advance(by: 5)
        hearing.now = early
        let done = Locked(false)
        let disconnect = Task {
            await arbiter.handleOutputDisconnected()
            done.value = true
        }
        let wait = PlaybackArbiter.outputMoveAllowance + AudioMonitor.playerSilenceWindow
        await TestWait.until { done.value || scheduler.scheduledDelays.last.map { abs($0 - wait) < 0.001 } == true }
        #expect(!done.value) // waiting, not judged yet
        #expect(mute.unmuteCount == 0)
        hearing.now = .heard // on the next output
        clock.advance(by: wait)
        guard await finishCheck(disconnect, done: done, scheduler: scheduler) else { return }
        await arbiter.waitUntilIdle()
        #expect(mute.unmuteCount == 0)
        #expect(await arbiter.mute.outlastsApps)
        #expect(holds.value.last == PauseHold(mute: .tap(whileQuiet: true), kept: true))
    }

    @Test("that sound still not measured at the third look, the real pause is taken as one that took, with no wait after the last look: unmuted, its pause over (C-2 of 1.4.4's review)")
    func quietMuteNeverMeasuredAfterDisconnectUnmuted() async {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), mute = FakeMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), hearing = Hearing(.heard), holds = Locked<[PauseHold]>([])
        let arbiter = await mutedWhileQuietForDisconnect(player, clock: clock, hearing: hearing, mute: mute,
                                                         published: published, holds: holds, scheduler: scheduler)
        clock.advance(by: 5)
        let judged = clock.now.addingTimeInterval(PlaybackArbiter.outputMoveAllowance)
        hearing.now = .measuring(remaining: 0.7)
        let done = Locked(false)
        let disconnect = Task {
            await arbiter.handleOutputDisconnected()
            done.value = true
        }
        guard await finishCheck(disconnect, done: done, scheduler: scheduler) else { return } // each wait, as it's made
        await arbiter.waitUntilIdle()
        #expect(hearing.since.filter { $0 == judged }.count == PlaybackArbiter.quietPauseLooks)
        // A wait between looks, none after the last.
        #expect(scheduler.scheduledDelays.filter { $0 == 0.7 }.count == PlaybackArbiter.quietPauseLooks - 1)
        #expect(mute.unmuteCount == 1)
        #expect(await !arbiter.pausedByUs)
        #expect(holds.value.last == PauseHold())
    }

    @Test("the pause ended while its sound is waited for, or while a refused press is held (a relaunch the watch can't mute again): the check ends there, not judged again, nothing forgotten or unmuted again (T-H2 of round 9)",
          arguments: [false, true])
    func quietMuteEndedWhileCheckWaitsAfterDisconnect(refused: Bool) async {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), mute = FakeMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), hearing = Hearing(.heard), holds = Locked<[PauseHold]>([])
        let arbiter = await mutedWhileQuietForDisconnect(player, clock: clock, hearing: hearing, mute: mute, published: published,
                                                         holds: holds, scheduler: scheduler, muting: true)
        #expect(await arbiter.restartWatch != nil) // the muted player's watch, a second apart
        clock.advance(by: 5)
        let judged = clock.now.addingTimeInterval(PlaybackArbiter.outputMoveAllowance)
        let wait = refused ? PlaybackArbiter.outputMoveAllowance + AudioMonitor.playerSilenceWindow : 0.7
        if refused { await player.setFailPause(StubError.failed) } else { hearing.now = .measuring(remaining: 0.7) }
        let done = Locked(false)
        let disconnect = Task {
            await arbiter.handleOutputDisconnected()
            done.value = true
        }
        await TestWait.until { done.value || scheduler.scheduledDelays.last.map { abs($0 - wait) < 0.001 } == true }
        #expect(!done.value) // the check waits
        let asked = hearing.timesAsked
        mute.relaunchMuted = false
        await scheduler.completeNext() // the watch's look: relaunched, and it can't be muted again
        await arbiter.waitUntilIdle()
        #expect(await !arbiter.pausedByUs) // its pause over: it plays on
        let unmutes = mute.unmuteCount
        hearing.now = .heard
        clock.advance(by: wait)
        guard await finishCheck(disconnect, done: done, scheduler: scheduler) else { return }
        await arbiter.waitUntilIdle()
        #expect(!hearing.since.dropFirst(asked).contains(judged)) // not judged again
        #expect(await !player.commandLog.contains("forgetPause"))
        #expect(mute.unmuteCount == unmutes)
        #expect(await !arbiter.mute.outlastsApps)
        #expect(await player.playCallCount == 0)
    }

    @Test("the pause ended while its refused real pause is still pressed as the output goes away (a relaunch the watch can't mute again, or AutoHush stopping): nothing is held for it, the disconnect ends at the press's answer, nothing forgotten or unmuted again (R11-2)",
          arguments: [false, true])
    func quietMuteEndedDuringRefusedDisconnectPress(stops: Bool) async {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), mute = FakeMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), hearing = Hearing(.heard), holds = Locked<[PauseHold]>([])
        let arbiter = await mutedWhileQuietForDisconnect(player, clock: clock, hearing: hearing, mute: mute, published: published,
                                                         holds: holds, scheduler: scheduler, muting: true)
        #expect(await arbiter.restartWatch != nil) // the muted player's watch, a second apart
        clock.advance(by: 5)
        await player.setFailPause(StubError.failed) // its real pause, refused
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
        if stops {
            await arbiter.shutdown() // not queued behind the disconnect (MonitoringPipeline.stop)
        } else {
            mute.relaunchMuted = false
            await scheduler.completeNext() // the watch's look: relaunched, and it can't be muted again
            await arbiter.waitUntilIdle()
            #expect(await !arbiter.pausedByUs) // its pause over: it plays on
        }
        #expect(await !arbiter.mutedInstead)
        let unmutes = mute.unmuteCount, made = scheduler.scheduledDelays.count
        await press.open()
        guard await endHold(after: made, expecting: nil, done: done, scheduler: scheduler) else { return }
        await disconnect.value
        await arbiter.waitUntilIdle()
        #expect(await !player.commandLog.contains("forgetPause"))
        #expect(mute.unmuteCount == unmutes)
        #expect(await !arbiter.mute.outlastsApps)
        #expect(await player.playCallCount == 0)
    }

    @Test("its real pause gone through as the output goes away, its sound heard only later than the whole hold (a tick's lag, or the Mac's clock set back during the press): each look waits as long as the monitor says, so the looks don't run out before it's heard; heard, it stays muted, its pause kept (R12-1)",
          arguments: [0.2, 5.0])
    func quietMuteLooksWaitAsLongAsMeasured(beyondHold: TimeInterval) async {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), mute = FakeMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), hearing = Hearing(.heard), holds = Locked<[PauseHold]>([])
        let arbiter = await mutedWhileQuietForDisconnect(player, clock: clock, hearing: hearing, mute: mute,
                                                         published: published, holds: holds, scheduler: scheduler)
        clock.advance(by: 5)
        let hold = PlaybackArbiter.outputMoveAllowance + AudioMonitor.playerSilenceWindow
        let heardAt = clock.now.addingTimeInterval(hold + beyondHold)
        // The monitor, in step with the clock: measuring until its sound is heard, then heard.
        hearing.answerBySince = { _ in
            clock.now < heardAt ? .measuring(remaining: heardAt.timeIntervalSince(clock.now)) : .heard
        }
        let made = scheduler.scheduledDelays.count, done = Locked(false)
        let disconnect = Task {
            await arbiter.handleOutputDisconnected()
            done.value = true
        }
        // Each of the check's waits run as long as it asked, the clock moved with it.
        // Counted from `made`: the next wait may be made before this loop looks again.
        var waits: [TimeInterval] = []
        while waits.count < PlaybackArbiter.quietPauseLooks {
            let seen = made + waits.count
            await TestWait.until { done.value || scheduler.scheduledDelays.count > seen }
            guard !done.value, scheduler.scheduledDelays.count > seen else { break }
            let wait = scheduler.scheduledDelays[seen]
            waits.append(wait)
            clock.advance(by: wait)
            await scheduler.completeLast() // the check's wait, the watch's older one left pending
        }
        await TestWait.until { done.value }
        guard done.value else { return } // fails, not hangs
        await disconnect.value
        await arbiter.waitUntilIdle()
        #expect(scheduler.scheduledDelays.count == made + 1) // one wait, as long as the monitor said
        #expect(waits.first.map { abs($0 - (hold + beyondHold)) < 0.001 } == true) // not cut short
        #expect(mute.unmuteCount == 0)
        #expect(await arbiter.pausedByUs)
        #expect(await arbiter.mute.outlastsApps)
        #expect(await player.playCallCount == 0)
    }

    @Test("the apps stopping while that sound is waited for (often with the disconnect) wait for its verdict: heard (an app keeping its output open), it stays muted, its pause kept; silent, or no longer measured (its output closed: the player untapped), unmuted, its pause the user's, never resumed (R3-1, the user's pick, 2026-12-04)",
          arguments: [PlayerHearing.heard, .silent, .unknown], [true, false])
    func quietMuteAppsStopWhileMeasuredAfterDisconnect(verdict: PlayerHearing, resumes: Bool) async {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), mute = FakeMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), hearing = Hearing(.heard), holds = Locked<[PauseHold]>([])
        let arbiter = await mutedWhileQuietForDisconnect(player, clock: clock, hearing: hearing, mute: mute, published: published,
                                                         holds: holds, scheduler: scheduler, resumes: resumes)
        clock.advance(by: 5)
        let judged = clock.now.addingTimeInterval(PlaybackArbiter.outputMoveAllowance)
        hearing.now = .measuring(remaining: 0.7)
        let done = Locked(false)
        let disconnect = Task {
            await arbiter.handleOutputDisconnected()
            done.value = true
        }
        await TestWait.until { done.value || scheduler.scheduledDelays.last == 0.7 }
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await arbiter.waitUntilIdle() // its resume ran, and waits for the verdict
        #expect(await arbiter.pendingResumeID == nil)
        #expect(await player.pauseCallCount == 1) // the check's press only: no pause kept meanwhile (T-A)
        #expect(mute.unmuteCount == 0)
        await arbiter.publishPlaybackState() // whatever publishes meanwhile
        #expect(published.state == .pausedByMonitor) // still AutoHush's pause, muted (R4-3)
        hearing.now = verdict
        clock.advance(by: PlaybackArbiter.outputMoveAllowance + AudioMonitor.playerSilenceWindow)
        guard await finishCheck(disconnect, done: done, scheduler: scheduler) else { return }
        await arbiter.waitUntilIdle()
        #expect(hearing.since.contains(judged))
        #expect(await player.playCallCount == 0)
        if verdict == .heard {
            // Kept muted; with no app playing, a later look still judges it by its own state (R4-1, left as it was).
            #expect(mute.unmuteCount == 0)
            #expect(await arbiter.pausedByUs)
            #expect(await arbiter.mute.outlastsApps)
            #expect(holds.value.last == PauseHold(mute: .tap(whileQuiet: true), kept: true)) // Muted, with Unmute
        } else {
            #expect(mute.unmuteCount == 1)
            #expect(await !arbiter.pausedByUs)
        }
    }

    @Test("while that sound is waited for, the watch's look (from an older time) reads the move's gap as silence: the mute stands until the verdict (R3-2)")
    func quietMuteWatchWaitsForVerdictAfterDisconnect() async {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), mute = FakeMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), hearing = Hearing(.heard), holds = Locked<[PauseHold]>([])
        let arbiter = await mutedWhileQuietForDisconnect(player, clock: clock, hearing: hearing, mute: mute,
                                                         published: published, holds: holds, scheduler: scheduler)
        #expect(await arbiter.restartWatch != nil) // the muted player's watch, a second apart
        clock.advance(by: 5)
        let judged = clock.now.addingTimeInterval(PlaybackArbiter.outputMoveAllowance)
        hearing.answerBySince = { $0 == judged ? nil : .silent } // the gap, to a look from before the press
        hearing.now = .measuring(remaining: 2)
        let done = Locked(false)
        let disconnect = Task {
            await arbiter.handleOutputDisconnected()
            done.value = true
        }
        await TestWait.until { done.value || scheduler.scheduledDelays.last == 2 }
        let asked = hearing.timesAsked
        await scheduler.completeNext() // the watch's look
        await arbiter.waitUntilIdle()
        #expect(hearing.since.dropFirst(asked).contains { $0 != judged }) // it looked, from its older time: silence
        #expect(mute.unmuteCount == 0)
        hearing.now = .heard // on the next output: the gap is over, for any look
        hearing.answerBySince = nil
        guard await finishCheck(disconnect, done: done, scheduler: scheduler) else { return }
        await arbiter.waitUntilIdle()
        #expect(mute.unmuteCount == 0)
        #expect(await arbiter.mute.outlastsApps)
    }

    @Test("the apps stopping while its real pause is still pressed, as the output goes away, wait for the verdict too: heard, it stays muted, its pause kept (R4-2)")
    func quietMuteAppsStopDuringPressAfterDisconnect() async {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), mute = FakeMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), hearing = Hearing(.heard), holds = Locked<[PauseHold]>([])
        let arbiter = await mutedWhileQuietForDisconnect(player, clock: clock, hearing: hearing, mute: mute,
                                                         published: published, holds: holds, scheduler: scheduler)
        clock.advance(by: 5)
        let press = Gate()
        await player.setBeforePause { await press.wait() }
        let done = Locked(false)
        let disconnect = Task {
            await arbiter.handleOutputDisconnected()
            done.value = true
        }
        await TestWait.until { await press.waiting == 1 }
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await arbiter.waitUntilIdle() // its resume ran, and waits for the verdict
        #expect(await arbiter.pendingResumeID == nil)
        #expect(mute.unmuteCount == 0)
        await press.open()
        guard await finishCheck(disconnect, done: done, scheduler: scheduler) else { return }
        await arbiter.waitUntilIdle()
        #expect(mute.unmuteCount == 0)
        #expect(await arbiter.pausedByUs)
        #expect(await arbiter.mute.outlastsApps)
        #expect(await player.playCallCount == 0)
    }

    @Test("its pause kept for another reason (Resume playback off), that press still under way as the output goes away: the mute is left to the check's verdict, heard, it stays muted, its pause kept, whether the press returns during the check or after it (F3 of round 5, R6-1)",
          arguments: [false, true])
    func quietMuteKeptPressLeavesMuteToDisconnectCheck(pressOutlastsCheck: Bool) async {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), mute = FakeMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), hearing = Hearing(.heard), holds = Locked<[PauseHold]>([])
        let arbiter = await mutedWhileQuietForDisconnect(player, clock: clock, hearing: hearing, mute: mute, published: published,
                                                         holds: holds, scheduler: scheduler, resumes: false)
        clock.advance(by: 5)
        hearing.now = .measuring(remaining: 2) // the watch's looks press nothing
        let press = Gate(), firstPress = Locked(true)
        await player.setBeforePause {
            guard firstPress.value else { return }
            firstPress.value = false
            await press.waitThroughCancel() // a press that goes on though its task is cancelled (AppleScript)
        }
        await arbiter.sourceChanged("org.example.viewer", playing: false) // its pause kept: pressed for real
        var tries = 0
        while await press.waiting == 0, tries < 50 { // the resume's wait, if it has one
            await scheduler.completeNext()
            await Task.yield()
            tries += 1
        }
        await TestWait.until { await press.waiting == 1 }
        await player.setBeforePause(nil) // no later press is held: a missing first one fails, not hangs
        let done = Locked(false)
        let disconnect = Task {
            await arbiter.handleOutputDisconnected()
            done.value = true
        }
        await TestWait.until { done.value || scheduler.scheduledDelays.last == 2 }
        if !pressOutlastsCheck {
            await press.open() // the kept pause's press took
            await arbiter.waitUntilIdle() // its keepPaused, over
            #expect(mute.unmuteCount == 0)
        }
        hearing.now = .heard // on the next output
        clock.advance(by: 2)
        guard await finishCheck(disconnect, done: done, scheduler: scheduler) else { await press.open(); return }
        if pressOutlastsCheck { await press.open() } // took, after the verdict
        await arbiter.waitUntilIdle()
        #expect(mute.unmuteCount == 0)
        #expect(await arbiter.mute.outlastsApps)
        #expect(await player.playCallCount == 0)
    }

    @Test("its pause kept for another reason (Resume playback off), that press refused while the check as the output goes away runs: still left to the check's verdict, not kept on its own (C2-R-1)")
    func quietMuteKeptPressRefusedLeavesMuteToDisconnectCheck() async {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), mute = FakeMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), hearing = Hearing(.heard), holds = Locked<[PauseHold]>([])
        let arbiter = await mutedWhileQuietForDisconnect(player, clock: clock, hearing: hearing, mute: mute, published: published,
                                                         holds: holds, scheduler: scheduler, resumes: false)
        clock.advance(by: 5)
        hearing.now = .measuring(remaining: 2) // the watch's looks press nothing
        let press = Gate(), firstPress = Locked(true)
        await player.setBeforePause {
            guard firstPress.value else { return }
            firstPress.value = false
            await press.waitThroughCancel()
        }
        await arbiter.sourceChanged("org.example.viewer", playing: false) // its pause kept: pressed for real
        var tries = 0
        while await press.waiting == 0, tries < 50 {
            await scheduler.completeNext()
            await Task.yield()
            tries += 1
        }
        await TestWait.until { await press.waiting == 1 }
        await player.setBeforePause(nil) // no later press is held: a missing first one fails, not hangs
        let done = Locked(false)
        let disconnect = Task {
            await arbiter.handleOutputDisconnected()
            done.value = true
        }
        await TestWait.until { done.value || scheduler.scheduledDelays.last == 2 }
        await player.setFailPause(StubError.failed) // the kept pause's press, refused
        await press.open()
        await arbiter.waitUntilIdle()
        #expect(await !arbiter.mute.outlastsApps) // not kept on its own
        #expect(mute.unmuteCount == 0)
        hearing.now = .silent // nothing on the next output: its pause took
        clock.advance(by: 2)
        guard await finishCheck(disconnect, done: done, scheduler: scheduler) else { return }
        await arbiter.waitUntilIdle()
        #expect(mute.unmuteCount == 1)
        #expect(await !arbiter.pausedByUs)
        #expect(await player.playCallCount == 0)
    }

    @Test("a kept mute's look reading the player's state as the output goes away doesn't lift the mute on that answer: the check's verdict decides (A2)")
    func keptQuietMuteStateReadWaitsForDisconnectCheck() async {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), mute = FakeMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), hearing = Hearing(.heard), holds = Locked<[PauseHold]>([])
        let arbiter = await mutedWhileQuietForDisconnect(player, clock: clock, hearing: hearing, mute: mute, published: published,
                                                         holds: holds, scheduler: scheduler, resumes: false)
        clock.advance(by: 5)
        hearing.now = .unknown // nothing measures it once no app plays
        await player.setFailPause(StubError.failed) // its pause, kept as the apps stop, refused: the mute kept
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await arbiter.waitUntilIdle()
        #expect(await arbiter.keptMuteStands)
        await player.setFailPause(nil) // the next press goes through
        let read = Gate(), firstRead = Locked(true)
        await player.setBeforeStateAnswer {
            guard firstRead.value else { return }
            firstRead.value = false
            await read.waitThroughCancel()
        }
        await scheduler.completeNext() // the watch's look at the kept mute, reading its state
        await TestWait.until { await read.waiting == 1 }
        let done = Locked(false)
        let disconnect = Task {
            await arbiter.handleOutputDisconnected()
            done.value = true
        }
        let wait = PlaybackArbiter.outputMoveAllowance + AudioMonitor.playerSilenceWindow
        await TestWait.until { done.value || scheduler.scheduledDelays.last.map { abs($0 - wait) < 0.001 } == true }
        #expect(!done.value)
        await read.open() // it says it's paused, as it does whatever it does
        await arbiter.waitUntilIdle()
        #expect(mute.unmuteCount == 0) // the mute stands until the verdict
        clock.advance(by: wait)
        guard await finishCheck(disconnect, done: done, scheduler: scheduler) else { return }
        await arbiter.waitUntilIdle()
        #expect(mute.unmuteCount == 1) // not measured: its pause took, the user's
        #expect(await !arbiter.pausedByUs)
    }

    @Test("a watch's look already measuring as the output goes away reads the move's gap as silence: the mute stands until the verdict (R4-2)")
    func quietMuteLookUnderWayWaitsForVerdictAfterDisconnect() async {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), mute = FakeMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), hearing = Hearing(.heard), holds = Locked<[PauseHold]>([])
        let arbiter = await mutedWhileQuietForDisconnect(player, clock: clock, hearing: hearing, mute: mute,
                                                         published: published, holds: holds, scheduler: scheduler)
        clock.advance(by: 5)
        let judged = clock.now.addingTimeInterval(PlaybackArbiter.outputMoveAllowance)
        hearing.answerBySince = { $0 == judged ? nil : .silent } // the gap, to a look from before the press
        hearing.now = .measuring(remaining: 2)
        let measuring = Gate(), firstAsk = Locked(true)
        hearing.beforeAnswer = {
            guard firstAsk.value else { return }
            firstAsk.value = false
            await measuring.wait()
        }
        await scheduler.completeNext() // the watch's look, held as it measures
        await TestWait.until { await measuring.waiting == 1 }
        let done = Locked(false)
        let disconnect = Task {
            await arbiter.handleOutputDisconnected()
            done.value = true
        }
        await TestWait.until { done.value || scheduler.scheduledDelays.last == 2 }
        let asked = hearing.timesAsked
        await measuring.open() // the look reads silence
        await arbiter.waitUntilIdle()
        #expect(hearing.since.dropFirst(asked).contains { $0 != judged }) // it looked, from its older time
        #expect(mute.unmuteCount == 0)
        hearing.now = .heard // on the next output
        hearing.answerBySince = nil
        guard await finishCheck(disconnect, done: done, scheduler: scheduler) else { return }
        await arbiter.waitUntilIdle()
        #expect(mute.unmuteCount == 0)
        #expect(await arbiter.mute.outlastsApps)
    }

    @Test("muted while it said it's paused, its pause kept as the apps stop (Resume playback off), its real pause gone through is taken as paused, not judged by its sound: unmuted, as before (the user's C-2 is the output going away)")
    func quietMuteKeptWithoutDisconnectNotJudgedBySound() async {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), mute = FakeMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), hearing = Hearing(.heard), holds = Locked<[PauseHold]>([])
        let arbiter = await mutedWhileQuietForDisconnect(player, clock: clock, hearing: hearing, mute: mute, published: published,
                                                         holds: holds, scheduler: scheduler, resumes: false)
        clock.advance(by: 5)
        let judged = [PlaybackArbiter.pauseTail, PlaybackArbiter.outputMoveAllowance].map { clock.now.addingTimeInterval($0) }
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        for _ in 0..<50 where mute.unmuteCount == 0 { // the resume's wait, if it has one
            await scheduler.completeNext()
            await Task.yield()
        }
        await TestWait.until { mute.unmuteCount == 1 }
        await arbiter.waitUntilIdle()
        #expect(mute.unmuteCount == 1) // still heard, all the same
        #expect(await !arbiter.pausedByUs)
        #expect(await !arbiter.mute.outlastsApps)
        #expect(await arbiter.playerState == .paused) // shown paused, not playing (N-1)
        #expect(published.state == .musicIdle)
        #expect(!hearing.since.contains { $0.map(judged.contains) ?? false })
        #expect(await player.playCallCount == 0)
    }

    @Test("heard just as it says it's paused (its pause's tail), then not, the player isn't muted")
    func heardTailWhileSayingPausedNotMuted() async {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), mute = FakeMute()
        let scheduler = ManualDebounceScheduler(), hearing = Hearing(.heard)
        let arbiter = PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: scheduler,
                                      clock: { clock.now }, hearsPlayer: { await hearing.answer(since: $0) },
                                      inputToPlayer: { _ in false }, playerMute: mute)
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await arbiter.waitForPause()
        hearing.now = .silent
        clock.advance(by: PlaybackArbiter.silentRecheckInterval)
        await scheduler.completeNext()
        await arbiter.waitForPause()
        await arbiter.waitUntilIdle()
        #expect(mute.muteCount == 0)
        #expect(await arbiter.pausedByUs == false)
    }

    @Test("muted while it said it's paused, the player going silent is only unmuted: no pause of AutoHush's to resume")
    func mutedWhileSayingPausedSilentUnmuted() async {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), mute = FakeMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), hearing = Hearing(.heard)
        let arbiter = PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: scheduler,
                                      clock: { clock.now }, onStatusUpdate: statuses(playback: { published.set($0) }),
                                      hearsPlayer: { await hearing.answer(since: $0) },
                                      inputToPlayer: { _ in false }, playerMute: mute)
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await arbiter.waitForPause()
        clock.advance(by: PlaybackArbiter.silentRecheckInterval)
        await scheduler.completeNext()
        await arbiter.waitForPause()
        await arbiter.waitUntilIdle()
        #expect(mute.muteCount == 1)
        hearing.now = .silent
        await nextLook(scheduler, arbiter, clock: clock)
        #expect(mute.unmuteCount == 1)
        #expect(await arbiter.pausedByUs == false)
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await arbiter.waitUntilIdle()
        #expect(await player.playCallCount == 0)
    }

    @Test("a mute made while it said it's paused counts for that pause only: muted in place of a later pause, its silence is that pause, still muted")
    func mutedWhileSayingPausedForgotten() async {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), mute = FakeMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), hearing = Hearing(.heard)
        let arbiter = PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: scheduler,
                                      clock: { clock.now }, onStatusUpdate: statuses(playback: { published.set($0) }),
                                      hearsPlayer: { await hearing.answer(since: $0) },
                                      inputToPlayer: { _ in false }, playerMute: mute)
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await arbiter.waitForPause()
        clock.advance(by: PlaybackArbiter.silentRecheckInterval)
        await scheduler.completeNext()
        await arbiter.waitForPause()
        await arbiter.waitUntilIdle()
        hearing.now = .silent
        await nextLook(scheduler, arbiter, clock: clock) // only unmuted: that pause is over
        #expect(mute.muteCount == 1 && mute.unmuteCount == 1)
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await arbiter.waitUntilIdle()

        // Later, playing: its pause doesn't take, so it's muted in its place.
        await player.setState(.playing)
        await arbiter.handlePlayerStateChange(.playing)
        await arbiter.waitUntilIdle()
        clock.advance(by: 10)
        hearing.now = .heard
        let pauses = await player.pauseCallCount
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await TestWait.until { await player.pauseCallCount == pauses + 1 }
        await arbiter.waitUntilIdle()
        await player.setState(.playing) // its pause didn't take
        await firstLook(scheduler, arbiter, clock: clock)
        #expect(mute.muteCount == 2)
        hearing.now = .silent
        await nextLook(scheduler, arbiter, clock: clock)
        #expect(mute.unmuteCount == 1) // kept until it plays again
        #expect(await arbiter.pausedByUs)
    }

    @Test("an app that can only be muted, said to play during the pause (the menu's Unmute), is the user's: left playing, not muted again")
    func muteOnlyAppUnmutedIsTheirs() async {
        let player = MockMusicPlayer(pausesByMuting: true), mute = FakeMute(), published = LastPublished()
        let arbiter = PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: ManualDebounceScheduler(),
                                      onStatusUpdate: statuses(playback: { published.set($0) }),
                                      hearsPlayer: { _ in .heard }, inputToPlayer: { _ in false }, playerMute: mute)
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await TestWait.until { await player.pauseCallCount == 1 }
        await arbiter.waitForPause()
        await player.setState(.playing)
        await arbiter.handlePlayerStateChange(.playing)
        #expect(await arbiter.pausedByUs == false)
        #expect(published.state == .musicPlaying)
        #expect(mute.muteCount == 0)
    }

    @Test("muted in place of the pause, the menu's Unmute lifts the mute: the user's, not paused or muted again while the apps play")
    func unmuteInsteadIsTheirs() async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakeMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler()
        let arbiter = await mutedForAnotherApp(player, clock: clock, mute: mute, published: published, scheduler: scheduler)
        await arbiter.unmuteInstead()
        await TestWait.until { mute.unmuteCount == 1 }
        await arbiter.waitUntilIdle()
        #expect(await arbiter.pausedByUs == false)
        #expect(published.state == .musicPlaying)
        await arbiter.handlePlayerHeard() // heard as it plays: theirs
        await arbiter.waitUntilIdle()
        #expect(mute.muteCount == 1)
        #expect(await player.pauseCallCount == 1)
    }

    @Test("muted, AntiDot mode turned on pauses the player for real and lifts the mute at once; still AutoHush's pause, resumed with the apps")
    func mutedAntiDotPausesAndUnmutes() async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakeMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), mutedInstead = Locked<[Bool]>([])
        let arbiter = await mutedForAnotherApp(player, clock: clock, mute: mute, published: published,
                                        mutedInstead: mutedInstead, scheduler: scheduler)
        await arbiter.setTapsAllowed(false)
        #expect(await player.pauseCallCount == 2)
        #expect(await player.uncoveredPauses == 1) // the mute goes: a player's backups at once
        #expect(mute.unmuteCount == 1)
        #expect(mutedInstead.value == [true, false])
        #expect(published.state == .pausedByMonitor)
        await arbiter.setTapsAllowed(true) // measuring again: nothing to do
        #expect(mute.unmuteCount == 1)
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await TestWait.until { await player.playCallCount == 1 }
    }
}
