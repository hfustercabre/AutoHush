import Foundation
import Testing
@testable import AutoHushKit
import AutoHushTestSupport

extension PlaybackArbiterTests {
    // MARK: - The same disconnect seen twice (R2-2 of 1.4.12's review)

    /// A player muted in place of its pause whose real pause is refused,
    /// with Pause on disconnect, its clock moved by hand.
    private func refusingMutedArbiter(_ player: MockMusicPlayer, clock: ManualClock, mute: FakePlayerMute,
                                      scheduler: ManualDebounceScheduler,
                                      told: Locked<[Bool]> = Locked([])) -> PlaybackArbiter {
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        return PlaybackArbiter(player: player, configuration: configuration, debounceScheduler: scheduler,
                               clock: { clock.now },
                               onStatusUpdate: { if case .pauseHold(let hold) = $0 { told.append(hold.outputGone) } },
                               playerMute: mute)
    }

    /// Runs `handling` (another sign of a disconnect), expecting it to press
    /// nothing, so to hold nothing: one that presses anyway, refused, is
    /// held, which fails here, that hold ended, so nothing hangs.
    private func expectNotPressedAgain(_ handling: @escaping @Sendable () async -> Void, scheduler: ManualDebounceScheduler,
                                       sourceLocation: SourceLocation = #_sourceLocation) async {
        let made = scheduler.scheduledDelays.count, done = Locked(false)
        let task = Task {
            await handling()
            done.value = true
        }
        await TestWait.until(sourceLocation: sourceLocation) { done.value || scheduler.scheduledDelays.count > made }
        #expect(scheduler.scheduledDelays.count == made, "not pressed again, so nothing held", sourceLocation: sourceLocation)
        if !done.value { await scheduler.completeLast() }
        await task.value
    }

    @Test("taken back during an output-gone check, or handed such a press, that disconnect handled again (refused, its mute kept), then its own watcher's sign of the same disconnect within 2 s of that check's end: not pressed again, its mute still kept (R2-2 of 1.4.12's review)",
          arguments: [false, true])
    func sameDisconnectAfterReplayNotPressedAgain(handedOver: Bool) async {
        let player = MockMusicPlayer(state: .playing, failPauseWith: MusicPlayerError.playerCommandFailed(.pressFailed))
        let clock = ManualClock(), mute = FakePlayerMute(), scheduler = ManualDebounceScheduler()
        let arbiter = refusingMutedArbiter(player, clock: clock, mute: mute, scheduler: scheduler)
        #expect(await arbiter.takeOverPause(pauseHold: PauseHold(mute: .tap(whileQuiet: false), outputGone: !handedOver)))
        let made = scheduler.scheduledDelays.count, done = Locked(false)
        let replay = Task {
            await arbiter.handleOutputGoneTakenBack(handedOver: handedOver)
            done.value = true
        }
        guard await endHold(after: made, expecting: outputGoneHold, done: done, scheduler: scheduler) else { return }
        await replay.value
        #expect(await arbiter.mute.outlastsApps) // refused: its pause kept
        #expect(await player.pauseCallCount == 1)

        clock.advance(by: 1)
        await expectNotPressedAgain({ await arbiter.handleOutputDisconnected() }, scheduler: scheduler)
        #expect(await player.pauseCallCount == 1)
        #expect(mute.unmuteCount == 0)
        #expect(await arbiter.mute.outlastsApps)
        #expect(await arbiter.pausedByUs)
    }

    @Test("taken back during an output-gone check, or handed such a press, its own watcher's sign of that disconnect first (refused, its mute kept), then that disconnect handled again within 2 s of that check's end: not pressed again, the check let go of, its mute still kept (R2-2 of 1.4.12's review)",
          arguments: [false, true])
    func replayAfterSameDisconnectNotPressedAgain(handedOver: Bool) async {
        let player = MockMusicPlayer(state: .playing, failPauseWith: MusicPlayerError.playerCommandFailed(.pressFailed))
        let clock = ManualClock(), mute = FakePlayerMute(), scheduler = ManualDebounceScheduler(), told = Locked<[Bool]>([])
        let arbiter = refusingMutedArbiter(player, clock: clock, mute: mute, scheduler: scheduler, told: told)
        #expect(await arbiter.takeOverPause(pauseHold: PauseHold(mute: .tap(whileQuiet: false), outputGone: !handedOver)))
        await disconnectThroughHold(arbiter, scheduler: scheduler) // refused: its pause kept
        #expect(await arbiter.mute.outlastsApps)
        #expect(await player.pauseCallCount == 1)
        #expect(told.value.last == !handedOver) // its take-back's check still told as under way

        clock.advance(by: 1)
        await expectNotPressedAgain({ await arbiter.handleOutputGoneTakenBack(handedOver: handedOver) },
                                    scheduler: scheduler)
        #expect(await player.pauseCallCount == 1)
        #expect(await !arbiter.outputGoneTakenBack)
        #expect(await !arbiter.pauseHold.outputGone)
        #expect(told.value.last == false) // told as no check under way
        #expect(mute.unmuteCount == 0)
        #expect(await arbiter.mute.outlastsApps)
    }

    @Test("a sign of the output going away 2 s or more after the last output-gone check's end is a new disconnect: pressed again; sooner, it isn't (R2-2 of 1.4.12's review)")
    func newDisconnectAfterSameDisconnectWindow() async {
        let player = MockMusicPlayer(state: .playing, failPauseWith: MusicPlayerError.playerCommandFailed(.pressFailed))
        let clock = ManualClock(), mute = FakePlayerMute(), scheduler = ManualDebounceScheduler()
        let arbiter = refusingMutedArbiter(player, clock: clock, mute: mute, scheduler: scheduler)
        #expect(await arbiter.takeOverPause(pauseHold: PauseHold(mute: .tap(whileQuiet: false))))
        await disconnectThroughHold(arbiter, scheduler: scheduler) // refused: its pause kept
        #expect(await player.pauseCallCount == 1)

        clock.advance(by: CoreAudioOutputDisconnectWatcher.sameDisconnect - 0.5)
        await expectNotPressedAgain({ await arbiter.handleOutputDisconnected() }, scheduler: scheduler)
        #expect(await player.pauseCallCount == 1)

        clock.advance(by: 0.5) // 2 s from that check's end
        await disconnectThroughHold(arbiter, scheduler: scheduler) // pressed, refused again: held
        #expect(await player.pauseCallCount == 2)
        #expect(await arbiter.mute.outlastsApps)
    }

    @Test("the clock set back after an output-gone check's end (a time sync): a sign of the output going away more than 2 s before it is a new disconnect, pressed again; within 2 s it still isn't (F3 of the race fixes' review)")
    func newDisconnectAfterClockSetBack() async {
        let player = MockMusicPlayer(state: .playing, failPauseWith: MusicPlayerError.playerCommandFailed(.pressFailed))
        let clock = ManualClock(), mute = FakePlayerMute(), scheduler = ManualDebounceScheduler()
        let arbiter = refusingMutedArbiter(player, clock: clock, mute: mute, scheduler: scheduler)
        #expect(await arbiter.takeOverPause(pauseHold: PauseHold(mute: .tap(whileQuiet: false))))
        await disconnectThroughHold(arbiter, scheduler: scheduler) // refused: its pause kept
        #expect(await player.pauseCallCount == 1)

        clock.advance(by: -1)
        await expectNotPressedAgain({ await arbiter.handleOutputDisconnected() }, scheduler: scheduler)
        #expect(await player.pauseCallCount == 1)

        clock.advance(by: -60)
        await disconnectThroughHold(arbiter, scheduler: scheduler) // pressed, refused again: held
        #expect(await player.pauseCallCount == 2)
        #expect(await arbiter.mute.outlastsApps)
    }

    @Test("a sign of the output going away within 2 s of an output-gone check's end, for another mute (Unmute, then a new app's refused pause muting it again): pressed (R2-2 of 1.4.12's review)")
    func disconnectOfAnotherMuteWithinWindowPressed() async {
        let player = MockMusicPlayer(state: .playing, failPauseWith: MusicPlayerError.playerCommandFailed(.pressFailed))
        let clock = ManualClock(), mute = FakePlayerMute(), scheduler = ManualDebounceScheduler()
        let arbiter = refusingMutedArbiter(player, clock: clock, mute: mute, scheduler: scheduler)
        #expect(await arbiter.takeOverPause(pauseHold: PauseHold(mute: .tap(whileQuiet: false))))
        await disconnectThroughHold(arbiter, scheduler: scheduler) // refused: its pause kept
        let checked = await arbiter.mute.generation
        await arbiter.unmuteInstead()
        await arbiter.sourceChanged("org.example.viewer", playing: true) // refused: muted again
        #expect(mute.muteCount == 2)
        #expect(await arbiter.mutedInstead)
        #expect(await arbiter.mute.generation != checked)
        let pressed = await player.pauseCallCount

        await disconnectThroughHold(arbiter, scheduler: scheduler) // pressed, refused: held
        #expect(await player.pauseCallCount == pressed + 1)
        #expect(await arbiter.mute.outlastsApps)
    }

    @Test("taken back during an output-gone check, AntiDot mode turned on while its tap is made and its real pause refused: nothing taken over, and the app told no check waits (mutation run of the 1.4.12 fixes)")
    func takenBackDuringOutputGoneCheckAntiDotRefused() async {
        let player = MockMusicPlayer(state: .playing, failPauseWith: MusicPlayerError.playerCommandFailed(.pressIgnored))
        let mute = FakePlayerMute(), tapsAllowed = Locked(true), told = Locked<[Bool]>([])
        let arbiter = PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: ManualDebounceScheduler(),
                                      onStatusUpdate: { if case .pauseHold(let hold) = $0 { told.append(hold.outputGone) } },
                                      playerMute: mute, tapsAllowed: { tapsAllowed.value })
        mute.whileMuting = { [arbiter] in
            tapsAllowed.value = false
            await arbiter.setTapsAllowed(false)
        }
        #expect(await !arbiter.takeOverPause(pauseHold: PauseHold(mute: .tap(whileQuiet: false), outputGone: true)))
        #expect(told.value.contains(true)) // told while its pause was held
        #expect(told.value.last == false)
        #expect(await !arbiter.outputGoneTakenBack)
    }

    @Test("taken back during an output-gone check, that disconnect handled again presses its pause only once the monitoring it was taken from, stopped, has ended its press, which that stop doesn't cut short; refused, it's held from its own press: two toggles both read as playing would play it on the next output (R5 of the 1.4.12 fixes' review)")
    func outputGoneTakenBackWaitsForEarlierPress() async {
        let player = MockMusicPlayer(state: .playing, failPauseWith: MusicPlayerError.playerCommandFailed(.pressFailed))
        let clock = ManualClock(), scheduler = ManualDebounceScheduler(), presses = OutputGonePresses()
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        let earlier = PlaybackArbiter(player: player, configuration: configuration, debounceScheduler: ManualDebounceScheduler(),
                                      clock: { clock.now }, playerMute: FakePlayerMute(), outputGonePresses: presses)
        #expect(await earlier.takeOverPause(pauseHold: PauseHold(mute: .tap(whileQuiet: false)))) // muted in place of its pause
        let first = Gate(), calls = Locked(0), overlapped = Locked(false), cancelled = Locked(false)
        await player.setBeforePause {
            guard calls.withLock({ $0 += 1; return $0 }) == 1 else {
                overlapped.value = await first.waiting > 0
                return
            }
            await first.waitThroughCancel() // a press that goes on though its task is cancelled (AppleScript)
            cancelled.value = Task.isCancelled // its check's waits would end at once
        }
        let disconnect = Task { await earlier.handleOutputDisconnected() }
        await TestWait.until { await first.waiting == 1 }
        // Taken back: the new monitoring takes the pause over, then the one it was taken
        // from stops, the task of its press cancelled, as its forwarder is.
        let mute = FakePlayerMute()
        let taking = PlaybackArbiter(player: player, configuration: configuration, debounceScheduler: scheduler,
                                     clock: { clock.now }, playerMute: mute, outputGonePresses: presses)
        #expect(await taking.takeOverPause(pauseHold: PauseHold(mute: .tap(whileQuiet: false), outputGone: true)))
        disconnect.cancel()
        await earlier.shutdown()
        let made = scheduler.scheduledDelays.count, done = Locked(false)
        let again = Task {
            await taking.handleOutputGoneTakenBack()
            done.value = true
        }
        await TestWait.until {
            let asked = await presses.asked
            return asked == 2 || calls.value == 2
        }
        #expect(calls.value == 1) // its turn waits for the earlier press
        clock.advance(by: 1) // that press takes a second more
        await first.open() // refused
        guard await endHold(after: made, expecting: outputGoneHold, done: done, scheduler: scheduler) else { return }
        await again.value
        await disconnect.value
        #expect(await player.pauseCallCount == 2)
        #expect(!overlapped.value)
        #expect(!cancelled.value)
        #expect(mute.unmuteCount == 0)
        #expect(await taking.mute.outlastsApps) // its pause kept, still tried
        #expect(await player.playCallCount == 0)
    }
}
