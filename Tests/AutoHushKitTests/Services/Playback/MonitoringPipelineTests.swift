import CoreAudio
import Foundation
import Testing
@testable import AutoHushKit
import AutoHushTestSupport

/// The pipeline wired as the app wires it, with stand-ins for what it reads
/// from macOS: an app starting to play reaches the arbiter, which pauses the
/// player.
@MainActor
@Suite("MonitoringPipeline", .waitsTimeLimit)
struct MonitoringPipelineTests {
    /// Process IDs no process can have, so the real owner lookup finds none.
    private nonisolated static let playerProcess = AudioProcessInfo(objectID: 1, bundleID: TestPlayer.bundleID, pid: 999_998)
    private nonisolated static let otherApp = AudioProcessInfo(objectID: 2, bundleID: "org.example.viewer", pid: 999_999)

    private struct Setup {
        let processes = MockAudioProcessSnapshotProvider()
        let meter = MockLevelMeter()
        let updates = PipelineUpdates()
        let outputs = MockOutputDisconnects()
        let configuration: AppConfiguration
        let pipeline: MonitoringPipeline

        /// `stopGrace`: how long a playing app must be quiet to count as stopped.
        @MainActor
        /// `playerMute`: mutes the player in place of a pause, as the app's
        /// readers do by default (it can't mute the stand-in player);
        /// `inputAt`: the user's latest input to the player, every start
        /// the user's while `nil`; `debounceScheduler`: the arbiter's waits
        /// (a pause taken over resumed, a refused press's hold), real ones
        /// unless given; `clock`: the pipeline's.
        init(player: any MusicPlayer, detectionMethod: DetectionMethod = .audioLevels,
             stopGrace: TimeInterval = TimingSettings.defaults.stopGrace, pausesOnOutputDisconnect: Bool = false,
             playerMute: @escaping @Sendable (String, @escaping @Sendable () -> Bool) -> (any PlayerMuting)? = {
                 ProcessPlayerMute(bundleID: $0, tapsAllowed: $1)
             }, inputAt: Locked<Date?>? = nil, debounceScheduler: (any PlaybackArbiterDebounceScheduling)? = nil,
             clock: @escaping @Sendable () -> Date = SteadyClock.now) {
            var configuration = AppConfiguration.testTicksOnly
            configuration.sourceStopGrace = stopGrace
            configuration.pausesOnOutputDisconnect = pausesOnOutputDisconnect
            self.configuration = configuration
            processes.processes = [MonitoringPipelineTests.playerProcess, MonitoringPipelineTests.otherApp]
            // The player's stand-in sound follows it: heard while it plays, silent once paused.
            if let mock = player as? MockMusicPlayer {
                meter.follow(MonitoringPipelineTests.playerProcess.objectID, playing: mock.plays, peak: 0.3)
            }
            let updates = updates
            pipeline = MonitoringPipeline(
                player: player,
                configuration: configuration,
                autoPauseEnabled: true,
                ignoredSourceIDs: [],
                detectionMethod: detectionMethod,
                learnedAssertions: [:],
                readers: .standIns(processes: processes, levelMeter: meter, outputDisconnects: outputs, playerMute: playerMute,
                                   playerInput: { _, _ in
                                       { since in inputAt.map { $0.value.map { $0 >= since } ?? false } ?? true }
                                   }),
                debounceScheduler: debounceScheduler,
                clock: clock,
                onStatusUpdate: { updates.all.append($0) }
            )
        }

        /// The other app's sound comes on, loud, as the audio server announces
        /// it; the player is heard too.
        func otherAppPlays() async {
            meter.peaks = [MonitoringPipelineTests.otherApp.objectID: 0.5, MonitoringPipelineTests.playerProcess.objectID: 0.3]
            await TestWait.until { processes.isObserving }
            processes.triggerChange()
        }
    }

    @Test("with Pause on disconnect, the output going away reaches the arbiter, which pauses the player; stopped, the pipeline stops watching")
    func outputDisconnectPausesPlayer() async {
        let player = MockMusicPlayer(state: .playing)
        let setup = Setup(player: player, pausesOnOutputDisconnect: true)
        await setup.pipeline.start()
        #expect(setup.outputs.isWatching)
        setup.outputs.disconnect()
        await TestWait.until { await player.pauseCallCount == 1 }
        setup.pipeline.stop()
        #expect(!setup.outputs.isWatching)
    }

    @Test("the output gone while the Mac sleeps: as it wakes, the watcher says whether it's back, and the player is paused only when it isn't (G-1 of 12-23)",
          arguments: [false, true])
    func outputGoneAsleep(isBack: Bool) async {
        let player = MockMusicPlayer(state: .playing)
        let setup = Setup(player: player, pausesOnOutputDisconnect: true)
        await setup.pipeline.start()
        setup.outputs.isBack.value = isBack
        setup.pipeline.setAsleep(true)
        setup.outputs.disconnect()
        setup.pipeline.setAsleep(false)
        await setup.pipeline.settled()
        #expect(await player.pauseCallCount == (isBack ? 0 : 1))
        setup.pipeline.stop()
    }

    @Test("with Pause on disconnect, paused, an app playing, the output going away: the player starts by itself as AutoHush's pause at once reads it, its report waiting behind that press, the user clicking in it only after that report: the report's time reaches the arbiter, so that start isn't taken for the click after it, and is paused for the app (N1 of the F2 fix's round 12); the same on a pipeline's clock a day behind SteadyClock's: the report is timed on it too (R-4 of the 1.4.16 review)", arguments: [0, -86_400] as [TimeInterval])
    func reportWaitingBehindPressKeepsItsTime(clockOffset: TimeInterval) async throws {
        let player = MockMusicPlayer(state: .paused), inputAt = Locked<Date?>(nil), answers = ManualSleep()
        let setup = Setup(player: player, pausesOnOutputDisconnect: true, inputAt: inputAt,
                          clock: { SteadyClock.now().addingTimeInterval(clockOffset) })
        await setup.pipeline.start()
        await setup.otherAppPlays()
        await TestWait.until { setup.updates.activeSources.last?.map(\.id) == ["org.example.viewer"] }
        #expect(await player.pauseCallCount == 0) // nothing to pause
        await player.setBeforeStateAnswer { // the press's read: held, then answering nothing
            await player.setBeforeStateAnswer(nil)
            await answers.sleep(.zero)
            await player.setUnansweredStateQueries(1)
        }
        setup.outputs.disconnect()
        await TestWait.until { answers.sleeping == 1 }
        await player.userSets(.playing) // it starts: its report queued behind the press
        try await Task.sleep(for: .milliseconds(300))
        inputAt.value = SteadyClock.now().addingTimeInterval(clockOffset) // the user's click, after that report, on the pipeline's clock
        try await Task.sleep(for: .milliseconds(300))
        answers.step()
        await TestWait.until { await player.pauseCallCount == 1 }
        await setup.pipeline.settled()
        #expect(await setup.pipeline.arbiter.pausedByUs)
        setup.pipeline.stop()
    }

    @Test("its clock is the arbiter's, the audio monitor's and the player's input's (R-4 of the 1.4.16 review)")
    func oneClock() async {
        let clock = ManualClock(start: Date(timeIntervalSinceReferenceDate: 1_000)), inputClock = Locked<Date?>(nil)
        let pipeline = MonitoringPipeline(
            player: MockMusicPlayer(state: .paused), configuration: .testTicksOnly, autoPauseEnabled: true, ignoredSourceIDs: [],
            detectionMethod: .audioLevels, learnedAssertions: [:],
            readers: .standIns(playerInput: { _, clock in
                inputClock.value = clock()
                return { _ in true }
            }),
            clock: { clock.now }, onStatusUpdate: { _ in })
        #expect(await pipeline.arbiter.clock() == clock.now)
        #expect(pipeline.monitor.clock() == clock.now)
        #expect(inputClock.value == clock.now)
        pipeline.stop()
    }

    @Test("once started, another app playing pauses the player, and the menu and Diagnostics hear of it; ignored, the music comes back")
    func otherAppPausesPlayer() async {
        let player = MockMusicPlayer(state: .playing)
        let setup = Setup(player: player)
        await setup.pipeline.start()
        await setup.otherAppPlays()
        await TestWait.until { await player.pauseCallCount == 1 }
        await TestWait.until { setup.updates.activeSources.last?.map(\.id) == ["org.example.viewer"] }
        #expect(setup.pipeline.activeAudioReport() == [.init(id: "org.example.viewer", state: .playing, evidence: .level(0.5))])

        setup.pipeline.setIgnoredSources(["org.example.viewer"])
        await TestWait.until { await player.playCallCount == 1 }
        await setup.pipeline.waitForResume()
        #expect(await player.playCallCount == 1)
        setup.pipeline.stop()
    }

    @Test("stopped while it tells the arbiter the Mac sleeps, as it starts, it doesn't observe the player after its stop")
    func stopWhileStartingAsleep() async {
        let player = MockMusicPlayer(state: .playing)
        let setup = Setup(player: player)
        let start = Task { await setup.pipeline.start(asleep: true) }
        await Task.yield() // the start runs up to telling the arbiter
        setup.pipeline.stop()
        #expect(await start.value == false)
        #expect(player.stateReports.observer?.isObserving == false)
    }

    /// Another app playing paused the player, which `setup` started.
    private func pausedForOtherApp(_ setup: Setup, _ mock: MockMusicPlayer) async {
        await setup.pipeline.start()
        await setup.otherAppPlays()
        await TestWait.until { setup.updates.playback.last == .pausedByMonitor }
        #expect(await mock.pauseCallCount == 1)
    }

    /// Auto-Pause off brings the music back, though the app still plays;
    /// measured again as it plays, so the next pause hears it.
    private func autoPauseOff(_ setup: Setup, _ mock: MockMusicPlayer) async {
        setup.pipeline.setAutoPauseEnabled(false)
        await TestWait.until { await mock.playCallCount == 1 }
        await setup.pipeline.waitForResume()
        setup.processes.triggerChange()
        await setup.pipeline.eventsDelivered()
    }

    @Test("held resumes reach the arbiter: nothing resumes, not even with Auto-Pause off, until they're let go")
    func heldResumesReachArbiter() async {
        let mock = MockMusicPlayer(state: .playing)
        let setup = Setup(player: mock)
        await pausedForOtherApp(setup, mock)
        setup.pipeline.holdResumes(true)
        setup.pipeline.setAutoPauseEnabled(false)
        await setup.pipeline.settled()
        #expect(await mock.playCallCount == 0)
        setup.pipeline.holdResumes(false)
        await TestWait.until { await mock.playCallCount == 1 }
        setup.pipeline.stop()
    }

    @Test("a call that came into the pause taken over reaches the arbiter, and only then (C-1 of 1.4.7's review)", arguments: [false, true])
    func callDuringPauseTakenOver(_ call: Bool) async {
        // The waits by hand: a run that stalls doesn't resume the pause taken
        // over before its call is read (T-1 of 12-23).
        let setup = Setup(player: MockMusicPlayer(state: .paused), debounceScheduler: ManualDebounceScheduler())
        #expect(await setup.pipeline.start(takingOverPause: true, pauseHold: PauseHold(call: call)))
        #expect(await setup.pipeline.arbiter.pause.call == call)
        setup.pipeline.stop()
    }

    @Test("taken back while its real pause was pressed as the output went away, once running it presses that pause again, held for its answer; taken back otherwise, nothing is pressed (R-1 of 1.4.12's review)",
          arguments: [false, true])
    func takenBackDuringOutputGoneCheck(_ outputGone: Bool) async {
        let player = MockMusicPlayer(state: .playing, failPauseWith: MusicPlayerError.playerCommandFailed(.pressFailed))
        let mute = FakePlayerMute()
        // The waits by hand: a run that stalls ends neither the pause taken
        // over (its resume) nor the refused press's hold (B-1 of 12-08).
        let setup = Setup(player: player, pausesOnOutputDisconnect: true, playerMute: { _, _ in mute },
                          debounceScheduler: ManualDebounceScheduler())
        #expect(await setup.pipeline.start(takingOverPause: true,
                                           pauseHold: PauseHold(mute: .tap(whileQuiet: false), outputGone: outputGone)))
        if outputGone {
            await TestWait.until { await player.pauseCallCount == 1 }
            #expect(await setup.pipeline.arbiter.outputGoneCheckUnderWay) // held through the sound's move
            #expect(mute.unmuteCount == 0)
        } else {
            await setup.pipeline.settled()
            #expect(await player.pauseCallCount == 0)
        }
        setup.pipeline.stop()
    }

    @Test("its pause pressed as the output went away by the monitoring it was taken back from, after its hold was read: pressed again here as it's handed over, held for its answer (R4 of the 1.4.12 fixes' review)")
    func outputGoneWhileHandedOver() async {
        let player = MockMusicPlayer(state: .playing, failPauseWith: MusicPlayerError.playerCommandFailed(.pressFailed))
        let mute = FakePlayerMute()
        // The waits by hand: a run that stalls ends neither the pause taken
        // over (its resume) nor the refused press's hold (B-1 of 12-08).
        let setup = Setup(player: player, pausesOnOutputDisconnect: true, playerMute: { _, _ in mute },
                          debounceScheduler: ManualDebounceScheduler())
        #expect(await setup.pipeline.start(takingOverPause: true, pauseHold: PauseHold(mute: .tap(whileQuiet: false))))
        setup.pipeline.outputGoneWhileHandedOver()
        #expect(setup.pipeline.outputGonePressUnderWay) // queued (R3-3 of the 1.4.12 fixes' review)
        await TestWait.until { await player.pauseCallCount == 1 }
        #expect(await setup.pipeline.arbiter.outputGoneCheckUnderWay) // held through the sound's move
        #expect(setup.pipeline.outputGonePressUnderWay) // pressed, its end not told
        #expect(mute.unmuteCount == 0)
        setup.pipeline.stop()
    }

    @Test("a press as the output went away, queued as its pause is handed on, is told as under way at once, until its end has reached the app behind what its arbiter told of it: here its pause taken, the user's (R3-3, R8-2 of the 1.4.12 fixes' review)")
    func outputGonePressToldUnderWay() async {
        let player = MockMusicPlayer(state: .paused)
        // The waits by hand: a run that stalls doesn't resume the pause taken
        // over before it's handed on (B-1 of 12-08).
        let setup = Setup(player: player, debounceScheduler: ManualDebounceScheduler())
        let pipeline = setup.pipeline
        #expect(await pipeline.start(takingOverPause: true))
        #expect(!pipeline.outputGonePressUnderWay)
        pipeline.outputGoneWhileHandedOver()
        #expect(pipeline.outputGonePressUnderWay) // before its arbiter has it
        await TestWait.until { !pipeline.outputGonePressUnderWay }
        // Its end, the user's, told before.
        #expect(setup.updates.all.contains { if case .holdsPause(false) = $0 { true } else { false } })
        #expect(await player.playCallCount == 0)
        pipeline.stop()
    }

    @Test("whether a kept mute is shown reaches the arbiter")
    func keptMuteShownReachesArbiter() async {
        let setup = Setup(player: MockMusicPlayer())
        setup.pipeline.setKeptMuteShown(false)
        await setup.pipeline.settled()
        #expect(await setup.pipeline.arbiter.keptMuteShown == false)
        setup.pipeline.stop()
    }

    @Test("Auto-Pause reaches the arbiter: off, the music comes back though the app still plays; on again, it's paused again")
    func autoPauseReachesArbiter() async {
        let mock = MockMusicPlayer(state: .playing)
        let setup = Setup(player: mock, stopGrace: 0)
        await pausedForOtherApp(setup, mock)
        await autoPauseOff(setup, mock)
        setup.pipeline.setAutoPauseEnabled(true)
        await TestWait.until { await mock.pauseCallCount == 2 }
        setup.pipeline.stop()
    }

    @Test("new timings reach the arbiter: Auto-Pause back on pauses as soon as they say, not after the old minute")
    func timingsReachArbiter() async {
        let mock = MockMusicPlayer(state: .playing)
        // A minute: Auto-Pause back on pauses only after it, unless shorter timings reached the arbiter.
        let setup = Setup(player: mock, stopGrace: 60)
        await pausedForOtherApp(setup, mock)
        await autoPauseOff(setup, mock)
        var shorter = setup.configuration
        shorter.sourceStopGrace = 0
        setup.pipeline.setConfiguration(shorter)
        setup.pipeline.setAutoPauseEnabled(true)
        await TestWait.until { await mock.pauseCallCount == 2 }
        setup.pipeline.stop()
    }

    @Test("the user's pause reaches the arbiter: once the app ignored counts again, nothing is paused or played, the pause is theirs")
    func usersPauseReachesArbiter() async {
        let mock = MockMusicPlayer(state: .playing)
        let setup = Setup(player: mock)
        await pausedForOtherApp(setup, mock)
        // The app ignored, it no longer counts: the pause ends and the music comes back.
        setup.pipeline.setIgnoredSources([Self.otherApp.bundleID])
        await TestWait.until { await mock.playCallCount == 1 }
        await setup.pipeline.waitForResume()
        // The user pauses it: its observer tells the arbiter.
        await mock.userSets(.paused)
        await TestWait.until { setup.updates.playback.last == .musicIdle }
        setup.pipeline.setIgnoredSources([])
        await setup.pipeline.settled()
        #expect(await mock.pauseCallCount == 1)
        #expect(await mock.playCallCount == 1)
        setup.pipeline.stop()
    }

    @Test("the user's play reaches the arbiter: played while the app is ignored, it can't be paused once the app counts again, and the menu hears why")
    func usersPlayReachesArbiter() async {
        let mock = MockMusicPlayer(state: .paused)
        await mock.setFailPause(MusicPlayerError.playerCommandFailed(.pressIgnored))
        let setup = Setup(player: mock)
        await setup.pipeline.start()
        setup.pipeline.setIgnoredSources([Self.otherApp.bundleID])
        await setup.otherAppPlays()
        await mock.userSets(.playing)
        await TestWait.until { setup.updates.playback.last == .musicPlaying }
        setup.pipeline.setIgnoredSources([])
        await TestWait.until { !setup.updates.pauseFailures.isEmpty }
        #expect(setup.updates.pauseFailures == [.playerCommandFailed(.pressIgnored)])
        setup.pipeline.stop()
    }

    @Test("started while the Mac sleeps, nothing is paused")
    func startedAsleep() async {
        let player = MockMusicPlayer(state: .playing)
        let setup = Setup(player: player)
        await setup.pipeline.start(asleep: true)
        await setup.otherAppPlays()
        await setup.pipeline.eventsDelivered()
        #expect(await player.pauseCallCount == 0)
        setup.pipeline.stop()
    }

    @Test("a wake while it starts asleep isn't lost: an app playing then pauses the player")
    func wakeWhileStarting() async {
        let player = MockMusicPlayer(state: .playing)
        let setup = Setup(player: player)
        let starting = Task { await setup.pipeline.start(asleep: true) }
        await Task.yield() // it has begun
        setup.pipeline.setAsleep(false)
        _ = await starting.value
        await setup.otherAppPlays()
        await TestWait.until { await player.pauseCallCount == 1 }
        setup.pipeline.stop()
    }

    @Test("stopped as the player's pause is pressed, it's done stopping only once that pause played the player again (before AutoHush quits)")
    func stopDuringPauseWaitsForIt() async {
        let player = MockMusicPlayer(state: .playing), pressed = ManualSleep()
        await player.setBeforeStateAnswer { // its pause pressed: shown once the test says
            if await player.pauseCallCount == 1 { await pressed.sleep(.zero) }
        }
        let setup = Setup(player: player)
        await setup.pipeline.start()
        await setup.otherAppPlays()
        await TestWait.until { pressed.sleeping == 1 }
        let stopping = Task { await setup.pipeline.stopAndRestoreVolume() }
        await TestWait.until { await setup.pipeline.arbiter.isShutDown }
        pressed.timeIsUp()
        await stopping.value
        #expect(await player.playCallCount == 1)
        #expect(await player.state == .playing)
    }

    @Test("a play its observer reports while the pipeline asks the player's state, as it starts, stands: the monitor knows it plays")
    func reportWhileStartingStands() async {
        let player = MockMusicPlayer(state: .paused)
        await player.setUnansweredStateQueries(1) // busy as it starts: no answer
        let answers = ManualSleep()
        await player.setBeforeStateAnswer { await answers.sleep(.zero) }
        let setup = Setup(player: player)
        let starting = Task { await setup.pipeline.start() }
        await TestWait.until { answers.sleeping == 1 }
        await player.setBeforeStateAnswer(nil)
        await player.userSets(.playing) // its observer says so
        answers.step()
        _ = await starting.value
        let monitor = setup.pipeline.monitor
        #expect(await monitor.queue.run { monitor.playerPlayingSince != nil })
        setup.pipeline.stop()
    }

    @Test("stopping stops watching the audio processes and their levels; stopped while it starts, it never watches them")
    func stopEndsMonitoring() async {
        let setup = Setup(player: MockMusicPlayer(state: .playing))
        await setup.pipeline.start()
        await TestWait.until { setup.processes.isObserving }
        await setup.pipeline.stopAndRestoreVolume()
        setup.processes.flush()
        #expect(!setup.processes.isObserving)
        #expect(setup.meter.stopAllCount >= 1)

        // Stopped while it asks the player's state, as it starts; then while
        // it asks again, to take a pause over.
        for takingOver in [false, true] {
            let player = MockMusicPlayer(state: .paused)
            let answers = ManualSleep()
            await player.setBeforeStateAnswer { await answers.sleep(.zero) }
            let stopped = Setup(player: player)
            let starting = Task { await stopped.pipeline.start(takingOverPause: takingOver) }
            await TestWait.until { answers.sleeping == 1 }
            if takingOver {
                answers.step()
                await TestWait.until { answers.sleeping == 1 }
            }
            await stopped.pipeline.stopAndRestoreVolume()
            answers.step()
            #expect(await starting.value == false)
            await stopped.pipeline.eventsDelivered() // the monitor's queue has nothing left to do
            #expect(!stopped.processes.isObserving)
        }
    }

    @Test("AntiDot mode turns a player's own taps off, with either way of detecting, and measuring turns them back on",
          arguments: [DetectionMethod.playbackSignals, .openStreams])
    func antiDotModeTurnsTapsOff(antiDot: DetectionMethod) async {
        let player = MockMutingMusicPlayer(MockMusicPlayer())
        let setup = Setup(player: player, detectionMethod: antiDot)
        #expect(!player.tapsAreAllowed)
        setup.pipeline.setDetectionMethod(.audioLevels)
        #expect(player.tapsAreAllowed)
        setup.pipeline.setDetectionMethod(antiDot)
        #expect(!player.tapsAreAllowed) // AntiDot mode promises no taps, whichever way it detects
        setup.pipeline.stop()
    }

    @Test("AntiDot mode, chosen while the monitoring runs, stops the player's mute in place of a pause; measuring allows it again",
          arguments: [DetectionMethod.playbackSignals, .openStreams])
    func antiDotModeStopsPlayerMute(antiDot: DetectionMethod) async {
        let allowed = Locked<(@Sendable () -> Bool)?>(nil)
        let setup = Setup(player: MockMusicPlayer(), playerMute: { _, tapsAllowed in
            allowed.value = tapsAllowed
            return FakePlayerMute(allowed: tapsAllowed)
        })
        #expect(allowed.value?() == true)
        setup.pipeline.setDetectionMethod(antiDot)
        #expect(allowed.value?() == false)
        setup.pipeline.setDetectionMethod(.audioLevels)
        #expect(allowed.value?() == true)
        setup.pipeline.stop()
    }
}
