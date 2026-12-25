import Foundation
import Testing
@testable import AutoHushKit
import AutoHushTestSupport

// While that sound is waited for: the watch's look, the pause ending,
// the apps stopping, a kept pause's press.
extension PlaybackArbiterTests {
    @Test("its real pause refused as the output goes away, as an app plays: held as long as its sound would be judged, so the watch's look doesn't read the move's gap as its pause; it stays muted, its pause kept (C2-REF-1)")
    func quietMuteRefusedAtDisconnectHeldThroughGap() async {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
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

    @Test("the pause ended while its sound is waited for, or while a refused press is held (a relaunch the watch can't mute again): the check ends there, not judged again, nothing forgotten or unmuted again (T-H2 of round 9)",
          arguments: [false, true])
    func quietMuteEndedWhileCheckWaitsAfterDisconnect(refused: Bool) async {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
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
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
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

    @Test("the apps stopping while that sound is waited for (often with the disconnect) wait for its verdict: heard (an app keeping its output open), it stays muted, its pause kept; silent, or no longer measured (its output closed: the player untapped), unmuted, its pause the user's, never resumed (R3-1, the user's pick, 2026-12-04)",
          arguments: [PlayerHearing.heard, .silent, .unknown], [true, false])
    func quietMuteAppsStopWhileMeasuredAfterDisconnect(verdict: PlayerHearing, resumes: Bool) async {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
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
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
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
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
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

    @Test("its pause kept for another reason (Resume playback off), that press still under way as the output goes away: the disconnect's waits for it, and the mute is left to the check's verdict, heard, it stays muted, its pause kept (F3 of round 5, R6-1)")
    func quietMuteKeptPressLeavesMuteToDisconnectCheck() async {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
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
        await TestWait.until { await arbiter.outputGonePresses.asked == 2 } // its press waits its turn
        await press.open() // the kept pause's press took
        await arbiter.waitUntilIdle() // its keepPaused, over
        #expect(mute.unmuteCount == 0)
        await TestWait.until { done.value || scheduler.scheduledDelays.last == 2 }
        hearing.now = .heard // on the next output
        clock.advance(by: 2)
        guard await finishCheck(disconnect, done: done, scheduler: scheduler) else { return }
        await arbiter.waitUntilIdle()
        #expect(mute.unmuteCount == 0)
        #expect(await arbiter.mute.outlastsApps)
        #expect(await player.playCallCount == 0)
    }

    @Test("its pause kept for another reason (Resume playback off), that press refused with the check as the output goes away begun, its press waiting: still left to the check's verdict, not kept on its own (C2-R-1)")
    func quietMuteKeptPressRefusedLeavesMuteToDisconnectCheck() async {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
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
        await TestWait.until { await arbiter.outputGonePresses.asked == 2 } // its press waits its turn
        await player.setFailPause(StubError.failed) // the kept pause's press, refused
        await player.setBeforePause { await player.setFailPause(nil) } // the disconnect's, taken
        await press.open()
        await arbiter.waitUntilIdle()
        #expect(await !arbiter.mute.outlastsApps) // not kept on its own
        await TestWait.until { done.value || scheduler.scheduledDelays.last == 2 }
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
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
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
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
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
}
