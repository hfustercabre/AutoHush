import Foundation
import Testing
@testable import AutoHushKit
import AutoHushTestSupport

extension PlaybackArbiterTests {
    // MARK: - A player that doesn't answer as an app starts (P-1 of 1.4.20's review)

    @Test("a player that doesn't answer as an app starts is asked again a second apart, three times at most: paused once it says it plays",
          arguments: 1...5)
    func unansweredPauseTriedAgain(_ unanswered: Int) async {
        let player = MockMusicPlayer(), scheduler = ManualDebounceScheduler()
        let arbiter = unmeasured(player, clock: ManualClock(), scheduler: scheduler, input: Locked(false))
        await player.setUnansweredStateQueries(unanswered)
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        let tries = min(unanswered, PlaybackArbiter.pauseRetries)
        for tried in 1...tries {
            #expect(await player.pauseCallCount == 0)
            #expect(scheduler.scheduledDelays.count == tried)
            #expect(scheduler.scheduledDelays.last == PlaybackArbiter.silentRecheckInterval)
            await scheduler.completeNext()
            await arbiter.waitUntilIdle()
        }
        let paused = unanswered <= PlaybackArbiter.pauseRetries
        #expect(await player.pauseCallCount == (paused ? 1 : 0))
        #expect(await arbiter.pausedByUs == paused)
        #expect(scheduler.scheduledDelays.count == tries) // given up after the third
    }

    @Test("a player that doesn't answer isn't paused by the next try once the apps stop, Auto-Pause is off, or the Mac sleeps",
          arguments: ["apps", "autoPause", "sleep"])
    func unansweredPauseCalledOff(_ by: String) async {
        let player = MockMusicPlayer(), scheduler = ManualDebounceScheduler()
        let arbiter = unmeasured(player, clock: ManualClock(), scheduler: scheduler, input: Locked(false))
        await player.setUnansweredStateQueries(1)
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        switch by {
        case "apps": await arbiter.sourceChanged("org.example.viewer", playing: false)
        case "autoPause": await arbiter.setAutoPauseEnabled(false)
        default: await arbiter.setAsleep(true)
        }
        await scheduler.completeNext()
        await arbiter.waitUntilIdle()
        #expect(await player.pauseCallCount == 0)
        #expect(await !arbiter.pausedByUs)
    }

    /// When the user starts the player, not playing as the app starts.
    enum UserStarts: String, CaseIterable, CustomTestStringConvertible {
        /// Between the tries, or in the first one's read, told or not; or
        /// in it, the player never having answered before.
        case betweenTries, duringRead, duringReadUntold, duringFirstReadEver
        var testDescription: String { rawValue }
    }

    /// An arbiter of `player` with nothing measured, told `input`.
    private func unmeasured(_ player: MockMusicPlayer, clock: ManualClock, scheduler: ManualDebounceScheduler,
                            input: Locked<Bool>) -> PlaybackArbiter {
        PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: scheduler, clock: { clock.now },
                        hearsPlayer: { _ in .unknown }, inputToPlayer: { _ in input.value })
    }

    @Test("started by the user before a next try, also while the player was being read, it's left playing; started by itself, it's paused",
          arguments: UserStarts.allCases, [true, false])
    func unansweredPauseLeftToUser(_ starts: UserStarts, byUser: Bool) async {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), scheduler = ManualDebounceScheduler(), input = Locked(false)
        let arbiter = unmeasured(player, clock: clock, scheduler: scheduler, input: input)
        if starts != .duringFirstReadEver { await arbiter.handlePlayerStateChange(.paused) }
        await player.setUnansweredStateQueries(1)
        let start: @Sendable () async -> Void = {
            input.value = byUser
            clock.advance(by: 1)
            await player.setState(.playing)
            if starts != .duringReadUntold { await arbiter.handlePlayerStateChange(.playing) }
        }
        if starts != .betweenTries {
            await player.setBeforeStateAnswer {
                await player.setBeforeStateAnswer(nil)
                await start()
            }
        }
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        #expect(scheduler.scheduledDelays.count == 1)
        if starts == .betweenTries { await start() }
        await scheduler.completeNext()
        await arbiter.waitUntilIdle()
        #expect(await player.pauseCallCount == (byUser ? 0 : 1))
        #expect(await arbiter.pause.leftToUser == byUser)
        #expect(await arbiter.pausedByUs == !byUser)
    }

    @Test("playing as the app starts, or judged as started by itself over it, then paused and played again by the user before the next try's answer: left playing (R2-1, R3-1 of the fixes' diff review)",
          arguments: [false, true])
    func unansweredPauseUserPausedAndPlayed(startedByItself: Bool) async {
        let player = MockMusicPlayer(), clock = ManualClock(), scheduler = ManualDebounceScheduler(), input = Locked(false)
        let arbiter = unmeasured(player, clock: clock, scheduler: scheduler, input: input)
        if startedByItself {
            await player.setState(.paused)
            await arbiter.handlePlayerStateChange(.paused)
            await arbiter.sourceChanged("org.example.viewer", playing: true)
            await player.setUnansweredStateQueries(1)
            await reportsPlaying(player, arbiter, clock: clock)
            await arbiter.waitUntilIdle()
        } else {
            await arbiter.handlePlayerStateChange(.playing)
            await player.setUnansweredStateQueries(1)
            await arbiter.sourceChanged("org.example.viewer", playing: true)
        }
        #expect(scheduler.scheduledDelays.count == 1)
        await player.setState(.paused)
        await arbiter.handlePlayerStateChange(.paused)
        await player.setBeforeStateAnswer {
            await player.setBeforeStateAnswer(nil)
            input.value = true
            await player.setState(.playing)
            await arbiter.handlePlayerStateChange(.playing)
        }
        clock.advance(by: 1)
        await scheduler.completeNext()
        await arbiter.waitUntilIdle()
        #expect(await player.pauseCallCount == 0)
        #expect(await arbiter.pause.leftToUser)
    }

    @Test("heard starting by itself, then not answering: paused at the next try, unless the user pressed something in it since",
          arguments: [true, false])
    func unansweredPauseOfJudgedStart(clicked: Bool) async {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), scheduler = ManualDebounceScheduler(), input = Locked(false)
        let arbiter = unmeasured(player, clock: clock, scheduler: scheduler, input: input)
        await arbiter.handlePlayerStateChange(.paused)
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        #expect(scheduler.scheduledDelays.isEmpty) // paused already: nothing to try again
        clock.advance(by: 10)
        await player.setState(.playing)
        await player.setUnansweredStateQueries(1)
        await arbiter.handlePlayerHeard()
        await arbiter.waitUntilIdle()
        #expect(scheduler.scheduledDelays.count == 1)
        input.value = clicked
        clock.advance(by: 1)
        await scheduler.completeNext()
        await arbiter.waitUntilIdle()
        #expect(await player.pauseCallCount == (clicked ? 0 : 1))
        #expect(await arbiter.pausedByUs == !clicked)
    }

    @Test("the user pressing something in it as a next try reads it, the player heard from then on but still not answering, or saying it's paused: not muted (R4-1 of the fixes' diff review)",
          arguments: [PlayerState.unknown, .paused])
    func unansweredPauseNotMutedOverUsersStart(_ says: PlayerState) async {
        let player = MockMusicPlayer(state: .paused), clock = ManualClock(), scheduler = ManualDebounceScheduler()
        let input = Locked(false), hearing = Hearing(.silent), mute = FakePlayerMute()
        let arbiter = PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: scheduler, clock: { clock.now },
                                      hearsPlayer: { await hearing.answer(since: $0) }, inputToPlayer: { _ in input.value }, playerMute: mute)
        await arbiter.handlePlayerStateChange(.paused)
        await player.setUnansweredStateQueries(says == .unknown ? 100 : 1)
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        #expect(scheduler.scheduledDelays.count == 1)
        await player.setBeforeStateAnswer {
            await player.setBeforeStateAnswer(nil)
            input.value = true
            hearing.now = .heard
        }
        for _ in 0..<5 where await arbiter.pendingPauseTask != nil {
            clock.advance(by: 1)
            await scheduler.completeNext()
            await arbiter.waitUntilIdle()
        }
        #expect(scheduler.scheduledDelays.count == 1)
        #expect(mute.muteCount == 0)
        #expect(await player.pauseCallCount == 0)
        #expect(await !arbiter.pausedByUs)
        #expect(await arbiter.pause.leftToUser == (says == .unknown)) // paused, a start by itself is still paused
    }

    @Test("paused by the user before the next try, just as the app started, it isn't taken for that app's pause: never resumed")
    func unansweredPauseNotTakenOver() async {
        let player = MockMusicPlayer(), clock = ManualClock(), scheduler = ManualDebounceScheduler()
        let arbiter = unmeasured(player, clock: clock, scheduler: scheduler, input: Locked(false))
        await arbiter.handlePlayerStateChange(.playing)
        await player.setUnansweredStateQueries(1)
        await arbiter.handleSourceChange(sourceID: "org.example.viewer", isPlaying: true, heardSince: clock.now)
        await arbiter.waitUntilIdle()
        clock.advance(by: 0.5)
        await player.setState(.paused)
        await arbiter.handlePlayerStateChange(.paused)
        clock.advance(by: 0.5)
        await scheduler.completeNext()
        await arbiter.waitUntilIdle()
        #expect(await !arbiter.pausedByUs)
        #expect(await player.state == .paused)
    }

    @Test("heard on and off while it doesn't answer, its three tries still run out (a look that hears it isn't one): then it's left")
    func unansweredPauseTriesNotRenewed() async {
        let player = MockMusicPlayer(), clock = ManualClock(), scheduler = ManualDebounceScheduler(), heard = Locked(false)
        let arbiter = PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: scheduler, clock: { clock.now },
                                      hearsPlayer: { since in
                                          guard since == nil else { return .silent }
                                          return heard.withLock { $0.toggle(); return $0 } ? .heard : .silent
                                      }, inputToPlayer: { _ in false }, playerMute: FakePlayerMute())
        await player.setUnansweredStateQueries(100)
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        for _ in 0..<20 where await arbiter.pendingPauseTask != nil {
            clock.advance(by: 1)
            await scheduler.completeNext()
            await arbiter.waitUntilIdle()
        }
        #expect(await arbiter.pendingPauseTask == nil)
        #expect(scheduler.scheduledDelays.count == 5) // heard twice, not heard three times
        #expect(await player.pauseCallCount == 0)
        #expect(await !arbiter.pausedByUs)
    }
}
