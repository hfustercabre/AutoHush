import Foundation
import Testing
@testable import AutoHushKit
import AutoHushTestSupport

extension PlaybackArbiterTests {
    // MARK: - The output going away while the Mac sleeps

    private func arbiterBesideOutput(_ player: MockMusicPlayer, on: Bool = true, isBack: Bool = false) -> PlaybackArbiter {
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = on
        return PlaybackArbiter(player: player, configuration: configuration, debounceScheduler: ManualDebounceScheduler(),
                               fadeSleep: { _ in }, goneOutputIsBack: { isBack })
    }

    @Test("an output that goes away while the Mac sleeps presses nothing then; as it wakes, a player that plays on is paused at once, once, unless that output is back by then, or Pause on disconnect is off (G-1 of 12-23)",
          arguments: [(true, false), (true, true), (false, false)])
    func outputGoneAsleepPausedOnWaking(on: Bool, isBack: Bool) async {
        let player = MockMusicPlayer(state: .playing)
        let arbiter = arbiterBesideOutput(player, on: on, isBack: isBack)
        await arbiter.setAsleep(true)
        await arbiter.handleOutputDisconnected()
        #expect(await player.pauseCallCount == 0) // it can't be pressed while the Mac sleeps
        await arbiter.setAsleep(false)
        await arbiter.waitUntilIdle()
        let pauses = on && !isBack ? 1 : 0
        #expect(await player.pauseCallCount == pauses)

        // Played again on the next output: a later sleep has nothing to pause for.
        await player.setState(.playing)
        await arbiter.setAsleep(true)
        await arbiter.setAsleep(false)
        await arbiter.waitUntilIdle()
        #expect(await player.pauseCallCount == pauses)
    }

    @Test("paused on waking as the output went away in the sleep, an app playing too: it stays paused once that app stops, the user's (G-1 of 12-23)")
    func outputGoneAsleepBesideAppStaysPaused() async {
        let player = MockMusicPlayer(state: .playing)
        let arbiter = arbiterBesideOutput(player)
        await arbiter.setAsleep(true)
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await arbiter.handleOutputDisconnected()
        await arbiter.setAsleep(false)
        await arbiter.waitUntilIdle()
        #expect(await player.state == .paused)
        #expect(await player.pauseCallCount == 1)
        #expect(await !arbiter.pausedByUs)
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await arbiter.waitUntilIdle()
        #expect(await player.playCallCount == 0)
    }
}
