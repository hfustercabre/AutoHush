import Foundation
import os

/// Decides when to pause and resume the media player. Rule: pause when any
/// foreign source starts; resume when ALL foreign sources have stopped (each
/// counts as stopped once silent for its stop grace), but only music it
/// paused itself, or found paused just as an app started (see
/// `takeOverPauseOfStartingApp`).
///
/// The player's state is pushed in through `handlePlayerStateChange` (from its
/// state observer) and cached for status display. The player is only queried
/// right before pausing or resuming, so those decisions always use its live
/// state.
///
/// The player is only paused while its audio plays on this Mac: playback on
/// another device (a player's own remote playback) does not compete with local
/// audio.
///
/// Pauses and resumes run in tasks of their own (`pauseTask`,
/// `pendingResumeTask`), so events keep arriving while the music fades: a
/// source that stops during the fade-out brings the music back up, and one
/// that starts during a fade-in fades it out again.
actor PlaybackArbiter: PlaybackArbiting {
    let player: any MusicPlayer
    /// Fades the player out before pausing and back in after playing.
    let fader: VolumeFader
    /// True while the music fades out ahead of a pause.
    var isFadingOut = false
    var configuration: AppConfiguration
    let debounceScheduler: any PlaybackArbiterDebounceScheduling
    /// What the app is told: the playback state, why a pause or resume
    /// failed, and whether the player is muted in place of the pause.
    let onStatusUpdate: @Sendable (MonitoringStatusUpdate) -> Void
    let onAudioLevelsNeededChange: @Sendable (Bool) -> Void
    /// Whether the music is paused by us now, for its loudness and the
    /// apps' (`AudioMonitor.setMusicPaused`).
    let onPausedByUsChange: @Sendable (Bool) -> Void
    /// Lowers the Mac's volume as the music resumes after quieter apps, by
    /// `resumeOffset` (Settings → Behavior, `levelsMusic`), once per pause:
    /// told of each pause, it takes a try again, or another monitoring's
    /// resume for the same quiet, as done. Nothing ever raises it back.
    let volumeLeveler: any ResumeLeveling?
    let resumeOffset: @Sendable () async -> Float?
    var publishedPausedByUs: Bool?
    /// The last pause failed, while other apps play: the music plays on.
    /// Over once they stop, a pause works, or the player stops playing.
    var pauseFailure: MusicPlayerError? {
        didSet { if pauseFailure != oldValue { onStatusUpdate(.pauseFailure(pauseFailure)) } }
    }
    /// The last resume got no answer from the player, or its play failed,
    /// after its tries: the menu says so with Try Again (`retryResume`; the
    /// user, 2026-10-25). Over once an app starts, the player says how it
    /// is, or Try Again.
    var resumeFailure: MusicPlayerError? {
        didSet { if resumeFailure != oldValue { onStatusUpdate(.resumeFailure(resumeFailure)) } }
    }
    var publishedAudioLevelsNeeded: Bool?
    let logger = AutoHushLogger(category: "PlaybackArbiter")

    /// Where AutoHush's pause stands: the one being taken, the one held,
    /// and the player left to the user after it. Its call is told on each
    /// change (`publishPauseHold`).
    var pause = PauseState() {
        didSet {
            publishPauseHold()
            publishLeftToUser()
        }
    }
    /// AutoHush holds the player's pause (or its mute in place of one).
    var pausedByUs: Bool { pause.held }
    /// When the player was seen to stop playing here, as far as the arbiter
    /// knows: it went from playing on this Mac to paused. `nil` while it plays.
    var stoppedPlayingAt: Date?
    /// The latest app to start playing: when it was first heard, and when it
    /// counted as playing.
    var latestStart: (heard: Date, counted: Date)?
    /// When AutoHush last paused the music at once as the output went away
    /// (`pauseAtOnceAsOutputWent`, `pauseAsOutputWent`), until it's seen
    /// playing again: a stop from then on is that pause, the user's, never
    /// a starting app's to take over and resume on the next output, whether
    /// the app counted before the press or just after (F2 of the race
    /// fixes' review). Set only while that pause stands: none once the
    /// press failed, was refused or didn't take (1 of the fix's review), nor
    /// once it's seen playing: read so with no such pause under way
    /// (`pausingAsOutputWent`), or resumed. A report that it plays isn't
    /// enough: one can be stale, posted just before the "Paused" (D1 of its
    /// round 2). Not timed against a stop, which a clock set back would
    /// defeat (4; a test's: the app's `clock` never steps back).
    var pausedAsOutputWentAt: Date? {
        didSet { if pausedAsOutputWentAt != nil { pauseAsOutputWentMarks += 1 } }
    }
    /// How many times that mark was set: a read again serves the mark it
    /// was asked for (`readingAgainAsOutputWent`; RA-2 of the F2 fix's
    /// round 10).
    var pauseAsOutputWentMarks = 0
    /// A mark of an earlier pause as the output went away that a later
    /// press took back when it failed or didn't take: no longer AutoHush's
    /// pause, still no input from before it counted for a start after it
    /// (`playerStartedDuringApps`; R8-1 of the F2 fix's round 18).
    var pauseFloorTakenBack: Date?
    /// Held pauses that became the user's as the output went away, by any
    /// way in (`handleOutputDisconnected`, `keepPaused(outputGone:)`): a
    /// restart mute whose tap was made meanwhile isn't held again
    /// (`muteInsteadOfPause`; A4, C-1 of 1.4.13's review).
    var outputGoneWhileHeld = 0
    /// The pause to come is for a start already judged not the user's
    /// (`playerStartedDuringApps`): not judged again as it reads the player
    /// playing, with less to go on (R5-2).
    var pauseForJudgedStart = false
    /// Presses as the output went away asked for (`OutputGonePresses`),
    /// from before their turn (R5-1 of the F2 fix's round 5) to their end.
    var pressesAsOutputWent = 0
    /// How many of them paused the music: a read of the player as playing
    /// across that may be from before it took (R6-1 of the F2 fix's round 6;
    /// only those that took, R7-2 of its round 7).
    var pausesAsOutputWentTaken = 0
    /// When reports that the player plays, or starts seen otherwise, came
    /// while AutoHush was pausing it as the output went away
    /// (`pausingAsOutputWent`), left to that pause, the first to the
    /// latest: checked again once that pausing ends without pausing the
    /// music, as a start while apps play, the user's input judged for that
    /// span (`endPausingAsOutputWent`; R6-3, R7-1, R7-3 of the F2 fix's
    /// rounds 6 and 7, RA-1, RB-2, RB-3 of rounds 10 and 11, N2 of 12).
    var playingReportedWhilePausing: ClosedRange<Date>?
    /// An app's pause (`startPause`) came while AutoHush was pausing the
    /// music as the output went away, left to it: started once that pausing
    /// ends without pausing the music, the player still playing, as it
    /// would have been, not judged as a start (#4 of the round-11 review).
    var pauseLeftWhilePausing = false
    /// The mark (`pauseAsOutputWentMarks`) `keepPaused`'s real pause as the
    /// output went away set, until that pause is judged
    /// (`realPauseRefused`; #6 of the round-11 review).
    var realPauseMark: Int?
    /// The mark (`pauseAsOutputWentMarks`) a read of the player again is
    /// waiting for (`readAgainWhilePausedAsOutputWent`): one at a time for
    /// a mark (L1-c of the F2 fix's round 9); a newer mark's read takes
    /// its place, with every try (RA-2 of round 10).
    var readingAgainAsOutputWent: Int?
    /// AutoHush pausing the music as the output went away: a press asked
    /// for, or a resume stopping for it (`resumesOutputGone`), whose pause
    /// at once is still to come (R5-1). A read of the player as playing
    /// meanwhile may come before that pause takes, and doesn't end it
    /// (`pausedAsOutputWentAt`); a report that it plays is from before it
    /// (`handlePlayerStateChange`).
    var pausingAsOutputWent: Bool { pressesAsOutputWent > 0 || resumeStoppedAsOutputWent }
    /// A resume under way stopping as the output went away
    /// (`resumesOutputGone`): told as such a hold, so a quit or take-back
    /// meanwhile doesn't resume it on the next output (R-3's residual).
    var resumeStoppedAsOutputWent: Bool { resumesOutputGone.values.contains { $0.gone.withLock { $0 } } }
    /// The arbiter's times: the app gives `SteadyClock.now`, which never
    /// steps back (R20-3); the guards against a clock set back are for the
    /// clocks tests give.
    let clock: @Sendable () -> Date
    /// Seconds on a clock a wall-clock step doesn't move (`Uptime`), for the
    /// output-gone check's spans (`realPauseRefused`; R13-I1, C2-REF-3).
    let uptime: @Sendable () -> TimeInterval
    var isShutDown = false
    /// Stopped handing its pause over (`shutdown(handingOver:)`): a page's
    /// own mute that held it is the new monitoring's now, which presses
    /// that real pause again when it knows of the press (R-4 of 1.4.12's
    /// review).
    var shutDownHandingOver = false
    /// While the Mac sleeps, nothing is paused or resumed (see `setAsleep`).
    var isAsleep = false
    /// A pause held when the Mac went to sleep, forgotten: the player is
    /// told once the Mac is awake.
    var forgotPauseInSleep = false
    /// The output went away while the Mac slept, when nothing can be
    /// pressed: handled once it's awake, unless that output is back by then
    /// (`setAsleep`; G-1 of 12-23).
    var outputGoneAsleep = false
    /// The number of the latest sleep or wake applied (see `setAsleep`).
    private var sleepChange = 0
    /// While held, nothing paused by us is resumed (see `holdResumes`).
    var resumesHeld: Bool
    /// Whether a mute kept with no app playing is shown, with Unmute
    /// (see `setKeptMuteShown`): not for a player that isn't chosen.
    var keptMuteShown = true
    var playerState: PlayerState = .unknown
    /// How many states the player's observer reported (`handlePlayerStateChange`).
    private(set) var playerReports = 0
    /// Assumed true until AudioMonitor reports, which it does on its first tick.
    var playsLocally = true
    /// It says it plays here, but wasn't heard when last asked
    /// (`hearsPlayer`): playing silently, not paused.
    var playsSilently = false
    /// Not heard, and only its open output said it plays (it reports no
    /// state, as a player's autoplaying trailers may): shown as not playing.
    var silentWithoutState = false
    /// Whether the player is heard, from the levels the monitor measures
    /// alongside other apps (`AudioMonitor.playerHearing`), counting only its
    /// sound after `since` when given. Never with a tap of its own: the menu
    /// opening listened so until the user dropped it (K5, 2026-10-26: macOS
    /// showed the purple dot each time).
    let hearsPlayer: @Sendable (_ since: Date?) async -> PlayerHearing
    /// Listens once to the apps that went quiet with their sound kept open
    /// (`AudioMonitor.listenToQuietApps`): whether one plays again. Asked
    /// just before a resume (R2, the user, 2026-10-27).
    let quietAppPlaysAgain: @Sendable () async -> Bool
    /// The apps playing that count only by their open output, not measured
    /// yet though they can be (`AudioMonitor.appsNotMeasuredYet`): a player
    /// starting among them waits for their measure (K1-1, the user, 2026-11-02).
    let appsNotMeasuredYet: @Sendable () async -> Set<String>
    /// Since when other apps play, without a gap: input to the player since
    /// then makes a start the user's (`playerStartedDuringApps`).
    var appsPlayingSince: Date?
    /// Since when the player has been heard while it says it doesn't play
    /// (`mutesHeardWhileQuiet`): still heard past a pause's tail, it's muted.
    var heardWhileQuietSince: Date?
    /// The pending look at whether the player is heard again (`watchRestart`),
    /// with its wait, and the looks called off whose tasks haven't ended
    /// (`waitUntilIdle`).
    var restartWatch: (task: Task<Void, Never>, wait: Task<Void, Never>)?
    var calledOffWatches: [UUID: (task: Task<Void, Never>, wait: Task<Void, Never>)] = [:]
    /// The look under way, once its wait is over (`waitUntilIdle`).
    var lookUnderWay: Task<Void, Never>?
    /// AutoHush's mute of the player during its pause (`PlayerMuting`),
    /// lifted in one place (`endPauseMute`); the app is told whether it's
    /// muted in place of the pause, and whether so while it said it
    /// doesn't play, or kept (`pauseHold`: for a pause taken back).
    var mute = MuteState() {
        didSet { publishPauseHold() }
    }
    /// Muted in place of the pause: it plays on, silent (`PauseMute.insteadOfPause`).
    var mutedInstead: Bool { mute.isInsteadOfPause }
    /// The mutes (their `generation`) whose real pause is pressed as the
    /// output went away (`realPauseRefused`), one entry per check, from the
    /// press to its answer (about 2 s for one judged by its sound or
    /// refused, held until its sound could reach the next output): until
    /// then, neither the apps' stop nor the watch's look lifts it, and it's
    /// shown as AutoHush's pause (R3-1, R3-2, R4-2, R4-3, C2-R-2, R10-I1, the
    /// user's picks, 2026-12-04/05: the player's sound moving to the next
    /// output reads as silence for about 1 s; an added app's refusal takes
    /// seconds).
    var outputGoneChecks: [Int] = []
    /// A pause taken back while such a check was under way for it
    /// (`PauseHold.outputGone`), its disconnect not handled again yet
    /// (`handleOutputGoneTakenBack`): until then, it counts as a check
    /// under way (R-1 of 1.4.12's review).
    var outputGoneTakenBack = false
    /// Pauses ending as the output went away (`keepPaused`), their end not
    /// told yet (`.holdsPause(false)`): told as a check under way till then
    /// (`pauseHold`), so a quit or a take-back in between never takes one
    /// for a pause AutoHush holds, to hand over or to take back as any (R1
    /// of the 1.4.12 fixes' review).
    var outputGoneEndings = 0
    /// Such a check is under way for the mute that stands now, or a pause
    /// taken back during one waits for its own.
    var outputGoneCheckUnderWay: Bool { outputGoneChecks.contains(mute.generation) || outputGoneTakenBack }
    /// How many such checks have begun: a pause kept for another reason,
    /// whose press one began during, is left to that check's verdict, even
    /// one over by the time that press returns (R6-1).
    var outputGoneChecksBegun = 0
    /// This arbiter's last output-gone check (`realPauseRefused`): the mute
    /// it was for, by its `generation`, and when it ended, whatever its
    /// answer (`outputGoneCheckJustEnded`; R2-2 of 1.4.12's review).
    var lastOutputGoneCheck: (generation: Int, ended: Date)?
    /// The last output-gone check, of the mute that stands now, ended less
    /// than `CoreAudioOutputDisconnectWatcher.sameDisconnect` ago: the output
    /// going away now is that same disconnect, as one watcher takes it, its
    /// answer standing. Across a hand-over two monitorings' watchers may each
    /// report it, and a take-back's replay presses it again; commands run one
    /// at a time, so the second comes right after that check ends (R2-2 of
    /// 1.4.12's review).
    var outputGoneCheckJustEnded: Bool {
        guard let lastOutputGoneCheck, lastOutputGoneCheck.generation == mute.generation else { return false }
        // Either way of it: a clock set back after the check (a test's: the
        // app's `clock` never steps back) stretches it no longer (F3 of the
        // race fixes' review).
        return CoreAudioOutputDisconnectWatcher.isSameDisconnect(clock().timeIntervalSince(lastOutputGoneCheck.ended))
    }
    /// The lifting of the last mute, under way (`publishPlaybackState`).
    var muteLift: Task<Void, Never>?
    /// Whether the user pressed a key or clicked in the player, while it was
    /// already in front, after a moment (`PlayerInput`; media keys don't
    /// count); by default always, so every start is the user's (the
    /// monitoring gives the real one).
    let inputToPlayer: @Sendable (Date) -> Bool
    let playerMute: (any PlayerMuting)?
    /// Whether the player may be muted through a tap now: not in AntiDot
    /// mode. Read live, so a mute whose tap was being made as it turned on
    /// is lifted too (`muteInsteadOfPause`).
    let tapsAllowed: @Sendable () -> Bool
    /// Its player's pause, pressed as the output went away or for a pause
    /// held already, waits for another press of it under way, this
    /// monitoring's or another's (`OutputGonePresses`: the session's, which
    /// every monitoring shares; R5 of the 1.4.12 fixes' review).
    /// Nonisolated, so tests see which one it has.
    nonisolated let outputGonePresses: OutputGonePresses
    /// Whether the output that went away is the one in use again
    /// (`OutputDisconnectWatching.isGoneOutputBack`): nothing is paused on
    /// waking for one that went and came back while the Mac slept (G-1 of
    /// 12-23).
    let goneOutputIsBack: @Sendable () async -> Bool
    var autoPauseEnabled: Bool
    var activeSources: Set<String> = [] {
        didSet { publishLeftToUser() }
    }
    /// The apps playing with their microphone on (calls).
    var callSources: Set<String> = []
    /// How the pause is held as the app was last told (`publishPauseHold`).
    var publishedPauseHold = PauseHold()
    /// Whether the player is the user's while other apps play, as the app
    /// was last told (`publishLeftToUser`).
    var publishedLeftToUser = false
    var pendingResumeTask: Task<Void, Never>?
    var pendingResumeID: UUID?
    /// The resume under way: the player plays and fades back in
    /// (`waitForResume`).
    var resumeTask: Task<Void, Never>?
    /// The resumes under way, by their `id`, each from its pause's end
    /// until its fade-in ends (`resumeNow`): set as the output goes away
    /// meanwhile (`handleOutputDisconnected`), read by the fade-in without
    /// waiting on the arbiter, so its play isn't pressed, or the music is
    /// paused at once once it was (R-3 of 1.4.12's review).
    /// `withAutoPause`: begun with Auto-Pause on. One Auto-Pause off
    /// brings is set only once Auto-Pause is on again by then (N3-1 of the
    /// race fixes' review).
    var resumesOutputGone: [UUID: (gone: OSAllocatedUnfairLock<Bool>, withAutoPause: Bool)] = [:]
    /// The pause (its `generation`) whose end left the music playing, not
    /// played by AutoHush: a
    /// press for it still under way then, taking after, stops music nobody
    /// would play again (`pressPause`; K1a-2 of 12-23). `nil` once
    /// AutoHush plays it itself, the output goes away or the Mac sleeps: a
    /// stop then is to stay.
    var endedPlaying: Int?
    /// The presses of the player's pause for one held already, and the
    /// looks at what each did once that one ended meanwhile (`pressPause`),
    /// each until it's over: a resume isn't over before them
    /// (`waitForResume`).
    var pausePresses: [UUID: Task<Void, Never>] = [:]
    /// A pause waiting for apps tracked while auto-pause was off to be
    /// measured again (see `setAutoPauseEnabled`).
    var pendingPauseTask: Task<Void, Never>?
    var pendingPauseID: UUID?
    /// The pause under way: the player's state is checked, then the music
    /// fades out and pauses.
    var pauseTask: Task<Void, Never>?
    /// A pause was asked for while `pauseTask` ran (`startPause`): looked at
    /// again as it ends (C-3 of 1.4.4's review).
    var pauseAskedAgain = false
    /// The debounce the pending resume and pause wait on before they run;
    /// `nil` for one that runs at once (`waitUntilIdle`).
    var pendingResumeWait: Task<Void, Never>?
    var pendingPauseWait: Task<Void, Never>?
    /// Pending resumes and pauses called off while their task still runs,
    /// by their ID, each with its debounce: the task ends on its own once
    /// that's over, finding it was called off (`pendingTaskEnded`). For
    /// `waitUntilIdle`, so a test sees that nothing more happens.
    var calledOff: [UUID: (task: Task<Void, Never>, wait: Task<Void, Never>?)] = [:]
    /// How long an app must play, at most, before the monitor counts it, as
    /// it last said (`handleStartConfirmationChange`); `nil` until it says.
    var longestStartConfirmation: TimeInterval?
    /// A pause taken over (`takeOverPause`) while its resume waits for the
    /// monitor to find an app still playing: when, and that resume.
    var takenOver: (at: Date, resume: UUID)?

    /// A resume is retried this often, this far apart, while the player does
    /// not answer, or doesn't do what it was told (a page that didn't follow
    /// its Play button): a timed-out query is not the user changing the player.
    static let resumeRetries = 2
    static let resumeRetryDelay: TimeInterval = 1
    /// A pause is tried again this often, `silentRecheckInterval` apart,
    /// while the player doesn't answer (a look that hears it isn't counted:
    /// the next one mutes it if it's still heard).
    static let pauseRetries = 3
    /// A press of the player's pause that took this long after it was made,
    /// or less, is taken as what stopped the music; longer, it may have been
    /// ignored and the user have paused since, with a media key, say, which
    /// no input in the player tells of: left paused (C-1 of 1.4.20's
    /// review). Such a pause sooner than this still counts as the press's.
    /// Within `PressCheck`'s first try (`PressCheck.wait`).
    static let latePressWindow: TimeInterval = 2
    /// How often a player playing silently, or paused or muted by AutoHush,
    /// is looked at again while other apps play. The monitor tells the moment
    /// it's heard again (`handlePlayerHeard`): this is the rest.
    static let silentRecheckInterval: TimeInterval = 1
    /// The player's sound up to this long after AutoHush's pause may be its
    /// sound from before it, still in the measure (a tick's lag, a buffer).
    static let pauseTail: TimeInterval = 0.4
    /// As the output goes away, the player's sound is judged from this long
    /// after its pause (`realPauseRefused`): it reaches the next output only
    /// about 1 s later, silent until then (measured 2026-12-04 in the VM,
    /// 1.0 and 1.1 s; the user's pick: wait ~1.5 s).
    static let outputMoveAllowance: TimeInterval = 1.5
    /// The first look at whether the pause took comes this long after it:
    /// past `pauseTail`, and a tick of the monitor's.
    static let restartWatchDelay: TimeInterval = 0.75
    /// Muted in place of the pause and still heard, its pause is pressed
    /// again this often (`lookWhileMuted`).
    static let mutedPauseRetry: TimeInterval = 2
    /// How long a failed press of its pause waits for the next, muted:
    /// `mutedPauseRetry`, doubled with each failure in a row, at most a
    /// minute (2026-10-27: a player whose way kept failing was pressed every
    /// second, the menu bar's Now Playing opened each time).
    static func mutedPauseWait(afterFailures failures: Int) -> TimeInterval {
        Backoff.doubling(afterFailures: failures, within: mutedPauseRetry...60)
    }
    /// The user's input counts as their play only when the player is heard
    /// again within this long of it (`userPlayedJustNow`).
    static let playInputWindow: TimeInterval = 3
    /// How long after a resume a polled player is asked again (`confirmResumeLater`).
    static let resumeConfirmDelay: TimeInterval = 3
    /// How many times the player is read again, `resumeConfirmDelay` apart,
    /// while it doesn't answer, to end a pause as the output went away
    /// (`readAgainWhilePausedAsOutputWent`; L1-b of the F2 fix's round 9).
    static let readAgainTries = 3
    /// A player's report handled at least this long after it came waited
    /// (behind a press as the output went away): a start it tells of is
    /// judged by the user's input before it came (N1 of the F2 fix's round 12).
    static let reportWaitCounted: TimeInterval = 0.5
    /// Once auto-pause is back on, the pause for apps already playing waits
    /// their stop grace plus this: a couple of the monitor's ticks.
    static let remeasureMargin: TimeInterval = 0.5
    /// After taking over a pause, how long the monitor, starting afresh, gets
    /// beyond the longest start it applies to find an app still playing.
    static let takeOverMargin: TimeInterval = 1.5
    /// The monitor hears an app up to a couple of its ticks after the app's
    /// sound starts (a new app's levels come from the next tick): a pause seen
    /// up to this long before the app was first heard may still be its doing.
    static let hearingDelay: TimeInterval = 0.5
    /// An app that pauses other players does it as it starts (one did 0.3 s
    /// after, measured): a pause up to this long after the app was first
    /// heard may be its doing. A later one, while the app isn't counted as
    /// playing yet (3 s for sound without video in AntiDot mode), is the user's.
    static let startPauseWindow: TimeInterval = 1
    /// A check of the player this long at most after an app counted as
    /// playing is the one that app's start called for, and may find a pause
    /// it made (`takeOverPauseOfStartingApp`).
    static let startCheckWindow: TimeInterval = 2

    init(
        player: any MusicPlayer,
        configuration: AppConfiguration,
        debounceScheduler: any PlaybackArbiterDebounceScheduling = TaskSleepDebounceScheduler(),
        fadeSleep: @escaping VolumeFader.Sleep = { try? await Task.sleep(for: .seconds($0)) },
        clock: @escaping @Sendable () -> Date = SteadyClock.now,
        uptime: (@Sendable () -> TimeInterval)? = nil,
        autoPauseEnabled: Bool = true,
        resumesHeld: Bool = false,
        onStatusUpdate: @escaping @Sendable (MonitoringStatusUpdate) -> Void = { _ in },
        onAudioLevelsNeededChange: @escaping @Sendable (Bool) -> Void = { _ in },
        onPausedByUsChange: @escaping @Sendable (Bool) -> Void = { _ in },
        volumeLeveler: any ResumeLeveling? = nil,
        resumeOffset: @escaping @Sendable () async -> Float? = { nil },
        hearsPlayer: @escaping @Sendable (_ since: Date?) async -> PlayerHearing = { _ in .unknown },
        quietAppPlaysAgain: @escaping @Sendable () async -> Bool = { false },
        appsNotMeasuredYet: @escaping @Sendable () async -> Set<String> = { [] },
        inputToPlayer: @escaping @Sendable (Date) -> Bool = { _ in true },
        playerMute: (any PlayerMuting)? = nil,
        tapsAllowed: @escaping @Sendable () -> Bool = { true },
        outputGonePresses: OutputGonePresses = OutputGonePresses(),
        goneOutputIsBack: @escaping @Sendable () async -> Bool = { false }
    ) {
        self.player = player
        self.fader = VolumeFader(
            player: player,
            fadeOut: configuration.fadeOutDuration,
            fadeIn: configuration.fadeInDuration,
            sleep: fadeSleep
        )
        self.configuration = configuration
        self.debounceScheduler = debounceScheduler
        self.clock = clock
        // Unless given (the app gives `Uptime.now`): `clock`'s, so a test
        // moving only that one moves both.
        self.uptime = uptime ?? { clock().timeIntervalSinceReferenceDate }
        self.autoPauseEnabled = autoPauseEnabled
        self.resumesHeld = resumesHeld
        self.onStatusUpdate = onStatusUpdate
        self.onAudioLevelsNeededChange = onAudioLevelsNeededChange
        self.onPausedByUsChange = onPausedByUsChange
        self.volumeLeveler = volumeLeveler
        self.resumeOffset = resumeOffset
        self.hearsPlayer = hearsPlayer
        self.quietAppPlaysAgain = quietAppPlaysAgain
        self.appsNotMeasuredYet = appsNotMeasuredYet
        self.inputToPlayer = inputToPlayer
        self.playerMute = playerMute
        self.tapsAllowed = tapsAllowed
        self.outputGonePresses = outputGonePresses
        self.goneOutputIsBack = goneOutputIsBack
    }

    /// Stops all future actions, including an already scheduled resume.
    /// Called as its monitoring stops: a new start replaces it, or AutoHush quits.
    /// `handingOver`: a new monitoring of the same player object has taken
    /// its pause over (`takeOverPause`), so a mute of the player's own that
    /// holds it is that one's now, and stays; its own tap's goes all the
    /// same (the new one made its own).
    func shutdown(handingOver: Bool = false) async {
        isShutDown = true
        shutDownHandingOver = handingOver
        cancelPendingPause()
        forgetPendingResume()
        await fader.abandon() // never leave the music faded down
        restartWatch?.task.cancel()
        restartWatch = nil
        await liftPauseMute()
        // Nor muted: a mute, unlike a pause, can't be undone by the user.
        if pause.heldByMute, !handingOver, let muting = player as? any MutingMusicPlayer { await muting.releaseMute() }
        pause.forgetHeldMute()
    }

    /// Whether `change` is newer than the latest sleep or wake applied
    /// (`setAsleep`), noted as the latest when it is; one no newer comes
    /// late and is ignored.
    func acceptsSleepChange(_ change: Int) -> Bool {
        guard change > sleepChange else { return false }
        sleepChange = change
        return true
    }

    /// Counts a state the player's observer reported (`playerReports`).
    func notePlayerReport() {
        playerReports += 1
    }
}
