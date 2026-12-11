import Foundation
import Testing
@testable import AutoHushKit
import AutoHushTestSupport

extension PlaybackArbiterTests {
    // MARK: - The race fixes' review: F2, N3-1, I1

    @Test("AutoHush's own pause at once as the output goes away, playing or resuming, its stop reported while still taken as playing, then an app heard just before counting: that pause stays the user's, never taken over as the app's and resumed on the next output (F2 of the race fixes' review)",
          arguments: [false, true])
    func ownPauseAsOutputWentNotTakenOver(duringResume: Bool) async {
        let player = MockMusicPlayer(state: .playing)
        await player.setVolumeLevel(60)
        let clock = ManualClock()
        // Fade-out steps 1–10, the wait before its volume is set back 11, fade-in 12–31.
        let steps = duringResume ? FadeSteps(holdingAt: 15) : FadeSteps()
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        let arbiter = await makeClockedArbiter(player: player, clock: clock, configuration: configuration,
                                               fadeSleep: { _ in await steps.step() })
        if duringResume {
            await pausedForViewer(arbiter)
            await arbiter.sourceChanged("org.example.viewer", playing: false)
            await TestWait.until { await steps.count == 15 }
        }
        await arbiter.handlePlayerStateChange(.playing) // its own report
        let heard = clock.now
        clock.advance(by: 0.3)
        await player.setBeforePause { await arbiter.handlePlayerStateChange(.paused) } // its report, early
        await arbiter.handleOutputDisconnected()
        if duringResume {
            await steps.letGo(15)
            await arbiter.waitForResume()
        }
        #expect(await player.state == .paused)
        let played = await player.playCallCount
        clock.advance(by: 0.2)
        await arbiter.sourceChanged("org.example.game", playing: true, heardSince: heard)
        #expect(await !arbiter.pausedByUs)
        await arbiter.sourceChanged("org.example.game", playing: false)
        await arbiter.waitUntilIdle()
        #expect(await player.playCallCount == played) // never played on the next output
        #expect(await player.state == .paused)
    }

    /// An arbiter on `clock`, at volume 60, Pause on disconnect on.
    private func clockedDisconnectArbiter(_ player: MockMusicPlayer, clock: ManualClock) async -> PlaybackArbiter {
        await player.setVolumeLevel(60)
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        return await makeClockedArbiter(player: player, clock: clock, configuration: configuration)
    }

    @Test("the pause at once as the output goes away refused, the music playing on: an app that then starts and pauses it has that pause taken over as usual, the music back once it stops (1 of the F2 fix's review)")
    func refusedPauseAsOutputWentLeavesTakeOver() async {
        let player = MockMusicPlayer(state: .playing)
        let clock = ManualClock()
        let arbiter = await clockedDisconnectArbiter(player, clock: clock)
        await player.setFailPause(StubError.failed)
        await arbiter.handleOutputDisconnected()
        #expect(await player.state == .playing) // refused: it plays on
        #expect(await !arbiter.pausingAsOutputWent) // its press is over
        await player.setFailPause(nil)
        let heard = clock.now
        clock.advance(by: 0.3)
        await pausedElsewhere(player, arbiter) // the app pauses it as it starts
        clock.advance(by: 0.2)
        await arbiter.sourceChanged("org.example.viewer", playing: true, heardSince: heard)
        #expect(await arbiter.pausedByUs)
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await TestWait.until { await player.playCallCount == 1 }
    }

    @Test("the clock set back between AutoHush's pause at once as the output goes away and its stop's report (a time sync), then an app heard just before that stop counting: still AutoHush's pause, the user's, never taken over (4 of the F2 fix's review)")
    func ownPauseAsOutputWentNotTakenOverAfterClockSetBack() async {
        let player = MockMusicPlayer(state: .playing)
        let clock = ManualClock()
        let arbiter = await clockedDisconnectArbiter(player, clock: clock)
        let heard = Locked(Date.distantPast)
        await player.setBeforePause {
            clock.advance(by: -10)
            heard.value = clock.now.addingTimeInterval(-0.3)
            await arbiter.handlePlayerStateChange(.paused) // its report, while still taken as playing
        }
        await arbiter.handleOutputDisconnected()
        #expect(await player.state == .paused)
        clock.advance(by: 0.2)
        await arbiter.sourceChanged("org.example.game", playing: true, heardSince: heard.value)
        #expect(await !arbiter.pausedByUs)
        await arbiter.sourceChanged("org.example.game", playing: false)
        await arbiter.waitUntilIdle()
        #expect(await player.playCallCount == 0)
    }

    @Test("AutoHush's own pause at once as the output goes away, then the player's stale \"Playing\" and its \"Paused\" (as some players post them), then an app heard just before counting: that pause stays the user's, never taken over (D1 of the F2 fix's round 2)")
    func ownPauseAsOutputWentNotTakenOverAfterStaleReport() async {
        let player = MockMusicPlayer(state: .playing)
        let clock = ManualClock()
        let arbiter = await clockedDisconnectArbiter(player, clock: clock)
        await arbiter.handlePlayerStateChange(.playing) // its own report
        let heard = clock.now
        await arbiter.handleOutputDisconnected()
        #expect(await player.state == .paused)
        clock.advance(by: 0.3)
        await arbiter.handlePlayerStateChange(.playing) // stale
        #expect(await arbiter.playerState == .paused) // read so: the report ignored
        await arbiter.handlePlayerStateChange(.paused)
        clock.advance(by: 0.2)
        await arbiter.sourceChanged("org.example.game", playing: true, heardSince: heard)
        #expect(await !arbiter.pausedByUs)
        await arbiter.sourceChanged("org.example.game", playing: false)
        await arbiter.waitUntilIdle()
        #expect(await player.playCallCount == 0)
        #expect(await player.state == .paused)
    }

    @Test("AutoHush's own pause at once as the output goes away, then the user playing the music again (read so from the player): an app that then starts and pauses it has that pause taken over as usual, the music back once it stops (D1 of the F2 fix's round 2)")
    func pauseAsOutputWentOverOncePlayedAgain() async {
        let player = MockMusicPlayer(state: .playing)
        let clock = ManualClock()
        let arbiter = await clockedDisconnectArbiter(player, clock: clock)
        await arbiter.handleOutputDisconnected()
        #expect(await player.state == .paused)
        clock.advance(by: 5)
        await player.overrideState(.playing) // the user plays it
        await arbiter.handlePlayerStateChange(.playing)
        clock.advance(by: 5)
        let heard = clock.now
        clock.advance(by: 0.3)
        await pausedElsewhere(player, arbiter) // the app pauses it as it starts
        clock.advance(by: 0.2)
        await arbiter.sourceChanged("org.example.viewer", playing: true, heardSince: heard)
        #expect(await arbiter.pausedByUs)
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await TestWait.until { await player.playCallCount == 1 }
    }

    @Test("AutoHush's own pause at once as the output goes away, then an app playing, then the music starting by itself (read so from the player): paused, as any player starting while apps play (R3-1 of the F2 fix's round 3)")
    func startedByItselfAfterPauseAsOutputWentPaused() async {
        let player = MockMusicPlayer(state: .playing)
        await player.setVolumeLevel(60)
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        let arbiter = PlaybackArbiter(player: player, configuration: configuration, debounceScheduler: ManualDebounceScheduler(),
                                      hearsPlayer: { _ in .heard }, inputToPlayer: { _ in false })
        await arbiter.handleOutputDisconnected()
        #expect(await player.state == .paused)
        let pauses = await player.pauseCallCount
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await arbiter.waitForPause()
        await player.overrideState(.playing) // started by itself (a headset's play)
        await arbiter.handlePlayerStateChange(.playing)
        await TestWait.until { await player.pauseCallCount > pauses }
        await arbiter.waitForPause()
        #expect(await arbiter.pausedByUs)
    }

    @Test("a resume Auto-Pause going off brings, the viewer still playing, Auto-Pause on again during its fade-in, the output going away then, the player's late \"Playing\" for that play coming while the resume's pause at once is pressed: no pause of AutoHush's made on top of it, the music stays paused, the user's, never played on the next output (R4-1 of the F2 fix's round 4)")
    func playingReportDuringPauseAtOnceNotPausedOnTop() async {
        let player = MockMusicPlayer(state: .playing)
        // Fade-out steps 1–10, the wait before its volume is set back 11, fade-in 12–31.
        let steps = FadeSteps(holdingAt: 15)
        await player.setVolumeLevel(60)
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        let arbiter = PlaybackArbiter(player: player, configuration: configuration, debounceScheduler: ManualDebounceScheduler(),
                                      fadeSleep: { _ in await steps.step() }, inputToPlayer: { _ in false }) // no input: not the user's play
        await pausedForViewer(arbiter)
        await arbiter.setAutoPauseEnabled(false) // the music comes back at once
        await TestWait.until { await steps.count == 15 }
        await arbiter.setAutoPauseEnabled(true)
        let reported = Locked(false)
        await player.setBeforePause {
            guard !reported.withLock({ was in defer { was = true }; return was }) else { return }
            await arbiter.handlePlayerStateChange(.playing) // its report of the resume's play, late
            await arbiter.waitForPause() // a pause begun meanwhile reads it before the press takes
        }
        await arbiter.handleOutputDisconnected()
        await steps.letGo(15)
        await arbiter.waitForResume()
        await arbiter.waitUntilIdle()
        #expect(reported.value)
        #expect(await player.state == .paused)
        #expect(await !arbiter.pausedByUs)
        let played = await player.playCallCount
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await arbiter.waitUntilIdle()
        #expect(await player.playCallCount == played) // never played on the next output
        #expect(await player.state == .paused)
    }

    /// An arbiter whose resume Auto-Pause going off brought, the viewer
    /// still playing, is held in its fade-in (step 15 of `steps`), Auto-Pause
    /// on again: no input to the player, so a start isn't the user's.
    private func resumeHeldWithAutoPauseBackOn(_ player: MockMusicPlayer, steps: FadeSteps,
                                               presses: OutputGonePresses = OutputGonePresses()) async -> PlaybackArbiter {
        await player.setVolumeLevel(60)
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        let arbiter = PlaybackArbiter(player: player, configuration: configuration, debounceScheduler: ManualDebounceScheduler(),
                                      fadeSleep: { _ in await steps.step() }, inputToPlayer: { _ in false },
                                      outputGonePresses: presses)
        await pausedForViewer(arbiter)
        await arbiter.setAutoPauseEnabled(false) // the music comes back at once
        await TestWait.until { await steps.count == 15 }
        await arbiter.setAutoPauseEnabled(true)
        return arbiter
    }

    /// Its resume over, the music paused, the user's, never played on the
    /// next output once the viewer stops.
    private func expectStaysPausedAsOutputWent(_ player: MockMusicPlayer, _ arbiter: PlaybackArbiter) async {
        await arbiter.waitForResume()
        await arbiter.waitUntilIdle()
        #expect(await player.state == .paused)
        #expect(await !arbiter.pausedByUs)
        let played = await player.playCallCount
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await arbiter.waitUntilIdle()
        #expect(await player.playCallCount == played)
        #expect(await player.state == .paused)
    }

    @Test("the player's late \"Playing\" for a resume's play coming once the output went away, the resume's pause at once still to come: before it's pressed (still in its fade-in), or waiting for another monitoring's press: no pause of AutoHush's made on top of it, the music stays paused, the user's (R5-1 of the F2 fix's round 5)",
          arguments: [false, true])
    func playingReportBeforePauseAtOnceNotPausedOnTop(waitingForAnotherPress: Bool) async {
        let player = MockMusicPlayer(state: .playing)
        let steps = FadeSteps(holdingAt: 15), presses = OutputGonePresses(), gate = Gate()
        let arbiter = await resumeHeldWithAutoPauseBackOn(player, steps: steps, presses: presses)
        let other = Task { // the other monitoring's press, held
            guard waitingForAnotherPress else { return }
            _ = await presses.press(player.bundleID) {
                await gate.wait()
                return (SteadyClock.now(), 0, nil)
            }
        }
        if waitingForAnotherPress { await TestWait.until { await presses.asked == 1 } }
        await arbiter.handleOutputDisconnected()
        if waitingForAnotherPress {
            await steps.letGo(15)
            await TestWait.until { await presses.asked == 2 } // the resume's press waits its turn
        }
        await arbiter.handlePlayerStateChange(.playing) // its report of the resume's play, late
        await arbiter.waitForPause() // a pause begun meanwhile reads it before the press takes
        await steps.letGo(15)
        await gate.open()
        await other.value
        await expectStaysPausedAsOutputWent(player, arbiter)
    }

    @Test("the player's late \"Playing\" for a resume's play coming while the resume's pause at once as the output went away is pressed, the player not answering then: no pause of AutoHush's made on top of it, the music stays paused, the user's (R5-2 of the F2 fix's round 5)")
    func unansweredPlayingReportDuringPauseAtOnceNotPausedOnTop() async {
        let player = MockMusicPlayer(state: .playing)
        let steps = FadeSteps(holdingAt: 15)
        let arbiter = await resumeHeldWithAutoPauseBackOn(player, steps: steps)
        let reported = Locked(false)
        await player.setBeforePause {
            guard !reported.withLock({ was in defer { was = true }; return was }) else { return }
            await player.setUnansweredStateQueries(1) // busy being pressed
            await arbiter.handlePlayerStateChange(.playing) // its report of the resume's play, late
            await arbiter.waitForPause()
        }
        await arbiter.handleOutputDisconnected()
        await steps.letGo(15)
        await TestWait.until { reported.value }
        await expectStaysPausedAsOutputWent(player, arbiter)
    }

    @Test("the player's late \"Playing\" for a resume's play coming while the resume's pause at once as the output went away is pressed, its read answering \"playing\" (as before that pause) only once the press has ended, then its \"Paused\", then an app heard just before counting: that pause stays AutoHush's, the user's, never taken over nor played on the next output (R6-1 of the F2 fix's round 6)")
    func playingReadAcrossPauseAtOnceEndIgnored() async {
        let player = MockMusicPlayer(state: .playing)
        let steps = FadeSteps(holdingAt: 15)
        let arbiter = await resumeHeldWithAutoPauseBackOn(player, steps: steps)
        let readHeld = Gate(), readAsked = Locked(false)
        let handling = Locked<Task<Void, Never>?>(nil)
        await player.setBeforePause {
            guard handling.value == nil else { return }
            await player.setBeforeStateAnswer {
                await player.setBeforeStateAnswer(nil)
                readAsked.value = true
                await readHeld.wait()
                await player.overrideState(.playing) // answers as it was before the press took
            }
            handling.value = Task { await arbiter.handlePlayerStateChange(.playing) } // its report of the resume's play, late
            await TestWait.until { readAsked.value }
        }
        await arbiter.handleOutputDisconnected()
        let heard = SteadyClock.now()
        await steps.letGo(15)
        await arbiter.waitForResume() // the press has ended
        await readHeld.open()
        await handling.value?.value
        #expect(await arbiter.playerState == .paused) // that read not taken (R7-2)
        await player.overrideState(.paused) // as it is
        await arbiter.handlePlayerStateChange(.paused) // its report
        await arbiter.sourceChanged("org.example.game", playing: true, heardSince: heard)
        #expect(await !arbiter.pausedByUs)
        await arbiter.sourceChanged("org.example.game", playing: false)
        await expectStaysPausedAsOutputWent(player, arbiter)
    }

    @Test("paused, an app playing, the output going away: the player starts by itself (no input) as AutoHush's pause at once waits on its read, which doesn't answer: nothing pressed, so that start, its report taken as from before the pause meanwhile, is paused as any start while apps play (R6-3 of the F2 fix's round 6)")
    func startReportedWhilePausingNothingPressedPaused() async {
        let player = MockMusicPlayer(state: .paused)
        await player.setVolumeLevel(60)
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        let arbiter = PlaybackArbiter(player: player, configuration: configuration, debounceScheduler: ManualDebounceScheduler(),
                                      hearsPlayer: { _ in .heard }, inputToPlayer: { _ in false })
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await arbiter.waitForPause()
        #expect(await player.pauseCallCount == 0) // nothing to pause
        await player.setBeforeStateAnswer { // the press's read
            await player.setBeforeStateAnswer(nil)
            await player.overrideState(.playing) // it starts by itself
            await arbiter.handlePlayerStateChange(.playing)
            await player.setUnansweredStateQueries(1) // the press's read isn't answered
        }
        await arbiter.handleOutputDisconnected()
        await TestWait.until { await player.pauseCallCount == 1 }
        await arbiter.waitForPause()
        #expect(await arbiter.pausedByUs)
        #expect(await player.state == .paused)
    }

    /// Paused, an app playing, Pause on disconnect on, no input to the
    /// player unless at `inputAt`. The tests using it hand the arbiter a
    /// report during `handleOutputDisconnected`'s press, which the app's
    /// pipeline queues behind it (`MonitoringPipelineTests`); they stand
    /// for a start reaching the arbiter during that press from outside the
    /// pipeline's commands (the player heard, a read again of its own, an
    /// app starting), which, unless something else stops a pause then (a
    /// pause under way or held), takes the same first step: noted, left to
    /// the press's end (R3-3, R4-3, R5-3 of the F2 fix's rounds 13 to 15).
    private func pausedWhileViewerPlays(_ player: MockMusicPlayer, inputAt: Locked<Date?> = Locked(nil),
                                        published: LastPublished = LastPublished()) async -> PlaybackArbiter {
        await player.setVolumeLevel(60)
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        let arbiter = PlaybackArbiter(player: player, configuration: configuration, debounceScheduler: ManualDebounceScheduler(),
                                      onStatusUpdate: statuses(playback: { published.set($0) }),
                                      hearsPlayer: { _ in .heard },
                                      inputToPlayer: { since in inputAt.value.map { $0 > since } ?? false })
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await arbiter.waitForPause()
        #expect(await player.pauseCallCount == 0) // nothing to pause
        return arbiter
    }

    @Test("paused, an app playing, the output going away: the player starts by itself as AutoHush's pause at once reads it, the read of its report answering only once that press has ended, pressing nothing: that start is still paused as any start while apps play (R7-1 of the F2 fix's round 7)")
    func startReportReadAnsweringAfterNothingPressedPaused() async {
        let player = MockMusicPlayer(state: .paused)
        let arbiter = await pausedWhileViewerPlays(player)
        let readHeld = Gate(), readAsked = Locked(false)
        let handling = Locked<Task<Void, Never>?>(nil)
        await player.setBeforeStateAnswer { // the press's read
            await player.setBeforeStateAnswer { // the report's read, held
                await player.setBeforeStateAnswer(nil)
                readAsked.value = true
                await readHeld.wait()
            }
            await player.overrideState(.playing) // it starts by itself
            handling.value = Task { await arbiter.handlePlayerStateChange(.playing) }
            await TestWait.until { readAsked.value }
            await player.setUnansweredStateQueries(1) // the press's read isn't answered
        }
        await arbiter.handleOutputDisconnected()
        await TestWait.until { await player.pauseCallCount == 1 }
        await readHeld.open()
        await handling.value?.value
        await arbiter.waitForPause()
        #expect(await arbiter.pausedByUs)
        #expect(await player.state == .paused)
    }

    @Test("a resume Auto-Pause going off brings, the viewer still playing, Auto-Pause on again and the output going away before its play: the player starting by itself meanwhile (no input) is paused as any start while apps play once the resume has stopped, pressing nothing (R7-3 of the F2 fix's round 7)")
    func startDuringResumeStoppedAsOutputWentPaused() async {
        let player = MockMusicPlayer(state: .playing)
        await player.setVolumeLevel(60)
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        let arbiter = PlaybackArbiter(player: player, configuration: configuration, debounceScheduler: ManualDebounceScheduler(),
                                      hearsPlayer: { _ in .heard }, inputToPlayer: { _ in false })
        await pausedForViewer(arbiter)
        let pauses = await player.pauseCallCount
        let gone = Locked(false)
        await player.setBeforeVolumeAnswer {
            guard !gone.withLock({ was in defer { was = true }; return was }) else { return }
            await arbiter.setAutoPauseEnabled(true)
            await arbiter.handleOutputDisconnected()
            await player.overrideState(.playing) // it starts by itself
            await arbiter.handlePlayerStateChange(.playing)
        }
        await arbiter.setAutoPauseEnabled(false) // the music comes back at once
        await TestWait.until { gone.value }
        await arbiter.waitForResume()
        await TestWait.until { await player.pauseCallCount > pauses }
        await arbiter.waitForPause()
        #expect(await player.playCallCount == 0) // the resume's play never pressed
        #expect(await arbiter.pausedByUs)
        #expect(await player.state == .paused)
    }

    /// Its music paused at once as the output went away (`pausedAsOutputWentAt`).
    private func pausedAsOutputWent(_ player: MockMusicPlayer, scheduler: ManualDebounceScheduler,
                                    presses: OutputGonePresses = OutputGonePresses(),
                                    userInput: Bool = true, published: LastPublished = LastPublished()) async -> PlaybackArbiter {
        await player.setVolumeLevel(60)
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        let arbiter = PlaybackArbiter(player: player, configuration: configuration, debounceScheduler: scheduler,
                                      fadeSleep: { _ in }, onStatusUpdate: statuses(playback: { published.set($0) }),
                                      hearsPlayer: { _ in .heard }, inputToPlayer: { _ in userInput },
                                      outputGonePresses: presses)
        await arbiter.handleOutputDisconnected()
        #expect(await player.state == .paused)
        #expect(await arbiter.pausedAsOutputWentAt != nil)
        return arbiter
    }

    @Test("AutoHush's own pause at once as the output goes away, then the user playing the music again, its report unchecked (no answer): read again a moment later, playing, that pause is over, and an app that then starts and pauses it has that pause taken over as usual (L1 of the F2 fix's round 8)")
    func pauseAsOutputWentOverOnceReadAgain() async {
        let player = MockMusicPlayer(state: .playing), scheduler = ManualDebounceScheduler()
        let arbiter = await pausedAsOutputWent(player, scheduler: scheduler)
        await player.overrideState(.playing) // the user plays it
        await player.setUnansweredStateQueries(1)
        await arbiter.handlePlayerStateChange(.playing)
        #expect(await arbiter.pausedAsOutputWentAt != nil) // unchecked: still AutoHush's
        for _ in scheduler.scheduledDelays { await scheduler.completeNext() }
        await TestWait.until { await arbiter.pausedAsOutputWentAt == nil }
        let heard = SteadyClock.now()
        await pausedElsewhere(player, arbiter) // the app pauses it as it starts
        await arbiter.sourceChanged("org.example.viewer", playing: true, heardSince: heard)
        #expect(await arbiter.pausedByUs)
    }

    @Test("AutoHush's own pause at once as the output goes away, then the user playing the music again, only heard, while an app plays: read again a moment later, playing, that pause is over (L1 of the F2 fix's round 8)")
    func pauseAsOutputWentOverOnceHeardAndReadAgain() async {
        let player = MockMusicPlayer(state: .playing), scheduler = ManualDebounceScheduler()
        let arbiter = await pausedAsOutputWent(player, scheduler: scheduler)
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await arbiter.waitForPause()
        await player.overrideState(.playing) // the user plays it, heard
        await arbiter.handlePlayerHeard()
        #expect(await arbiter.pausedAsOutputWentAt != nil) // not read: still AutoHush's
        #expect(readsAgain(scheduler) == 1)
        for _ in scheduler.scheduledDelays { await scheduler.completeNext() }
        await TestWait.until { await arbiter.pausedAsOutputWentAt == nil }
    }

    @Test("AutoHush's own pause at once as the output goes away, the user playing the music again, the output going away once more, Auto-Pause turned off while its press waits its turn: read playing in that turn, nothing pressed, that pause is over (L1 of the F2 fix's round 8)")
    func pauseAsOutputWentOverOncePressReadsItPlaying() async {
        let player = MockMusicPlayer(state: .playing), presses = OutputGonePresses(), gate = Gate()
        let arbiter = await pausedAsOutputWent(player, scheduler: ManualDebounceScheduler(), presses: presses)
        await player.overrideState(.playing) // the user plays it, unreported
        let asked = await presses.asked
        let other = Task { // the other monitoring's press, held
            _ = await presses.press(player.bundleID) {
                await gate.wait()
                return (SteadyClock.now(), 0, nil)
            }
        }
        await TestWait.until { await presses.asked == asked + 1 }
        let handling = Task { await arbiter.handleOutputDisconnected() }
        await TestWait.until { await presses.asked == asked + 2 }
        await arbiter.setAutoPauseEnabled(false)
        await gate.open()
        await handling.value
        await other.value
        #expect(await player.state == .playing) // not pressed
        #expect(await arbiter.pausedAsOutputWentAt == nil)
    }

    /// The reads of the player again scheduled (`readAgainWhilePausedAsOutputWent`).
    private func readsAgain(_ scheduler: ManualDebounceScheduler) -> Int {
        scheduler.scheduledDelays.filter { $0 == PlaybackArbiter.resumeConfirmDelay }.count
    }

    @Test("AutoHush's own pause at once as the output goes away, its stale \"Playing\" unchecked (no answer), then its \"Paused\", an app playing, the music then starting by itself (no input), first seen by the read again: paused as any start while apps play (L1-a of the F2 fix's round 9)")
    func startFirstSeenByReadAgainPaused() async {
        let player = MockMusicPlayer(state: .playing), scheduler = ManualDebounceScheduler()
        let arbiter = await pausedAsOutputWent(player, scheduler: scheduler, userInput: false)
        await player.setUnansweredStateQueries(1)
        await arbiter.handlePlayerStateChange(.playing) // stale, unchecked
        await arbiter.handlePlayerStateChange(.paused)
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await arbiter.waitForPause()
        let pauses = await player.pauseCallCount
        await player.overrideState(.playing) // it starts by itself, its report still to come
        #expect(readsAgain(scheduler) == 1)
        #expect(scheduler.scheduledDelays.first == PlaybackArbiter.resumeConfirmDelay)
        await scheduler.completeNext() // the read again only
        await TestWait.until { await player.pauseCallCount > pauses }
        await arbiter.waitForPause()
        #expect(await arbiter.pausedByUs)
    }

    @Test("AutoHush's own pause at once as the output goes away, then the user playing the music again, the player not answering its report's read nor the read again: read again until it answers, playing, that pause is over (L1-b of the F2 fix's round 9)")
    func pauseAsOutputWentOverOnceReadAgainAnswers() async {
        let player = MockMusicPlayer(state: .playing), scheduler = ManualDebounceScheduler()
        let arbiter = await pausedAsOutputWent(player, scheduler: scheduler)
        await player.overrideState(.playing) // the user plays it
        await player.setUnansweredStateQueries(2)
        await arbiter.handlePlayerStateChange(.playing)
        #expect(readsAgain(scheduler) == 1)
        await scheduler.completeNext() // no answer either
        await TestWait.until { readsAgain(scheduler) == 2 }
        #expect(await arbiter.pausedAsOutputWentAt != nil)
        await scheduler.completeNext()
        await TestWait.until { await arbiter.pausedAsOutputWentAt == nil }
    }

    @Test("the user playing the music again after AutoHush's own pause at once as the output went away, an app playing, its report unchecked and taken as the user's start: the player is read again once, not twice (L1-c of the F2 fix's round 9)")
    func userStartAfterPauseAsOutputWentReadAgainOnce() async {
        let player = MockMusicPlayer(state: .playing), scheduler = ManualDebounceScheduler()
        let arbiter = await pausedAsOutputWent(player, scheduler: scheduler)
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await arbiter.waitForPause()
        await player.overrideState(.playing) // the user plays it
        await player.setUnansweredStateQueries(1)
        await arbiter.handlePlayerStateChange(.playing)
        await arbiter.waitUntilIdle()
        #expect(await !arbiter.pausedByUs) // the user's
        #expect(readsAgain(scheduler) == 1)
    }

    @Test("AutoHush's own pause at once as the output goes away, its stale \"Playing\" unchecked (no answer) and so shown playing, then another stale \"Playing\" read paused, stopped or not running: shown as read, that pause still AutoHush's (the F2 fix's mutation run)",
          arguments: [PlayerState.paused, .stopped, .notRunning])
    func stalePlayingReadNotPlayingShownSo(read: PlayerState) async {
        let player = MockMusicPlayer(state: .playing), published = LastPublished()
        let arbiter = await pausedAsOutputWent(player, scheduler: ManualDebounceScheduler(), published: published)
        await player.setUnansweredStateQueries(1)
        await arbiter.handlePlayerStateChange(.playing) // stale, unchecked: taken as playing
        #expect(published.state == .musicPlaying)
        await player.overrideState(read)
        await arbiter.handlePlayerStateChange(.playing) // stale again, read
        #expect(await arbiter.playerState == read)
        #expect(published.state == .musicIdle)
        #expect(await arbiter.pausedAsOutputWentAt != nil)
    }

    @Test("AutoHush's own pause at once as the output goes away, its stale \"Playing\" unchecked (no answer) and so shown playing, read again a moment later paused: shown paused, that pause still AutoHush's (the F2 fix's mutation run)")
    func stalePlayingReadAgainPausedShownSo() async {
        let player = MockMusicPlayer(state: .playing), scheduler = ManualDebounceScheduler(), published = LastPublished()
        let arbiter = await pausedAsOutputWent(player, scheduler: scheduler, published: published)
        await player.setUnansweredStateQueries(1)
        await arbiter.handlePlayerStateChange(.playing) // stale, unchecked: taken as playing
        #expect(published.state == .musicPlaying)
        #expect(readsAgain(scheduler) == 1)
        await scheduler.completeNext()
        await TestWait.until { await arbiter.playerState == .paused }
        #expect(published.state == .musicIdle)
        #expect(await arbiter.pausedAsOutputWentAt != nil)
    }

    @Test("paused, an app playing, the output going away: the user starts the player as AutoHush's pause at once reads it, neither that read nor its report's answering: nothing pressed, that start is the user's, left playing and shown so (the F2 fix's mutation run)")
    func userStartWhilePausingNothingPressedShownPlaying() async {
        let player = MockMusicPlayer(state: .paused), published = LastPublished()
        let inputAt = Locked<Date?>(nil)
        let arbiter = await pausedWhileViewerPlays(player, inputAt: inputAt, published: published)
        await player.setBeforeStateAnswer { // the press's read
            await player.setBeforeStateAnswer(nil)
            inputAt.value = SteadyClock.now() // their click
            await player.overrideState(.playing) // the user starts it
            await player.setUnansweredStateQueries(1) // its report's read isn't answered
            await arbiter.handlePlayerStateChange(.playing)
            await player.setUnansweredStateQueries(1) // nor the press's
        }
        await arbiter.handleOutputDisconnected()
        await arbiter.waitUntilIdle()
        #expect(await player.pauseCallCount == 0)
        #expect(await !arbiter.pausedByUs)
        #expect(await player.state == .playing)
        #expect(published.state == .musicPlaying)
    }

    @Test("AutoHush's own pause at once as the output goes away, an app playing, the music then starting by itself (no input), the output going away again as its report is read, that pause at once waiting for another monitoring's press: shown playing as read, no pause of AutoHush's made on top of it, that press pauses it, the user's (the F2 fix's mutation run)")
    func startReadAsPressBeginsNotPausedOnTop() async {
        let player = MockMusicPlayer(state: .playing), presses = OutputGonePresses(), gate = Gate(), published = LastPublished()
        let arbiter = await pausedAsOutputWent(player, scheduler: ManualDebounceScheduler(), presses: presses,
                                               userInput: false, published: published)
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await arbiter.waitForPause()
        let pauses = await player.pauseCallCount, asked = await presses.asked
        let other = Task { // the other monitoring's press, held
            _ = await presses.press(player.bundleID) {
                await gate.wait()
                return (SteadyClock.now(), 0, nil)
            }
        }
        await TestWait.until { await presses.asked == asked + 1 }
        let pressing = Locked<Task<Void, Never>?>(nil)
        await player.setBeforeStateAnswer { // its report's read
            await player.setBeforeStateAnswer(nil)
            pressing.value = Task { await arbiter.handleOutputDisconnected() } // the output goes away again
            await TestWait.until { await presses.asked == asked + 2 } // its press waits its turn
        }
        await player.overrideState(.playing) // it starts by itself
        await arbiter.handlePlayerStateChange(.playing)
        await arbiter.waitForPause()
        #expect(published.state == .musicPlaying) // as read, its pause still to come
        #expect(await player.pauseCallCount == pauses) // none on top of it
        #expect(await !arbiter.pausedByUs)
        await gate.open()
        await other.value
        await pressing.value?.value
        await arbiter.waitUntilIdle()
        #expect(await player.pauseCallCount == pauses + 1) // that press
        #expect(await player.state == .paused)
        #expect(await !arbiter.pausedByUs) // the user's
    }

    @Test("AutoHush's own pause at once as the output goes away, its stale \"Playing\" unchecked, then its \"Paused\", an app playing, the music then starting by itself (no input), the output going away again, its pause at once waiting for another monitoring's press: that start, first seen by the read again or heard, starts no pause of AutoHush's on top of it; that press pauses it, the user's, never played on the next output (RA-1 of the F2 fix's round 10); that press reading it with no answer, pressing nothing, the start is paused as any start while apps play once it has ended (RB-4 of round 11)",
          arguments: [false, true], [false, true])
    func startSeenWhilePressWaitsNotPausedOnTop(heard: Bool, pressesNothing: Bool) async {
        let player = MockMusicPlayer(state: .playing), presses = OutputGonePresses(), gate = Gate()
        let scheduler = ManualDebounceScheduler()
        let arbiter = await pausedAsOutputWent(player, scheduler: scheduler, presses: presses, userInput: false)
        await player.setUnansweredStateQueries(1)
        await arbiter.handlePlayerStateChange(.playing) // stale, unchecked
        await arbiter.handlePlayerStateChange(.paused)
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await arbiter.waitForPause()
        let pauses = await player.pauseCallCount, asked = await presses.asked
        let other = Task { // the other monitoring's press, held
            _ = await presses.press(player.bundleID) {
                await gate.wait()
                return (SteadyClock.now(), 0, nil)
            }
        }
        await TestWait.until { await presses.asked == asked + 1 }
        await player.overrideState(.playing) // it starts by itself, its report still to come
        let pressing = Task { await arbiter.handleOutputDisconnected() } // the output goes away again
        await TestWait.until { await presses.asked == asked + 2 } // its press waits its turn
        if heard {
            await arbiter.handlePlayerHeard()
        } else {
            #expect(readsAgain(scheduler) == 1)
            await scheduler.completeNext() // the read again only
            await TestWait.until { await arbiter.playerState == .playing }
        }
        await arbiter.waitForPause()
        #expect(await player.pauseCallCount == pauses) // none on top of it
        #expect(await !arbiter.pausedByUs)
        if pressesNothing { await player.setUnansweredStateQueries(1) } // the press's read
        await gate.open()
        await other.value
        await pressing.value
        await arbiter.waitForPause()
        await arbiter.waitUntilIdle()
        #expect(await player.pauseCallCount == pauses + 1) // that press, or the start's pause
        #expect(await player.state == .paused)
        #expect(await arbiter.pausedByUs == pressesNothing)
        guard !pressesNothing else { return }
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await arbiter.waitUntilIdle()
        #expect(await player.playCallCount == 0)
    }

    @Test("a resume Auto-Pause going off brings, Auto-Pause on again before its play, the output going away then: its play isn't pressed, the music stays paused, the user's (N3-1 of the race fixes' review)")
    func disconnectAfterAutoPauseBackOnBeforeResumePlay() async {
        let player = MockMusicPlayer(state: .playing)
        let arbiter = await disconnectArbiter(player)
        await pausedForViewer(arbiter)
        await arbiter.sourceChanged("org.example.viewer", playing: false) // its resume waits on the stop grace
        let gone = Locked(false)
        await player.setBeforeVolumeAnswer {
            guard !gone.withLock({ was in defer { was = true }; return was }) else { return }
            await arbiter.setAutoPauseEnabled(true)
            await arbiter.handleOutputDisconnected()
        }
        await arbiter.setAutoPauseEnabled(false) // the music comes back at once
        await TestWait.until { gone.value }
        await arbiter.waitForResume()
        #expect(await player.playCallCount == 0)
        #expect(await player.state == .paused)
        #expect(await player.volumeLevel == 60)
        #expect(await !arbiter.pausedByUs)
    }

    @Test("playing, the output going away while another monitoring presses the same player as the output went away: this one waits its turn, reads it again, and doesn't press it twice (I1 of the race fixes' review)")
    func disconnectWaitsForAnotherMonitoringsPress() async {
        let player = MockMusicPlayer(state: .playing)
        await player.setVolumeLevel(60)
        let presses = OutputGonePresses(), gate = Gate()
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        let arbiter = PlaybackArbiter(player: player, configuration: configuration,
                                      debounceScheduler: ManualDebounceScheduler(), fadeSleep: { _ in },
                                      outputGonePresses: presses)
        let other = Task { // the other monitoring's press, held
            await presses.press(player.bundleID) {
                await gate.wait()
                await player.overrideState(.paused)
                return (SteadyClock.now(), 0, nil)
            }
        }
        await TestWait.until { await presses.asked == 1 }
        let handling = Task { await arbiter.handleOutputDisconnected() }
        await TestWait.until { await presses.asked == 2 }
        #expect(await player.pauseCallCount == 0) // its turn not come
        await gate.open()
        await handling.value
        _ = await other.value
        #expect(await player.pauseCallCount == 0) // read again: paused, not pressed
        #expect(await player.state == .paused)
    }
}
