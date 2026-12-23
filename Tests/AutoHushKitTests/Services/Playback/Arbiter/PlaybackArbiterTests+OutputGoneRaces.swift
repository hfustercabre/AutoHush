import Foundation
import Testing
@testable import AutoHushKit
import AutoHushTestSupport

// The rare races around AutoHush's pause at once as the output goes away
// left by the race fixes' review (RB-1, RB-2, RB-3, RA-2, RA-3, D4 of the F2
// fix's rounds 10 and 11).
extension PlaybackArbiterTests {
    /// Pause on disconnect on, its clock `clock`, the user's input to the
    /// player at `inputAt` (none while `nil`), its sound never measured.
    private func raceArbiter(_ player: any MusicPlayer, clock: ManualClock = ManualClock(),
                             scheduler: ManualDebounceScheduler = ManualDebounceScheduler(),
                             presses: OutputGonePresses = OutputGonePresses(),
                             inputAt: Locked<Date?> = Locked(nil)) -> PlaybackArbiter {
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        return PlaybackArbiter(player: player, configuration: configuration, debounceScheduler: scheduler,
                               fadeSleep: { _ in }, clock: { clock.now },
                               inputToPlayer: { since in inputAt.value.map { $0 >= since } ?? false },
                               outputGonePresses: presses)
    }

    /// Another monitoring's press as the output went away, held until
    /// `gate` opens; `pauses`: it pauses the player then.
    private func otherMonitoringsPress(_ player: MockMusicPlayer, presses: OutputGonePresses, gate: Gate,
                                       pauses: Bool = false) async -> Task<Void, Never> {
        let asked = await presses.asked
        let other = Task {
            await presses.run(player.bundleID) {
                await gate.wait()
                if pauses { await player.overrideState(.paused) }
            }
        }
        await TestWait.until { await presses.asked == asked + 1 }
        return other
    }

    /// The reads of the player again scheduled (`readAgainWhilePausedAsOutputWent`).
    private func readsAgainScheduled(_ scheduler: ManualDebounceScheduler) -> Int {
        scheduler.scheduledDelays.filter { $0 == PlaybackArbiter.resumeConfirmDelay }.count
    }

    @Test("playing, the output going away while another monitoring presses the same player so, an app starting as this one's press waits its turn: no fade-out and pause of AutoHush's first, which that press would find paused and the app's stop would resume on the next output; the music stays paused, the user's (RB-1 of the F2 fix's round 10)")
    func appStartWhilePressWaitsLeftToIt() async {
        let player = MockMusicPlayer(state: .playing), presses = OutputGonePresses(), gate = Gate()
        await player.setVolumeLevel(60)
        let arbiter = raceArbiter(player, presses: presses)
        let other = await otherMonitoringsPress(player, presses: presses, gate: gate, pauses: true)
        let asked = await presses.asked
        let handling = Task { await arbiter.handleOutputDisconnected() }
        await TestWait.until { await presses.asked == asked + 1 } // its press waits its turn
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        #expect(await player.pauseCallCount == 0) // left to that press
        #expect(await !arbiter.pausedByUs)
        await gate.open()
        await other.value
        await handling.value
        await arbiter.waitUntilIdle()
        #expect(await player.pauseCallCount == 0) // paused by the other: read so, not pressed
        #expect(await !arbiter.pausedByUs) // the user's
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await arbiter.waitUntilIdle()
        #expect(await player.playCallCount == 0)
        #expect(await player.state == .paused)
    }

    @Test("a page heard while it says it's paused (an ad), muted by its own mute as an app starts, the output going away as that mute is made while another monitoring presses it so: that mute isn't held on top of the press under way (R-2 of 1.4.13's review), the page told its pause is forgotten; its press, finding it paused, presses nothing; the user's, never resumed on the next output (RB-1 of the F2 fix's round 10)")
    func pageMuteWhilePressWaitsNotHeld() async {
        let player = MockMusicPlayer(state: .paused), presses = OutputGonePresses(), gate = Gate()
        await player.setPlaysAnyway(true)
        let muting = MockMutingMusicPlayer(player)
        let arbiter = raceArbiter(muting, presses: presses)
        let other = await otherMonitoringsPress(player, presses: presses, gate: gate)
        let asked = await presses.asked
        let handling = Locked<Task<Void, Never>?>(nil)
        await muting.setBeforeMute {
            await muting.setBeforeMute(nil)
            handling.value = Task { await arbiter.handleOutputDisconnected() }
            await TestWait.until { await presses.asked == asked + 1 } // its press waits its turn
        }
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await arbiter.waitForPause()
        #expect(await !arbiter.pausedByUs) // its own mute, not held on top
        #expect(await player.commandLog.contains("forgetPause"))
        await gate.open()
        await other.value
        await handling.value?.value
        await arbiter.waitUntilIdle()
        #expect(await player.pauseCallCount == 0)
        #expect(await !arbiter.pausedByUs) // the user's
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await arbiter.waitUntilIdle()
        #expect(await player.playCallCount == 0)
    }

    @Test("the same, the page playing by the time that press's turn comes, and refusing it: it's paused for the app, as at its start (R-2 of 1.4.13's review)")
    func pageMuteWhilePressWaitsPausedOnceItFails() async {
        let player = MockMusicPlayer(state: .paused), presses = OutputGonePresses(), gate = Gate()
        await player.setPlaysAnyway(true)
        let muting = MockMutingMusicPlayer(player)
        let arbiter = raceArbiter(muting, presses: presses)
        let other = await otherMonitoringsPress(player, presses: presses, gate: gate)
        let asked = await presses.asked
        let handling = Locked<Task<Void, Never>?>(nil)
        await muting.setBeforeMute {
            await muting.setBeforeMute(nil)
            handling.value = Task { await arbiter.handleOutputDisconnected() }
            await TestWait.until { await presses.asked == asked + 1 } // its press waits its turn
        }
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await arbiter.waitForPause()
        #expect(await !arbiter.pausedByUs)
        await player.setPlaysAnyway(false)
        await player.setState(.playing) // the ad over
        await player.setFailPause(StubError.failed) // that press refused
        let pressed = Locked(0)
        await player.setBeforePause {
            pressed.value += 1
            if pressed.value > 1 { await player.setFailPause(nil) } // the app's pause takes
        }
        await gate.open()
        await other.value
        await handling.value?.value
        await arbiter.waitUntilIdle()
        #expect(await player.state == .paused)
        #expect(await arbiter.pausedByUs)
    }

    @Test("a page playing, an app starting, AutoHush's pause reading it as the output goes away, its pause at once taking during that read, the page heard anyway (its ignored press muting it): that mute isn't held as AutoHush's pause on top, the page is told its pause is forgotten, never resumed on the next output once the app stops (R-2 of 1.4.13's review)")
    func pageMuteAfterPressAtOnceNotHeld() async {
        let player = MockMusicPlayer(state: .playing)
        await player.setVolumeLevel(60)
        let muting = MockMutingMusicPlayer(player)
        let arbiter = raceArbiter(muting)
        await player.setBeforeStateAnswer { // the app's pause's read
            await player.setBeforeStateAnswer(nil)
            await arbiter.handleOutputDisconnected() // its pause at once, taking
            await player.setPlaysAnyway(true) // heard all the same: its press ignored, it mutes itself
        }
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await arbiter.waitForPause()
        await arbiter.waitUntilIdle()
        #expect(await player.pauseCallCount == 1) // the pause at once only
        #expect(await player.muteIfPlayingAnywayCount == 1)
        #expect(await !arbiter.pausedByUs) // not held on top: the user's
        #expect(await player.commandLog.contains("forgetPause"))
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await arbiter.waitUntilIdle()
        #expect(await player.playCallCount == 0) // never resumed on the next output
    }

    @Test("playing, the output going away while another monitoring presses the same player so, an app starting as this one's press waits its turn, that press then refused: the music playing on over the app is paused as at its start, not left playing with nothing said (RB-2 of the F2 fix's round 10), even after a click in the player since the app started: that's an app's pause, not a start judged by the user's input (#4 of round 11)",
          arguments: [false, true])
    func appStartWhilePressWaitsPausedOnceItFails(userInput: Bool) async {
        let player = MockMusicPlayer(state: .playing), presses = OutputGonePresses(), gate = Gate()
        let clock = ManualClock(), inputAt = Locked<Date?>(nil)
        await player.setVolumeLevel(60)
        let arbiter = raceArbiter(player, clock: clock, presses: presses, inputAt: inputAt)
        let other = await otherMonitoringsPress(player, presses: presses, gate: gate)
        let asked = await presses.asked
        let handling = Task { await arbiter.handleOutputDisconnected() }
        await TestWait.until { await presses.asked == asked + 1 }
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        #expect(await player.pauseCallCount == 0) // left to that press
        clock.advance(by: 1)
        if userInput { inputAt.value = clock.now } // a click in the player
        let pressed = Locked(0)
        await player.setFailPause(StubError.failed) // that press refused
        await player.setBeforePause {
            pressed.value += 1
            if pressed.value > 1 { await player.setFailPause(nil) } // the app's pause takes
        }
        await gate.open()
        await other.value
        await handling.value
        await arbiter.waitForPause()
        await arbiter.waitUntilIdle()
        #expect(pressed.value == 2)
        #expect(await arbiter.pausedByUs)
        #expect(await player.state == .paused)
    }

    /// Paused, an app playing, the output going away: the player starts as
    /// AutoHush's pause at once reads it, its report (`reportedAt`) waiting
    /// behind that press (a pipeline command), a slow player answering that
    /// read with nothing after 5 s; the report handled once the press ends.
    /// `inputAfter`: the user's click this long after the report came
    /// (negative: before), none if `nil`; `slow`: how long that read takes.
    private func startReportedDuringSlowPress(inputAfter: TimeInterval?, slow: TimeInterval = 5) async -> (PlaybackArbiter, MockMusicPlayer) {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), inputAt = Locked<Date?>(nil)
        await player.setVolumeLevel(60)
        let arbiter = raceArbiter(player, clock: clock, inputAt: inputAt)
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        #expect(await player.pauseCallCount == 0) // nothing to pause
        clock.advance(by: 10)
        let reportedAt = Locked(clock.now)
        await player.setBeforeStateAnswer { // the press's read
            await player.setBeforeStateAnswer(nil)
            await player.overrideState(.playing) // it starts
            reportedAt.value = clock.now // its report, queued
            if let inputAfter { inputAt.value = clock.now.addingTimeInterval(inputAfter) }
            clock.advance(by: slow) // a slow player
            await player.setUnansweredStateQueries(1)
        }
        await arbiter.handleOutputDisconnected()
        await arbiter.handlePlayerStateChange(.playing, reportedAt: reportedAt.value)
        await arbiter.waitForPause()
        return (arbiter, player)
    }

    @Test("paused, an app playing, the output going away: the user starts the player (their click just before) as AutoHush's pause at once reads it, a slow player answering nothing for seconds, its report waiting behind that press: that start is judged by the input before its report came, the user's, left playing (RB-3 of the F2 fix's round 10, N1 of round 12)")
    func userStartWhileSlowPressReadJudgedFromItsReport() async {
        let (arbiter, player) = await startReportedDuringSlowPress(inputAfter: -0.5)
        #expect(await player.pauseCallCount == 0)
        #expect(await arbiter.pause.leftToUser)
        #expect(await player.state == .playing)
    }

    @Test("paused, an app playing, the output going away: the player starts by itself as AutoHush's pause at once reads it, a slow player answering nothing for seconds, its report waiting behind that press, the user clicking in it only after that report came: that start isn't taken for the click after it, and is paused as any start while apps play (#5 of the F2 fix's round 11, N1 of round 12)")
    func clickAfterStartSeenNotTakenForIt() async {
        let (arbiter, player) = await startReportedDuringSlowPress(inputAfter: 2)
        #expect(await player.pauseCallCount == 1)
        #expect(await arbiter.pausedByUs)
    }

    @Test("paused, an app playing, the output going away: the user starts the player as AutoHush's pause at once reads it, the read answering nothing at once, the user's click recorded just after the player's report: a report that hardly waited is judged as before, by the input up to now, the user's, left playing (N1 of the F2 fix's round 12)")
    func promptReportJudgedUpToNow() async {
        let (arbiter, player) = await startReportedDuringSlowPress(inputAfter: 0.1, slow: 0.2)
        #expect(await player.pauseCallCount == 0)
        #expect(await arbiter.pause.leftToUser)
    }

    /// AutoHush's pause at once as the output went away, an app playing
    /// since, the music then starting by itself, the output going away again,
    /// its pause at once waiting for another monitoring's press (`gate`).
    private func startedWhilePressWaits(_ player: MockMusicPlayer, clock: ManualClock, inputAt: Locked<Date?>,
                                        presses: OutputGonePresses, gate: Gate) async -> (PlaybackArbiter, Task<Void, Never>, Task<Void, Never>) {
        await player.setVolumeLevel(60)
        let arbiter = raceArbiter(player, clock: clock, presses: presses, inputAt: inputAt)
        await arbiter.handleOutputDisconnected()
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        #expect(await player.pauseCallCount == 1) // that pause only
        await player.overrideState(.playing) // it starts by itself, its report still to come
        let other = await otherMonitoringsPress(player, presses: presses, gate: gate)
        let asked = await presses.asked
        let pressing = Task { await arbiter.handleOutputDisconnected() } // the output goes away again
        await TestWait.until { await presses.asked == asked + 1 } // its press waits its turn
        return (arbiter, other, pressing)
    }

    @Test("a start heard twice while AutoHush's pause at once as the output went away waits its turn, the user's click between the two, that press then answering nothing for seconds: the start is judged by the input up to the latest time it was heard, not by the input of the last seconds, the user's, left playing (RB-3 of the F2 fix's round 10, N2 of round 12)")
    func startNotedTwiceJudgedToTheLatest() async {
        let player = MockMusicPlayer(state: .playing), clock = ManualClock(), inputAt = Locked<Date?>(nil)
        let presses = OutputGonePresses(), gate = Gate()
        let (arbiter, other, pressing) = await startedWhilePressWaits(player, clock: clock, inputAt: inputAt,
                                                                      presses: presses, gate: gate)
        let pauses = await player.pauseCallCount
        clock.advance(by: 1)
        await arbiter.handlePlayerHeard() // noted, left to that press
        clock.advance(by: 2)
        inputAt.value = clock.now // the user's click
        clock.advance(by: 0.2)
        await arbiter.handlePlayerHeard() // noted again
        await player.setBeforeStateAnswer { // that press's read, slow: the click over 3 s before its end
            await player.setBeforeStateAnswer(nil)
            clock.advance(by: 4)
            await player.setUnansweredStateQueries(1)
        }
        await gate.open()
        await other.value
        await pressing.value
        await arbiter.waitForPause()
        #expect(await player.pauseCallCount == pauses)
        #expect(await arbiter.pause.leftToUser)
    }

    @Test("a start heard twice, 4 s apart, while AutoHush's pause at once as the output went away waits its turn, the user's click just after the first, that press refused, the output going away again as its end reads the player, that press refused too: the start is still judged by the span it was heard over, not from that read, the user's, left playing (R-3 of 1.4.13's review)")
    func startSpanKeptAcrossSecondPausing() async {
        let player = MockMusicPlayer(state: .playing), clock = ManualClock(), inputAt = Locked<Date?>(nil)
        let presses = OutputGonePresses(), gate = Gate(), secondGate = Gate()
        let (arbiter, other, pressing) = await startedWhilePressWaits(player, clock: clock, inputAt: inputAt,
                                                                      presses: presses, gate: gate)
        clock.advance(by: 1)
        await arbiter.handlePlayerHeard() // noted, left to that press
        inputAt.value = clock.now.addingTimeInterval(0.5) // the user's click, just after
        clock.advance(by: 4)
        await arbiter.handlePlayerHeard() // noted again: the span from the first
        await player.setFailPause(StubError.failed) // both presses refused
        let reads = Locked(0), secondOther = Locked<Task<Void, Never>?>(nil), second = Locked<Task<Void, Never>?>(nil)
        await player.setBeforeStateAnswer {
            reads.value += 1
            guard reads.value == 2 else { return } // that press's end reading the player
            await player.setBeforeStateAnswer(nil)
            let asked = await presses.asked
            secondOther.value = Task { await presses.run(player.bundleID) { await secondGate.wait() } }
            await TestWait.until { await presses.asked == asked + 1 }
            second.value = Task { await arbiter.handleOutputDisconnected() } // the output goes away again
            await TestWait.until { await presses.asked == asked + 2 } // its press waits its turn
            clock.advance(by: 1)
        }
        await gate.open()
        await other.value
        await pressing.value
        await secondGate.open()
        await secondOther.value?.value
        await second.value?.value
        await arbiter.waitForPause()
        await arbiter.waitUntilIdle()
        #expect(reads.value == 2)
        #expect(await arbiter.pause.leftToUser)
        #expect(await !arbiter.pausedByUs)
    }

    @Test("a start heard while AutoHush's pause at once as the output went away waits its turn (the user's click just before it), then another app starting, that press then refused: the music playing on is paused for that new app, as at its start, not left to the user for the click before it (N3 of the F2 fix's round 12)")
    func appPauseLeftWinsOverNotedStart() async {
        let player = MockMusicPlayer(state: .playing), clock = ManualClock(), inputAt = Locked<Date?>(nil)
        let presses = OutputGonePresses(), gate = Gate()
        let (arbiter, other, pressing) = await startedWhilePressWaits(player, clock: clock, inputAt: inputAt,
                                                                      presses: presses, gate: gate)
        clock.advance(by: 0.5)
        inputAt.value = clock.now // the user's click
        clock.advance(by: 0.5)
        await arbiter.handlePlayerHeard() // noted, left to that press
        clock.advance(by: 1)
        await arbiter.sourceChanged("org.example.call", playing: true) // its pause left to that press
        #expect(await !arbiter.pausedByUs)
        let pressed = Locked(0)
        await player.setFailPause(StubError.failed) // that press refused
        await player.setBeforePause {
            pressed.value += 1
            if pressed.value > 1 { await player.setFailPause(nil) } // the app's pause takes
        }
        await gate.open()
        await other.value
        await pressing.value
        await arbiter.waitForPause()
        #expect(pressed.value == 2)
        #expect(await arbiter.pausedByUs)
        #expect(await player.state == .paused)
    }

    /// Playing, Pause on disconnect on, the player heard: its first
    /// hearing (the pause task's, after its read) held until `hearing` opens.
    private func pauseHeldAfterItsRead(_ player: MockMusicPlayer, hearing: Gate,
                                       presses: OutputGonePresses = OutputGonePresses()) async -> (PlaybackArbiter, Task<Void, Never>) {
        await player.setVolumeLevel(60)
        let heard = Locked(0)
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        let arbiter = PlaybackArbiter(player: player, configuration: configuration, debounceScheduler: ManualDebounceScheduler(),
                                      fadeSleep: { _ in },
                                      hearsPlayer: { _ in
                                          heard.value += 1
                                          if heard.value == 1 { await hearing.wait() }
                                          return .heard
                                      },
                                      inputToPlayer: { _ in false }, outputGonePresses: presses)
        let starting = Task { await arbiter.sourceChanged("org.example.viewer", playing: true) }
        await TestWait.until { heard.value == 1 } // read playing, its hearing held
        return (arbiter, starting)
    }

    @Test("an app starting, AutoHush's pause read the player playing and is asking whether it's heard as the output goes away, its pause at once taking: no fade-out and pause of its own after, on a player already paused, which would be resumed on the next output once the app stops; the music stays paused, the user's (R3-2 of the F2 fix's round 13)")
    func pauseUnderWayStopsAfterPauseAsOutputWent() async {
        let player = MockMusicPlayer(state: .playing), hearing = Gate()
        let (arbiter, starting) = await pauseHeldAfterItsRead(player, hearing: hearing)
        await arbiter.handleOutputDisconnected()
        #expect(await player.pauseCallCount == 1) // paused at once
        await hearing.open()
        await starting.value
        await arbiter.waitForPause()
        await arbiter.waitUntilIdle()
        #expect(await player.pauseCallCount == 1)
        #expect(await !arbiter.pausedByUs)
        #expect(await player.state == .paused)
    }

    @Test("an app starting, AutoHush's pause read the player playing and is asking whether it's heard as the output goes away, its pause at once waiting for another monitoring's press, then refused: no fade-out and pause on top meanwhile, which that press would find paused; that pause begun once it fails, as at the app's start (R3-2 of the F2 fix's round 13)")
    func pauseUnderWayLeftToPressWaitingItsTurn() async {
        let player = MockMusicPlayer(state: .playing), hearing = Gate(), gate = Gate()
        let presses = OutputGonePresses()
        let (arbiter, starting) = await pauseHeldAfterItsRead(player, hearing: hearing, presses: presses)
        let other = await otherMonitoringsPress(player, presses: presses, gate: gate)
        let asked = await presses.asked
        let pressing = Task { await arbiter.handleOutputDisconnected() }
        await TestWait.until { await presses.asked == asked + 1 } // its press waits its turn
        await hearing.open()
        await starting.value
        #expect(await player.pauseCallCount == 0) // left to that press
        let pressed = Locked(0)
        await player.setFailPause(StubError.failed) // that press refused
        await player.setBeforePause {
            pressed.value += 1
            if pressed.value > 1 { await player.setFailPause(nil) } // the app's pause takes
        }
        await gate.open()
        await other.value
        await pressing.value
        await arbiter.waitForPause()
        await arbiter.waitUntilIdle()
        #expect(pressed.value == 2)
        #expect(await arbiter.pausedByUs)
        #expect(await player.state == .paused)
    }

    @Test("AutoHush's pause at once as the output went away, an app playing since, the user playing the music, its \"Playing\" handled a while later (it waited), the user's click after that report but before the read that shows the start: that start is judged by the input up to that read, the user's, left playing (R3-1 of the F2 fix's round 13)")
    func startShownByReadJudgedUpToIt() async {
        let player = MockMusicPlayer(state: .playing), clock = ManualClock(), inputAt = Locked<Date?>(nil)
        await player.setVolumeLevel(60)
        let arbiter = raceArbiter(player, clock: clock, inputAt: inputAt)
        await arbiter.handleOutputDisconnected()
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        #expect(await player.pauseCallCount == 1) // that pause only
        let reportedAt = clock.now // a "Playing", maybe stale
        clock.advance(by: 0.4)
        inputAt.value = clock.now // the user's click
        await player.overrideState(.playing) // the user plays it
        clock.advance(by: 0.4)
        await arbiter.handlePlayerStateChange(.playing, reportedAt: reportedAt)
        await arbiter.waitForPause()
        #expect(await player.pauseCallCount == 1)
        #expect(await arbiter.pause.leftToUser)
    }

    @Test("paused, an app playing, the user playing the music, its \"Playing\" waiting behind AutoHush's pause at once as the output goes away, the player read slowly; the music then starting again by itself: the start the read shows is judged by the input since that pause, not the click before it, even within seconds of it, and paused for the app (R4-1, R5-1 of the F2 fix's rounds 14 and 15)",
          arguments: [1.0, 4.0])
    func startAfterPauseAsOutputWentNotTakenForClickBefore(readTakes: TimeInterval) async {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), inputAt = Locked<Date?>(nil)
        await player.setVolumeLevel(60)
        let arbiter = raceArbiter(player, clock: clock, inputAt: inputAt)
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        clock.advance(by: 1)
        inputAt.value = clock.now // the user's click
        await player.overrideState(.playing) // they play it, its report queued
        let reportedAt = clock.now
        await player.setBeforeStateAnswer { // the press's read, slow
            await player.setBeforeStateAnswer(nil)
            clock.advance(by: readTakes)
        }
        await arbiter.handleOutputDisconnected()
        #expect(await player.pauseCallCount == 1) // paused at once, the user's
        clock.advance(by: 0.5)
        await player.overrideState(.playing) // it starts again by itself
        await arbiter.handlePlayerStateChange(.playing, reportedAt: reportedAt)
        await arbiter.waitForPause()
        #expect(await player.pauseCallCount == 2)
        #expect(await arbiter.pausedByUs)
    }

    @Test("paused, an app playing, the user playing the music just before the output goes away, AutoHush's pause at once pausing it; the music then heard starting again by itself a moment later: that click, before the pause, isn't taken for the new start, paused for the app (R5-1 of the F2 fix's round 15)")
    func heardStartAfterPauseAsOutputWentNotTakenForClickBefore() async {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), inputAt = Locked<Date?>(nil)
        await player.setVolumeLevel(60)
        let arbiter = raceArbiter(player, clock: clock, inputAt: inputAt)
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        clock.advance(by: 1)
        inputAt.value = clock.now // the user's click
        await player.overrideState(.playing) // they play it
        clock.advance(by: 0.5)
        await arbiter.handleOutputDisconnected()
        #expect(await player.pauseCallCount == 1) // paused at once, the user's
        clock.advance(by: 0.5)
        await player.overrideState(.playing) // it starts again by itself
        await arbiter.handlePlayerHeard()
        await arbiter.waitForPause()
        #expect(await player.pauseCallCount == 2)
        #expect(await arbiter.pausedByUs)
    }

    @Test("paused, an app playing, the user playing the music just before the output goes away, AutoHush's pause at once pausing it; another output going away seconds later, its press finding the music paused, the music heard starting by itself as it reads it: that start, rechecked at the press's end, isn't taken for the click before the first pause, paused for the app (R6-1, R7-3 of the F2 fix's rounds 16 and 17)")
    func startNotedAfterSecondDisconnectNotTakenForClickBefore() async {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), inputAt = Locked<Date?>(nil)
        await player.setVolumeLevel(60)
        let arbiter = raceArbiter(player, clock: clock, inputAt: inputAt)
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        clock.advance(by: 1)
        inputAt.value = clock.now // the user's click
        await player.overrideState(.playing) // they play it
        clock.advance(by: 0.3)
        await arbiter.handleOutputDisconnected()
        #expect(await player.pauseCallCount == 1) // paused at once, the user's
        clock.advance(by: 2.1)
        await player.setBeforeStateAnswer { // the second press's read: paused
            await player.setBeforeStateAnswer(nil)
            clock.advance(by: 0.1)
            await arbiter.handlePlayerHeard() // it starts by itself: noted
            await player.setBeforeStateAnswer { // read at the press's end: playing
                await player.setBeforeStateAnswer(nil)
                await player.overrideState(.playing)
            }
        }
        await arbiter.handleOutputDisconnected()
        await arbiter.waitForPause()
        #expect(await player.pauseCallCount == 2)
        #expect(await arbiter.pausedByUs)
    }

    @Test("AutoHush's pause at once as the output went away, an app playing since, the Mac's clock then set back a minute, the user playing the music: their click isn't taken as from before that pause, theirs, left playing (R6-2 of the F2 fix's round 16)")
    func clockSetBackAfterPauseAsOutputWentUserStartStands() async {
        let player = MockMusicPlayer(state: .playing), clock = ManualClock(), inputAt = Locked<Date?>(nil)
        await player.setVolumeLevel(60)
        let arbiter = raceArbiter(player, clock: clock, inputAt: inputAt)
        await arbiter.handleOutputDisconnected()
        clock.advance(by: 1)
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        #expect(await player.pauseCallCount == 1) // that pause only
        clock.advance(by: -60) // the clock set back
        inputAt.value = clock.now.addingTimeInterval(-0.5) // the user's click
        await player.overrideState(.playing)
        await arbiter.handlePlayerStateChange(.playing)
        await arbiter.waitForPause()
        #expect(await player.pauseCallCount == 1)
        #expect(await arbiter.pause.leftToUser)
    }

    @Test("an app starting, AutoHush's pause read the player playing and is asking whether it's heard as the output goes away, its pause at once taking, the music then starting again by itself: that start, left to the pause under way, is paused once it ends, not let play over the app (R4-2 of the F2 fix's round 14)")
    func startDuringPauseStoppedForPauseAsOutputWentPaused() async {
        let player = MockMusicPlayer(state: .playing), hearing = Gate()
        let (arbiter, starting) = await pauseHeldAfterItsRead(player, hearing: hearing)
        await arbiter.handleOutputDisconnected()
        #expect(await player.pauseCallCount == 1) // paused at once
        await player.overrideState(.playing) // it starts again by itself
        await arbiter.handlePlayerStateChange(.playing)
        await hearing.open()
        await starting.value
        await arbiter.waitForPause()
        await arbiter.waitUntilIdle()
        #expect(await player.pauseCallCount == 2)
        #expect(await arbiter.pausedByUs)
        #expect(await player.state == .paused)
    }

    @Test("AutoHush's pause at once as the output went away, its read again waiting for a stale \"Playing\", the user playing the music (read so: that pause over), the output going away again, the user playing it once more, unchecked: that new pause is read again too, every try, not left to the older read (RA-2 of the F2 fix's round 10)")
    func newPauseAsOutputWentReadAgainOwnTries() async {
        let player = MockMusicPlayer(state: .playing), scheduler = ManualDebounceScheduler()
        let arbiter = raceArbiter(player, scheduler: scheduler)
        await arbiter.handleOutputDisconnected()
        #expect(await arbiter.pausedAsOutputWentAt != nil)
        await player.setUnansweredStateQueries(1)
        await arbiter.handlePlayerStateChange(.playing) // stale, unchecked
        await arbiter.handlePlayerStateChange(.paused)
        #expect(readsAgainScheduled(scheduler) == 1)
        await player.overrideState(.playing) // the user plays it
        await arbiter.handlePlayerStateChange(.playing)
        #expect(await arbiter.pausedAsOutputWentAt == nil) // read playing: over
        await arbiter.handleOutputDisconnected() // once more
        #expect(await arbiter.pausedAsOutputWentAt != nil)
        await player.setUnansweredStateQueries(1)
        await arbiter.handlePlayerStateChange(.playing) // stale again, unchecked
        #expect(readsAgainScheduled(scheduler) == 2) // its own
        await scheduler.completeNext() // the older read: given up for the newer one, still waiting
        await player.setUnansweredStateQueries(1)
        await arbiter.handlePlayerStateChange(.playing) // stale again, unchecked
        #expect(readsAgainScheduled(scheduler) == 2) // one at a time
        let reads = await player.stateQueryCount
        await scheduler.completeNext() // read paused: that pause stands
        await TestWait.until { await player.stateQueryCount > reads }
        #expect(await arbiter.pausedAsOutputWentAt != nil)
    }

    @Test("AutoHush's pause at once as the output went away, its stale \"Playing\" unchecked, then its \"Paused\", an app playing, the user starting the music (their input just after that report), the read again answering only its second try: that start, first seen then, is judged by the input since that report, the user's, left playing (RA-3 of the F2 fix's round 10)")
    func startFirstReadAgainLateJudgedFromItsReport() async {
        let player = MockMusicPlayer(state: .playing), clock = ManualClock(), scheduler = ManualDebounceScheduler()
        let inputAt = Locked<Date?>(nil)
        let arbiter = raceArbiter(player, clock: clock, scheduler: scheduler, inputAt: inputAt)
        await arbiter.handleOutputDisconnected()
        clock.advance(by: 10)
        await player.setUnansweredStateQueries(1)
        await arbiter.handlePlayerStateChange(.playing) // stale, unchecked
        await arbiter.handlePlayerStateChange(.paused)
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        #expect(await player.pauseCallCount == 1) // the pause as the output went away
        clock.advance(by: 1)
        inputAt.value = clock.now
        await player.overrideState(.playing) // the user starts it, unreported
        clock.advance(by: 2)
        await player.setUnansweredStateQueries(1)
        await scheduler.completeNext() // no answer
        await TestWait.until { readsAgainScheduled(scheduler) == 2 }
        clock.advance(by: 3)
        await scheduler.completeNext()
        await TestWait.until {
            let leftToUser = await arbiter.pause.leftToUser, pauses = await player.pauseCallCount
            return leftToUser || pauses > 1
        }
        await arbiter.waitForPause()
        #expect(await arbiter.pause.leftToUser) // the user's
        #expect(await player.pauseCallCount == 1)
        #expect(await player.state == .playing)
    }

    @Test("paused, an app playing, the user playing the music just before the output goes away, AutoHush's pause at once pausing it, a stale \"Playing\" unanswered, then \"Paused\"; the music starting by itself, first seen by the read again: that start isn't taken for the click before the pause, paused for the app (R7-2 of the F2 fix's round 17)")
    func startFirstReadAgainNotTakenForClickBeforePause() async {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), scheduler = ManualDebounceScheduler()
        let inputAt = Locked<Date?>(nil)
        await player.setVolumeLevel(60)
        let arbiter = raceArbiter(player, clock: clock, scheduler: scheduler, inputAt: inputAt)
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        clock.advance(by: 1)
        inputAt.value = clock.now // the user's click
        await player.overrideState(.playing) // they play it
        clock.advance(by: 0.5)
        await arbiter.handleOutputDisconnected()
        #expect(await player.pauseCallCount == 1) // paused at once, the user's
        await player.setUnansweredStateQueries(1)
        await arbiter.handlePlayerStateChange(.playing) // stale, unanswered: read again later
        await arbiter.waitForPause()
        await arbiter.handlePlayerStateChange(.paused)
        #expect(readsAgainScheduled(scheduler) == 1)
        clock.advance(by: 1)
        await player.overrideState(.playing) // it starts by itself, unreported
        await scheduler.completeNext()
        await TestWait.until { await player.pauseCallCount == 2 }
        await arbiter.waitForPause()
        #expect(await arbiter.pausedByUs)
    }

    @Test("muted in place of a pause while an app plays, the output going away: its real pause, taken, is AutoHush's own as the output went away, a read of it playing during that press notwithstanding (R1 of its review), so another app heard just before that stop and counting just after doesn't take it over and resume it on the next output (D4 of the race fixes' review)")
    func mutedRealPauseAsOutputWentNotTakenOver() async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler()
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        let arbiter = await mutedForAnotherApp(player, clock: clock, mute: mute, published: published,
                                               configuration: configuration, scheduler: scheduler)
        let pauses = await player.pauseCallCount
        let heard = clock.now
        clock.advance(by: 0.3)
        await player.setBeforePause { // a read of it meanwhile (a read again, a look), still playing
            await player.setBeforePause(nil)
            _ = await arbiter.livePlayerState()
        }
        await arbiter.handleOutputDisconnected()
        await arbiter.waitUntilIdle()
        #expect(await player.pauseCallCount == pauses + 1) // its real pause, taken
        #expect(await !arbiter.pausedByUs) // the user's
        #expect(await arbiter.pausedAsOutputWentAt != nil)
        await pausedElsewhere(player, arbiter) // its stop's report
        clock.advance(by: 0.2)
        await arbiter.sourceChanged("org.example.other", playing: true, heardSince: heard)
        #expect(await !arbiter.pausedByUs) // not taken over
        await arbiter.sourceChanged("org.example.other", playing: false)
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await arbiter.waitUntilIdle()
        #expect(await player.playCallCount == 0)
    }

    /// A page heard while it says it's paused (an ad), muted by its own mute
    /// as an app starts, the output going away as that mute is made while
    /// another monitoring presses it so (`gate`): its press waits its turn.
    private func pageMutedWhilePressWaits(scheduler: ManualDebounceScheduler, gate: Gate) async
        -> (PlaybackArbiter, MockMusicPlayer, other: Task<Void, Never>, handling: Locked<Task<Void, Never>?>) {
        let player = MockMusicPlayer(state: .paused), presses = OutputGonePresses()
        await player.setPlaysAnyway(true)
        let muting = MockMutingMusicPlayer(player)
        let arbiter = raceArbiter(muting, scheduler: scheduler, presses: presses)
        let other = await otherMonitoringsPress(player, presses: presses, gate: gate)
        let asked = await presses.asked
        let handling = Locked<Task<Void, Never>?>(nil)
        await muting.setBeforeMute {
            await muting.setBeforeMute(nil)
            handling.value = Task { await arbiter.handleOutputDisconnected() }
            await TestWait.until { await presses.asked == asked + 1 } // its press waits its turn
        }
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await arbiter.waitForPause()
        #expect(await !arbiter.pausedByUs) // its own mute, not held on top (R-2 of 1.4.13's review)
        return (arbiter, player, other, handling)
    }

    @Test("a page muted by its own mute as an app starts, the output going away as that mute is made while another monitoring presses it so, a call then starting: that mute isn't held (R-2 of 1.4.13's review), so no call is kept in it, before or after that press (RB-1 of the F2 fix's round 10)")
    func pageMuteWhilePressWaitsKeepsNoCall() async {
        let gate = Gate()
        let (arbiter, player, other, handling) = await pageMutedWhilePressWaits(scheduler: ManualDebounceScheduler(), gate: gate)
        await arbiter.handleCallChange(sourceID: "org.example.viewer", inCall: true)
        #expect(await !arbiter.pause.call)
        await gate.open()
        await other.value
        await handling.value?.value
        await arbiter.waitUntilIdle()
        #expect(await !arbiter.pausedByUs) // the user's
        #expect(await !arbiter.pause.call)
        #expect(await player.commandLog.contains("forgetPause"))
    }

    @Test("a player saying it's paused while heard, an app playing, muted while quiet as the output goes away while another monitoring presses it so, the app stopping as that press waits, its resume to try again (no answer): its press finds it paused, and that resume is called off, never pressing play (RB-1 of the F2 fix's round 10; on a page's own mute until R-2 of 1.4.13's review, which no longer holds it then)")
    func pauseHeldWhilePressWaitsCallsOffResume() async {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), mute = FakePlayerMute(), hearing = Hearing(.heard)
        let scheduler = ManualDebounceScheduler(), presses = OutputGonePresses(), gate = Gate()
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        let arbiter = PlaybackArbiter(player: player, configuration: configuration, debounceScheduler: scheduler,
                                      clock: { clock.now }, hearsPlayer: { await hearing.answer(since: $0) },
                                      inputToPlayer: { _ in false }, playerMute: mute, outputGonePresses: presses)
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await arbiter.waitForPause()
        let other = await otherMonitoringsPress(player, presses: presses, gate: gate)
        let asked = await presses.asked
        let done = Locked(false)
        mute.whileMuting = { // the output goes away as it's muted
            mute.whileMuting = nil
            Task {
                await arbiter.handleOutputDisconnected()
                done.value = true
            }
            await TestWait.until { await presses.asked == asked + 1 } // its press waits its turn
        }
        clock.advance(by: PlaybackArbiter.silentRecheckInterval)
        await scheduler.completeNext() // the look: heard, muted while quiet
        await TestWait.until { await arbiter.pausedByUs }
        await player.setUnansweredStateQueries(1) // its resume's read: no answer
        let looks = scheduler.scheduledDelays.count // the watch's looks wait as long as a try again
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await TestWait.until { scheduler.scheduledDelays.dropFirst(looks).contains(PlaybackArbiter.resumeRetryDelay) }
        #expect(await arbiter.pendingResumeID != nil) // its resume waits to try again
        await player.setFailPause(MusicPlayerError.playerCommandFailed(.pressFailed)) // its real pause refused
        let made = scheduler.scheduledDelays.count
        await gate.open()
        await other.value
        guard await endHold(after: made, expecting: outputGoneHold, done: done, scheduler: scheduler) else { return }
        await arbiter.waitUntilIdle()
        #expect(await arbiter.pendingResumeID == nil) // called off
        await scheduler.completeNext() // its try again's wait
        await arbiter.waitUntilIdle()
        #expect(await player.playCallCount == 0)
    }

    @Test("a player saying it's paused while heard, an app playing, paused for a call, muted while quiet as the output goes away while another monitoring presses it so: its press finds it paused, that pause kept as the output went, its real pause refused, still muted, and no call's any more (RB-1 of the F2 fix's round 10)")
    func quietMuteHeldWhilePressWaitsForgetsCall() async {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), mute = FakePlayerMute(), hearing = Hearing(.heard)
        let scheduler = ManualDebounceScheduler(), presses = OutputGonePresses(), gate = Gate()
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        let arbiter = PlaybackArbiter(player: player, configuration: configuration, debounceScheduler: scheduler,
                                      clock: { clock.now }, hearsPlayer: { await hearing.answer(since: $0) },
                                      inputToPlayer: { _ in false }, playerMute: mute, outputGonePresses: presses)
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await arbiter.waitForPause()
        let other = await otherMonitoringsPress(player, presses: presses, gate: gate)
        let asked = await presses.asked
        let done = Locked(false)
        mute.whileMuting = { // the output goes away as it's muted
            mute.whileMuting = nil
            Task {
                await arbiter.handleOutputDisconnected()
                done.value = true
            }
            await TestWait.until { await presses.asked == asked + 1 } // its press waits its turn
        }
        clock.advance(by: PlaybackArbiter.silentRecheckInterval)
        await scheduler.completeNext() // the look: heard, muted while quiet
        await TestWait.until { await arbiter.pausedByUs }
        await arbiter.handleCallChange(sourceID: "org.example.viewer", inCall: true)
        #expect(await arbiter.pause.call)
        await player.setFailPause(MusicPlayerError.playerCommandFailed(.pressFailed)) // its real pause refused
        let made = scheduler.scheduledDelays.count
        await gate.open()
        await other.value
        guard await endHold(after: made, expecting: outputGoneHold, done: done, scheduler: scheduler) else { return }
        await arbiter.waitUntilIdle()
        #expect(await arbiter.pausedByUs) // still muted
        #expect(await !arbiter.pause.call)
    }

    @Test("paused as the output went away, an app playing since, the user's click just before that pause, the output going away again as the music starts by itself, that press refused: the start, rechecked once it fails, isn't taken for the click before the first pause, paused for the app (R8-1 of the F2 fix's round 18)")
    func startAfterFailedSecondPressNotTakenForClickBeforeFirst() async {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), inputAt = Locked<Date?>(nil)
        await player.setVolumeLevel(60)
        let arbiter = raceArbiter(player, clock: clock, inputAt: inputAt)
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        clock.advance(by: 1)
        inputAt.value = clock.now // the user's click
        await player.overrideState(.playing) // they play it
        clock.advance(by: 0.3)
        await arbiter.handleOutputDisconnected()
        #expect(await player.pauseCallCount == 1) // paused at once, the user's
        clock.advance(by: 1.8)
        let pressed = Locked(0)
        await player.setFailPause(StubError.failed) // the second press refused
        await player.setBeforePause {
            pressed.value += 1
            if pressed.value > 1 { await player.setFailPause(nil) } // the app's pause takes
        }
        await player.setBeforeStateAnswer { // the second press's read: it has started by itself
            await player.setBeforeStateAnswer(nil)
            await player.overrideState(.playing)
            clock.advance(by: 0.1)
            await arbiter.handlePlayerHeard() // noted, left to that press
        }
        await arbiter.handleOutputDisconnected()
        await arbiter.waitForPause()
        #expect(pressed.value == 2)
        #expect(await arbiter.pausedByUs)
    }

    @Test("presses as the output went away failing one after another, the Mac's clock set back between them: the newest pause they took back is the floor for judging a start, not an older one the clock now dates later (R19-2 of the F2 fix's round 19)")
    func newestFloorTakenBackStands() async {
        let clock = ManualClock()
        let arbiter = raceArbiter(MockMusicPlayer(state: .paused), clock: clock)
        let older = clock.now
        await arbiter.takeBackPauseMark(older)
        clock.advance(by: -60) // the clock set back
        let newer = clock.now.addingTimeInterval(-1)
        await arbiter.takeBackPauseMark(newer)
        #expect(await arbiter.pauseFloorTakenBack == newer)
    }

    @Test("a pause as the output went away taken back by a failed press, the Mac's clock then set back past it, the music starting while an app plays: that floor, after now, is dropped, never counting again once the clock passes it (R19-3 of the F2 fix's round 19)")
    func floorTakenBackAfterNowDropped() async {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock()
        await player.setVolumeLevel(60)
        let arbiter = raceArbiter(player, clock: clock)
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await arbiter.takeBackPauseMark(clock.now)
        clock.advance(by: -60) // the clock set back
        await player.overrideState(.playing) // it starts by itself
        await arbiter.handlePlayerStateChange(.playing)
        await arbiter.waitForPause()
        #expect(await arbiter.pauseFloorTakenBack == nil)
        #expect(await arbiter.pausedByUs) // paused for the app
    }

    @Test("a pause as the output went away taken back by a failed press, the Mac's clock then set back, apps starting anew, the clock passing that pause's time again, the user starting the music: their click, after the apps started, isn't left out for that older floor, theirs, left playing (R20-1 of the F2 fix's round 20)")
    func floorTakenBackGoesWithNewApps() async {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), inputAt = Locked<Date?>(nil)
        await player.setVolumeLevel(60)
        let arbiter = raceArbiter(player, clock: clock, inputAt: inputAt)
        let floor = clock.now
        await arbiter.takeBackPauseMark(floor)
        clock.advance(by: -60) // the clock set back
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        clock.advance(by: 60.5) // past that floor again
        inputAt.value = floor.addingTimeInterval(-0.5) // the user's click
        await player.overrideState(.playing)
        await arbiter.handlePlayerStateChange(.playing)
        await arbiter.waitForPause()
        #expect(await player.pauseCallCount == 0)
        #expect(await arbiter.pause.leftToUser)
    }

    @Test("a start heard while AutoHush's pause at once as the output went away waits its turn, the user's click just before it, the Mac's clock set back a minute during that press (a time sync), which answers nothing: the start is judged by the input up to now, the user's, left playing (R8-2 of the F2 fix's round 18)")
    func startNotedJudgedThoughClockSetBackDuringPress() async {
        let player = MockMusicPlayer(state: .playing), clock = ManualClock(), inputAt = Locked<Date?>(nil)
        let presses = OutputGonePresses(), gate = Gate()
        let (arbiter, other, pressing) = await startedWhilePressWaits(player, clock: clock, inputAt: inputAt,
                                                                      presses: presses, gate: gate)
        let pauses = await player.pauseCallCount
        clock.advance(by: 1)
        inputAt.value = clock.now // the user's click
        clock.advance(by: 0.2)
        await arbiter.handlePlayerHeard() // noted, left to that press
        await player.setBeforeStateAnswer { // that press's read
            await player.setBeforeStateAnswer(nil)
            clock.advance(by: -60) // the clock set back
            inputAt.value = inputAt.value?.addingTimeInterval(-60) // macOS keeps how long ago it was
            await player.setUnansweredStateQueries(1)
        }
        await gate.open()
        await other.value
        await pressing.value
        await arbiter.waitForPause()
        #expect(await player.pauseCallCount == pauses)
        #expect(await arbiter.pause.leftToUser)
    }

    @Test("paused as the output went away, an app playing since, the music starting by itself, its \"Playing\" read as the output goes away again, that press waiting for another monitoring's, then refused: the start, left to it, is paused once it fails, not let play over the app (R6-3 of the F2 fix's round 6, R7-1 of round 7)")
    func startReportedAsPressBeginsDuringItsReadRechecked() async {
        let player = MockMusicPlayer(state: .playing), presses = OutputGonePresses(), gate = Gate()
        await player.setVolumeLevel(60)
        let arbiter = raceArbiter(player, presses: presses)
        await arbiter.handleOutputDisconnected()
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        #expect(await player.pauseCallCount == 1) // that pause only
        await player.overrideState(.playing) // it starts by itself
        let other = await otherMonitoringsPress(player, presses: presses, gate: gate)
        let asked = await presses.asked
        let pressing = Locked<Task<Void, Never>?>(nil)
        await player.setBeforeStateAnswer { // the report's read: the output goes away again meanwhile
            await player.setBeforeStateAnswer(nil)
            pressing.value = Task { await arbiter.handleOutputDisconnected() }
            await TestWait.until { await presses.asked == asked + 1 } // its press waits its turn
        }
        await arbiter.handlePlayerStateChange(.playing)
        #expect(await player.pauseCallCount == 1) // left to that press
        let pressed = Locked(0)
        await player.setFailPause(StubError.failed) // that press refused
        await player.setBeforePause {
            pressed.value += 1
            if pressed.value > 1 { await player.setFailPause(nil) } // the app's pause takes
        }
        await gate.open()
        await other.value
        await pressing.value?.value
        await arbiter.waitForPause()
        await arbiter.waitUntilIdle()
        #expect(pressed.value == 2)
        #expect(await arbiter.pausedByUs)
    }

    @Test("muted in place of a pause while an app plays, a read of the player begun before the output goes away and answered playing after its real pause took there: that read, maybe from before the pause, doesn't end its mark (R6-1 of the F2 fix's round 6, D4 of the race fixes' review)")
    func readAcrossTakenRealPauseKeepsItsMark() async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), gate = Gate(), entered = Locked(false)
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        let arbiter = await mutedForAnotherApp(player, clock: clock, mute: mute, published: published,
                                               configuration: configuration, scheduler: scheduler)
        let pauses = await player.pauseCallCount
        await player.setBeforeStateAnswer { // a read begun before (a read again, a look), slow
            await player.setBeforeStateAnswer(nil)
            entered.value = true
            await gate.wait()
            await player.overrideState(.playing) // as it was when read
        }
        let reading = Task { _ = await arbiter.livePlayerState() }
        await TestWait.until { entered.value }
        await arbiter.handleOutputDisconnected()
        await arbiter.waitUntilIdle()
        #expect(await player.pauseCallCount == pauses + 1) // its real pause, taken
        #expect(await arbiter.pausedAsOutputWentAt != nil)
        await gate.open()
        await reading.value
        await player.overrideState(.paused)
        #expect(await arbiter.pausedAsOutputWentAt != nil) // still AutoHush's pause as the output went
    }

    @Test("AutoHush's pause at once as the output went away, its stale \"Playing\" unchecked (its read again waiting), the user playing the music unreported, the output going away again, pausing it again: that new pause, marked over the first with no read between, is read again on its own (RA-2 of the F2 fix's round 10)")
    func newMarkOverOldReadAgainOnItsOwn() async {
        let player = MockMusicPlayer(state: .playing), scheduler = ManualDebounceScheduler()
        let arbiter = raceArbiter(player, scheduler: scheduler)
        await arbiter.handleOutputDisconnected()
        await player.setUnansweredStateQueries(1)
        await arbiter.handlePlayerStateChange(.playing) // stale, unchecked
        #expect(readsAgainScheduled(scheduler) == 1)
        await player.overrideState(.playing) // the user plays it, unreported
        await arbiter.handleOutputDisconnected() // read playing in its turn: paused again, a new mark
        #expect(await player.pauseCallCount == 2)
        await player.setUnansweredStateQueries(1)
        await arbiter.handlePlayerStateChange(.playing) // stale again, unchecked
        #expect(readsAgainScheduled(scheduler) == 2) // its own
    }
}
