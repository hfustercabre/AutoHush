import Foundation
import Testing
@testable import AutoHushKit
import AutoHushTestSupport

extension PlaybackArbiterTests {
    // MARK: - The player the user's while other apps play, as the app is told

    @Test("played by the user over an app, the player is told as theirs, once, until another app starts or none plays, also when the last one stops while the Mac sleeps (G-2 of 12-23)",
          arguments: ["another app", "none", "none, asleep"])
    func leftToUserTold(until end: String) async {
        let player = MockMusicPlayer(state: .paused), told = Locked<[Bool]>([])
        let arbiter = PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: ManualDebounceScheduler(),
                                      onStatusUpdate: { if case .leftToUser(let left) = $0 { told.append(left) } })
        await arbiter.refreshPlaybackState()
        await arbiter.sourceChanged("org.example.viewer", playing: true) // a game
        #expect(told.value.isEmpty)
        await player.setState(.playing)
        await arbiter.handlePlayerStateChange(.playing) // the user plays music over it
        await arbiter.waitUntilIdle()
        #expect(await player.pauseCallCount == 0)
        #expect(told.value == [true])
        switch end {
        case "another app": await arbiter.sourceChanged("com.example.streamer", playing: true)
        case "none": await arbiter.sourceChanged("org.example.viewer", playing: false)
        default:
            await arbiter.setAsleep(true)
            await arbiter.sourceChanged("org.example.viewer", playing: false)
        }
        #expect(told.value == [true, false])
    }

    @Test("unmuted from the card while an app plays, the player is told as the user's until it stops (G-2 of 12-23)")
    func unmutedToldLeftToUser() async {
        let player = MockMusicPlayer(failPauseWith: MusicPlayerError.playerCommandFailed(.pressFailed)), told = Locked<[Bool]>([])
        let arbiter = PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: ManualDebounceScheduler(),
                                      onStatusUpdate: { if case .leftToUser(let left) = $0 { told.append(left) } },
                                      playerMute: FakePlayerMute())
        await arbiter.sourceChanged("org.example.viewer", playing: true) // it refuses its pause: muted
        #expect(await arbiter.mutedInstead)
        await arbiter.unmuteInstead()
        #expect(told.value == [true])
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        #expect(told.value == [true, false])
    }
}
