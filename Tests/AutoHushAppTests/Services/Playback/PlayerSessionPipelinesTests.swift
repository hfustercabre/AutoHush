import Foundation
import Testing
@testable import AutoHushApp
@testable import AutoHushKit
import AutoHushTestSupport

/// The monitorings the player session makes: the engine's pipelines, with
/// the session's setup (the pipeline itself is tested with the engine).
@MainActor
@Suite("PlayerSession: its pipelines", .waitsTimeLimit)
struct PlayerSessionPipelinesTests {
    /// A process ID no process can have, so the real owner lookup finds none.
    private nonisolated static let playerProcess = AudioProcessInfo(objectID: 1, bundleID: TestPlayer.bundleID, pid: 999_998)

    private static func setup(_ settings: MonitoringSettings, learned: [String: AnnouncedAssertions] = [:],
                              resumesHeld: Bool = false) -> PlayerSession.MonitoringSetup {
        PlayerSession.MonitoringSetup(configuration: .testTicksOnly, settings: settings,
                                      learnedAssertions: learned, resumesHeld: resumesHeld)
    }

    @Test("the session's monitorings are pipelines made with its setup: Auto-Pause, held resumes, ignored apps, detection, learned signals, hosted apps")
    func madeForSession() async {
        // As the app makes them, reading macOS; never started.
        let muting = MockMutingMusicPlayer(MockMusicPlayer())
        let antiDot = MonitoringSettings(autoPause: true, ignored: [], timings: .defaults, detection: .playbackSignals)
        let live = PlayerSession.pipelines(hostedApp: { _ in nil })(muting, Self.setup(antiDot), { _ in })
        #expect(live is MonitoringPipeline)
        #expect(!muting.tapsAreAllowed) // AntiDot mode: no taps
        live.stop()

        // With stand-ins, started: a web app's page plays, loud, telling macOS
        // so, over the player; another app, ignored, has its output open.
        let page = AudioProcessInfo(objectID: 2, bundleID: "com.apple.WebKit.WebContent", pid: 999_999)
        let ignored = AudioProcessInfo(objectID: 3, bundleID: "com.example.ignored", pid: 999_997)
        let site = AudioSource(id: "com.example.site", name: "Site")
        let processes = MockAudioProcessSnapshotProvider()
        processes.processes = [Self.playerProcess, page, ignored]
        let meter = MockLevelMeter()
        meter.peaks = [page.objectID: 0.5, Self.playerProcess.objectID: 0.3] // the player heard too
        let assertions = MockPowerAssertions()
        assertions.held = [page.pid: MockPowerAssertions.playing]
        let readers = MonitoringPipeline.Readers.standIns(processes: processes, levelMeter: meter, powerAssertions: assertions)
        let player = MockMusicPlayer(state: .playing)
        let updates = PipelineUpdates()
        let levels = MonitoringSettings(autoPause: true, ignored: [ignored.bundleID], timings: .defaults, detection: .audioLevels)
        let monitoring = PlayerSession.pipelines(hostedApp: { $0 == page.pid ? site : nil }, readers: { readers })(
            player, Self.setup(levels, learned: [site.id: AnnouncedAssertions(system: ["Earlier"])], resumesHeld: true),
            { updates.all.append($0) }
        )
        await monitoring.start(takingOverPause: false, pauseHold: PauseHold(), asleep: false)
        await TestWait.until { processes.isObserving }
        processes.triggerChange()
        await TestWait.until { updates.playback.last == .pausedByMonitor }
        #expect(await player.pauseCallCount == 1)
        #expect(updates.activeSources.last == [site]) // the page named by its app
        #expect(updates.detection.last == .audioLevel)
        #expect(updates.learned == [site.id: AnnouncedAssertions(system: ["Earlier", "Playing"])])
        #expect(monitoring.activeAudioReport().map(\.isIgnored) == [true, false]) // the ignored app, then the site

        // The site stops counting: its pause stays, resumes being held.
        let told = updates.playback.count
        monitoring.setIgnoredSources([ignored.bundleID, site.id])
        await TestWait.until { await player.playCallCount > 0 || updates.playback.count > told }
        #expect(await player.playCallCount == 0)
        await monitoring.stopAndRestoreVolume()
    }

    @Test("the session's monitorings share one turn at a player's real pause pressed as the output went away, so one taken back during such a press presses it again only once the one it was taken from has ended its own (R5 of the 1.4.12 fixes' review)")
    func outputGonePressesShared() {
        let make = PlayerSession.pipelines(hostedApp: { _ in nil }, readers: { .standIns() })
        let player = MockMusicPlayer()
        let settings = MonitoringSettings(autoPause: true, ignored: [], timings: .defaults, detection: .audioLevels)
        let earlier = make(player, Self.setup(settings), { _ in }), taking = make(player, Self.setup(settings), { _ in })
        let shared = (earlier as? MonitoringPipeline)?.arbiter.outputGonePresses
        #expect(shared != nil)
        #expect(shared === (taking as? MonitoringPipeline)?.arbiter.outputGonePresses)
        earlier.stop()
        taking.stop()
    }
}
