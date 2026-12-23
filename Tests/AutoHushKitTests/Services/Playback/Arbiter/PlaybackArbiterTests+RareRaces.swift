import Foundation
import Testing
@testable import AutoHushKit
import AutoHushTestSupport

// The rare races left after the race fixes' review (A4, C2-REF-2 and the
// others listed on 2026-12-07).
extension PlaybackArbiterTests {
    @Test("paused for an app, the player started again by itself, the output going away while the mute standing for its pause is made: paused for real at once, not held again, never unmuted or resumed on the next output once the app stops (A4)")
    func outputGoneDuringRestartMuteTap() async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler()
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        let arbiter = await pausedForAnotherApp(player, clock: clock, mute: mute, published: published,
                                                configuration: configuration, scheduler: scheduler)
        await player.setState(.playing) // started again by itself
        mute.whileMuting = {
            mute.whileMuting = nil
            await arbiter.handleOutputDisconnected()
        }
        await firstLook(scheduler, arbiter, clock: clock) // heard: its restart muted
        #expect(mute.muteCount == 1)
        #expect(await !arbiter.pausedByUs)
        #expect(await player.uncoveredPauses == 1) // paused for real, as the output went
        #expect(mute.unmuteCount == 1)
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await arbiter.waitUntilIdle()
        #expect(await player.state == .paused)
        #expect(await player.playCallCount == 0)
    }

    @Test("paused for an app, the player started again by itself, a take-back of a press as the output went away handled while the mute standing for its pause is made: paused for real at once, not held again, never unmuted or resumed on the next output once the app stops (A4's other ways in; C-1 of 1.4.13's review)")
    func outputGoneTakenBackDuringRestartMuteTap() async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler()
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        let arbiter = await pausedForAnotherApp(player, clock: clock, mute: mute, published: published,
                                                configuration: configuration, scheduler: scheduler)
        await player.setState(.playing) // started again by itself
        mute.whileMuting = {
            mute.whileMuting = nil
            await arbiter.handleOutputGoneTakenBack(handedOver: true)
        }
        await firstLook(scheduler, arbiter, clock: clock) // heard: its restart muted
        #expect(mute.muteCount == 1)
        #expect(await !arbiter.pausedByUs)
        #expect(await player.uncoveredPauses == 1) // paused for real, as the output went
        #expect(mute.unmuteCount == 1)
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await arbiter.waitUntilIdle()
        #expect(await player.state == .paused)
        #expect(await player.playCallCount == 0)
    }

    @Test("paused for an app, the player started again by itself, the output going away while its restart mute is made, that pause then refused while the app plays: unmuted, its pause failed, shown so, never held again (A4)")
    func outputGoneDuringRestartMuteTapRefused() async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler()
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        let arbiter = await pausedForAnotherApp(player, clock: clock, mute: mute, published: published,
                                                configuration: configuration, scheduler: scheduler)
        await player.setState(.playing) // started again by itself
        mute.whileMuting = {
            mute.whileMuting = nil
            await arbiter.handleOutputDisconnected()
            await player.setFailPause(MusicPlayerError.playerCommandFailed(.pressFailed))
        }
        await firstLook(scheduler, arbiter, clock: clock)
        #expect(await !arbiter.pausedByUs)
        #expect(mute.unmuteCount == 1)
        #expect(await arbiter.pauseFailure != nil) // "Couldn't pause", with Try Again
    }

    @Test("paused for an app, the player started again by itself, AntiDot mode turned on as its restart mute is made, the output going away during the real pause that mode then presses, which takes, the disconnect's own press waiting for it to end (two toggles at once would play it on the next output: C-2 of 1.4.13's review), then refused: the pause is the user's, unmuted, never resumed on the next output once the app stops, the ending told and a player's own mute let go too (row 11 of the 1.4.12 races; its mutation run)",
          arguments: [false, true])
    func outputGoneDuringAntiDotPauseOfRestartMute(muting: Bool) async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), taps = Locked(true), made = Locked(0), done = Locked(false)
        let holds = Locked<[PauseHold]>([])
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        let arbiter = await pausedForAnotherApp(player, clock: clock, mute: mute, published: published,
                                                configuration: configuration, tapsAllowed: taps, scheduler: scheduler,
                                                muting: muting, holds: holds)
        await player.setState(.playing) // started again by itself
        // As the pipeline does: the flag first, then the arbiter told.
        mute.whileMuting = {
            mute.whileMuting = nil
            taps.value = false
            await arbiter.setTapsAllowed(false)
        }
        let presses = arbiter.outputGonePresses
        await player.setBeforePause { // AntiDot mode's real pause, before it answers
            await player.setBeforePause { // the disconnect's own press, once that mode's has ended
                await player.setBeforePause(nil)
                await TestWait.until { mute.unmuteCount == 1 } // that mode's press answered: unmuted
                await player.setFailPause(MusicPlayerError.playerCommandFailed(.pressFailed))
            }
            made.value = scheduler.scheduledDelays.count
            #expect(await presses.asked == 1) // in the player's turn (C-2 of 1.4.13's review)
            Task {
                await arbiter.handleOutputDisconnected()
                done.value = true
            }
            // The disconnect's press waits its turn, not pressed meanwhile.
            await TestWait.until {
                if await presses.asked == 2 { return true }
                return await player.pauseCallCount > 2
            }
            try? await Task.sleep(for: .milliseconds(50))
            #expect(await player.pauseCallCount == 2) // the app's, AntiDot mode's
        }
        // Told as a check under way while a mute of its own is let go, so a
        // take-back or quit then reads it (C-3 of 1.4.13's review; here the
        // disconnect's own check still tells it).
        let toldWhileForgetting = Locked<Bool?>(nil)
        await (arbiter.player as? MockMutingMusicPlayer)?.setWhileForgetting {
            toldWhileForgetting.value = holds.value.last?.outputGone
        }
        await firstLook(scheduler, arbiter, clock: clock) // heard: its restart muted, then paused for real
        #expect(mute.muteCount == 1)
        #expect(await player.uncoveredPauses == 1) // AntiDot mode's real pause
        #expect(toldWhileForgetting.value == (muting ? true : nil))
        #expect(holds.value.last == (await arbiter.pauseHold)) // its ending told over, the check or not
        // Refused once that mode's press had ended the mute: nothing left to hold.
        guard await endHold(after: made.value, expecting: nil, done: done, scheduler: scheduler) else { return }
        await arbiter.waitUntilIdle()
        #expect(await player.pauseCallCount == 3) // the app's, AntiDot mode's, the disconnect's (refused)
        #expect(mute.unmuteCount == 1)
        #expect(await !arbiter.pausedByUs) // the user's
        #expect(published.state == .musicIdle)
        // A mute of its own standing in for the pause is let go too (`forgetPause`).
        #expect(await player.commandLog.contains("forgetPause") == muting)
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await arbiter.waitUntilIdle()
        #expect(await player.state == .paused)
        #expect(await player.playCallCount == 0) // never resumed on the next output
    }

    @Test("paused for an app, the player started again by itself, AntiDot mode turned on as its restart mute is made while another monitoring presses the player as the output went away, the output going away here as that mode's real pause waits its turn, the disconnect's own press after it, refused or not: that mode's real pause is still pressed, by its backups at once, before it's unmuted (C-2 of 1.4.13's review, F1 of its fix's); the pause is the user's, never resumed on the next output once the app stops",
          arguments: [false, true])
    func antiDotPausePressedThoughDisconnectWaits(refused: Bool) async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), taps = Locked(true), gate = Gate(), done = Locked(false)
        let unmutedAtItsPress = Locked<Int?>(nil)
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        let arbiter = await pausedForAnotherApp(player, clock: clock, mute: mute, published: published,
                                                configuration: configuration, tapsAllowed: taps, scheduler: scheduler)
        let presses = arbiter.outputGonePresses
        await player.setState(.playing) // started again by itself
        let other = Task { await presses.run(player.bundleID) { await gate.wait() } } // another monitoring's press
        await TestWait.until { await presses.asked == 1 }
        mute.whileMuting = {
            mute.whileMuting = nil
            taps.value = false // AntiDot mode turned on as its tap is made
        }
        clock.advance(by: PlaybackArbiter.restartWatchDelay)
        await scheduler.completeNext() // the first look: heard, muted, then that mode's real pause asked for
        await TestWait.until { await presses.asked == 2 } // it waits its turn
        Task {
            await arbiter.handleOutputDisconnected()
            done.value = true
        }
        await TestWait.until { await presses.asked == 3 } // the disconnect's press waits after it
        await player.setBeforePause { // that mode's real pause
            unmutedAtItsPress.value = mute.unmuteCount
            await player.setBeforePause { // the disconnect's press, answering once that mode has unmuted it
                await player.setBeforePause(nil)
                await TestWait.until { mute.unmuteCount == 1 }
                if refused { await player.setFailPause(MusicPlayerError.playerCommandFailed(.pressFailed)) }
            }
        }
        let made = scheduler.scheduledDelays.count
        await gate.open()
        await other.value
        // Its mute ended by then: nothing held, refused or not.
        guard await endHold(after: made, expecting: nil, done: done, scheduler: scheduler) else { return }
        await arbiter.waitUntilIdle()
        #expect(await player.uncoveredPauses == 1) // AntiDot mode's real pause, by its backups at once
        #expect(unmutedAtItsPress.value == 0) // pressed before it's unmuted
        #expect(await player.pauseCallCount == 3) // the app's, AntiDot mode's, the disconnect's
        #expect(mute.unmuteCount == 1)
        #expect(await !arbiter.pausedByUs) // the user's
        #expect(await arbiter.pauseFailure == nil)
        #expect(published.state == .musicIdle)
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await arbiter.waitUntilIdle()
        #expect(await player.state == .paused)
        #expect(await player.playCallCount == 0) // never resumed on the next output
    }

    @Test("paused for an app, the player started again by itself, AntiDot mode turned on as its restart mute is made while another monitoring presses the player as the output went away, the menu's Unmute as that mode's real pause waits its turn: that pause isn't pressed, the player playing on, the user's, not paused, unmuted once only (C-2 of 1.4.13's review: re-checked in its turn)")
    func antiDotPauseNotPressedAfterUnmuteInItsTurn() async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), taps = Locked(true), gate = Gate()
        let arbiter = await pausedForAnotherApp(player, clock: clock, mute: mute, published: published,
                                                tapsAllowed: taps, scheduler: scheduler)
        let presses = arbiter.outputGonePresses
        await player.setState(.playing) // started again by itself
        let other = Task { await presses.run(player.bundleID) { await gate.wait() } } // another monitoring's press
        await TestWait.until { await presses.asked == 1 }
        mute.whileMuting = {
            mute.whileMuting = nil
            taps.value = false // AntiDot mode turned on as its tap is made
        }
        clock.advance(by: PlaybackArbiter.restartWatchDelay)
        await scheduler.completeNext() // the first look: heard, muted, then that mode's real pause asked for
        await TestWait.until { await presses.asked == 2 } // it waits its turn
        await arbiter.unmuteInstead() // the menu's Unmute meanwhile
        await TestWait.until { mute.unmuteCount == 1 }
        await gate.open()
        await other.value
        await arbiter.waitUntilIdle()
        #expect(await player.uncoveredPauses == 0) // not pressed in its turn
        #expect(await player.pauseCallCount == 1) // the app's only
        #expect(mute.unmuteCount == 1)
        #expect(await !arbiter.pausedByUs) // the user's
        #expect(await arbiter.playerState == .playing) // not taken as paused
        #expect(published.state == .musicPlaying)
        #expect(await player.state == .playing)
    }

    @Test("muted in place of the pause, AntiDot mode turned on while another monitoring presses the player as the output went away, monitoring stopped (AutoHush quits) as that mode's real pause waits its turn, the turn coming as the stop sets the volume back: that pause isn't pressed, the music left playing, unmuted (C-1 of 1.4.19's review)")
    func antiDotPauseNotPressedOnceStopped() async throws {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), taps = Locked(true), gate = Gate(), fadeGate = Gate()
        let holdsFade = Locked(false), fadeHeld = Locked(false)
        let arbiter = await pausedForAnotherApp(player, clock: clock, mute: mute, published: published, tapsAllowed: taps,
                                                scheduler: scheduler, fadeSleep: { _ in
            if holdsFade.value { fadeHeld.value = true; await fadeGate.wait() }
        })
        await player.setState(.playing) // its pause didn't take
        await firstLook(scheduler, arbiter, clock: clock) // heard: muted
        try #require(mute.muteCount == 1)
        // A fade under way, its volume to be set back by the stop: the stop's
        // way to the arbiter's turn, held there.
        await player.setVolumeLevel(50)
        await arbiter.fader.setDurations(fadeOut: 1, fadeIn: 0)
        holdsFade.value = true
        let fade = Task { try? await arbiter.fader.fadeOutAndPause() }
        await TestWait.until { fadeHeld.value }
        let presses = arbiter.outputGonePresses
        let other = Task { await presses.run(player.bundleID) { await gate.wait() } } // another monitoring's press
        await TestWait.until { await presses.asked == 1 }
        taps.value = false // AntiDot mode turned on
        let antiDot = Task { await arbiter.setTapsAllowed(false) }
        await TestWait.until { await presses.asked == 2 } // its real pause waits its turn
        await player.setBeforeVolumeSet {
            await player.setBeforeVolumeSet(nil)
            await gate.open() // its turn comes as the stop sets the volume back
            await other.value
            await antiDot.value
        }
        await arbiter.shutdown()
        await fadeGate.open()
        _ = await fade.value
        #expect(await player.uncoveredPauses == 0) // not pressed once stopped
        #expect(await player.pauseCallCount == 1) // the app's only
        #expect(mute.unmuteCount == 1) // the stop lifted the mute
        #expect(await player.state == .playing)
    }

    @Test("muted in place of the pause, AntiDot mode turned on while another monitoring presses the player as the output went away, the player found silent (it paused itself) as that mode's real pause waits its turn: that pause isn't pressed, but the mute kept in its pause is lifted all the same, no tap left in AntiDot mode; still AutoHush's pause, resumed with the apps (C-2 of 1.4.13's review: re-checked in its turn)")
    func antiDotLiftsMuteKeptInPauseInItsTurn() async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let hearing = Hearing(.heard), scheduler = ManualDebounceScheduler(), taps = Locked(true), gate = Gate()
        let arbiter = await pausedForAnotherApp(player, clock: clock, hearing: hearing, mute: mute, published: published,
                                                tapsAllowed: taps, scheduler: scheduler)
        await player.setState(.playing) // its pause didn't take
        await firstLook(scheduler, arbiter, clock: clock) // heard: muted
        #expect(mute.muteCount == 1)
        let presses = arbiter.outputGonePresses
        let other = Task { await presses.run(player.bundleID) { await gate.wait() } } // another monitoring's press
        await TestWait.until { await presses.asked == 1 }
        taps.value = false // AntiDot mode turned on
        let antiDot = Task { await arbiter.setTapsAllowed(false) }
        await TestWait.until { await presses.asked == 2 } // its real pause waits its turn
        await player.setState(.paused) // it paused itself
        hearing.now = .silent
        clock.advance(by: PlaybackArbiter.silentRecheckInterval)
        await scheduler.completeNext() // the look: silent, paused, the mute kept in its pause
        await TestWait.until { await !arbiter.mutedInstead }
        #expect(mute.unmuteCount == 0)
        await gate.open()
        await other.value
        await antiDot.value
        await arbiter.waitUntilIdle()
        #expect(await player.uncoveredPauses == 0) // paused already: not pressed
        #expect(await player.pauseCallCount == 1) // the app's only
        #expect(mute.unmuteCount == 1) // no tap left in AntiDot mode
        #expect(await arbiter.pausedByUs) // still AutoHush's pause
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await TestWait.until { await player.playCallCount == 1 } // resumed with the apps
        #expect(mute.unmuteCount == 1)
    }

    @Test("a kept pause's real pause pressed slowly (Resume playback off), the menu's Unmute and then a new app's pause meanwhile, that old press then taking: the newer pause stands, AutoHush's, muted if refused, not ended by the old press (C2-REF-2)",
          arguments: [false, true])
    func keptPauseTookLeavesNewerPause(newRefused: Bool) async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), ran = Locked(false)
        var configuration = AppConfiguration.testing
        configuration.resumesPlayback = false
        let arbiter = await mutedForAnotherApp(player, clock: clock, mute: mute, published: published,
                                               configuration: configuration, scheduler: scheduler)
        let unmutes = mute.unmuteCount
        await player.setBeforePause { // the kept pause's real pause, slow
            guard !ran.value else { return }
            ran.value = true
            await arbiter.unmuteInstead()
            if newRefused { await player.setFailPause(MusicPlayerError.playerCommandFailed(.pressFailed)) }
            await arbiter.sourceChanged("org.example.other", playing: true)
            await arbiter.waitForPause()
            await player.setFailPause(nil) // that old press takes
        }
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await arbiter.waitUntilIdle()
        await player.setBeforePause(nil)
        #expect(ran.value)
        #expect(await arbiter.pausedByUs) // the newer pause stands
        #expect(published.state == .pausedByMonitor)
        if newRefused {
            #expect(await arbiter.mutedInstead)
            #expect(mute.unmuteCount == unmutes + 1) // only the Unmute's
        }
    }

    @Test("paused, an app starting, the user pressing Play in the player as AutoHush's pause reads it: that start is judged as any start while apps play, the user's left playing; with no input from them, paused for the app (R5-2)",
          arguments: [true, false])
    func userStartDuringPauseReadJudged(userInput: Bool) async {
        let player = MockMusicPlayer(state: .paused), input = Locked<Date?>(nil), published = LastPublished()
        await player.setVolumeLevel(60)
        let arbiter = PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: ManualDebounceScheduler(),
                                      fadeSleep: { _ in }, onStatusUpdate: statuses(playback: { published.set($0) }),
                                      inputToPlayer: { after in input.value.map { $0 > after } ?? false })
        await arbiter.handlePlayerStateChange(.paused)
        await player.setBeforeStateAnswer { // the pause's read: the user plays it meanwhile
            await player.setBeforeStateAnswer(nil)
            if userInput { input.value = SteadyClock.now() }
            await player.setState(.playing)
        }
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await arbiter.waitForPause()
        await arbiter.waitUntilIdle()
        if userInput {
            #expect(await player.pauseCallCount == 0)
            #expect(await arbiter.pause.leftToUser)
            #expect(published.state == .musicPlaying)
        } else {
            #expect(await player.pauseCallCount == 1)
            #expect(published.state == .pausedByMonitor)
        }
    }

    @Test("paused for an app, the player started again by itself, unreported, another app starting as the user's click is recent: that pause's read doesn't take it as the user's start, the pause is AutoHush's, made again (D1 of R5-2's review)")
    func restartDuringHeldPauseNotJudgedAsStart() async {
        let player = MockMusicPlayer(), clock = ManualClock(), published = LastPublished()
        let arbiter = await pausedForAnotherApp(player, clock: clock, userPlayed: Locked(true), published: published,
                                                fadeSleep: { _ in })
        #expect(await arbiter.pausedByUs)
        await player.setState(.playing) // by itself, not reported yet
        await arbiter.sourceChanged("org.example.other", playing: true)
        await arbiter.waitForPause()
        await arbiter.waitUntilIdle()
        #expect(await !arbiter.pause.leftToUser)
        #expect(await player.pauseCallCount == 2)
        #expect(await arbiter.pausedByUs)
    }

    /// Muted while it said it's paused, a disconnect handled in a task, the
    /// clock moved past the quiet mute's setup. `done` is set as it ends.
    private func quietMuteDisconnect(_ arbiter: PlaybackArbiter, done: Locked<Bool>) -> Task<Void, Never> {
        Task {
            await arbiter.handleOutputDisconnected()
            done.value = true
        }
    }

    @Test("muted while it said it's paused, the output going away: shown as paused, with the mute's Unmute, from the check's start, not as a stale Playing; its pause taken, Not playing (C2-INT-1, N-1)")
    func quietMuteCheckShownFromItsStart() async {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), hearing = Hearing(.heard), holds = Locked<[PauseHold]>([])
        let arbiter = await mutedWhileQuietForDisconnect(player, clock: clock, hearing: hearing, mute: mute,
                                                         published: published, holds: holds, scheduler: scheduler)
        clock.advance(by: 5)
        published.set(.musicPlaying) // as last shown, stale
        hearing.now = .measuring(remaining: 0.7)
        let done = Locked(false), disconnect = quietMuteDisconnect(arbiter, done: done)
        await TestWait.until { done.value || scheduler.scheduledDelays.last.map { abs($0 - 0.7) < 0.001 } == true }
        #expect(!done.value) // its sound waited for
        #expect(published.state == .pausedByMonitor)
        hearing.now = .silent
        clock.advance(by: 3)
        guard await finishCheck(disconnect, done: done, scheduler: scheduler) else { return }
        await TestWait.until { mute.unmuteCount == 1 }
        await arbiter.waitUntilIdle()
        #expect(mute.unmuteCount == 1)
        #expect(published.state == .musicIdle)
    }

    @Test("muted while it said it's paused, the output going away, its real pause slow to answer: its sound until the press answered, and a pause's tail after, isn't a refusal: silent after it, the pause took, unmuted (C2-REF-4)")
    func quietMuteSlowPressJudgedFromItsAnswer() async {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), hearing = Hearing(.heard), holds = Locked<[PauseHold]>([])
        let arbiter = await mutedWhileQuietForDisconnect(player, clock: clock, hearing: hearing, mute: mute,
                                                         published: published, holds: holds, scheduler: scheduler)
        clock.advance(by: 5)
        let slow = PlaybackArbiter.outputMoveAllowance + 0.3
        let answered = clock.now.addingTimeInterval(slow), quietFrom = answered.addingTimeInterval(PlaybackArbiter.pauseTail)
        await player.setBeforePause { clock.advance(by: slow) }
        hearing.answerBySince = { since in since.map { $0 < quietFrom ? .heard : .silent } }
        let done = Locked(false), disconnect = quietMuteDisconnect(arbiter, done: done)
        await TestWait.until { done.value || hearing.since.contains(quietFrom) }
        clock.advance(by: 3)
        guard await finishCheck(disconnect, done: done, scheduler: scheduler) else { return }
        await TestWait.until { mute.unmuteCount == 1 }
        await arbiter.waitUntilIdle()
        #expect(hearing.since.contains(quietFrom))
        #expect(mute.unmuteCount == 1)
        #expect(await !arbiter.pausedByUs)
    }

    @Test("muted while it said it's paused, the output going away: an early silence (the move's gap) waited out without using one of the looks; heard at the fourth, its pause refused, still muted (R7-I1)")
    func quietMuteEarlySilenceUsesNoLook() async {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), hearing = Hearing(.heard), holds = Locked<[PauseHold]>([])
        let arbiter = await mutedWhileQuietForDisconnect(player, clock: clock, hearing: hearing, mute: mute,
                                                         published: published, holds: holds, scheduler: scheduler)
        clock.advance(by: 5)
        let judged = clock.now.addingTimeInterval(PlaybackArbiter.outputMoveAllowance), looks = Locked(0)
        let answers: [PlayerHearing] = [.silent, .measuring(remaining: 0.4), .measuring(remaining: 0.05), .heard]
        hearing.answerBySince = { since in
            guard since == judged else { return nil }
            defer { looks.value += 1 }
            return answers[min(looks.value, answers.count - 1)]
        }
        let done = Locked(false), disconnect = quietMuteDisconnect(arbiter, done: done)
        await TestWait.until { done.value || looks.value > 0 } // the check begun: the watch's look waits for it
        guard await finishCheck(disconnect, done: done, scheduler: scheduler) else { return }
        await arbiter.waitUntilIdle()
        #expect(looks.value == 4)
        #expect(mute.unmuteCount == 0)
        #expect(await arbiter.mute.outlastsApps)
    }

    @Test("muted while it said it's paused, the output going away, silent before its sound can be judged and the clock never reaching then: only the first early look is free, the check ends after the usual looks plus one, as one that took (R7-I1)")
    func quietMuteEarlySilenceEndsAfterItsLooks() async {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), hearing = Hearing(.heard), holds = Locked<[PauseHold]>([])
        let arbiter = await mutedWhileQuietForDisconnect(player, clock: clock, hearing: hearing, mute: mute,
                                                         published: published, holds: holds, scheduler: scheduler)
        clock.advance(by: 5)
        let judged = clock.now.addingTimeInterval(PlaybackArbiter.outputMoveAllowance)
        hearing.now = .silent
        let done = Locked(false), disconnect = quietMuteDisconnect(arbiter, done: done)
        await TestWait.until { done.value || hearing.since.contains(judged) } // the check begun: the watch's look waits for it
        guard await finishCheck(disconnect, done: done, scheduler: scheduler) else { return }
        await TestWait.until { mute.unmuteCount == 1 }
        await arbiter.waitUntilIdle()
        #expect(hearing.since.filter { $0 == judged }.count == PlaybackArbiter.quietPauseLooks + 1)
        #expect(mute.unmuteCount == 1)
    }

    @Test("muted while it said it's paused, the output going away, the Mac's clock set back a minute during its real pause's press (a time sync): its sound judged from the allowance after the press all the same, not a minute later (C2-REF-3)")
    func quietMuteCheckIgnoresClockStepBack() async {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), hearing = Hearing(.heard), holds = Locked<[PauseHold]>([])
        let arbiter = await mutedWhileQuietForDisconnect(player, clock: clock, hearing: hearing, mute: mute, published: published,
                                                         holds: holds, scheduler: scheduler, steadyUptime: true)
        clock.advance(by: 5)
        hearing.now = .silent
        await player.setBeforePause { clock.setWallClock(by: -60) }
        let made = scheduler.scheduledDelays.count, hold = PlaybackArbiter.outputMoveAllowance + AudioMonitor.playerSilenceWindow
        let done = Locked(false), disconnect = quietMuteDisconnect(arbiter, done: done)
        // Its first look waits out the move's gap: as long as from the press, not a minute more.
        await TestWait.until { done.value || scheduler.scheduledDelays.dropFirst(made).contains { abs($0 - hold) < 0.001 } }
        #expect(!done.value)
        #expect(!scheduler.scheduledDelays.dropFirst(made).contains { $0 > hold + 0.001 })
        clock.advance(by: 3)
        guard await finishCheck(disconnect, done: done, scheduler: scheduler) else { return }
        await TestWait.until { mute.unmuteCount == 1 }
        await arbiter.waitUntilIdle()
        #expect(mute.unmuteCount == 1) // silent: its pause took
    }

    @Test("a look left from a pause that's over doesn't judge the next one, a starting app's taken over: it stays AutoHush's, resumed once that app stops (K1a-5 of 12-23)")
    func watchEndsWithItsPause() async {
        let player = MockMusicPlayer(), clock = ManualClock(), published = LastPublished(), scheduler = ManualDebounceScheduler()
        let arbiter = await pausedForAnotherApp(player, clock: clock, published: published, scheduler: scheduler)
        #expect(await arbiter.restartWatch != nil)
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await arbiter.waitForResume()
        await TestWait.until { await player.playCallCount == 1 }
        await arbiter.waitForResume()
        // An app that pauses other players starts within that look's second.
        let started = clock.now
        clock.advance(by: 0.2)
        await pausedElsewhere(player, arbiter)
        await arbiter.sourceChanged("com.example.streamer", playing: true, heardSince: started)
        #expect(await arbiter.pausedByUs)
        for _ in scheduler.scheduledDelays { await scheduler.completeNext() }
        await arbiter.waitUntilIdle()
        #expect(await arbiter.pausedByUs)
        #expect(published.state == .pausedByMonitor)
        await arbiter.sourceChanged("com.example.streamer", playing: false)
        await TestWait.until { await player.playCallCount == 2 }
    }

    @Test("an app pausing the music at once (no fade-out) during a resume's fade-in: that resume's end doesn't say it plays (K1a-7 of 12-23)")
    func resumeEndKeepsNewerPause() async {
        let player = MockMusicPlayer(), steps = FadeSteps(holdingAt: 3)
        await player.setVolumeLevel(60)
        var configuration = AppConfiguration.testing
        configuration.fadeOutDuration = 0
        configuration.fadeInDuration = 2
        let arbiter = PlaybackArbiter(player: player, configuration: configuration, debounceScheduler: ManualDebounceScheduler(),
                                      fadeSleep: { _ in await steps.step() })
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await TestWait.until { await steps.count == 3 } // fading in
        await arbiter.sourceChanged("com.example.streamer", playing: true)
        #expect(await arbiter.pausedByUs)
        await steps.letGo(3)
        await arbiter.waitForResume()
        #expect(await player.state == .paused)
        #expect(await arbiter.playerState == .paused)
    }
}
