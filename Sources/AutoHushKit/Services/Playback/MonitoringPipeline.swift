import Foundation
import os

/// Everything one start creates (see GLOSSARY.md) — arbiter, audio monitor
/// and player observer — wired together, started and torn down as a unit.
/// The engine's front door: the app makes its monitoring only through it,
/// so `AudioMonitor` and `PlaybackArbiter` stay internal (X19, the full
/// check, 2026-10-20).
///
/// Commands to the arbiter (player state changes, auto-pause on/off) and
/// status updates for the menu each travel through a single ordered stream,
/// so neither side can see them out of order.
@MainActor
package final class MonitoringPipeline {
    /// What the app tells the arbiter.
    private enum ArbiterCommand: Sendable {
        /// With when it came: it may wait behind a press that takes
        /// seconds, and a start is judged by the user's input before it
        /// (N1 of the F2 fix's round 12).
        case playerState(PlayerState, at: Date)
        case autoPause(Bool)
        case configuration(AppConfiguration)
        /// With its number (see `PlaybackArbiter.setAsleep`).
        case asleep(Bool, change: Int)
        case resumesHeld(Bool)
        case keptMuteShown(Bool)
        case outputDisconnected
        /// A pause taken back during an output-gone check, its disconnect
        /// handled again (`PlaybackArbiter.handleOutputGoneTakenBack`);
        /// `handedOver`: that check began only after the take-back's hold
        /// was read, or that take-back gave it back to the monitoring it
        /// kept again (`outputGoneWhileHandedOver`).
        case outputGoneTakenBack(handedOver: Bool)
        case tapsAllowed(Bool)
        case retryResume
        case retryPause
        case unmuteInstead
        /// Nothing for the arbiter: resumed once the commands sent before it
        /// have reached it (`settled`).
        case delivered(CheckedContinuation<Void, Never>)
    }

    /// What reaches the app, in order: the arbiter's and the monitor's
    /// updates, and the end of each press `outputGoneWhileHandedOver`
    /// queued, behind what its arbiter told of it (`outputGonePressUnderWay`).
    private enum StatusEvent: Sendable {
        case update(MonitoringStatusUpdate)
        case outputGonePressHandled
    }

    /// Internal for tests, which look at where it stands.
    let arbiter: PlaybackArbiter
    /// Internal for tests, which look at what it was told.
    let monitor: AudioMonitor
    /// Told whether it may tap its sound, when it can (see `allowTaps`).
    private let tapsPlayer: any TapsAllowingPlayer?
    /// Whether the player may be muted through a tap (`PlayerMuting`): not
    /// in AntiDot mode.
    private let tapsAllowed: OSAllocatedUnfairLock<Bool>
    private let playerObserver: any PlayerStateObserving
    /// How many states the player's observer reported: one that came while
    /// `start` read the player's state is newer than that read.
    private let playerReports: OSAllocatedUnfairLock<Int>
    private let outputDisconnects: any OutputDisconnectWatching
    private let arbiterCommands: AsyncStream<ArbiterCommand>.Continuation
    private let statusUpdates: AsyncStream<StatusEvent>.Continuation
    /// The presses `outputGoneWhileHandedOver` queued whose end hasn't
    /// reached the app yet (`outputGonePressUnderWay`).
    private let handedOverPresses: OSAllocatedUnfairLock<Int>
    private let forwarders: [Task<Void, Never>]
    /// Started by `stop()`: the arbiter stopping, which sets back a faded volume.
    private var shutdown: Task<Void, Never>?
    /// Numbers each sleep and wake told to the arbiter, which reach it by two
    /// ways (directly from `start`, and through the commands).
    private var sleepChanges = 0
    private var isStopped: Bool { shutdown != nil }

    /// What the audio monitor reads from macOS; tests stand in for it.
    package struct Readers {
        let processes: any AudioProcessSnapshotProviding
        let levelMeter: any AudioLevelMetering?
        let audioCapturePermission: any AudioCapturePermissionChecking
        let powerAssertions: any PowerAssertionReading
        /// When the output in use goes away (Pause on disconnect).
        let outputDisconnects: any OutputDisconnectWatching
        /// Mutes the player with this bundle ID while taps are allowed, in
        /// place of a pause that didn't take, a start by itself, or a refused one.
        let playerMute: @Sendable (String, @escaping @Sendable () -> Bool) -> (any PlayerMuting)?
        /// For the player with this bundle ID: whether the user pressed a
        /// key or clicked in it, while it was already in front, after a
        /// moment (media keys don't count), timed on the pipeline's clock.
        let playerInput: @Sendable (String, @escaping @Sendable () -> Date) -> @Sendable (Date) -> Bool

        package init(
            processes: any AudioProcessSnapshotProviding = HALAudioProcessSnapshotProvider(),
            levelMeter: any AudioLevelMetering? = ProcessTapLevelMeter(),
            audioCapturePermission: any AudioCapturePermissionChecking = TCCAudioCapturePermission(),
            powerAssertions: any PowerAssertionReading = IOKitPowerAssertionReader(),
            outputDisconnects: any OutputDisconnectWatching = CoreAudioOutputDisconnectWatcher(),
            playerMute: @escaping @Sendable (String, @escaping @Sendable () -> Bool) -> (any PlayerMuting)? = {
                ProcessPlayerMute(bundleID: $0, tapsAllowed: $1)
            },
            playerInput: @escaping @Sendable (String, @escaping @Sendable () -> Date) -> @Sendable (Date) -> Bool = {
                bundleID, clock in
                let input = PlayerInput(bundleID: bundleID, clock: clock)
                return { input.since($0) }
            }
        ) {
            self.playerMute = playerMute
            self.playerInput = playerInput
            self.processes = processes
            self.levelMeter = levelMeter
            self.audioCapturePermission = audioCapturePermission
            self.powerAssertions = powerAssertions
            self.outputDisconnects = outputDisconnects
        }
    }

    /// `hostedApp` names a process's app when its program doesn't (see
    /// `ProcessAudioSourceIdentifier`). `resumesHeld`: it starts with
    /// resumes held (see `holdResumes`). `volumeLeveler` lowers the Mac's
    /// volume as the music resumes after quieter apps (Settings → Behavior):
    /// the app's one, which every monitoring shares. `outputGonePresses`:
    /// the session's one, which every monitoring shares, so a player's real
    /// pause pressed as the output went away, or for a pause held already,
    /// is pressed by one of them at a time (R5 of the 1.4.12 fixes'
    /// review). `debounceScheduler`: the
    /// arbiter's waits before a deferred decision, real ones unless given
    /// (tests end them themselves: B-1 of 12-08). `clock`: the times of the
    /// arbiter and of what hands it times (the monitor, the player's input,
    /// its reports), one that never steps back unless a test's (R20-3; one
    /// for all, so a test can tell each takes it: R-4 of the 1.4.16 review).
    package init(
        player: any MusicPlayer,
        hostedApp: @escaping @Sendable (pid_t) -> AudioSource? = { _ in nil },
        configuration: AppConfiguration,
        autoPauseEnabled: Bool,
        resumesHeld: Bool = false,
        ignoredSourceIDs: Set<String>,
        detectionMethod: DetectionMethod,
        learnedAssertions: [String: AnnouncedAssertions],
        volumeLeveler: any ResumeLeveling? = nil,
        outputGonePresses: OutputGonePresses = OutputGonePresses(),
        readers: Readers = Readers(),
        debounceScheduler: (any PlaybackArbiterDebounceScheduling)? = nil,
        clock: @escaping @Sendable () -> Date = SteadyClock.now,
        onStatusUpdate: @escaping @MainActor (MonitoringStatusUpdate) -> Void
    ) {
        let (statusStream, statusUpdates) = AsyncStream.makeStream(of: StatusEvent.self)
        let (commandStream, arbiterCommands) = AsyncStream.makeStream(of: ArbiterCommand.self)

        // The arbiter decides when audio levels are needed; the monitor, created
        // after it, captures audio only then.
        let monitorLink = MonitorLink()
        let tapsAllowed = OSAllocatedUnfairLock(initialState: Self.allowsTaps(detectionMethod))
        self.tapsAllowed = tapsAllowed
        let arbiter = PlaybackArbiter(
            player: player,
            configuration: configuration,
            debounceScheduler: debounceScheduler ?? TaskSleepDebounceScheduler(),
            clock: clock,
            uptime: Uptime.now,
            autoPauseEnabled: autoPauseEnabled,
            resumesHeld: resumesHeld,
            onStatusUpdate: { statusUpdates.yield(.update($0)) },
            onAudioLevelsNeededChange: { monitorLink.monitor?.setAudioLevelsNeeded($0) },
            onPausedByUsChange: { monitorLink.monitor?.setMusicPaused($0) },
            volumeLeveler: volumeLeveler,
            resumeOffset: { await monitorLink.monitor?.resumeOffsetDB() },
            hearsPlayer: { since in await monitorLink.monitor?.playerHearing(since: since) ?? .unknown },
            quietAppPlaysAgain: { await monitorLink.monitor?.listenToQuietApps() ?? false },
            appsNotMeasuredYet: { await monitorLink.monitor?.appsNotMeasuredYet() ?? [] },
            inputToPlayer: readers.playerInput(player.bundleID, clock),
            playerMute: readers.playerMute(player.bundleID) { tapsAllowed.withLock { $0 } },
            tapsAllowed: { tapsAllowed.withLock { $0 } },
            outputGonePresses: outputGonePresses,
            goneOutputIsBack: { [outputDisconnects = readers.outputDisconnects] in await outputDisconnects.isGoneOutputBack() }
        )
        let monitor = AudioMonitor(
            configuration: configuration,
            arbiter: arbiter,
            snapshotProvider: readers.processes,
            levelMeter: readers.levelMeter,
            audioCapturePermission: readers.audioCapturePermission,
            sourceIdentifier: ProcessAudioSourceIdentifier(hostedApp: hostedApp),
            ignoredSourceIDs: ignoredSourceIDs,
            powerAssertions: readers.powerAssertions,
            learnedAssertions: learnedAssertions,
            onAssertionsLearned: { statusUpdates.yield(.update(.learnedAssertions($0, $1))) },
            detectionMethod: detectionMethod,
            audioLevelsNeeded: false, // until the arbiter knows the player's state
            clock: clock,
            uptime: Uptime.now,
            onActiveSourcesChange: { statusUpdates.yield(.update(.activeSources($0))) },
            onDetectionModeChange: { statusUpdates.yield(.update(.detection($0))) }
        )
        monitorLink.monitor = monitor
        tapsPlayer = player as? any TapsAllowingPlayer
        Self.allowTaps(for: tapsPlayer, in: detectionMethod)
        let playerReports = OSAllocatedUnfairLock(initialState: 0)
        self.playerReports = playerReports
        self.playerObserver = player.makeStateObserver { [weak monitor] state in
            playerReports.withLock { $0 += 1 }
            arbiterCommands.yield(.playerState(state, at: clock()))
            monitor?.setPlayerPlaying(state == .playing)
        }
        self.arbiter = arbiter
        self.monitor = monitor
        self.outputDisconnects = readers.outputDisconnects
        self.arbiterCommands = arbiterCommands
        self.statusUpdates = statusUpdates
        let handedOverPresses = OSAllocatedUnfairLock(initialState: 0)
        self.handedOverPresses = handedOverPresses
        self.forwarders = [
            Task {
                for await command in commandStream {
                    switch command {
                    case .playerState(let state, let at): await arbiter.handlePlayerStateChange(state, reportedAt: at)
                    case .autoPause(let enabled):  await arbiter.setAutoPauseEnabled(enabled)
                    case .configuration(let configuration): await arbiter.setConfiguration(configuration)
                    case .asleep(let asleep, let change): await arbiter.setAsleep(asleep, change: change)
                    case .resumesHeld(let held): await arbiter.holdResumes(held)
                    case .keptMuteShown(let shown): await arbiter.setKeptMuteShown(shown)
                    case .outputDisconnected: await arbiter.handleOutputDisconnected()
                    case .outputGoneTakenBack(let handedOver):
                        await arbiter.handleOutputGoneTakenBack(handedOver: handedOver)
                        // Its end, once what the arbiter told of it has gone
                        // before (R3-3, R8-2 of the 1.4.12 fixes' review).
                        if handedOver { statusUpdates.yield(.outputGonePressHandled) }
                    case .tapsAllowed(let allowed): await arbiter.setTapsAllowed(allowed)
                    case .retryResume: await arbiter.retryResume()
                    case .retryPause: await arbiter.retryPause()
                    case .unmuteInstead: await arbiter.unmuteInstead()
                    case .delivered(let continuation): continuation.resume()
                    }
                }
            },
            Task { @MainActor in
                for await event in statusStream {
                    switch event {
                    case .update(let update): onStatusUpdate(update)
                    case .outputGonePressHandled: handedOverPresses.withLock { $0 -= 1 }
                    }
                }
            },
        ]
    }

    /// Observes the player, seeds the arbiter with its live state, takes over
    /// a pause handed over by the AutoHush before this one when asked to, then
    /// starts audio monitoring — unless `stop()` was called in the meantime.
    /// `true` when it took a pause over (`takingOverPause`, and the player is
    /// paused, or muted again as `pauseHold` says, a call having come into
    /// it when it says so: see `PlaybackArbiter.takeOverPause`). Started
    /// while the Mac sleeps (`asleep`), the arbiter knows it before any app
    /// reaches it; a wake told meanwhile wins, though it may reach the
    /// arbiter first (the changes are numbered).
    @discardableResult
    package func start(takingOverPause: Bool = false, pauseHold: PauseHold = PauseHold(),
                       asleep: Bool = false) async -> Bool {
        if asleep {
            sleepChanges += 1
            await arbiter.setAsleep(true, change: sleepChanges)
            // Stopped meanwhile: its observer, stopped already, isn't started.
            guard !isStopped else { return false }
        }
        // Observe before seeding so no state change can slip in between.
        playerObserver.start()
        let reports = playerReports.withLock { $0 }
        let initialState = await arbiter.refreshPlaybackState()
        guard !isStopped else { return false }
        // Before monitoring starts, so the apps it finds see the pause as ours.
        let tookOver = takingOverPause
            ? await arbiter.takeOverPause(pauseHold: pauseHold) : false
        guard !isStopped else { return tookOver }
        // A report meanwhile told the monitor already, and is newer.
        if playerReports.withLock({ $0 }) == reports { monitor.setPlayerPlaying(initialState == .playing) }
        monitor.start()
        let commands = arbiterCommands
        outputDisconnects.start { commands.yield(.outputDisconnected) }
        // Taken back as its real pause was pressed as the output went away:
        // pressed and answered again, now that the apps and its sound are
        // measured, behind the commands as that disconnect's own (R-1 of
        // 1.4.12's review).
        if tookOver, pauseHold.outputGone { commands.yield(.outputGoneTakenBack(handedOver: false)) }
        return tookOver
    }

    /// The pause it holds was pressed as the output went away by a
    /// monitoring that held it before, none pressing it again since: the
    /// one it was taken back from, after the take-back read its hold, an
    /// earlier take-back's, or one stopped meanwhile
    /// (`HeldPauses.handOver`, `takeOutputGoneSeen`); or, this one kept
    /// again as another player is chosen, by one a take-back of its player
    /// took that press from (`HeldPauses.choose`, `giveBackOutputGone`):
    /// pressed and answered again here, as one taken back during that check
    /// (R4, R4-1, R5-1, R6-1 of the 1.4.12 fixes' review).
    package func outputGoneWhileHandedOver() {
        guard case .enqueued = arbiterCommands.yield(.outputGoneTakenBack(handedOver: true)) else { return }
        handedOverPresses.withLock { $0 += 1 }
    }

    /// A press `outputGoneWhileHandedOver` queued is under way, its end not
    /// told yet, behind what its arbiter told of it: the pause it holds
    /// isn't handed over at a quit meanwhile, as one whose check the arbiter
    /// told of (`PauseHold.outputGone`; R3-3, R8-2 of the 1.4.12 fixes' review).
    package var outputGonePressUnderWay: Bool { handedOverPresses.withLock { $0 > 0 } }

    package func stop() {
        stop(handingOver: false)
    }

    /// Stops; `handingOver`: the monitoring started for the same player
    /// object in its place has taken its pause over, so a mute of the
    /// player's own holding it is that one's now, and stays (its observer
    /// and its arbiter lift only what's theirs: `PlaybackArbiter.shutdown`).
    package func stop(handingOver: Bool) {
        guard !isStopped else { return }
        playerObserver.stop(handingOver: handingOver)
        monitor.stop()
        outputDisconnects.stop()
        arbiterCommands.finish()
        statusUpdates.finish()
        forwarders.forEach { $0.cancel() }
        let arbiter = arbiter
        shutdown = Task { await arbiter.shutdown(handingOver: handingOver) }
    }

    /// Stops as the Mac goes to sleep, once its arbiter has been told: it
    /// won't follow its player after waking, so a player muted in place of
    /// its pause is paused for real first, as the chosen one is
    /// (`PlaybackArbiter.setAsleep`; K1a-4 of 12-23). Told directly, as
    /// `start` does, ahead of the commands on their way: it ends with it.
    package func stopForSleep() async {
        guard !isStopped else { return }
        sleepChanges += 1
        await arbiter.setAsleep(true, change: sleepChanges)
        await arbiter.releaseMuteForgottenInSleep()
        stop()
    }

    /// Stops, and waits until a faded-down player has its volume back, and
    /// until the pause under way ends: one pressed as it stopped plays the
    /// player again (`PlaybackArbiter.pauseMusicIfNeeded`), before AutoHush quits.
    package func stopAndRestoreVolume() async {
        stop()
        await shutdown?.value
        await arbiter.waitForPause()
    }

    /// Returns once no resume is under way, the music fading back in
    /// included (see `PlaybackArbiter.waitForResume`).
    package func waitForResume() async {
        await arbiter.waitForResume()
    }

    package func setAutoPauseEnabled(_ enabled: Bool) {
        arbiterCommands.yield(.autoPause(enabled))
    }

    /// The Mac goes to sleep, or woke up: see `PlaybackArbiter.setAsleep`.
    package func setAsleep(_ asleep: Bool) {
        sleepChanges += 1
        arbiterCommands.yield(.asleep(asleep, change: sleepChanges))
    }

    /// Holds resumes, or lets them happen again: see
    /// `PlaybackArbiter.holdResumes`.
    package func holdResumes(_ held: Bool) {
        arbiterCommands.yield(.resumesHeld(held))
    }

    /// Whether a mute kept with no app playing is shown, with Unmute: see
    /// `PlaybackArbiter.setKeptMuteShown`.
    package func setKeptMuteShown(_ shown: Bool) {
        arbiterCommands.yield(.keptMuteShown(shown))
    }

    /// Try Again on the menu's "Couldn't resume" (`PlaybackArbiter.retryResume`).
    package func retryResume() {
        arbiterCommands.yield(.retryResume)
    }

    /// Try Again in the alert after the menu's "Couldn't pause"
    /// (`PlaybackArbiter.retryPause`).
    package func retryPause() {
        arbiterCommands.yield(.retryPause)
    }

    /// Unmute on the player card (the menu's or Settings'), for a player muted in place of its pause
    /// (`PlaybackArbiter.unmuteInstead`).
    package func unmuteInstead() {
        arbiterCommands.yield(.unmuteInstead)
    }

    /// Applies new timings and thresholds live.
    package func setConfiguration(_ configuration: AppConfiguration) {
        monitor.setConfiguration(configuration)
        arbiterCommands.yield(.configuration(configuration))
    }

    package func setDetectionMethod(_ method: DetectionMethod) {
        monitor.setDetectionMethod(method)
        Self.allowTaps(for: tapsPlayer, in: method)
        let allowed = Self.allowsTaps(method)
        tapsAllowed.withLock { $0 = allowed }
        arbiterCommands.yield(.tapsAllowed(allowed)) // a mute standing for a pause is lifted
    }

    /// AntiDot mode promises no audio taps, with either of its ways of
    /// detecting: a player that mutes itself through one (a web app that
    /// refuses to pause) doesn't then, nor listens to itself first, and one
    /// with backups knows it can't be muted in place of a pause.
    private static func allowTaps(for player: any TapsAllowingPlayer?, in method: DetectionMethod) {
        player?.allowTaps(Self.allowsTaps(method))
    }

    /// Only while audio levels are measured: AntiDot mode is off.
    static func allowsTaps(_ method: DetectionMethod) -> Bool { !method.isAntiDot }

    package func setIgnoredSources(_ ids: Set<String>) {
        monitor.setIgnoredSources(ids)
    }

    package func activeAudioReport() -> [ActiveAudioReport.Entry] {
        monitor.activeAudioReport()
    }

    /// Returns once what the monitor has seen so far has reached the
    /// arbiter (see `AudioMonitor.eventsDelivered`); tests use it.
    func eventsDelivered() async {
        await monitor.eventsDelivered()
    }

    /// Returns once the commands sent before it and what the monitor has
    /// seen have reached the arbiter, and the arbiter has nothing left
    /// running (`PlaybackArbiter.waitUntilIdle`); tests use it to check that
    /// something didn't happen without waiting out a time limit. Stopped,
    /// no command reaches it, and it doesn't wait for them.
    func settled() async {
        await withCheckedContinuation { continuation in
            if case .terminated = arbiterCommands.yield(.delivered(continuation)) { continuation.resume() }
        }
        await monitor.eventsDelivered()
        await arbiter.waitUntilIdle()
    }
}

/// Lets the arbiter reach the monitor that is created after it.
///
/// Unchecked: `monitor` is set once, in `MonitoringPipeline.init`, right
/// after the monitor is made and before any command can reach the arbiter;
/// after that it's only read, by the arbiter's callbacks, which run only
/// from commands (a weak load is atomic). Never set it again: a monitor
/// rebuilt in place would race with those reads.
private final class MonitorLink: @unchecked Sendable {
    weak var monitor: AudioMonitor?
}
