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
    /// holds are told to `holds`.
    func mutedWhileQuietForDisconnect(_ player: MockMusicPlayer, clock: ManualClock, hearing: Hearing, mute: FakeMute,
                                      published: LastPublished, holds: Locked<[PauseHold]>,
                                      scheduler: ManualDebounceScheduler, resumes: Bool = true) async -> PlaybackArbiter {
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        configuration.resumesPlayback = resumes
        let playback = statuses(playback: { published.set($0) }), told = pauseHoldChanges(mute: { holds.append($0) })
        let arbiter = PlaybackArbiter(player: player, configuration: configuration, debounceScheduler: scheduler,
                                      clock: { clock.now }, onStatusUpdate: { playback($0); told($0) },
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

    @Test("muted while it said it's paused, the output going away as an app plays: its real pause, gone through, is judged by its sound past the pause's tail; still heard, it's refused: it stays muted, shown as Muted with Unmute, its pause kept and still tried (C-2 of 1.4.4's review, the user's pick, 2026-12-04)")
    func quietMuteHeardAfterDisconnectStaysMuted() async {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), mute = FakeMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), hearing = Hearing(.heard), holds = Locked<[PauseHold]>([])
        let arbiter = await mutedWhileQuietForDisconnect(player, clock: clock, hearing: hearing, mute: mute,
                                                         published: published, holds: holds, scheduler: scheduler)
        clock.advance(by: 5)
        await arbiter.handleOutputDisconnected()
        await arbiter.waitUntilIdle()
        #expect(await player.pauseCallCount == 1) // its real pause, pressed
        // Its sound counted from the press, past the pause's tail.
        #expect(hearing.since.last == .some(clock.now.addingTimeInterval(PlaybackArbiter.pauseTail)))
        #expect(mute.unmuteCount == 0)
        #expect(await arbiter.pausedByUs)
        #expect(await arbiter.mute.outlastsApps)
        #expect(published.state == .pausedByMonitor)
        #expect(holds.value.last == PauseHold(mute: .tap(whileQuiet: true), kept: true)) // Muted, with Unmute
        #expect(await player.playCallCount == 0)
    }

    @Test("that sound not measured long enough past the pause's tail yet is waited for, then judged: heard, the pause is refused, still muted (C-2 of 1.4.4's review)")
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
        while !done.value { // the look that was pending, then the wait
            await scheduler.completeNext()
            await Task.yield()
        }
        await disconnect.value
        await arbiter.waitUntilIdle()
        #expect(mute.unmuteCount == 0)
        #expect(await arbiter.mute.outlastsApps)
        #expect(holds.value.last == PauseHold(mute: .tap(whileQuiet: true), kept: true))
    }

    @Test("muted while it said it's paused, the output going away as an app plays: silent past the pause's tail, or not measured (AntiDot mode), its real pause took, as before: unmuted, its pause over, the user's (C-2 of 1.4.4's review)",
          arguments: [PlayerHearing.silent, .unknown])
    func quietMuteSilentAfterDisconnectUnmuted(_ after: PlayerHearing) async {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), mute = FakeMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), hearing = Hearing(.heard), holds = Locked<[PauseHold]>([])
        let arbiter = await mutedWhileQuietForDisconnect(player, clock: clock, hearing: hearing, mute: mute,
                                                         published: published, holds: holds, scheduler: scheduler)
        hearing.now = after
        await arbiter.handleOutputDisconnected()
        await TestWait.until { mute.unmuteCount == 1 }
        await arbiter.waitUntilIdle()
        #expect(await player.pauseCallCount == 1)
        #expect(await !arbiter.pausedByUs)
        #expect(holds.value.last == PauseHold())
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await arbiter.waitUntilIdle()
        #expect(await player.playCallCount == 0)
    }

    @Test("that sound still not measured at the third look, the real pause is taken as one that took, with no wait after the last look: unmuted, its pause over (C-2 of 1.4.4's review)")
    func quietMuteNeverMeasuredAfterDisconnectUnmuted() async {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), mute = FakeMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), hearing = Hearing(.heard), holds = Locked<[PauseHold]>([])
        let arbiter = await mutedWhileQuietForDisconnect(player, clock: clock, hearing: hearing, mute: mute,
                                                         published: published, holds: holds, scheduler: scheduler)
        clock.advance(by: 5)
        let judged = clock.now.addingTimeInterval(PlaybackArbiter.pauseTail)
        hearing.now = .measuring(remaining: 0.7)
        let done = Locked(false)
        let disconnect = Task {
            await arbiter.handleOutputDisconnected()
            done.value = true
        }
        while !done.value { // each wait, as it's made
            await scheduler.completeNext()
            await Task.yield()
        }
        await disconnect.value
        await arbiter.waitUntilIdle()
        #expect(hearing.since.filter { $0 == judged }.count == PlaybackArbiter.quietPauseLooks)
        // A wait between looks, none after the last.
        #expect(scheduler.scheduledDelays.filter { $0 == 0.7 }.count == PlaybackArbiter.quietPauseLooks - 1)
        #expect(mute.unmuteCount == 1)
        #expect(await !arbiter.pausedByUs)
        #expect(holds.value.last == PauseHold())
    }

    @Test("the apps stopping while that sound is waited for end the mute: the real pause isn't judged again, nothing of it kept (C-2 of 1.4.4's review)")
    func quietMuteEndedWhileMeasuredAfterDisconnect() async {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), mute = FakeMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), hearing = Hearing(.heard), holds = Locked<[PauseHold]>([])
        let arbiter = await mutedWhileQuietForDisconnect(player, clock: clock, hearing: hearing, mute: mute,
                                                         published: published, holds: holds, scheduler: scheduler)
        clock.advance(by: 5)
        let judged = clock.now.addingTimeInterval(PlaybackArbiter.pauseTail)
        hearing.now = .measuring(remaining: 0.7)
        let done = Locked(false)
        let disconnect = Task {
            await arbiter.handleOutputDisconnected()
            done.value = true
        }
        await TestWait.until { done.value || scheduler.scheduledDelays.last == 0.7 }
        hearing.now = .heard
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await TestWait.until { mute.unmuteCount == 1 }
        while !done.value {
            await scheduler.completeNext()
            await Task.yield()
        }
        await disconnect.value
        await arbiter.waitUntilIdle()
        #expect(hearing.since.filter { $0 == judged }.count == 1)
        #expect(await !arbiter.mute.outlastsApps)
        #expect(holds.value.last?.isMutedWhileQuiet != true)
    }

    @Test("muted while it said it's paused, its pause kept as the apps stop (Resume playback off), its real pause gone through is taken as paused, not judged by its sound: unmuted, as before (the user's C-2 is the output going away)")
    func quietMuteKeptWithoutDisconnectNotJudgedBySound() async {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), mute = FakeMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), hearing = Hearing(.heard), holds = Locked<[PauseHold]>([])
        let arbiter = await mutedWhileQuietForDisconnect(player, clock: clock, hearing: hearing, mute: mute, published: published,
                                                         holds: holds, scheduler: scheduler, resumes: false)
        clock.advance(by: 5)
        let judged = clock.now.addingTimeInterval(PlaybackArbiter.pauseTail)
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
        #expect(!hearing.since.contains(judged))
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
