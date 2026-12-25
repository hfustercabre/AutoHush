import Foundation
import Testing
@testable import AutoHushKit
import AutoHushTestSupport

extension PlaybackArbiterTests {
    // MARK: - A muted player with one Play/Pause control, pressed by two at once

    /// What presses the real pause of a player muted in place of it, as the
    /// watch's look presses it quietly.
    enum PressedToo: String, CaseIterable, CustomTestStringConvertible {
        case sleep, antiDot, outputGone, pauseKept

        var testDescription: String { rawValue }
    }

    /// Runs `body` in the next press of the player's pause, once it read the
    /// player and before it presses it.
    private func inNextPress(of player: MockMusicPlayer, _ body: @escaping @Sendable () async -> Void) async {
        await player.setBeforePause {
            await player.setBeforePause(nil)
            await body()
        }
    }

    /// Waits until the player was asked for its `count`th pause, or that one
    /// waits its turn, then a moment more, for one that wouldn't wait.
    private func waitForPress(_ count: Int, of player: MockMusicPlayer, _ presses: OutputGonePresses, asked: Int) async {
        await TestWait.until {
            if await presses.asked == asked { return true }
            return await player.pauseCallCount == count
        }
        try? await Task.sleep(for: .milliseconds(50))
    }

    @Test("muted, its pause pressed quietly by a look, and by what comes during that press (the Mac going to sleep, AntiDot mode turned on, the output going away, its pause kept as the apps stop): the second waits for the first, so a player with one Play/Pause control is paused, not toggled twice and playing on",
          arguments: PressedToo.allCases)
    func pressedDuringQuietPress(_ by: PressedToo) async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler()
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        configuration.resumesPlayback = by != .pauseKept
        let arbiter = await mutedForAnotherApp(player, clock: clock, mute: mute, published: published,
                                               configuration: configuration, scheduler: scheduler)
        await player.setPausesByToggle(true)
        let presses = arbiter.outputGonePresses, other = Locked<Task<Void, Never>?>(nil)
        await inNextPress(of: player) {
            other.value = Task {
                switch by {
                case .sleep: await arbiter.setAsleep(true)
                case .antiDot: await arbiter.setTapsAllowed(false)
                case .outputGone: await arbiter.handleOutputDisconnected()
                case .pauseKept: await arbiter.sourceChanged("org.example.viewer", playing: false)
                }
            }
            await self.waitForPress(3, of: player, presses, asked: 2)
        }
        await nextLook(scheduler, arbiter, clock: clock) // still heard: its pause pressed
        await other.value?.value
        await arbiter.waitUntilIdle()
        #expect(await player.quietPauses == 1)
        #expect(await player.pauseCallCount == 3) // the app's, the look's, the other's
        #expect(await player.state == .paused)
        if by == .sleep {
            #expect(await !arbiter.pausedByUs)
            await arbiter.setAsleep(false)
            await arbiter.waitUntilIdle()
            #expect(await player.state == .paused)
            #expect(await player.playCallCount == 0)
        }
    }

    @Test("muted, a look begun before the Mac goes to sleep finding it still heard as the sleep presses its real pause: not pressed after it, so the player wakes paused")
    func quietPressDueDuringSleepsPress() async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let hearing = Hearing(.heard), scheduler = ManualDebounceScheduler()
        let arbiter = await mutedForAnotherApp(player, clock: clock, hearing: hearing, mute: mute, published: published,
                                               scheduler: scheduler)
        await player.setPausesByToggle(true)
        let presses = arbiter.outputGonePresses, sleep = Locked<Task<Void, Never>?>(nil)
        let pressed = Gate()
        await inNextPress(of: player) { // the sleep's
            await pressed.open()
            await self.waitForPress(3, of: player, presses, asked: 2)
        }
        hearing.beforeAnswer = {
            hearing.beforeAnswer = nil
            sleep.value = Task { await arbiter.setAsleep(true) }
            await pressed.wait()
        }
        await nextLook(scheduler, arbiter, clock: clock)
        await sleep.value?.value
        await arbiter.waitUntilIdle()
        #expect(await player.quietPauses == 0)
        #expect(await player.pauseCallCount == 2) // the app's, the sleep's
        #expect(await player.state == .paused)
        #expect(await !arbiter.pausedByUs)
        #expect(mute.unmuteCount == 1)
        await arbiter.setAsleep(false)
        await arbiter.waitUntilIdle()
        #expect(await player.state == .paused)
    }

    @Test("muted, its real pause pressed as its pause is kept (Resume playback off), the Mac going to sleep during that press: the sleep's waits for it, and the player wakes paused")
    func sleepDuringKeptPausesPress() async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler()
        var configuration = AppConfiguration.testing
        configuration.resumesPlayback = false
        let arbiter = await mutedForAnotherApp(player, clock: clock, mute: mute, published: published,
                                               configuration: configuration, scheduler: scheduler)
        await player.setPausesByToggle(true)
        let presses = arbiter.outputGonePresses, sleep = Locked<Task<Void, Never>?>(nil)
        await inNextPress(of: player) {
            sleep.value = Task { await arbiter.setAsleep(true) }
            await self.waitForPress(3, of: player, presses, asked: 2)
        }
        await arbiter.sourceChanged("org.example.viewer", playing: false) // its resume keeps the pause instead
        await arbiter.waitUntilIdle()
        await sleep.value?.value
        #expect(await player.state == .paused)
        #expect(await !arbiter.pausedByUs)
        #expect(mute.unmuteCount == 1)
        await arbiter.setAsleep(false)
        await arbiter.waitUntilIdle()
        #expect(await player.state == .paused)
        #expect(await player.playCallCount == 0)
    }

    // MARK: - No longer due in its turn

    /// What comes while a press of a muted player's pause waits for another
    /// monitoring's press of that player.
    enum WhileWaiting: String, CaseIterable, CustomTestStringConvertible {
        case unmute, unmuteThenNextApp, shutdown, sleep, outputGone

        var testDescription: String { rawValue }
    }

    @Test("muted, a look's quiet press waiting for another monitoring's press of the player: not pressed once its pause is over (the menu's Unmute), another app's stands, AutoHush stops, the Mac sleeps or the output goes away, whose own press decides",
          arguments: WhileWaiting.allCases)
    func quietPressNoLongerDue(_ meanwhile: WhileWaiting) async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), gate = Gate()
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        let arbiter = await mutedForAnotherApp(player, clock: clock, mute: mute, published: published,
                                               configuration: configuration, scheduler: scheduler)
        let presses = arbiter.outputGonePresses
        let other = Task { await presses.run(player.bundleID) { await gate.wait() } }
        await TestWait.until { await presses.asked == 1 }
        let look = Task { await nextLook(scheduler, arbiter, clock: clock) }
        await TestWait.until { await presses.asked == 2 }
        var ends: Task<Void, Never>?
        switch meanwhile {
        case .unmute: await arbiter.unmuteInstead()
        case .unmuteThenNextApp:
            await arbiter.unmuteInstead()
            await arbiter.sourceChanged("com.example.streamer", playing: true)
            #expect(await arbiter.pausedByUs)
        case .shutdown: await arbiter.shutdown()
        case .sleep: ends = Task { await arbiter.setAsleep(true) }
        case .outputGone: ends = Task { await arbiter.handleOutputDisconnected() }
        }
        if ends != nil { await TestWait.until { await presses.asked == 3 } }
        await gate.open()
        await other.value
        await ends?.value
        await look.value
        await arbiter.waitUntilIdle()
        #expect(await player.quietPauses == 0)
        let plays = meanwhile == .unmute || meanwhile == .shutdown
        #expect(await player.state == (plays ? .playing : .paused))
    }

    @Test("muted, its real pause as its pause is kept (Resume playback off) waiting for another monitoring's press of the player: not pressed once the menu's Unmute ended the mute, or AutoHush stops",
          arguments: [WhileWaiting.unmute, .shutdown])
    func keptPressNoLongerDue(_ meanwhile: WhileWaiting) async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), gate = Gate()
        var configuration = AppConfiguration.testing
        configuration.resumesPlayback = false
        let arbiter = await mutedForAnotherApp(player, clock: clock, mute: mute, published: published,
                                               configuration: configuration, scheduler: scheduler)
        let presses = arbiter.outputGonePresses
        let other = Task { await presses.run(player.bundleID) { await gate.wait() } }
        await TestWait.until { await presses.asked == 1 }
        await arbiter.handleSourceChange(sourceID: "org.example.viewer", isPlaying: false)
        await TestWait.until { await presses.asked == 2 }
        if meanwhile == .unmute { await arbiter.unmuteInstead() } else { await arbiter.shutdown() }
        await gate.open()
        await other.value
        await arbiter.waitUntilIdle()
        #expect(await player.pauseCallCount == 1) // the app's
        #expect(await player.state == .playing)
        #expect(mute.unmuteCount == 1)
        #expect(await !arbiter.pausedByUs || meanwhile == .shutdown)
    }

    /// How a quiet press that waited its turn goes.
    enum LatePress: CaseIterable { case taken, refused, pauseEnds }

    @Test("muted, a look's quiet press that waited its turn: timed from when it was pressed, so the next look listens from then, or, refused, tries again a retry's wait after it; its pause ending during it, it's played again however long it waited",
          arguments: LatePress.allCases)
    func quietPressTimedFromItsTurn(_ late: LatePress) async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), gate = Gate()
        let arbiter = await mutedForAnotherApp(player, clock: clock, mute: mute, published: published, scheduler: scheduler)
        let presses = arbiter.outputGonePresses
        let other = Task { await presses.run(player.bundleID) { await gate.wait() } }
        await TestWait.until { await presses.asked == 1 }
        let look = Task { await nextLook(scheduler, arbiter, clock: clock) }
        await TestWait.until { await presses.asked == 2 }
        clock.advance(by: PlaybackArbiter.latePressWindow + 1)
        let pressed = clock.now
        if late == .refused { await player.setFailPause(MusicPlayerError.playerCommandFailed(.pressFailed)) }
        if late == .pauseEnds {
            await inNextPress(of: player) {
                await arbiter.handleSourceChange(sourceID: "org.example.viewer", isPlaying: false, heardSince: nil)
                await TestWait.until { await !arbiter.pausedByUs }
            }
        }
        await gate.open()
        await other.value
        await look.value
        await arbiter.waitForResume()
        await arbiter.waitUntilIdle()
        #expect(await player.quietPauses == 1)
        #expect(await player.state == (late == .taken ? .paused : .playing))
        #expect(await arbiter.mute.pausePressed == (late == .taken ? pressed : nil))
        #expect(await arbiter.mute.pauseFailures?.last == (late == .refused ? pressed : nil))
    }

    @Test("muted, AntiDot mode's real pause under way as the apps stop, its pause kept (Resume playback off): the kept pause's press waits, finds it paused and unmuted, and that pause ends, not held for good")
    func keptPauseAfterAntiDotsPress() async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler()
        var configuration = AppConfiguration.testing
        configuration.resumesPlayback = false
        let arbiter = await mutedForAnotherApp(player, clock: clock, mute: mute, published: published,
                                               configuration: configuration, scheduler: scheduler)
        await player.setPausesByToggle(true)
        let presses = arbiter.outputGonePresses
        await inNextPress(of: player) {
            await arbiter.handleSourceChange(sourceID: "org.example.viewer", isPlaying: false)
            await TestWait.until { await presses.asked == 2 }
        }
        await arbiter.setTapsAllowed(false)
        await arbiter.waitUntilIdle()
        #expect(await player.state == .paused)
        #expect(await !arbiter.pausedByUs)
        #expect(mute.unmuteCount == 1)
        #expect(published.state == .musicIdle)
    }

    @Test("muted, its real pause pressed as its pause is kept (Resume playback off) and refused, the Mac going to sleep during that press, its own refused too: it stays muted, the music not waking out loud")
    func sleepAfterKeptPausesRefusedPress() async {
        let player = MockMusicPlayer(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        let scheduler = ManualDebounceScheduler(), sleep = Locked<Task<Void, Never>?>(nil)
        var configuration = AppConfiguration.testing
        configuration.resumesPlayback = false
        let arbiter = await mutedForAnotherApp(player, clock: clock, mute: mute, published: published,
                                               configuration: configuration, scheduler: scheduler)
        await player.setFailPause(MusicPlayerError.playerCommandFailed(.pressFailed))
        let presses = arbiter.outputGonePresses
        await inNextPress(of: player) {
            sleep.value = Task { await arbiter.setAsleep(true) }
            await self.waitForPress(3, of: player, presses, asked: 2)
            await player.setBeforePause { await TestWait.until { await arbiter.mute.outlastsApps } } // the kept pause's refusal told
        }
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await arbiter.waitUntilIdle()
        await sleep.value?.value
        #expect(await player.pauseCallCount == 3) // the app's, the kept pause's, the sleep's
        #expect(await arbiter.keptMuteStands)
        #expect(mute.unmuteCount == 0)
    }
}
