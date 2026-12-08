import Foundation
import Testing
@testable import AutoHushKit
import AutoHushTestSupport

extension PlaybackArbiterTests {
    // MARK: - The output going away during a resume (R-3 of 1.4.12's review)

    @Test("the output going away as a resume presses play (the player still reading paused): the resume pauses the music at once, the user's volume set back, shown as paused, never played on the next output; that pause refused, it plays on, shown so, its resume not said to have failed (R-3 of 1.4.12's review)",
          arguments: [false, true])
    func disconnectDuringResumePlay(pauseRefused: Bool) async {
        let player = MockMusicPlayer(state: .playing)
        let states = Locked<[PlaybackState]>([])
        let arbiter = await disconnectArbiter(player, states: states)
        await pausedForViewer(arbiter)
        if pauseRefused { await player.setFailPause(StubError.failed) }
        await player.setBeforePlay { await arbiter.handleOutputDisconnected() }
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await TestWait.until { await player.playCallCount == 1 }
        await arbiter.waitForResume()
        #expect(await player.uncoveredPauses == 1) // no mute will stand in: a player's backups at once
        #expect(await player.state == (pauseRefused ? .playing : .paused))
        #expect(await arbiter.playerState == (pauseRefused ? .playing : .paused))
        #expect(await player.volumeLevel == 60)
        #expect(await !arbiter.pausedByUs)
        #expect(await arbiter.resumeFailure == nil)
        #expect(states.value.last == (pauseRefused ? .musicPlaying : .musicIdle))
        #expect(await player.playCallCount == 1)
    }

    @Test("the output going away during a resume: told as a pause held as the output went away until that resume ends, so a monitoring taking the player back meanwhile leaves it paused, the user's, not resumed on the next output (R-3's residual)")
    func disconnectDuringResumeTellsOutputGone() async {
        let player = MockMusicPlayer(state: .playing)
        await player.setVolumeLevel(60)
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        let holds = Locked<[PauseHold]>([]), told = Locked<PauseHold?>(nil)
        let arbiter = PlaybackArbiter(player: player, configuration: configuration, debounceScheduler: ManualDebounceScheduler(),
                                      fadeSleep: { _ in }, onStatusUpdate: pauseHoldChanges(mute: { holds.append($0) }))
        await pausedForViewer(arbiter)
        await player.setBeforePlay {
            await player.setBeforePlay(nil)
            await arbiter.handleOutputDisconnected()
            told.value = holds.value.last
        }
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await TestWait.until { await player.playCallCount == 1 }
        await arbiter.waitForResume()
        #expect(told.value?.outputGone == true) // told as it stopped
        #expect(holds.value.last?.outputGone == false) // over with it
        let taking = PlaybackArbiter(player: player, configuration: configuration, debounceScheduler: ManualDebounceScheduler(),
                                     fadeSleep: { _ in })
        #expect(await taking.takeOverPause(pauseHold: told.value ?? PauseHold()))
        await taking.handleOutputGoneTakenBack()
        await taking.waitUntilIdle()
        #expect(await !taking.pausedByUs) // the user's
        #expect(await player.playCallCount == 1)
    }

    @Test("the output going away as a resume reads the volume, before its play: play isn't pressed, the user's volume set back, the music stays paused, the user's (R-3 of 1.4.12's review)")
    func disconnectBeforeResumePlay() async {
        let player = MockMusicPlayer(state: .playing)
        let states = Locked<[PlaybackState]>([])
        let arbiter = await disconnectArbiter(player, states: states)
        await pausedForViewer(arbiter)
        let gone = Locked(false)
        await player.setBeforeVolumeAnswer {
            guard !gone.withLock({ was in defer { was = true }; return was }) else { return }
            await arbiter.handleOutputDisconnected()
        }
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await TestWait.until { gone.value }
        await arbiter.waitForResume()
        #expect(await player.playCallCount == 0)
        #expect(await player.pauseCallCount == 1)
        #expect(await player.state == .paused)
        #expect(await player.volumeLevel == 60)
        #expect(await !arbiter.pausedByUs)
        #expect(await arbiter.resumeFailure == nil)
        #expect(states.value.last == .musicIdle)
    }

    @Test("the output going away just as a resume's play takes, before its check reads it (the player's report first): the resume pauses it at once, its check never pressing play again, shown as paused (R-3 of 1.4.12's review)")
    func disconnectAsResumePlayTakes() async {
        let player = MockMusicPlayer(state: .playing)
        let arbiter = await disconnectArbiter(player)
        await pausedForViewer(arbiter)
        let gone = Locked(false)
        await player.setBeforeStateAnswer {
            // Consumed before any wait: the handler's own read comes back here.
            guard await player.playCallCount == 1, await player.state == .playing,
                  !gone.withLock({ was in defer { was = true }; return was }) else { return }
            await arbiter.handlePlayerStateChange(.playing) // its observer's report
            await arbiter.handleOutputDisconnected()
        }
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await TestWait.until { gone.value }
        await arbiter.waitForResume()
        #expect(await player.playCallCount == 1) // never pressed again
        #expect(await player.uncoveredPauses == 1)
        #expect(await player.state == .paused)
        #expect(await arbiter.playerState == .paused)
        #expect(await player.volumeLevel == 60)
    }

    @Test("the output going away during a resume's fade-in: the fade-in stops, the music paused at once by the resume, the user's volume set back, shown as paused, not playing (R-3 of 1.4.12's review)")
    func disconnectDuringResumeFadeIn() async {
        let player = MockMusicPlayer(state: .playing)
        // Fade-out steps 1–10, the wait before its volume is set back 11, fade-in 12–31.
        let steps = FadeSteps(holdingAt: 15)
        let states = Locked<[PlaybackState]>([])
        let arbiter = await disconnectArbiter(player, steps: steps, states: states)
        await pausedForViewer(arbiter)
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await TestWait.until { await steps.count == 15 }
        await arbiter.handleOutputDisconnected()
        await steps.letGo(15)
        await arbiter.waitForResume()
        #expect(await steps.count < 31) // the fade-in's other steps never came
        #expect(await player.state == .paused)
        #expect(await player.uncoveredPauses == 1)
        #expect(await player.volumeLevel == 60)
        #expect(await arbiter.playerState == .paused)
        #expect(states.value.last == .musicIdle)
    }

    @Test("a resume's play refused as the output goes away: neither tried again nor said to have failed, the music stays paused, the user's (R-3 of 1.4.12's review)")
    func refusedResumePlayAsOutputGoes() async {
        let player = MockMusicPlayer(state: .playing)
        let arbiter = await disconnectArbiter(player)
        await pausedForViewer(arbiter)
        await player.setFailPlay(StubError.failed)
        await player.setBeforePlay { await arbiter.handleOutputDisconnected() }
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await TestWait.until { await player.playCallCount == 1 }
        await arbiter.waitForResume()
        #expect(await !arbiter.pausedByUs)
        #expect(await arbiter.pendingResumeID == nil) // not tried again
        #expect(await arbiter.resumeFailure == nil)
        #expect(await player.state == .paused)
        #expect(await player.volumeLevel == 60)
    }

    @Test("a page muted in place of its pause, the output going away as its resume reads the volume: not played, and told its pause is forgotten, so its mute goes once it's paused for real (R-3 of 1.4.12's review)")
    func disconnectBeforeResumePlayForgetsPageMute() async {
        let player = MockMusicPlayer()
        await player.overrideState(.paused)
        await player.setPlaysAnyway(true)
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        let arbiter = PlaybackArbiter(player: MockMutingMusicPlayer(player), configuration: configuration,
                                      debounceScheduler: ManualDebounceScheduler())
        await pausedForViewer(arbiter) // the page muted for it
        let gone = Locked(false)
        await player.setBeforeVolumeAnswer {
            guard !gone.withLock({ was in defer { was = true }; return was }) else { return }
            await arbiter.handleOutputDisconnected()
        }
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await TestWait.until { gone.value }
        await arbiter.waitForResume()
        let log = await player.commandLog
        #expect(!log.contains("play"))
        #expect(log.contains("forgetPause"))
        #expect(await !arbiter.pausedByUs)
    }

    @Test("a page muted in place of its pause, its resume's play refused as the output goes away: told its pause is forgotten, so its mute goes once it's paused for real, not tried again (R-3 of 1.4.12's review)")
    func refusedResumePlayAsOutputGoesForgetsPageMute() async {
        let player = MockMusicPlayer()
        await player.overrideState(.paused)
        await player.setPlaysAnyway(true)
        var configuration = AppConfiguration.testing
        configuration.pausesOnOutputDisconnect = true
        let arbiter = PlaybackArbiter(player: MockMutingMusicPlayer(player), configuration: configuration,
                                      debounceScheduler: ManualDebounceScheduler())
        await pausedForViewer(arbiter) // the page muted for it
        await player.setFailPlay(StubError.failed)
        await player.setBeforePlay { await arbiter.handleOutputDisconnected() }
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await TestWait.until { await player.playCallCount == 1 }
        await arbiter.waitForResume()
        #expect(await player.commandLog.contains("forgetPause"))
        #expect(await arbiter.pendingResumeID == nil)
        #expect(await !arbiter.pausedByUs)
    }

    @Test("a held player's resume, its Auto-Pause off as it resumes (`HeldPauses.end`): the output going away during its fade-in still stops it, the music paused at once, the user's, not played on the next output (F1 of the R-3 fix's review)")
    func disconnectDuringHeldResumeFadeIn() async {
        let player = MockMusicPlayer(state: .playing)
        // Fade-out steps 1–10, the wait before its volume is set back 11, fade-in 12–31.
        let steps = FadeSteps(holdingAt: 15)
        let arbiter = await disconnectArbiter(player, steps: steps)
        await pausedForViewer(arbiter)
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await TestWait.until { await steps.count == 15 }
        await arbiter.setAutoPauseEnabled(false) // as its pause's end is told (`HeldPauses.end`)
        await arbiter.handleOutputDisconnected()
        await steps.letGo(15)
        await arbiter.waitForResume()
        #expect(await steps.count < 31) // the fade-in's other steps never came
        #expect(await player.state == .paused)
        #expect(await player.volumeLevel == 60)
        #expect(await arbiter.playerState == .paused)
    }

    @Test("a resume Auto-Pause going off brings, an app still playing or not: the output going away during its fade-in leaves it playing, as Pause on disconnect follows Auto-Pause (F1 of the R-3 fix's review, A1 of its round 2)",
          arguments: [true, false])
    func disconnectDuringAutoPauseOffResumeLeft(appPlays: Bool) async {
        let player = MockMusicPlayer(state: .playing)
        let steps = FadeSteps(holdingAt: 15)
        let arbiter = await disconnectArbiter(player, steps: steps)
        await pausedForViewer(arbiter)
        // Stopped, its resume waits on the stop grace, which never passes here.
        if !appPlays { await arbiter.sourceChanged("org.example.viewer", playing: false) }
        await arbiter.setAutoPauseEnabled(false) // the music comes back at once
        await TestWait.until { await steps.count == 15 }
        await arbiter.handleOutputDisconnected()
        await steps.letGo(15)
        await arbiter.waitForResume()
        #expect(await steps.count == 31)
        #expect(await player.pauseCallCount == 1) // the viewer's pause only
        #expect(await player.state == .playing)
        #expect(await arbiter.playerState == .playing)
    }

    @Test("once a resume has ended, the output going away pauses the music at once as usual: no resume left that would answer it (R-3 of 1.4.12's review)")
    func disconnectAfterResumePausesAtOnce() async {
        let player = MockMusicPlayer(state: .playing)
        let arbiter = await disconnectArbiter(player)
        await pausedForViewer(arbiter)
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await TestWait.until { await player.playCallCount == 1 }
        await arbiter.waitForResume()
        #expect(await arbiter.resumesOutputGone.isEmpty)
        await arbiter.handleOutputDisconnected()
        #expect(await player.uncoveredPauses == 1)
        #expect(await player.state == .paused)
    }
}
