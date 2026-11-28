import Foundation
import Testing
@testable import AutoHushApp
@testable import AutoHushKit
import AutoHushTestSupport

@MainActor
@Suite("PlayerSession: a player no longer chosen", .waitsTimeLimit)
struct PlayerSessionReleaseTests {
    /// A player that turns something on in its app to be controlled (an
    /// added app's page switch, a mute), counting the times it's turned back off.
    private let added = MockMusicPlayer(bundleID: "com.example.added", name: "Added", canFade: false, releasesOnQuit: true)
    private let other = MockMusicPlayer(bundleID: "com.example.other", name: "Other")
    private let monitorings = FakeMonitorings()

    /// A session with the added app chosen, not started yet.
    private func makeSession() -> PlayerSession {
        PlayerSession(
            player: added,
            players: MusicPlayerCatalog(players: [added, other]),
            preferences: Preferences(store: InMemoryPreferenceStore()),
            settings: MonitoringSettings(autoPause: true, ignored: [], timings: TimingSettings(), detection: .audioLevels),
            makeMonitoring: monitorings.make,
            locateApp: { URL(fileURLWithPath: "/Applications/\($0).app") }
        )
    }

    private func session() async -> PlayerSession {
        let session = makeSession()
        session.launch()
        await TestWait.until { session.state.health == .ready }
        return session
    }

    @Test("what it turned on in its app goes back off once another is chosen, and as AutoHush quits, monitored or not")
    func released() async {
        let session = await session()
        session.choose(other)
        await TestWait.until { await added.releases == 1 }
        // Chosen again, then another: once more.
        session.choose(added)
        session.choose(other)
        await TestWait.until { await added.releases == 2 }

        // Chosen again and monitored, then AutoHush quits.
        session.choose(added)
        await TestWait.until { session.state.health == .ready }
        await session.quit()?.value
        #expect(await added.releases == 3)

        // Quitting before it was ever monitored.
        let quitting = makeSession().quit()
        #expect(quitting != nil)
        await quitting?.value
        #expect(await added.releases == 4)
    }

    @Test("with its pause held, only once that pause is over")
    func releasedAfterItsPause() async {
        let session = await session()
        monitorings.made[0].send(.playback(.pausedByMonitor))
        session.choose(other)
        await TestWait.until { session.isHoldingPause }
        #expect(await added.releases == 0)
        monitorings.made[0].send(.playback(.musicPlaying))
        monitorings.made[0].send(.holdsPause(false))
        await TestWait.until { await added.releases == 1 }
    }

    @Test("held paused by the AutoHush before this one, handed over: once that pause is over, or as AutoHush quits")
    func handedOverHeldReleased() async {
        let preferences = Preferences(store: InMemoryPreferenceStore())
        func handedOver() -> PlayerSession {
            preferences.pauseHandover = PauseHandover(at: Date().addingTimeInterval(-5), player: nil,
                                                      holdsChosen: false, held: [added.bundleID])
            return PlayerSession(
                player: other,
                players: MusicPlayerCatalog(players: [added, other]),
                preferences: preferences,
                settings: MonitoringSettings(autoPause: true, ignored: [], timings: TimingSettings(), detection: .audioLevels),
                makeMonitoring: monitorings.make,
                locateApp: { URL(fileURLWithPath: "/Applications/\($0).app") }
            )
        }
        monitorings.findPauses = true
        let session = handedOver()
        session.launch()
        await TestWait.until { session.state.health == .ready && session.isHoldingPause }
        let held = monitorings.of(added.bundleID)[0]
        // As the arbiter tells it (G-1 of 11-27): found paused, taken over
        // with no app counted yet (shown idle), then resumed.
        held.send(.playback(.musicIdle))
        held.send(.holdsPause(false))
        held.send(.playback(.musicIdle))
        held.send(.holdsPause(true))
        held.send(.playback(.musicPlaying))
        held.send(.holdsPause(false))
        await TestWait.until { await added.releases == 1 }

        let quitting = handedOver()
        quitting.launch()
        await TestWait.until { quitting.state.health == .ready && quitting.isHoldingPause }
        await quitting.quit()?.value
        #expect(await added.releases == 2)
    }

    @Test("chosen again while its pause is held, it keeps what it turned on, and quitting turns it off once")
    func chosenAgainWhilePauseHeld() async {
        let session = await session()
        monitorings.made[0].send(.playback(.pausedByMonitor))
        session.choose(other)
        await TestWait.until { session.isHoldingPause && session.state.health == .ready && monitorings.made.count == 2 }
        session.choose(added) // its held pause taken back
        await TestWait.until { session.state.health == .ready && monitorings.made.count == 3 }
        #expect(await added.releases == 0)
        await session.quit()?.value
        #expect(await added.releases == 1)
    }
}
