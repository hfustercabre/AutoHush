import Foundation
import AutoHushKit

/// A player's monitoring, as the player session runs it: a
/// `MonitoringPipeline`; tests stand in for it.
@MainActor
protocol SessionMonitoring: HeldMonitoring {
    /// Starts it, taking over a pause handed over when `takingOverPause`,
    /// held as `pauseHold` says: muted again so when it's found playing (or
    /// heard as it says it's paused: `PlaybackArbiter.takeOverPause`), a
    /// call having come into it; `true` when it took one over (see
    /// `MonitoringPipeline.start`).
    @discardableResult
    func start(takingOverPause: Bool, pauseHold: PauseHold, asleep: Bool) async -> Bool
    func setAsleep(_ asleep: Bool)
    func setConfiguration(_ configuration: AppConfiguration)
    func activeAudioReport() -> [ActiveAudioReport.Entry]
    /// Try Again on "Couldn't resume": see `MonitoringPipeline.retryResume`.
    func retryResume()
    /// Try Again after "Couldn't pause": see `MonitoringPipeline.retryPause`.
    func retryPause()
    /// Unmute, muted in place of the pause: see `MonitoringPipeline.unmuteInstead`.
    func unmuteInstead()
}

extension MonitoringPipeline: SessionMonitoring {}

/// The chosen player, from its start until AutoHush quits (see
/// GLOSSARY.md): it starts the player, tries again after a failed start,
/// checks again that AutoHush may still control it, runs its monitoring
/// with the monitoring settings, and keeps the held pauses and the
/// hand-over. Choosing a player, noticing whether it's installed and
/// learning a web app's controls happen outside, and call it; the menu and
/// Settings show its state.
@MainActor
final class PlayerSession {
    /// What the session knows, for the menu and Settings.
    struct State: Equatable {
        /// Whether the chosen player's monitoring runs, and if not, why;
        /// `nil` while no player is chosen.
        var health: AppHealthState?
        var playback: PlaybackState = .unknown
        var detection: DetectionMode = .pending
        /// The apps playing right now, ignored ones included, by name; none
        /// unless monitoring runs.
        var activeSources: [AudioSource] = []
        /// Why the player couldn't be controlled, while that's what the menu
        /// says: a start that failed with an error, or a pause that failed.
        var controlError: ControlError?
        /// How AutoHush holds the player's pause, as its monitoring last
        /// said (`MonitoringStatusUpdate.pauseHold`): muted by its tap in
        /// place of the pause (one that didn't take, a start by itself, or a
        /// refused one), the menu saying Muted, so while quiet or kept; a
        /// call in it. Taken back by the next monitoring, it's muted again
        /// so, and kept; handed over at a quit, only its call goes on (its
        /// mute is lifted), so the pause stays after it with Stay paused
        /// after calls (`PauseHandover`; C-1 of 1.4.7's review).
        var pauseHold = PauseHold()
        /// AutoHush holds the player's pause, or its mute in place of one,
        /// as its monitoring last said (`MonitoringStatusUpdate.holdsPause`),
        /// shown or not: a pause just taken over or back, or a resume still
        /// waiting, though no app plays (G-2 of 11-27).
        var holdsPause = false
        /// The player is the user's while other apps play, as its monitoring
        /// last said (`MonitoringStatusUpdate.leftToUser`; G-2 of 12-23).
        var leftToUser = false
        /// Why the last resume was given up (no answer, or its play failed),
        /// while the menu says so with Try Again.
        var resumeError: ControlError?
    }

    /// What a new monitoring starts with.
    struct MonitoringSetup {
        let configuration: AppConfiguration
        let settings: MonitoringSettings
        let learnedAssertions: [String: AnnouncedAssertions]
        /// It starts with resumes held (see `PlayerSession.holdResumes`).
        var resumesHeld: Bool
    }

    /// Makes a player's monitoring, whose updates go to the closure.
    typealias MakeMonitoring = @MainActor (
        any MusicPlayer, MonitoringSetup, @escaping @MainActor (MonitoringStatusUpdate) -> Void
    ) -> any SessionMonitoring

    /// After a failed start, starting is tried again by itself: while a
    /// permission is missing every `permissionInterval`, since it may be
    /// granted any moment; otherwise after `delays.lowerBound`, doubling up
    /// to `delays.upperBound`, so a busy or hung player isn't flooded with
    /// requests. macOS announces neither. A player that isn't running is
    /// started on when it opens, and one that isn't installed when it's back.
    struct Retries {
        var permissionInterval: TimeInterval = 3
        var delays: ClosedRange<TimeInterval> = 5...60
        /// Waits between the startup checks after the player launches
        /// (`startupRetryDelay`); tests stand in for it.
        var startupWait: @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0) }
    }

    /// Startup checks after the player launches are retried this often, this
    /// far apart, while it is not ready to answer.
    static let startupRetries = 3
    static let startupRetryDelay: TimeInterval = 2
    /// A restart for an update or by another copy takes seconds: an older
    /// hand-over is stale.
    static let pauseHandoverMaxAge: TimeInterval = 60

    var state: State {
        didSet { if state != oldValue { didChange(state) } }
    }
    /// Called each time `state` changes.
    var didChange: @MainActor (State) -> Void = { _ in }
    /// What monitoring follows; each change goes to the monitorings that
    /// follow it. Held pauses follow Auto-Pause, the ignored apps, the
    /// detection method and the timings too (`HeldPauses.setConfiguration`,
    /// K1-7).
    var settings: MonitoringSettings {
        didSet { follow(settings, from: oldValue) }
    }
    /// The media player AutoHush pauses and resumes; `nil` until one is chosen.
    var player: any MusicPlayer?

    let players: MusicPlayerCatalog
    let preferences: Preferences
    let monitoringMaker: MakeMonitoring
    let locateApp: PlayerOption.Locate
    let retries: Retries
    /// The time now, for the hand-over's age; tests stand in for it.
    let now: @MainActor () -> Date
    let logger = AutoHushLogger(category: "PlayerSession")

    /// The chosen player's monitoring, while it runs.
    var monitoring: any SessionMonitoring?
    /// Which monitoring an update comes from: the current one has this, and
    /// none once it's torn down.
    var monitoringToken = UUID()
    /// The monitoring of players AutoHush held paused when the user chose
    /// another, running on to end those pauses (`HeldPauses`).
    let heldPauses = HeldPauses()
    /// Players no longer chosen, released once their held pause is over.
    var leftPlayers: [String: any MusicPlayer] = [:]
    /// Each start has its number; one that finds a newer one started gives up.
    var startGeneration = 0
    /// The starts requested and not over yet (`requestStart`).
    var startTasks: [UUID: Task<Void, Never>] = [:]
    var retryTimer: Timer?
    /// Failed starts in a row, for the delay before the next one.
    var failedStarts = 0
    /// The problem of the last failed start, logged as an error once; its
    /// repeats (every few seconds while a permission is missing) go to the
    /// debug log.
    var loggedStartupProblem: String?
    /// The check that AutoHush may still control the player, while one runs:
    /// see `checkAccess()`.
    var accessCheck: Task<Void, Never>?
    /// The first monitoring that starts may take over a pause handed over by
    /// the AutoHush before this one; later ones don't.
    var pauseHandoverChecked = false
    /// Between the Mac going to sleep and waking up: a monitoring started
    /// meanwhile (the player relaunched in a dark wake) knows it too.
    var isAsleep = false
    /// While resumes are held (`holdResumes`): a monitoring started meanwhile
    /// starts held too.
    var resumesHeld = false
    /// AutoHush is quitting: nothing starts any more (see `quit`).
    var hasQuit = false
    /// `launch()` ran, once the copies of AutoHush opened before this one
    /// quit: before, a start asked for (a player chosen, opened, Try Again)
    /// waits for it, so no monitoring runs beside theirs or takes a pause
    /// over before they hand theirs over.
    var hasLaunched = false
    /// The startup checks a start asked for before `launch()` wants
    /// (`requestStart`), for the start it then makes.
    var startRetriesAtLaunch = 0
    /// The last start found the chosen player not running: until it opens,
    /// its monitoring runs only to list the apps playing, while Auto-Pause
    /// is on (`listenUntilPlayerOpens`).
    var waitsForPlayerToOpen = false

    init(
        player: any MusicPlayer?,
        players: MusicPlayerCatalog,
        preferences: Preferences,
        settings: MonitoringSettings,
        makeMonitoring: @escaping MakeMonitoring,
        locateApp: @escaping PlayerOption.Locate,
        retries: Retries = Retries(),
        now: @escaping @MainActor () -> Date = { Date() }
    ) {
        self.player = player
        self.players = players
        self.preferences = preferences
        self.settings = settings
        monitoringMaker = makeMonitoring
        self.locateApp = locateApp
        self.retries = retries
        self.now = now
        state = State(health: player == nil ? nil : .starting)
        heldPauses.onEnded = { [weak self] bundleID in
            guard let self, let left = self.leftPlayers.removeValue(forKey: bundleID) else { return }
            self.releaseLeft(left)
        }
    }

    /// Makes `MonitoringPipeline`s, whose processes are named by `hostedApp`
    /// when their program doesn't say (a Safari web app). Each reads macOS
    /// through readers of its own, from `readers`; tests stand in for them.
    /// All share `volumeLeveler`, the app's one: a pause held as another
    /// player is chosen and the new one's, resuming for the same quiet, lower
    /// the Mac's volume once (`ResumeLeveling`: once per pause), and one
    /// `OutputGonePresses`, so a player's real pause pressed as the output
    /// went away, or for a pause held already, is pressed by one of them at
    /// a time.
    static func pipelines(
        hostedApp: @escaping @Sendable (pid_t) -> AudioSource?,
        volumeLeveler: any ResumeLeveling? = nil,
        readers: @escaping @MainActor () -> MonitoringPipeline.Readers = { MonitoringPipeline.Readers() }
    ) -> MakeMonitoring {
        // One for all of them: a player's real pause pressed as the output
        // went away, or for a pause held already, is pressed by one
        // monitoring at a time (R5 of the 1.4.12 fixes' review).
        let outputGonePresses = OutputGonePresses()
        return { player, setup, onUpdate in
            MonitoringPipeline(
                player: player,
                hostedApp: hostedApp,
                configuration: setup.configuration,
                autoPauseEnabled: setup.settings.autoPause,
                resumesHeld: setup.resumesHeld,
                ignoredSourceIDs: setup.settings.ignored,
                detectionMethod: setup.settings.detection,
                learnedAssertions: setup.learnedAssertions,
                volumeLeveler: volumeLeveler,
                outputGonePresses: outputGonePresses,
                readers: readers(),
                onStatusUpdate: onUpdate
            )
        }
    }
}
