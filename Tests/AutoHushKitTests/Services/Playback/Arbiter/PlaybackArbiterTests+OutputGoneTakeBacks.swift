import Foundation
import Testing
@testable import AutoHushKit
import AutoHushTestSupport

extension PlaybackArbiterTests {
    // MARK: - Taken back during an output-gone check (R-1 of 1.4.12's review)

    @Test("taken back while its real pause was pressed as the output went away, found playing (that pause refused): muted again, shown as AutoHush's pause, not resumed meanwhile; that disconnect handled again once the monitoring runs, refused, it's held through the move, then stays muted, its pause kept, never resumed on the next output (R-1 of 1.4.12's review)")
    func takenBackDuringOutputGoneCheckRefused() async {
        let player = MockMusicPlayer(state: .playing, failPauseWith: MusicPlayerError.playerCommandFailed(.pressFailed))
        let clock = ManualClock(), mute = FakePlayerMute(), scheduler = ManualDebounceScheduler()
        let states = Locked<[PlaybackState]>([]), holds = Locked<[PauseHold]>([])
        let arbiter = PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: scheduler,
                                      clock: { clock.now },
                                      onStatusUpdate: { update in
                                          switch update {
                                          case .playback(let state): states.append(state)
                                          case .pauseHold(let hold): holds.append(hold)
                                          default: break
                                          }
                                      },
                                      playerMute: mute)
        #expect(await arbiter.takeOverPause(pauseHold: PauseHold(mute: .tap(whileQuiet: false), outputGone: true)))
        #expect(mute.muteCount == 1)
        #expect(states.value.last == .pausedByMonitor)
        #expect(holds.value.last?.outputGone == true) // not handed over at a quit (R-2)

        await scheduler.completeNext() // the take-over's resume, no app found: it waits for that check
        await arbiter.waitUntilIdle()
        #expect(mute.unmuteCount == 0)

        let made = scheduler.scheduledDelays.count, done = Locked(false)
        let again = Task {
            await arbiter.handleOutputGoneTakenBack()
            done.value = true
        }
        guard await endHold(after: made, expecting: outputGoneHold, done: done, scheduler: scheduler) else { return }
        await again.value
        await arbiter.waitUntilIdle()
        #expect(await player.pauseCallCount == 1)
        #expect(mute.unmuteCount == 0)
        #expect(await arbiter.mute.outlastsApps) // its pause kept, still tried
        #expect(states.value.last == .pausedByMonitor)
        #expect(holds.value.last == PauseHold(mute: .tap(whileQuiet: false), kept: true))
        #expect(await player.playCallCount == 0)
    }

    @Test("taken back while its real pause was pressed as the output went away, found paused (that pause took under its tap): taken over, not resumed meanwhile; that disconnect handled again ends it, the user's, never played on the next output (R-1 of 1.4.12's review)")
    func takenBackDuringOutputGoneCheckTook() async {
        let player = MockMusicPlayer(state: .paused)
        let mute = FakePlayerMute(), scheduler = ManualDebounceScheduler(), holds = Locked<[PauseHold]>([])
        let arbiter = PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: scheduler,
                                      onStatusUpdate: { if case .pauseHold(let hold) = $0 { holds.append(hold) } },
                                      playerMute: mute)
        #expect(await arbiter.takeOverPause(pauseHold: PauseHold(mute: .tap(whileQuiet: false), outputGone: true)))
        #expect(await arbiter.pausedByUs)
        #expect(holds.value.last?.outputGone == true)
        await arbiter.handleOutputGoneTakenBack()
        await scheduler.completeNext() // the take-over's resume, called off
        await arbiter.waitUntilIdle()
        #expect(await !arbiter.pausedByUs)
        #expect(await player.playCallCount == 0)
        #expect(mute.muteCount == 0)
        #expect(holds.value.last?.outputGone == false)
    }

    @Test("taken back while its real pause was pressed as the output went away, muted as it was heard while it said it's paused: muted again; that disconnect handled again, judged by its sound, still heard, it stays muted, its pause kept (R-1 of 1.4.12's review)")
    func takenBackDuringQuietOutputGoneCheck() async {
        let player = MockMusicPlayer(state: .paused)
        let mute = FakePlayerMute()
        let arbiter = PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: ManualDebounceScheduler(),
                                      hearsPlayer: { _ in .heard }, playerMute: mute)
        #expect(await arbiter.takeOverPause(pauseHold: PauseHold(mute: .tap(whileQuiet: true), outputGone: true)))
        #expect(mute.muteCount == 1)
        await arbiter.handleOutputGoneTakenBack()
        await arbiter.waitUntilIdle()
        #expect(mute.unmuteCount == 0)
        #expect(await arbiter.mute.outlastsApps)
        #expect(await player.playCallCount == 0)
    }

    @Test("stopped during an output-gone press its player took: handing its pause over, a page's own mute, the new monitoring's now, isn't told its pause is forgotten; stopped plainly, it is, so a mute the press made doesn't stay (R-4 of 1.4.12's review)",
          arguments: [false, true])
    func stoppedDuringOutputGonePress(handingOver: Bool) async {
        let inner = MockMusicPlayer(state: .playing)
        let page = MockMutingMusicPlayer(inner)
        let arbiter = PlaybackArbiter(player: page, configuration: .testing, debounceScheduler: ManualDebounceScheduler(),
                                      playerMute: FakePlayerMute())
        #expect(await arbiter.takeOverPause(pauseHold: PauseHold(mute: .tap(whileQuiet: false), outputGone: true)))
        await inner.setBeforePause { await arbiter.shutdown(handingOver: handingOver) }
        await arbiter.handleOutputGoneTakenBack()
        #expect(await inner.pauseCallCount == 1)
        #expect(await inner.commandLog.contains("forgetPause") == !handingOver)
        #expect(await page.releasedMutes == 0) // no mute of its own lifted either way
    }

    @Test("taken back during an output-gone check but not running: nothing taken over, and nothing waits for that check")
    func takenBackDuringOutputGoneCheckNotRunning() async {
        let arbiter = PlaybackArbiter(player: MockMusicPlayer(state: .notRunning), configuration: .testing,
                                      debounceScheduler: ManualDebounceScheduler(), playerMute: FakePlayerMute())
        #expect(await !arbiter.takeOverPause(pauseHold: PauseHold(mute: .tap(whileQuiet: true), outputGone: true)))
        #expect(await !arbiter.outputGoneTakenBack)
        #expect(await !arbiter.pauseHold.outputGone)
    }

    @Test("its real pause pressed as the output goes away: the app is told that check is under way from the press, and its end only with its answer (refused: kept), never as neither, so a take-back meanwhile presses it again (R-1 of 1.4.12's review)")
    func outputGoneCheckToldWithAnswer() async {
        let player = MockMusicPlayer(state: .playing, failPauseWith: MusicPlayerError.playerCommandFailed(.pressFailed))
        let clock = ManualClock(), mute = FakePlayerMute(), scheduler = ManualDebounceScheduler(), holds = Locked<[PauseHold]>([])
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        let arbiter = PlaybackArbiter(player: player, configuration: configuration, debounceScheduler: scheduler,
                                      clock: { clock.now },
                                      onStatusUpdate: { if case .pauseHold(let hold) = $0 { holds.append(hold) } },
                                      playerMute: mute)
        #expect(await arbiter.takeOverPause(pauseHold: PauseHold(mute: .tap(whileQuiet: false)))) // muted in place of its pause
        let told = holds.value.count
        await disconnectThroughHold(arbiter, scheduler: scheduler)
        let during = Array(holds.value.dropFirst(told))
        #expect(during.first == PauseHold(mute: .tap(whileQuiet: false), outputGone: true))
        #expect(during.last == PauseHold(mute: .tap(whileQuiet: false), kept: true))
        #expect(!during.contains(PauseHold(mute: .tap(whileQuiet: false)))) // never as neither
    }

    @Test("its real pause pressed as the output goes away and taken: told as a check under way until its end is told, the player's own mute lifted meanwhile, never as a pause AutoHush holds with no check, which a quit would hand over (R1 of the 1.4.12 fixes' review)")
    func outputGoneCheckTookToldWithItsEnd() async {
        let page = MockMutingMusicPlayer(MockMusicPlayer(state: .playing))
        let scheduler = ManualDebounceScheduler(), told = Locked<[String]>([])
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        let arbiter = PlaybackArbiter(player: page, configuration: configuration, debounceScheduler: scheduler,
                                      onStatusUpdate: { told.append(Self.toldHold($0)) }, playerMute: FakePlayerMute())
        await page.setWhileForgetting { told.append("forgetting") }
        #expect(await arbiter.takeOverPause(pauseHold: PauseHold(mute: .tap(whileQuiet: false)))) // muted in place of its pause
        told.value = []
        await disconnectThroughHold(arbiter, held: false, scheduler: scheduler) // its pause took
        Self.expectToldWithItsEnd(told.value)
    }

    @Test("taken back during an output-gone check, found paused: that disconnect handled again is told as a check under way until the pause's end is told, never as a pause AutoHush holds with no check (R2 of the 1.4.12 fixes' review)")
    func outputGoneTakenBackToldWithItsEnd() async {
        let page = MockMutingMusicPlayer(MockMusicPlayer(state: .paused))
        let told = Locked<[String]>([])
        let arbiter = PlaybackArbiter(player: page, configuration: .testing, debounceScheduler: ManualDebounceScheduler(),
                                      onStatusUpdate: { told.append(Self.toldHold($0)) }, playerMute: FakePlayerMute())
        await page.setWhileForgetting { told.append("forgetting") }
        #expect(await arbiter.takeOverPause(pauseHold: PauseHold(outputGone: true)))
        told.value = ["checking"] // as told by the take-over
        await arbiter.handleOutputGoneTakenBack()
        await arbiter.waitUntilIdle()
        Self.expectToldWithItsEnd(told.value)
    }

    @Test("a check begun in the monitoring it was taken back from after the take-back read its hold: pressed again as it's handed over, so taken there, the pause found paused ends, the user's, never resumed (R4 of the 1.4.12 fixes' review)")
    func outputGoneWhileHandedOver() async {
        let player = MockMusicPlayer(state: .paused)
        let scheduler = ManualDebounceScheduler()
        let arbiter = PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: scheduler, playerMute: FakePlayerMute())
        #expect(await arbiter.takeOverPause()) // found paused, its hold read before that check
        await arbiter.handleOutputGoneTakenBack() // nothing to do: not taken back during one
        #expect(await arbiter.pausedByUs)
        await arbiter.handleOutputGoneTakenBack(handedOver: true)
        await scheduler.completeNext() // the take-over's resume, called off
        await arbiter.waitUntilIdle()
        #expect(await !arbiter.pausedByUs)
        #expect(await player.playCallCount == 0)
    }

    @Test("taken back during an output-gone check, a call in that pause, handled again before the take-over's resume came: that resume is called off and the call forgotten, as at the disconnect; refused, it stays muted, its real pause not pressed again by that resume (mutation run of the 1.4.12 fixes)")
    func takenBackDuringOutputGoneCheckResumeCalledOff() async {
        let player = MockMusicPlayer(state: .playing, failPauseWith: MusicPlayerError.playerCommandFailed(.pressFailed))
        let clock = ManualClock(), mute = FakePlayerMute(), scheduler = ManualDebounceScheduler()
        let arbiter = PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: scheduler,
                                      clock: { clock.now }, playerMute: mute)
        #expect(await arbiter.takeOverPause(pauseHold: PauseHold(mute: .tap(whileQuiet: false), call: true, outputGone: true)))
        #expect(await arbiter.pause.call)
        let made = scheduler.scheduledDelays.count, done = Locked(false) // the take-over's resume, pending
        let again = Task {
            await arbiter.handleOutputGoneTakenBack()
            done.value = true
        }
        guard await endHold(after: made, expecting: outputGoneHold, done: done, scheduler: scheduler) else { return }
        await again.value
        #expect(await !arbiter.pause.call)
        await scheduler.completeNext() // the take-over's resume, called off
        await arbiter.waitUntilIdle()
        #expect(await player.pauseCallCount == 1)
        #expect(mute.unmuteCount == 0)
        #expect(await arbiter.mute.outlastsApps)
    }

    @Test("taken back during an output-gone check, its pause over before that disconnect is handled again (forgotten as the Mac sleeps): nothing pressed, and the app told the check is over (mutation run of the 1.4.12 fixes)")
    func takenBackDuringOutputGoneCheckEndedFirst() async {
        let player = MockMusicPlayer(state: .paused), told = Locked<[Bool]>([])
        let arbiter = PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: ManualDebounceScheduler(),
                                      onStatusUpdate: { if case .pauseHold(let hold) = $0 { told.append(hold.outputGone) } },
                                      playerMute: FakePlayerMute())
        #expect(await arbiter.takeOverPause(pauseHold: PauseHold(outputGone: true)))
        await arbiter.setAsleep(true) // its pause forgotten
        await arbiter.waitUntilIdle()
        #expect(await !arbiter.pausedByUs)
        #expect(told.value.last == true) // still waiting for that check
        await arbiter.handleOutputGoneTakenBack()
        #expect(told.value.last == false)
        #expect(await player.pauseCallCount == 0)
    }

    @Test("taken back during an output-gone check, or handed such a press, its mute kept in place of a kept pause through a sleep since (its real pause refused again): that disconnect handled again while the Mac sleeps presses and ends nothing, only lets the check go; awake, that mute is looked at again, its pause pressed then (R6 of the 1.4.12 fixes' review)",
          arguments: [false, true])
    func outputGoneTakenBackWhileAsleep(handedOver: Bool) async {
        let player = MockMusicPlayer(state: .playing, failPauseWith: MusicPlayerError.playerCommandFailed(.pressFailed))
        let mute = FakePlayerMute(), scheduler = ManualDebounceScheduler(), told = Locked<[Bool]>([])
        let arbiter = PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: scheduler,
                                      onStatusUpdate: { if case .pauseHold(let hold) = $0 { told.append(hold.outputGone) } },
                                      playerMute: mute)
        #expect(await arbiter.takeOverPause(pauseHold: PauseHold(mute: .tap(whileQuiet: false), kept: true,
                                                                 outputGone: !handedOver)))
        await arbiter.setAsleep(true) // its real pause refused again: it stays muted (K1-2 of 11-11)
        #expect(await arbiter.keptMuteStands)
        #expect(await player.pauseCallCount == 1)
        await player.setFailPause(nil) // it would take now
        await arbiter.handleOutputGoneTakenBack(handedOver: handedOver)
        #expect(await player.pauseCallCount == 1) // nothing pressed while the Mac sleeps
        #expect(await arbiter.keptMuteStands)
        #expect(mute.unmuteCount == 0)
        #expect(await !arbiter.outputGoneTakenBack)
        #expect(told.value.last == false)

        await arbiter.setAsleep(false)
        await scheduler.completeNext() // the kept mute's look (the take-over's watch), awake
        await arbiter.waitUntilIdle()
        #expect(await player.quietPauses == 1) // pressed now, by a way that shows nothing
    }

    /// What the app was told of how the pause is held: "checking" or "not
    /// checking" (`PauseHold.outputGone`), "holds" or "free" (`.holdsPause`).
    private static func toldHold(_ update: MonitoringStatusUpdate) -> String {
        switch update {
        case .pauseHold(let hold): hold.outputGone ? "checking" : "not checking"
        case .holdsPause(let holds): holds ? "holds" : "free"
        default: "other"
        }
    }

    /// From an output-gone check on, the app is told it's under way until
    /// the pause's end ("free"), the player's own mute lifted before, and
    /// only then that it's over.
    private static func expectToldWithItsEnd(_ told: [String], sourceLocation: SourceLocation = #_sourceLocation) {
        let told = told.filter { $0 != "other" }
        guard let end = told.firstIndex(of: "free") else {
            Issue.record("its end told: \(told)", sourceLocation: sourceLocation)
            return
        }
        #expect(told.first == "checking", "\(told)", sourceLocation: sourceLocation)
        #expect(!told[..<end].contains("not checking"), "never as held with no check: \(told)", sourceLocation: sourceLocation)
        #expect(told[..<end].contains("forgetting"), "\(told)", sourceLocation: sourceLocation)
        #expect(told.last == "not checking", "\(told)", sourceLocation: sourceLocation)
    }
}
