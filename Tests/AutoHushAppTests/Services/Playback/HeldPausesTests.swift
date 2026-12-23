import Foundation
import Testing
@testable import AutoHushKit
import AutoHushTestSupport
@testable import AutoHushApp

@Suite("HeldPauses", .waitsTimeLimit)
@MainActor
struct HeldPausesTests {
    let viewer = MockMusicPlayer(bundleID: "org.example.viewer", name: "Viewer")
    let streamer = MockMusicPlayer(bundleID: "com.example.streamer", name: "Streamer")
    let radio = MockMusicPlayer(bundleID: "com.example.radio", name: "Radio")
    let library = MockMusicPlayer(bundleID: "com.example.library", name: "Library")
    static let pressed = MonitoringStatusUpdate.pauseHold(PauseHold(mute: .tap(whileQuiet: false), outputGone: true))

    @Test("a held pause's monitoring runs on while its player is paused by it, and stops once it plays again")
    func stopsOncePlaying() async {
        let held = HeldPauses()
        let monitoring = FakeMonitoring()
        let token = UUID()
        #expect(held.choose(streamer, leaving: viewer, current: monitoring, token: token,
                            holdsPause: true)) // kept: left running
        #expect(held.bundleIDs == ["org.example.viewer"])

        #expect(held.takes(.playback(.pausedByMonitor), from: token)) // still holding it
        #expect(held.takes(.detection(.audioLevel), from: token))
        #expect(monitoring.stops == 0 && held.bundleIDs == ["org.example.viewer"]) // not ending: it would stop only later

        #expect(held.takes(.playback(.musicPlaying), from: token)) // the other apps stopped: it plays again
        #expect(held.takes(.holdsPause(false), from: token))
        await TestWait.until { monitoring.stops == 1 }
        #expect(monitoring.stops == 1 && held.isEmpty)
        #expect(!held.takes(.playback(.musicPlaying), from: token)) // no longer kept
    }

    @Test("a held pause's monitoring shows no kept mute: its player isn't chosen, so a mute it would keep with no app playing is lifted instead (D2)")
    func heldShowsNoKeptMute() {
        let held = HeldPauses()
        let leaving = FakeMonitoring(), handedOver = FakeMonitoring()
        _ = held.choose(streamer, leaving: viewer, current: leaving, token: UUID(), holdsPause: true)
        held.keep(handedOver, token: UUID(), player: radio, awaitingTakeOver: true)
        #expect(leaving.keptMutesShown == [false])
        #expect(handedOver.keptMutesShown == [false])
    }

    @Test("a held pause's monitoring stops only once its player has faded back in, which stopping would cut short")
    func stopsAfterFadeIn() async {
        let held = HeldPauses()
        let monitoring = FakeMonitoring()
        let token = UUID()
        held.keep(monitoring, token: token, player: viewer)
        monitoring.beginResume() // the other apps stopped: it plays, fading in
        #expect(held.takes(.holdsPause(false), from: token))
        await TestWait.until { monitoring.isWaitingForResume } // it stops only once that wait is over
        #expect(monitoring.stops == 0 && !held.isEmpty)
        #expect(held.bundleIDs.isEmpty) // its pause is over: not handed over at a quit
        #expect(held.takes(.playback(.musicPlaying), from: token)) // still its own

        monitoring.endResume()
        await TestWait.until { monitoring.stops == 1 }
        #expect(monitoring.stops == 1 && held.isEmpty)
    }

    @Test("a held pause that is ending pauses nothing more, whatever Auto-Pause is set to meanwhile")
    func endingPausesNothing() async {
        let held = HeldPauses()
        let monitoring = FakeMonitoring()
        let token = UUID()
        held.keep(monitoring, token: token, player: viewer)
        held.setAutoPauseEnabled(true)
        #expect(monitoring.autoPause == true)
        monitoring.beginResume() // the other apps stopped: it plays, fading in
        _ = held.takes(.holdsPause(false), from: token)
        // An app starting now would have it pause a player that isn't chosen.
        #expect(monitoring.autoPause == false)
        held.setAutoPauseEnabled(true) // the user turns Auto-Pause on meanwhile
        #expect(monitoring.autoPause == false)

        monitoring.endResume()
        await TestWait.until { monitoring.stops == 1 }
        #expect(monitoring.stops == 1 && held.isEmpty)
    }

    @Test("a player chosen again while it fades back in is taken back at once, and its monitoring stopped once: nothing is parked")
    func takenBackWhileFadingIn() async {
        let held = HeldPauses()
        let monitoring = FakeMonitoring()
        let token = UUID()
        held.keep(monitoring, token: token, player: viewer)
        monitoring.beginResume()
        _ = held.takes(.holdsPause(false), from: token)
        #expect(!held.choose(viewer, leaving: streamer, current: nil, token: UUID(), holdsPause: false))
        #expect(monitoring.stops == 1 && held.isEmpty)
        #expect(held.takesBack("org.example.viewer")?.heldBy == nil) // only a real pause to take back, if any

        monitoring.endResume()
        await TestWait.until { monitoring.resumeWaitsOver == 1 }
        #expect(monitoring.stops == 1)
    }

    @Test("not holding a pause, the monitoring left isn't kept")
    func notKeptWithoutPause() {
        let held = HeldPauses()
        #expect(!held.choose(streamer, leaving: viewer, current: FakeMonitoring(), token: UUID(), holdsPause: false))
        #expect(held.isEmpty)
    }

    @Test("monitoring started for a handed-over pause ignores the state it first finds, until it has taken the pause over")
    func awaitingTakeOver() async {
        let held = HeldPauses()
        let monitoring = FakeMonitoring()
        let token = UUID()
        held.keep(monitoring, token: token, player: viewer, awaitingTakeOver: true)
        #expect(held.takes(.playback(.musicIdle), from: token)) // its first look: paused, not by it yet
        #expect(monitoring.stops == 0 && held.bundleIDs == ["org.example.viewer"])
        #expect(held.takes(.playback(.pausedByMonitor), from: token)) // taken over
        _ = held.takes(.holdsPause(false), from: token) // then played again
        await TestWait.until { monitoring.stops == 1 }
        #expect(monitoring.stops == 1 && held.isEmpty)

        // Nothing to take over (played or quit meanwhile): dropped.
        let other = FakeMonitoring()
        let otherToken = UUID()
        held.keep(other, token: otherToken, player: viewer, awaitingTakeOver: true)
        held.drop(otherToken)
        #expect(other.stops == 1 && held.isEmpty)
    }

    @Test("monitoring taking a handed-over pause over with no app found yet ends once that pause is over, though it's never shown as paused by AutoHush (G-1 of 11-27)")
    func awaitingTakeOverShownIdle() async {
        let held = HeldPauses()
        let monitoring = FakeMonitoring()
        let token = UUID()
        held.keep(monitoring, token: token, player: viewer, awaitingTakeOver: true)
        _ = held.takes(.playback(.musicIdle), from: token) // its first look: paused,
        _ = held.takes(.holdsPause(false), from: token) // not by it yet
        _ = held.takes(.playback(.musicIdle), from: token) // taken over, no app found yet: shown idle
        _ = held.takes(.holdsPause(true), from: token)
        _ = held.takes(.playback(.musicIdle), from: token) // shown again meanwhile: still its pause
        #expect(monitoring.stops == 0 && held.bundleIDs == ["org.example.viewer"])
        _ = held.takes(.playback(.musicPlaying), from: token) // no app turned up: resumed
        _ = held.takes(.holdsPause(false), from: token)
        await TestWait.until { monitoring.stops == 1 }
        #expect(held.isEmpty)
    }

    @Test("monitoring taking a handed-over pause over counts from its start's answer that it took it over, whatever it said before (G-1 of 11-27)")
    func awaitingTakeOverEndsAtTookOver() async {
        let held = HeldPauses()
        let monitoring = FakeMonitoring()
        let token = UUID()
        held.keep(monitoring, token: token, player: viewer, awaitingTakeOver: true)
        _ = held.takes(.holdsPause(false), from: token) // its first look: paused, not by it yet
        #expect(monitoring.stops == 0)
        held.tookOver(token)
        _ = held.takes(.holdsPause(false), from: token) // resumed: its pause is over
        await TestWait.until { monitoring.stops == 1 }
        #expect(held.isEmpty)
    }

    @Test("the user taking the player over stops it too; a state shown meanwhile doesn't, its pause still held")
    func stopsWhenTakenOver() async {
        let held = HeldPauses()
        let monitoring = FakeMonitoring()
        let token = UUID()
        held.keep(monitoring, token: token, player: viewer)
        _ = held.takes(.playback(.unknown), from: token)
        _ = held.takes(.playback(.musicIdle), from: token) // no app plays: its resume waits
        #expect(monitoring.stops == 0 && held.bundleIDs == ["org.example.viewer"])
        _ = held.takes(.playback(.musicIdle), from: token) // the user stopped or quit it
        _ = held.takes(.holdsPause(false), from: token)
        await TestWait.until { monitoring.stops == 1 }
    }

    @Test("what AntiDot learns in a held pause's monitoring goes to the app; the current monitoring's updates aren't taken")
    func learnedAssertionsAndCurrent() {
        let held = HeldPauses()
        let token = UUID()
        held.keep(FakeMonitoring(), token: token, player: viewer)
        #expect(!held.takes(.learnedAssertions("com.example.video", AnnouncedAssertions()), from: token))
        #expect(!held.takes(.playback(.musicPlaying), from: UUID()))
    }

    @Test("Auto-Pause, the ignored apps and the detection method reach held monitoring, the detection method parked ones too; keeping a player again stops its earlier monitoring")
    func settingsAndReplacing() {
        let held = HeldPauses()
        let first = FakeMonitoring()
        held.keep(first, token: UUID(), player: viewer)
        held.setAutoPauseEnabled(false)
        held.setIgnoredSources(["com.example.video"])
        held.setDetectionMethod(.playbackSignals)
        #expect(first.autoPause == false && first.ignored == ["com.example.video"])
        #expect(first.detectionMethods == [.playbackSignals])

        let second = FakeMonitoring()
        held.keep(second, token: UUID(), player: viewer)
        #expect(first.stops == 1 && held.bundleIDs == ["org.example.viewer"])

        let parked = FakeMonitoring()
        _ = held.choose(streamer, leaving: streamer, current: parked, token: UUID(), holdsPause: true)
        held.setAutoPauseEnabled(true)
        held.setDetectionMethod(.audioLevels) // AntiDot mode off: no tap is left behind either way
        #expect(parked.autoPause == nil && parked.detectionMethods == [.audioLevels])
    }

    @Test("later timings and switches reach held monitoring, each for its own player: Resume playback turned off meanwhile keeps its pause (K1-7)")
    func configurationFollows() {
        let held = HeldPauses()
        let viewerMonitoring = FakeMonitoring()
        let libraryMonitoring = FakeMonitoring()
        held.keep(viewerMonitoring, token: UUID(), player: viewer)
        held.keep(libraryMonitoring, token: UUID(), player: library)
        var configuration = AppConfiguration(timings: TimingSettings(resumesPlayback: false))
        configuration.musicPlayerBundleID = "com.example.chosen"
        held.setConfiguration(configuration)

        #expect(viewerMonitoring.configurations.map(\.resumesPlayback) == [false])
        #expect(libraryMonitoring.configurations.map(\.resumesPlayback) == [false])
        // Its own player's audio still never counts as another app playing.
        #expect(viewerMonitoring.configurations.map(\.musicPlayerBundleID) == ["org.example.viewer"])
        #expect(libraryMonitoring.configurations.map(\.musicPlayerBundleID) == ["com.example.library"])
    }

    @Test("sleep forgets them all, each told of it before it stops (K1a-4 of 12-23); quitting stops each with its volume back")
    func sleepAndQuit() async {
        let held = HeldPauses()
        let viewerMonitoring = FakeMonitoring()
        let streamerMonitoring = FakeMonitoring()
        held.keep(viewerMonitoring, token: UUID(), player: viewer)
        held.keep(streamerMonitoring, token: UUID(), player: streamer)
        held.stopAll()
        #expect(held.isEmpty)
        await TestWait.until { viewerMonitoring.sleepStops == 1 && streamerMonitoring.sleepStops == 1 }
        #expect(viewerMonitoring.stops == 0 && streamerMonitoring.stops == 0)

        let fading = FakeMonitoring()
        held.keep(fading, token: UUID(), player: viewer)
        await held.stopAndRestoreAll()
        #expect(fading.restoredStops == 1 && held.isEmpty)
    }

    @Test("one whose pause is ending as the Mac sleeps stops at once: it holds nothing to pause for real (K1a-4 of 12-23)")
    func endingStopsAtOnceForSleep() {
        let held = HeldPauses()
        let ending = FakeMonitoring(), token = UUID()
        held.keep(ending, token: token, player: viewer)
        #expect(held.takes(.holdsPause(false), from: token)) // it plays again, fading in
        held.stopAll()
        #expect(ending.stops == 1 && ending.sleepStops == 0)
    }

    @Test("quitting while one still stops for a sleep waits for it, its player let go of only then (K1a-4 of 12-23)")
    func quitWaitsForSleepStop() async {
        let held = HeldPauses()
        let sleeping = FakeMonitoring(), pressed = Gate(), answered = Gate(), ended = Locked(false)
        held.onEnded = { _ in ended.value = true }
        sleeping.whileStoppingForSleep = {
            await pressed.open()
            await answered.wait()
        }
        held.keep(sleeping, token: UUID(), player: viewer)
        held.stopAll()
        await pressed.wait()
        #expect(held.isEmpty && held.isStoppingForSleep)
        #expect(!ended.value)
        let quit = Task {
            await held.stopAndRestoreAll()
            return sleeping.sleepStops
        }
        await Task.yield()
        await answered.open()
        #expect(await quit.value == 1)
        #expect(ended.value && !held.isStoppingForSleep)
    }
}
