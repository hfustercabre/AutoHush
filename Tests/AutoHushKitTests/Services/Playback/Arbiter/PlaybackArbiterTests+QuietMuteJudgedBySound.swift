import Foundation
import Testing
@testable import AutoHushKit
import AutoHushTestSupport

// Muted while it said it's paused, the output going away as an app plays:
// its real pause judged by its sound (C-2 of 1.4.4's review).
extension PlaybackArbiterTests {
    /// Heard while it says it's paused, as another app plays: muted a moment
    /// later, past a pause's tail (`mutesHeardWhileQuiet`), with Pause on
    /// disconnect on (and Resume playback off, if `resumes` is false). Its
    /// holds are told to `holds`. `muting`: a player that taps its own sound
    /// (`MockMutingMusicPlayer`), so its `forgetPause` is logged.
    func mutedWhileQuietForDisconnect(_ player: MockMusicPlayer, clock: ManualClock, hearing: Hearing, mute: FakePlayerMute,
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
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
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

    @Test("that sound not measured long enough since then yet is waited for, then judged: heard, the pause is refused, still muted (C-2 of 1.4.4's review)")
    func quietMuteMeasuredAfterDisconnect() async {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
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
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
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
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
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
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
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

    @Test("its real pause gone through as the output goes away, its sound heard only later than the whole hold (a tick's lag, or the Mac's clock set back during the press): each look waits as long as the monitor says, so the looks don't run out before it's heard; heard, it stays muted, its pause kept (R12-1)",
          arguments: [0.2, 5.0])
    func quietMuteLooksWaitAsLongAsMeasured(beyondHold: TimeInterval) async {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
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

    @Test("muted while it said it's paused, its pause kept as the apps stop (Resume playback off), its real pause gone through is taken as paused, not judged by its sound: unmuted, as before (the user's C-2 is the output going away)")
    func quietMuteKeptWithoutDisconnectNotJudgedBySound() async {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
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
}
