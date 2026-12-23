import Foundation
import Testing
@testable import AutoHushKit
import AutoHushTestSupport

// Pause on disconnect (Settings → Behavior): the output in use
// going away pauses the music at once and for good.
extension PlaybackArbiterTests {
    /// An arbiter for `player`, at volume 60 so it fades, its fades' waits
    /// counted (and held) by `steps`; the switch `on`, Auto-Pause `autoPause`.
    func disconnectArbiter(_ player: MockMusicPlayer, steps: FadeSteps = FadeSteps(), on: Bool = true,
                                   autoPause: Bool = true, states: Locked<[PlaybackState]> = Locked([])) async -> PlaybackArbiter {
        await player.setVolumeLevel(60)
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = on
        return PlaybackArbiter(player: player, configuration: configuration, debounceScheduler: ManualDebounceScheduler(),
                               fadeSleep: { _ in await steps.step() }, autoPauseEnabled: autoPause,
                               onStatusUpdate: statuses(playback: { states.append($0) }))
    }

    @Test("playing, the output going away pauses the music at once, without a fade, says it isn't playing, and nothing resumes it")
    func disconnectPausesAtOnce() async {
        let player = MockMusicPlayer(state: .playing)
        let steps = FadeSteps()
        let states = Locked<[PlaybackState]>([])
        let arbiter = await disconnectArbiter(player, steps: steps, states: states)
        await arbiter.handleOutputDisconnected()
        #expect(await player.pauseCallCount == 1)
        #expect(await player.uncoveredPauses == 1) // no mute will stand in: a player's backups at once
        #expect(await steps.count == 1) // only the wait before the volume is set back
        #expect(states.value.last == .musicIdle)
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await arbiter.waitUntilIdle()
        #expect(await player.playCallCount == 0)
    }

    @Test("a pause of AutoHush's is the user's once the output goes away, said so at once: the music stays paused when the apps stop")
    func disconnectKeepsPause() async {
        let player = MockMusicPlayer(state: .playing)
        let states = Locked<[PlaybackState]>([])
        let arbiter = await disconnectArbiter(player, states: states)
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await arbiter.waitUntilIdle()
        #expect(await player.pauseCallCount == 1)
        #expect(states.value.last == .pausedByMonitor)
        await arbiter.handleOutputDisconnected()
        #expect(states.value.last == .musicIdle) // Viewer still plays: no longer our pause
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await arbiter.waitUntilIdle()
        #expect(await player.playCallCount == 0)
        #expect(await player.pauseCallCount == 1)
    }

    @Test("a pause fading out as the output goes away pauses where it got to, not fading on, and is forgotten: the music stays paused")
    func disconnectDuringFadeOut() async {
        let player = MockMusicPlayer(state: .playing)
        let steps = FadeSteps(holdingAt: 2)
        let arbiter = await disconnectArbiter(player, steps: steps)
        await arbiter.handleSourceChange(sourceID: "org.example.viewer", isPlaying: true) // its pause runs on its own
        await TestWait.until { await steps.count == 2 } // fading out: 10 steps of 0.1 s in all
        await arbiter.handleOutputDisconnected()
        await steps.letGo(2)
        await arbiter.waitUntilIdle()
        #expect(await player.pauseCallCount == 1)
        #expect(await steps.count < 10) // the fade's other 8 steps never came
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await arbiter.waitUntilIdle()
        #expect(await player.playCallCount == 0)
    }

    @Test("a pause fading out as the output goes away, refused, is tried once more uncovered (every backup) before its mute is lifted; taken, it's paused and said so (K1-1 of 11-11, R2)",
          arguments: [false, true])
    func refusedDisconnectDuringFadeOutTriesUncovered(backupsPause: Bool) async {
        let player = MockMusicPlayer(state: .playing)
        await player.setVolumeLevel(60)
        await player.setFailPause(MusicPlayerError.playerCommandFailed(.pressFailed))
        await player.setBackupsPause(backupsPause)
        let steps = FadeSteps(holdingAt: 2), mute = FakePlayerMute()
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        let arbiter = PlaybackArbiter(player: player, configuration: configuration, debounceScheduler: ManualDebounceScheduler(),
                                      fadeSleep: { _ in await steps.step() }, playerMute: mute)
        await arbiter.handleSourceChange(sourceID: "org.example.viewer", isPlaying: true) // its pause runs on its own
        await TestWait.until { await steps.count == 2 }
        await arbiter.handleOutputDisconnected()
        await steps.letGo(2)
        await arbiter.waitUntilIdle()
        #expect(await player.uncoveredPauses == 1) // tried with every backup
        #expect(mute.unmuteCount == mute.muteCount) // no mute left standing
        #expect(await arbiter.pausedByUs == false)
        #expect(await arbiter.playerState == (backupsPause ? .paused : .playing)) // shown as it is
        // Refused again while the viewer plays: "Couldn't pause"; taken, none (C-1, R1 of 1.4.9's review).
        #expect(await arbiter.pauseFailure == (backupsPause ? nil : .playerCommandFailed(.pressFailed)))
    }

    @Test("a pause fading out as the output goes away, refused after the last app stopped, is tried once more uncovered (every backup): taken, it's paused; refused, it plays on at the user's volume (diff-kit-1)",
          arguments: [false, true])
    func refusedDisconnectAfterAppsStopTriesUncovered(backupsPause: Bool) async {
        let player = MockMusicPlayer(state: .playing)
        await player.setVolumeLevel(60)
        await player.setFailPause(MusicPlayerError.playerCommandFailed(.pressFailed))
        await player.setBackupsPause(backupsPause)
        let steps = FadeSteps(holdingAt: 2), mute = FakePlayerMute()
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        let arbiter = PlaybackArbiter(player: player, configuration: configuration, debounceScheduler: ManualDebounceScheduler(),
                                      fadeSleep: { _ in await steps.step() }, playerMute: mute)
        await arbiter.handleSourceChange(sourceID: "org.example.viewer", isPlaying: true) // its pause runs on its own
        await TestWait.until { await steps.count == 2 }
        await arbiter.handleOutputDisconnected() // cut short: it pauses where it got to
        await arbiter.handleSourceChange(sourceID: "org.example.viewer", isPlaying: false) // the video stops too
        await steps.letGo(2)
        await arbiter.waitUntilIdle()
        #expect(await player.uncoveredPauses == 1) // tried with every backup
        #expect(mute.muteCount == 0) // no app left to mute it for
        #expect(await player.state == (backupsPause ? .paused : .playing))
        #expect(await arbiter.playerState == (backupsPause ? .paused : .playing)) // shown as it is
        #expect(await arbiter.pausedByUs == false) // the user's: nothing resumes it
        #expect(await player.playCallCount == 0)
        #expect(await player.volumeLevel == 60)
        #expect(await arbiter.pauseFailure == nil) // no app left: nothing to say
        #expect(await !arbiter.pausingAsOutputWent) // its press is over
        #expect(await arbiter.pausesAsOutputWentTaken == (backupsPause ? 1 : 0))
        #expect((await arbiter.pausedAsOutputWentAt != nil) == backupsPause) // AutoHush's own once paused
    }

    @Test("that retry going through without taking (the player plays on, no error) is shown as playing, not paused (R3 of 1.4.4's fixes' diff review)")
    func ignoredRetryAfterAppsStopShownPlaying() async {
        let player = MockMusicPlayer(state: .playing)
        await player.setVolumeLevel(60)
        await player.setIgnoredPresses(1000) // each pause goes through, none takes
        let steps = FadeSteps(holdingAt: 2), mute = FakePlayerMute()
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        let arbiter = PlaybackArbiter(player: player, configuration: configuration, debounceScheduler: ManualDebounceScheduler(),
                                      fadeSleep: { _ in await steps.step() }, playerMute: mute)
        await arbiter.handleSourceChange(sourceID: "org.example.viewer", isPlaying: true)
        await TestWait.until { await steps.count == 2 }
        await arbiter.handleOutputDisconnected()
        await arbiter.handleSourceChange(sourceID: "org.example.viewer", isPlaying: false)
        await steps.letGo(2)
        await arbiter.waitUntilIdle()
        #expect(await player.uncoveredPauses == 1) // the retry
        #expect(await player.state == .playing)
        #expect(await arbiter.playerState == .playing) // shown as it is
        #expect(await arbiter.pausedByUs == false)
        #expect(await arbiter.pauseFailure == nil) // no app left: nothing to say
        #expect(await arbiter.pausesAsOutputWentTaken == 0) // it plays on
        #expect(await arbiter.pausedAsOutputWentAt == nil)
    }

    @Test("muted in place of a pause refused as the output goes away, its uncovered retry going through without taking is shown as playing, not paused, as the retry with no app left is (S-3 of the 2026-12-02 check), and, the viewer still playing, its pause failed (C-1 of 1.4.9's review); the viewer stopping meanwhile, nothing failed (R1)",
          arguments: [false, true])
    func ignoredRetryWhileMutedShownPlaying(viewerStops: Bool) async {
        let player = MockMusicPlayer(state: .playing)
        await player.setVolumeLevel(60)
        await player.setIgnoredPresses(1000) // each pause goes through, none takes
        let steps = FadeSteps(holdingAt: 2), mute = FakePlayerMute()
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        let arbiter = PlaybackArbiter(player: player, configuration: configuration, debounceScheduler: ManualDebounceScheduler(),
                                      fadeSleep: { _ in await steps.step() }, playerMute: mute)
        if viewerStops {
            mute.whileMuting = { await arbiter.handleSourceChange(sourceID: "org.example.viewer", isPlaying: false) }
        }
        await arbiter.handleSourceChange(sourceID: "org.example.viewer", isPlaying: true) // its pause runs on its own
        await TestWait.until { await steps.count == 2 }
        await arbiter.handleOutputDisconnected() // muted in place of the pause
        await steps.letGo(2)
        await arbiter.waitUntilIdle()
        #expect(mute.muteCount == 1)
        #expect(await player.uncoveredPauses == 1) // the retry before the tap is lifted
        guard !viewerStops else {
            #expect(await arbiter.pauseFailure == nil) // no app left: nothing to say
            return
        }
        #expect(await player.state == .playing)
        #expect(await arbiter.playerState == .playing) // shown as it is
        #expect(await arbiter.pausedByUs == false)
        #expect(await arbiter.pauseFailure == .playerCommandFailed(.pressIgnored)) // "Couldn't pause", with Try Again
    }

    @Test("an app starting while the pause refused with no app left is tried once more uncovered gets the music paused (here muted, its pause refused again), not left playing over it (C-3 of 1.4.4's review)")
    func appStartingDuringUncoveredRetryPauses() async {
        let player = MockMusicPlayer(state: .playing)
        await player.setVolumeLevel(60)
        await player.setFailPause(MusicPlayerError.playerCommandFailed(.pressFailed))
        let steps = FadeSteps(holdingAt: 2), mute = FakePlayerMute()
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        let arbiter = PlaybackArbiter(player: player, configuration: configuration, debounceScheduler: ManualDebounceScheduler(),
                                      fadeSleep: { _ in await steps.step() }, playerMute: mute)
        let presses = Locked(0)
        await player.setBeforePause {
            presses.value += 1
            // The second press is the uncovered retry: another app starts during it.
            if presses.value == 2 { await arbiter.handleSourceChange(sourceID: "org.example.other", isPlaying: true) }
        }
        await arbiter.handleSourceChange(sourceID: "org.example.viewer", isPlaying: true) // its pause runs on its own
        await TestWait.until { await steps.count == 2 }
        await arbiter.handleOutputDisconnected() // cut short: it pauses where it got to
        await arbiter.handleSourceChange(sourceID: "org.example.viewer", isPlaying: false) // the video stops too
        await steps.letGo(2)
        await arbiter.waitUntilIdle()
        #expect(await player.uncoveredPauses == 1) // the retry
        #expect(presses.value >= 3) // paused again for the other app
        #expect(mute.muteCount == 1) // refused again: muted in its place
        #expect(await arbiter.pausedByUs)
    }

    @Test("a fade-out called off (the app stopped), its music not coming back up yet as the output goes away, is paused at once, not faded in on the next one (diff-kit-2)")
    func disconnectBeforeComeback() async {
        let player = MockMusicPlayer(state: .playing)
        let steps = FadeSteps(holdingAt: 2)
        let arbiter = await disconnectArbiter(player, steps: steps)
        await arbiter.handleSourceChange(sourceID: "org.example.viewer", isPlaying: true) // its pause runs on its own
        await TestWait.until { await steps.count == 2 }
        await arbiter.handleSourceChange(sourceID: "org.example.viewer", isPlaying: false) // called off within the step
        await arbiter.handleOutputDisconnected()
        await steps.letGo(2)
        await arbiter.waitUntilIdle()
        #expect(await player.pauseCallCount == 1)
        #expect(await player.state == .paused)
        #expect(await player.playCallCount == 0)
        #expect(await player.volumeLevel == 60)
    }

    @Test("a fade-out's pause refused leaves the volume down while the mute in its place is made, then sets it back behind the mute, or, unmutable, as it plays on: no blip at full volume (K1-3 of 11-11)",
          arguments: [true, false])
    func refusedFadeOutRestoresBehindMute(mutes: Bool) async {
        let player = MockMusicPlayer(state: .playing)
        await player.setVolumeLevel(60)
        await player.setFailPause(MusicPlayerError.playerCommandFailed(.pressFailed))
        let mute = FakePlayerMute(works: mutes), atMute = Locked<Int?>(nil)
        mute.whileMuting = { atMute.value = await player.volumeLevel ?? 60 }
        let arbiter = PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: ManualDebounceScheduler(),
                                      fadeSleep: { _ in }, playerMute: mute)
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await arbiter.waitUntilIdle()
        #expect(mute.muteCount == 1)
        #expect((atMute.value ?? 60) < 60) // still down while the mute was made
        #expect(await player.volumeLevel == 60) // then set back
        #expect(await arbiter.pausedByUs == mutes)
    }

    @Test("music coming back up after a fade-out called off (the app stopped within it) is paused at once as the output goes away, not faded in on the next one")
    func disconnectDuringComeback() async {
        let player = MockMusicPlayer(state: .playing)
        // Called off at its second step, the fade-out comes back up in two: steps 3 and 4.
        let steps = FadeSteps(holdingAt: 2, 4)
        let arbiter = await disconnectArbiter(player, steps: steps)
        await arbiter.handleSourceChange(sourceID: "org.example.viewer", isPlaying: true) // its pause runs on its own
        await TestWait.until { await steps.count == 2 }
        await arbiter.handleSourceChange(sourceID: "org.example.viewer", isPlaying: false) // the music comes back up
        await steps.letGo(2)
        await TestWait.until { await steps.count == 4 }
        await arbiter.handleOutputDisconnected()
        #expect(await !arbiter.pause.outputGone) // paused at once, not the fading pause's
        await steps.letGo(4)
        await arbiter.waitUntilIdle()
        #expect(await player.pauseCallCount == 1)
        #expect(await player.state == .paused)
        #expect(await player.playCallCount == 0)
    }

    @Test("a mute standing in for the pause (a web app's ad) is turned into a real pause once the output goes away")
    func disconnectEndsMute() async {
        let player = MockMusicPlayer()
        await player.overrideState(.paused)
        await player.setPlaysAnyway(true)
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        let arbiter = PlaybackArbiter(player: MockMutingMusicPlayer(player), configuration: configuration,
                                      debounceScheduler: ManualDebounceScheduler())
        await arbiter.sourceChanged("org.example.viewer", playing: true) // muted for it
        await arbiter.handleOutputDisconnected()
        #expect(await player.commandLog.contains("forgetPause"))
    }

    @Test("a page muting itself in place of the pause (an ad) as the output goes away during the fade-out isn't held, and is told the pause is forgotten: nothing else would ever lift that mute (the output-gone page mute of the 2026-12-02 check)")
    func disconnectDuringFadeOutForgetsPageMute() async {
        let player = MockMusicPlayer(state: .playing)
        await player.setVolumeLevel(60)
        let steps = FadeSteps(holdingAt: 2)
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        let arbiter = PlaybackArbiter(player: MockMutingMusicPlayer(player), configuration: configuration,
                                      debounceScheduler: ManualDebounceScheduler(), fadeSleep: { _ in await steps.step() })
        await arbiter.handleSourceChange(sourceID: "org.example.viewer", isPlaying: true) // its pause runs on its own
        await TestWait.until { await steps.count == 2 }
        // An ad starts: its button reads "Play" while it's heard.
        await player.overrideState(.paused)
        await player.setPlaysAnyway(true)
        await arbiter.handleOutputDisconnected()
        await steps.letGo(2)
        await arbiter.waitUntilIdle()
        let log = await player.commandLog
        #expect(log.contains("mute"))
        #expect(log.firstIndex(of: "forgetPause") ?? -1 > log.firstIndex(of: "mute") ?? .max)
        #expect(await arbiter.pausedByUs == false)
    }

    @Test("that page mute made as the Mac falls asleep is told its pause is forgotten once the Mac wakes, not while it sleeps (C-4 of 1.4.9's review)")
    func disconnectDuringFadeOutForgetsPageMuteAfterSleep() async {
        let player = MockMusicPlayer(state: .playing)
        await player.setVolumeLevel(60)
        let steps = FadeSteps(holdingAt: 2)
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        let muting = MockMutingMusicPlayer(player)
        let arbiter = PlaybackArbiter(player: muting, configuration: configuration,
                                      debounceScheduler: ManualDebounceScheduler(), fadeSleep: { _ in await steps.step() })
        let slept = Locked(false)
        await muting.setBeforeMute { // the Mac falls asleep as the page mutes itself
            guard !slept.withLock({ was in defer { was = true }; return was }) else { return }
            await arbiter.setAsleep(true)
        }
        await arbiter.handleSourceChange(sourceID: "org.example.viewer", isPlaying: true) // its pause runs on its own
        await TestWait.until { await steps.count == 2 }
        // An ad starts: its button reads "Play" while it's heard.
        await player.overrideState(.paused)
        await player.setPlaysAnyway(true)
        await arbiter.handleOutputDisconnected()
        await steps.letGo(2)
        await arbiter.waitUntilIdle()
        #expect(slept.value)
        #expect(await player.commandLog.contains("mute"))
        #expect(await !player.commandLog.contains("forgetPause")) // it can't act while the Mac sleeps
        await arbiter.setAsleep(false)
        await arbiter.waitUntilIdle()
        #expect(await player.commandLog.filter { $0 == "forgetPause" }.count == 1)
    }

    @Test("music playing with the Mac's volume lowered (Level the volume) leaves it lowered as the output goes away: nothing raises it")
    func disconnectKeepsLevel() async {
        let player = MockMusicPlayer(state: .playing)
        let leveler = RecordingVolumeLeveler()
        var configuration = AppConfiguration.testing
        configuration.levelsMusic = true
        configuration.pausesOnOutputDisconnect = true
        let arbiter = PlaybackArbiter(player: player, configuration: configuration, debounceScheduler: ManualDebounceScheduler(),
                                      fadeSleep: { _ in }, volumeLeveler: leveler, resumeOffset: { -6 })
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await arbiter.sourceChanged("org.example.viewer", playing: false) // resumed, lowered 6 dB
        await TestWait.until { await player.playCallCount == 1 }
        await arbiter.waitUntilIdle()
        await arbiter.handleOutputDisconnected()
        #expect(leveler.log == ["lower -6.0"])
    }

    @Test("music playing with the Mac's volume lowered (Level the volume) keeps it lowered when its pause fails as the output goes away")
    func failedDisconnectPauseKeepsLevel() async {
        let player = MockMusicPlayer(state: .playing)
        let leveler = RecordingVolumeLeveler()
        var configuration = AppConfiguration.testing
        configuration.levelsMusic = true
        configuration.pausesOnOutputDisconnect = true
        let arbiter = PlaybackArbiter(player: player, configuration: configuration, debounceScheduler: ManualDebounceScheduler(),
                                      fadeSleep: { _ in }, volumeLeveler: leveler, resumeOffset: { -6 })
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await arbiter.sourceChanged("org.example.viewer", playing: false) // resumed, lowered 6 dB
        await TestWait.until { await player.playCallCount == 1 }
        await arbiter.waitUntilIdle()
        await player.setFailPause(StubError.failed)
        await arbiter.handleOutputDisconnected()
        #expect(leveler.log == ["lower -6.0"])
    }

    @Test("with the switch off, or Auto-Pause off, the output going away changes nothing", arguments: [(false, true), (true, false)])
    func disconnectIgnored(on: Bool, autoPause: Bool) async {
        let player = MockMusicPlayer(state: .playing)
        let arbiter = await disconnectArbiter(player, on: on, autoPause: autoPause)
        await arbiter.handleOutputDisconnected()
        await arbiter.waitUntilIdle()
        #expect(await player.pauseCallCount == 0)
    }

    @Test("a player playing on another device isn't paused when this Mac's output goes away")
    func disconnectLeavesRemotePlayback() async {
        let player = MockMusicPlayer(state: .playing)
        let arbiter = await disconnectArbiter(player)
        await arbiter.handleLocalPlaybackChange(false)
        await arbiter.handleOutputDisconnected()
        #expect(await player.pauseCallCount == 0)
    }

    /// Paused for an app (faded out), the pause held.
    func pausedForViewer(_ arbiter: PlaybackArbiter) async {
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await arbiter.waitUntilIdle()
        #expect(await arbiter.pausedByUs)
    }

    @Test("a page muting itself in place of the pause at once as the output goes away is told that pause is forgotten: nothing else would lift its mute (K4a-5 of 12-23)")
    func disconnectForgetsPagesMuteInPlace() async {
        let player = MockMusicPlayer.webPage()
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        let arbiter = PlaybackArbiter(player: MockMutingMusicPlayer(player), configuration: configuration,
                                      debounceScheduler: ManualDebounceScheduler(), fadeSleep: { _ in })
        await arbiter.handleOutputDisconnected()
        #expect(await player.commandLog == ["pause", "forgetPause"])
    }

    @Test("so is one whose pause for an app is being pressed as the output goes away, or, the Mac asleep by then, once it wakes (K4a-5 of 12-23)",
          arguments: [false, true])
    func disconnectDuringPressForgetsPagesMute(asleep: Bool) async {
        let player = MockMusicPlayer.webPage()
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        let arbiter = PlaybackArbiter(player: MockMutingMusicPlayer(player), configuration: configuration,
                                      debounceScheduler: ManualDebounceScheduler(), fadeSleep: { _ in })
        await player.setBeforePause {
            await arbiter.handleOutputDisconnected()
            if asleep { await arbiter.setAsleep(true) }
        }
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await arbiter.waitUntilIdle()
        #expect(await player.commandLog == (asleep ? ["pause"] : ["pause", "forgetPause"]))
        #expect(await !arbiter.pausedByUs)
        await arbiter.setAsleep(false)
        await arbiter.waitUntilIdle()
        #expect(await player.commandLog == ["pause", "forgetPause"])
    }

    @Test("so is one playing again by itself, paused once more by its backups as the output goes away while the tap standing for its pause is made (K4a-5 of 12-23)")
    func disconnectWhileTapMadeForgetsPagesMute() async {
        let player = MockMusicPlayer.webPage(), clock = ManualClock(), mute = FakePlayerMute(), published = LastPublished()
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        let arbiter = await pausedForAnotherApp(player, clock: clock, mute: mute, published: published,
                                                configuration: configuration, muting: true)
        mute.whileMuting = { await arbiter.handleOutputDisconnected() }
        await reportsPlaying(player, arbiter, clock: clock)
        await arbiter.waitUntilIdle()
        #expect(mute.unmuteCount == 1)
        #expect(await !arbiter.pausedByUs)
        #expect(await player.uncoveredPauses == 1)
        #expect(await player.commandLog.last == "forgetPause") // after that press, not only as its pause ended
    }

    @Test("paused by AutoHush, playing again by itself, and fading out again for a second app as the output goes away: that fade stops where it got to, and the music stays paused, the user's, once the apps stop (K1a-3 of 12-23)")
    func disconnectDuringFadeOutOfHeldPause() async {
        let player = MockMusicPlayer(state: .playing)
        // Fade-out steps 1–10, the wait before its volume is set back 11, the second fade-out from 12.
        let steps = FadeSteps(holdingAt: 14)
        let arbiter = await disconnectArbiter(player, steps: steps)
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        #expect(await arbiter.pausedByUs)
        await player.setState(.playing) // by itself, not reported yet
        await arbiter.handleSourceChange(sourceID: "com.example.streamer", isPlaying: true)
        await TestWait.until { await steps.count == 14 }
        await arbiter.handleOutputDisconnected()
        await steps.letGo(14)
        await arbiter.waitUntilIdle()
        #expect(await steps.count == 15) // no more of the fade, only the wait before the volume is set back
        #expect(await player.state == .paused)
        #expect(await player.volumeLevel == 60)
        #expect(await !arbiter.pausedByUs)
        for app in ["org.example.viewer", "com.example.streamer"] { await arbiter.sourceChanged(app, playing: false) }
        await arbiter.waitUntilIdle()
        #expect(await player.playCallCount == 0)
    }

    @Test("the same before that fade-out began: paused at once, without a fade, and left paused (K1a-3 of 12-23)")
    func disconnectBeforeFadeOutOfHeldPause() async {
        let player = MockMusicPlayer(state: .playing), hearing = Hearing(.unknown), steps = FadeSteps()
        await player.setVolumeLevel(60)
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        let arbiter = PlaybackArbiter(player: player, configuration: configuration, debounceScheduler: ManualDebounceScheduler(),
                                      fadeSleep: { _ in await steps.step() }, hearsPlayer: { await hearing.answer(since: $0) })
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await player.setState(.playing)
        let faded = await steps.count
        hearing.beforeAnswer = {
            hearing.beforeAnswer = nil
            await arbiter.handleOutputDisconnected()
        }
        await arbiter.sourceChanged("com.example.streamer", playing: true)
        await arbiter.waitUntilIdle()
        #expect(await steps.count == faded + 1) // only the wait before the volume is set back
        #expect(await player.state == .paused)
        #expect(await !arbiter.pausedByUs)
        for app in ["org.example.viewer", "com.example.streamer"] { await arbiter.sourceChanged(app, playing: false) }
        await arbiter.waitUntilIdle()
        #expect(await player.playCallCount == 0)
    }
}
