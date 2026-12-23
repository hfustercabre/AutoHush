import Foundation
import AutoHushKit

/// A player's monitoring, as `HeldPauses` keeps it: a `MonitoringPipeline`
/// (see `SessionMonitoring`).
@MainActor
protocol HeldMonitoring: AnyObject {
    func stop()
    /// Stops; `handingOver`: the monitoring started for the same player
    /// object in its place has taken its pause over, or the one that held
    /// it before holds it again (kept again by `HeldPauses.choose`, parked
    /// again for a start begun anew by `restartsTakeBack`): a mute of the
    /// player's own stays (see `MonitoringPipeline.stop(handingOver:)`).
    func stop(handingOver: Bool)
    /// Stops as the Mac goes to sleep, a player muted in place of its pause
    /// paused for real first: see `MonitoringPipeline.stopForSleep`.
    func stopForSleep() async
    /// Stops, and waits until a faded-down player has its volume back.
    func stopAndRestoreVolume() async
    /// Returns once no resume is under way, the music fading back in included.
    func waitForResume() async
    func setAutoPauseEnabled(_ enabled: Bool)
    func setIgnoredSources(_ ids: Set<String>)
    func setDetectionMethod(_ method: DetectionMethod)
    func setConfiguration(_ configuration: AppConfiguration)
    /// See `PlaybackArbiter.holdResumes`.
    func holdResumes(_ held: Bool)
    /// See `PlaybackArbiter.setKeptMuteShown`.
    func setKeptMuteShown(_ shown: Bool)
    /// See `MonitoringPipeline.outputGoneWhileHandedOver`.
    func outputGoneWhileHandedOver()
    /// See `MonitoringPipeline.outputGonePressUnderWay`.
    var outputGonePressUnderWay: Bool { get }
}

/// The monitoring of players AutoHush held paused when the user chose
/// another. Each runs on only to end its own pause, as it would have (the
/// other apps stop: its player plays again), and stops once its player is
/// anything but paused by it: played again (once faded back in), or taken
/// over by the user, or muted with its real pause refused and no app
/// playing: with no card to show that mute, it's unmuted (D2, the user's
/// pick, 2026-11-07). A player chosen again is taken back (`choose`,
/// `takesBack`), its monitoring parked until the new one has taken the
/// pause over (`handOver`); the Mac sleeping forgets them all (`stopAll`),
/// as any pause then (decision S2), each told of it before it stops, so one
/// muted in place of its pause is paused for real first (K1a-4 of 12-23);
/// quitting hands them over
/// (`handedOverBundleIDs`, `stopAndRestoreAll`), but not one whose real pause
/// is pressed as the output went away, not answered yet (R-2 of 1.4.12's
/// review).
@MainActor
final class HeldPauses {
    // MARK: - State

    private struct Held {
        let token: UUID
        /// The player object it monitors.
        let player: any MusicPlayer
        let monitoring: any HeldMonitoring
        /// Started to take a handed-over pause over: what it reports before
        /// it has (the player's state as it found it) doesn't count. Over
        /// once it says it holds that pause, or its start says it took it
        /// over (`tookOver`): shown idle while no app is counted yet, it
        /// may never say it's paused by AutoHush (G-1 of 11-27).
        var awaitingTakeOver: Bool
        /// Its player is no longer paused by it: it stops once the resume
        /// under way is over (`end`).
        var isEnding = false
        /// How its pause is held, as it last said
        /// (`MonitoringStatusUpdate.pauseHold`): muted in place of the pause
        /// by its monitoring's own tap, so while quiet or kept, and a call
        /// in it (C-1 of 1.4.7's review).
        var pauseHold: PauseHold
        /// Its player object is let go of once it stops (`MusicPlayer.release`):
        /// parked as another object of its app took its place (`Parked.releasing`),
        /// then kept again (`choose`).
        var releasesPlayer = false
        /// Kept again while a press of its pause as the output went away
        /// waits for an earlier take-back's start to hand that pause on to
        /// it (`Parked.outputGoneSeen`): its resumes stay held till then,
        /// then go as this says, the session's setting (`afterHandOver`),
        /// and its pause isn't handed over at a quit meanwhile (R8-1, R8-2
        /// of the 1.4.12 fixes' review).
        var resumesAfterPress: Bool?

        var bundleID: String { player.bundleID }
    }

    /// The monitoring that held a pause taken back (its player chosen
    /// again, or the chosen one checked again or its permission lost),
    /// left running, its resumes held, until the next start has taken that
    /// pause over (`handOver`): the new hold exists before this one lets
    /// go, so a mute standing for the pause is never lifted between them
    /// (app-services-2, diff-app-1). With no start to take it, it stops as
    /// before (`endParked`); another player chosen first, it's kept again
    /// (`choose`).
    private struct Parked {
        let monitoring: any HeldMonitoring
        /// Its updates come with it: how its mute stands is followed until
        /// a start takes it (K1a-5 of 11-27).
        let token: UUID
        /// The player object it monitors.
        let player: any MusicPlayer
        var pauseHold: PauseHold
        /// Let go of once it's stopped (`MusicPlayer.release`): another
        /// object of its app took its place (checked again), and it turned
        /// something on in that app.
        let releasing: (any MusicPlayer)?
        /// Kept to take a handed-over pause over, and not yet (`Held.awaitingTakeOver`).
        var awaitingTakeOver: Bool
        /// Its pause is over (played, the user's; it found none to take
        /// over) while a start was taking it, and it hasn't paused its
        /// player again since: not kept again (`choose`; C-1/R-1 of
        /// 1.4.11's review).
        var ended = false
        /// It told of a real pause pressed as the output went away while a
        /// start was taking it, after that start read how it held its pause
        /// (`PauseHold.outputGone`: one in that read, told again as its mute
        /// or call changes, isn't; R6-3), or a later take-back's monitoring,
        /// kept again, was given back such a press (`giveBackOutputGone`):
        /// that start's monitoring presses it again (`handOver`), or, a later
        /// take-back of its player begun, that one's (`takeOutputGoneSeen`),
        /// unless the parked one's pause ends first (`endParkedPause`; R4,
        /// R3-1, R4-1, R5-1, R6-1, R6-3, R7-3 of the 1.4.12 fixes' review).
        var outputGoneSeen = false

        init(_ monitoring: any HeldMonitoring, token: UUID, player: any MusicPlayer, pauseHold: PauseHold,
             chosen: any MusicPlayer, awaitingTakeOver: Bool = false) {
            self.monitoring = monitoring
            self.token = token
            self.player = player
            self.pauseHold = pauseHold
            releasing = player.releasesOnQuit && !PlayerSession.isSame(player, chosen) ? player : nil
            self.awaitingTakeOver = awaitingTakeOver
        }
    }

    /// A take-back a start answers for (`takesBack`), until its `handOver`.
    struct TakeBack {
        fileprivate let id: UUID
        /// The player object whose monitoring held the pause, parked; `nil`
        /// when none runs any more (a start that failed stopped it), so
        /// only a real pause is left to take back.
        let heldBy: (any MusicPlayer)?
        /// How that pause was held, as what held it last said: muted by
        /// that monitoring's tap in place of the pause, so while quiet or
        /// kept in place of a kept pause (K1a-1 of 11-27); a call in it, kept
        /// also when that one stopped since (C-1 of 1.4.7's review); its real
        /// pause pressed as the output went away, not answered or not
        /// pressed again yet (R-1 of 1.4.12's review, R4-1 of its fixes').
        let pauseHold: PauseHold
        /// Such a press it took from earlier take-backs or a monitoring
        /// stopped (`takeOutputGoneSeen`), which only its new monitoring
        /// presses again: given back if that one never runs (R5-1 of the
        /// 1.4.12 fixes' review).
        fileprivate let outputGoneTaken: Bool
    }

    private var held: [Held] = []
    /// The player taken back, whose next monitoring takes its pause over.
    private var pendingTakeBack: String?
    /// What's left of that pause's hold once what held it stops (its start
    /// failed): a call that came into it, as the real pause it leaves is
    /// taken back all the same (C-1 of 1.4.7's review), and its real pause
    /// pressed as the output went away, whose answer, a pause, is the
    /// user's (R3 of the 1.4.12 fixes' review); its mute is lifted with it.
    private var pendingHold = PauseHold()
    /// The monitoring that held it, parked until a start takes it (`takesBack`).
    private var parked: Parked?
    /// Parked monitorings a start took, by its take-back, until its `handOver`.
    private var handingOver: [UUID: Parked] = [:]
    /// The latest take-back of each player, until its `handOver`: one taken
    /// earlier is handed over to the one that took the pause on from it
    /// (R2-2), and a start of that player begun meanwhile takes it
    /// (`restartsTakeBack`, R2-3).
    private var latestTakeBack: [String: TakeBack] = [:]
    /// Players whose pause was pressed as the output went away, with no
    /// monitoring to press it again: one stopped as it handed over had
    /// pressed it after its own take-back read its hold, or a take-back
    /// took such a press (`TakeBack.outputGoneTaken`) and its start began
    /// anew (`restartsTakeBack`) or gave up as its player was chosen again
    /// (`choose`), or its new monitoring took nothing over (`handOver`). A
    /// later take-back's monitoring presses it (`takeOutputGoneSeen`), or
    /// the parked one, kept again (`choose`), while a take-back is under way
    /// or pending (`pruneOutputGoneCarried`) and that pause isn't over
    /// (`endParkedPause`; R4-1, R5-1, R6-1, R6-2, R7-3 of the 1.4.12 fixes'
    /// review).
    private var outputGoneCarried: Set<String> = []
    /// The settings given last, which a parked one, kept again (`choose`),
    /// takes: they reach only the kept ones (R1 of the R5 fix's review).
    private var autoPauseEnabled: Bool?
    private var ignoredSources: Set<String>?
    private var configuration: AppConfiguration?
    /// A player's held pause is over (not taken back): what it turned on
    /// in its app can go back off (`PlayerSession.releaseLeft`).
    var onEnded: @MainActor (String) -> Void = { _ in }

    /// Those told that the Mac goes to sleep, still stopping (`stopAll`):
    /// their players' pauses pressed for real first (K1a-4 of 12-23).
    private var stoppingForSleep: [UUID: Task<Void, Never>] = [:]

    // MARK: - Queries

    /// Some are still stopping for a sleep: a quit meanwhile waits for them
    /// (`stopAndRestoreAll`).
    var isStoppingForSleep: Bool { !stoppingForSleep.isEmpty }

    /// None kept or parked, a pause still ending (its player fading back
    /// in) included.
    var isEmpty: Bool { held.isEmpty && parked == nil && handingOver.isEmpty }
    /// The players held paused: not those whose pause is ending.
    var bundleIDs: [String] { held.filter { !$0.isEnding }.map(\.bundleID) }
    /// Those handed over at a quit: not those whose real pause is pressed
    /// as the output went away, its answer not in (`PauseHold.outputGone`;
    /// R-2 of 1.4.12's review), nor those a press of, as the output went
    /// away, is awaited for or under way, its end not told
    /// (`outputGonePressUnderWay`, `Held.resumesAfterPress`; R8-2 of its
    /// fixes' review).
    var handedOverBundleIDs: [String] { handedOver.map(\.bundleID) }
    /// Of those, the ones a call came into (`PauseHold.call`).
    var handedOverAfterCalls: [String] { handedOver.filter(\.pauseHold.call).map(\.bundleID) }
    private var handedOver: [Held] {
        held.filter {
            !$0.isEnding && !$0.pauseHold.outputGone && $0.resumesAfterPress == nil
                && !$0.monitoring.outputGonePressUnderWay && !outputGonePressUnderWay(for: $0.bundleID)
        }
    }

    /// A real pause of `bundleID`'s pressed as the output went away after
    /// its take-back read its hold, or given back for an earlier take-back's
    /// start (`Parked.outputGoneSeen`): that start presses it again in the
    /// monitoring it made, as it hands over (`handOver`; R3-3, R8-1 of the
    /// 1.4.12 fixes' review).
    private func outputGonePressAwaited(for bundleID: String) -> Bool {
        handingOver.values.contains { $0.player.bundleID == bundleID && $0.outputGoneSeen }
    }

    /// Whether `bundleID`'s pause has such a press awaited, or one under way
    /// in what it was taken back from, or one queued there whose end isn't
    /// told: not handed over at a quit then (R3-3, R8-2 of the 1.4.12
    /// fixes' review).
    func outputGonePressUnderWay(for bundleID: String) -> Bool {
        outputGonePressAwaited(for: bundleID) || allParked.contains {
            $0.player.bundleID == bundleID && ($0.pauseHold.outputGone || $0.monitoring.outputGonePressUnderWay)
        }
    }

    /// Whether `monitoring` is kept here, holding its player's pause.
    func keeps(_ monitoring: any HeldMonitoring) -> Bool {
        held.contains { $0.monitoring === monitoring }
    }

    /// Whether `monitoring` is parked, its pause to be taken back by the
    /// next start (its player chosen again as it took the pause over), or
    /// taken by that start already (R2-1 of the F1 fix's review).
    func parks(_ monitoring: any HeldMonitoring) -> Bool {
        allParked.contains { $0.monitoring === monitoring }
    }

    /// `player` is let go of once its parked monitoring stops (`Parked.releasing`).
    func releasesOnceParkedStops(_ player: any MusicPlayer) -> Bool {
        allParked.contains { $0.releasing.map { PlayerSession.isSame($0, player) } ?? false }
    }

    private var allParked: [Parked] { [parked].compactMap { $0 } + handingOver.values }

    // MARK: - Choosing

    /// The user chooses `chosen` while `current` (its updates come with
    /// `token`) monitors `leaving`, holding its player paused when
    /// `holdsPause` (as `pauseHold` says: muted in place of the pause by its
    /// tap, so while quiet or kept; a call in it): it's kept, and `true`
    /// says the session lets go of it: left running, or stopped here
    /// handing over (see below).
    /// A player held paused that is chosen again is taken back, and so is
    /// the one held now when its app is chosen again (checked again: a new
    /// player) or its permission was lost (the same one): the monitoring
    /// that held the pause is parked, left running until the next start has
    /// taken it over (`handOver`), and `true` says so for the current one.
    /// Another player chosen while one taken back waits for its start (that
    /// start gives up): what held its pause, parked, holds it again as it did
    /// before, its resumes as `resumesHeld` says, rather than stopped by the
    /// next start (R5 of 11-27's bug hunt). So does one a start took
    /// already, while its new monitoring starts, whichever player is chosen
    /// (any choice ends that start), unless that new one holds the pause
    /// now: kept for it (now or by an earlier choice), it's handed over as
    /// before (F1 of the R5 fix's review). Kept again, that new one, on the
    /// same player object, stops handing the pause back to it, so a mute of
    /// the player's own (a page's) it stands on isn't lifted (P-1 of
    /// 1.4.11's review). Only a player's latest take-back is kept again, and
    /// none whose later monitoring runs on, parked: the start of each hands
    /// it over to that one (C-3, R2-2 of 1.4.11's review).
    func choose(_ chosen: any MusicPlayer, leaving: (any MusicPlayer)?, current: (any HeldMonitoring)?, token: UUID,
                holdsPause: Bool, pauseHold: PauseHold = PauseHold(), resumesHeld: Bool = false) -> Bool {
        defer { pruneOutputGoneCarried() }
        let bundleID = chosen.bundleID
        var leftRunning = false
        let latest = latestTakeBack
        for (id, back) in handingOver where !(holdsPause && leaving?.bundleID == back.player.bundleID)
            && !held.contains(where: { $0.bundleID == back.player.bundleID })
            && parked?.player.bundleID != back.player.bundleID
            && latest[back.player.bundleID].map({ $0.id == id }) ?? true {
            handingOver[id] = nil
            if latestTakeBack[back.player.bundleID]?.id == id { latestTakeBack[back.player.bundleID] = nil }
            // Its pause over meanwhile: it stops, as a parked one would.
            if back.ended {
                stopParked(back)
                continue
            }
            // Given back before its resumes are let go (`keepAgain`): pressed
            // at once, its arbiter presses it before it can resume (R7-1 of
            // the 1.4.12 fixes' review); left to an earlier take-back's
            // `handOver`, its resumes held till that start has handed over
            // (`afterHandOver`; R8-1). Its own player chosen, it's parked
            // again at once below: carried to that take-back, whose
            // monitoring presses it once, its resumes never let go till then
            // (R6-2).
            let outputGoneTaken = latest[back.player.bundleID].map({ $0.id == id && $0.outputGoneTaken }) == true
            let carried = outputGoneTaken && back.player.bundleID == bundleID
            if carried {
                outputGoneCarried.insert(bundleID)
            } else if outputGoneTaken {
                giveBackOutputGone(to: back)
            }
            // Its own player chosen, it's parked again at once below: its
            // kept mute isn't told it has nothing to show it with, which
            // would lift it as it stands (A3 of the 1.4.12 fixes' review,
            // round 2).
            keepAgain(back, resumesHeld: resumesHeld || carried, parkedAgain: back.player.bundleID == bundleID)
            if !leftRunning, let current, let leaving, PlayerSession.isSame(back.player, leaving) {
                current.stop(handingOver: true)
                leftRunning = true
            }
        }
        if let back = parked, pendingTakeBack != bundleID {
            parked = nil
            pendingTakeBack = nil
            pendingHold = PauseHold()
            // A press carried for its take-back (its start begun anew, or
            // an earlier take-back's monitoring taking nothing over): no
            // take-back presses it now, this one does, given back as above
            // (R6-1, R7-1, R8-1 of the 1.4.12 fixes' review).
            if outputGoneCarried.remove(back.player.bundleID) != nil { giveBackOutputGone(to: back) }
            keepAgain(back, resumesHeld: resumesHeld)
        }
        if holdsPause, let current, let leaving, leaving.bundleID != bundleID {
            keep(current, token: token, player: leaving, pauseHold: pauseHold)
            leftRunning = true
        }
        if let index = held.firstIndex(where: { $0.bundleID == bundleID }) {
            let taken = held.remove(at: index)
            // Its pause ending already (it plays again): nothing to hand over.
            if taken.isEnding { stopHeld(taken) }
            takeBack(bundleID, parking: taken.isEnding ? nil
                : Parked(taken.monitoring, token: taken.token, player: taken.player, pauseHold: taken.pauseHold,
                         chosen: chosen, awaitingTakeOver: taken.awaitingTakeOver))
        } else if holdsPause, let leaving, leaving.bundleID == bundleID {
            takeBack(bundleID, parking: current.map {
                Parked($0, token: token, player: leaving, pauseHold: pauseHold, chosen: chosen)
            })
            leftRunning = current != nil
        }
        return leftRunning
    }

    // MARK: - Take-backs

    /// `bundleID`'s pause is taken back by its next start, `parking` the
    /// monitoring that held it till then, its resumes held: this player's
    /// own parked one, from an earlier take-back no start took, stops, as
    /// before, unless it's taken back again with nothing new to park
    /// (another player's parked one was kept again by `choose`).
    private func takeBack(_ bundleID: String, parking: Parked?) {
        if pendingTakeBack == bundleID, parking == nil { return }
        endParked()
        pendingTakeBack = bundleID
        pendingHold = Self.left(parking?.pauseHold ?? PauseHold())
        parking?.monitoring.holdResumes(true)
        parked = parking
    }

    /// Monitoring for `bundleID` starts: whether it takes a held pause back
    /// over (the player taken back last only), and what held it, for its
    /// `handOver` once it has started. Any start ends the wait, so a pause
    /// is never taken over for a player AutoHush didn't pause: another
    /// player's start stops what's parked (none is, once another player is
    /// chosen: `choose` keeps it again).
    func takesBack(_ bundleID: String) -> TakeBack? {
        defer {
            pendingTakeBack = nil
            pendingHold = PauseHold()
            pruneOutputGoneCarried()
        }
        guard pendingTakeBack == bundleID else {
            endParked()
            return nil
        }
        var taken = parked
        parked = nil
        var hold = taken?.pauseHold ?? pendingHold
        // A check seen for an earlier take-back is in this one's read, or
        // over (R2-1 of the 1.4.12 fixes' review); one seen by the
        // monitorings earlier take-backs hand over, or carried from one
        // stopped, isn't: this one's monitoring presses it again (R4-1).
        taken?.outputGoneSeen = false
        let outputGoneTaken = takeOutputGoneSeen(of: bundleID)
        if outputGoneTaken { hold.outputGone = true }
        let takeBack = TakeBack(id: UUID(), heldBy: taken?.player, pauseHold: hold, outputGoneTaken: outputGoneTaken)
        if let taken { handingOver[takeBack.id] = taken }
        latestTakeBack[bundleID] = takeBack
        return takeBack
    }

    /// A start of `bundleID` begins, none taken back for it, while an
    /// earlier start's take-back of it waits for its `handOver` (the player
    /// opened, Try Again): that start's new monitoring, torn down by this
    /// one, can't take the pause over, so this start takes it back, what
    /// held it parked again (R2-3 of 1.4.11's review). Its pause over
    /// meanwhile, it stops. `true` when what held it is parked again for
    /// `player`'s own object: the monitoring torn down hands it back.
    /// The presses that start's take-back took are carried to this one's
    /// (`TakeBack.outputGoneTaken`; R5-1 of the 1.4.12 fixes' review).
    @discardableResult
    func restartsTakeBack(_ player: any MusicPlayer) -> Bool {
        defer { pruneOutputGoneCarried() }
        let bundleID = player.bundleID
        guard pendingTakeBack == nil, let latest = latestTakeBack.removeValue(forKey: bundleID) else { return false }
        if latest.outputGoneTaken { outputGoneCarried.insert(bundleID) }
        guard let back = handingOver.removeValue(forKey: latest.id) else {
            pendingTakeBack = bundleID
            pendingHold = Self.left(latest.pauseHold)
            return false
        }
        if back.ended {
            // Its pause over before this start: a press carried for it, or
            // seen by an earlier start's monitoring, was that pause's, and
            // goes with it, as in `endParkedPause` (R7-3's path).
            outputGoneCarried.remove(bundleID)
            for (id, earlier) in handingOver where earlier.player.bundleID == bundleID {
                handingOver[id]?.outputGoneSeen = false
            }
            stopParked(back)
            return false
        }
        pendingTakeBack = bundleID
        pendingHold = Self.left(back.pauseHold)
        parked = back
        return PlayerSession.isSame(back.player, player)
    }

    /// The start that took `takeBack` is over, `player`'s new monitoring
    /// running (the chosen one's, kept here as another was chosen
    /// meanwhile, or parked as the same was chosen again): the one parked
    /// for it stops, handing the pause over when
    /// the new one took it over on the same player object (`tookOver`), so
    /// a mute of the player's own is that one's now; else as before, its
    /// mutes lifted. Stopped already (sleep, quit): nothing more. `true`
    /// when the new one, having taken it over, presses its pause again as
    /// the output went away: the parked one began to after its take-back
    /// read its hold, or was given such a press for it (`choose`'s
    /// `giveBackOutputGone`), or one queued to it is still under way, lost
    /// as it stops (`HeldMonitoring.outputGonePressUnderWay`; R3-3), or,
    /// this the latest take-back of its player, one an earlier take-back's
    /// hands over or one stopped did (`Parked.outputGoneSeen`,
    /// `takeOutputGoneSeen`; R4, R3-1, R4-1, R5-1, R6-1, R3-3 of the 1.4.12
    /// fixes' review). Not taken over, such a press is carried to the
    /// player's next take-back, if one is under way or pending.
    @discardableResult
    func handOver(_ takeBack: TakeBack, tookOver: Bool, to player: any MusicPlayer) -> Bool {
        defer { pruneOutputGoneCarried() }
        let latest = latestTakeBack.first { $0.value.id == takeBack.id }?.key
        if let latest { latestTakeBack[latest] = nil }
        guard let parked = handingOver.removeValue(forKey: takeBack.id) else { return false }
        let handsOver = tookOver && PlayerSession.isSame(parked.player, player)
        var outputGoneSeen = parked.outputGoneSeen || parked.monitoring.outputGonePressUnderWay
        if tookOver, let latest, takeOutputGoneSeen(of: latest) { outputGoneSeen = true }
        // The latest of its player: those taken before it, whose starts'
        // new monitoring was this one, stopped as it hands the pause on,
        // hand theirs over too (R2-2 of 1.4.11's review).
        if handsOver, latest != nil {
            for (id, earlier) in handingOver where PlayerSession.isSame(earlier.player, player) {
                handingOver[id] = nil
                stopParked(earlier, handingOver: true)
            }
        }
        stopParked(parked, handingOver: handsOver)
        // Not carried from a pause over already (R7-3's sibling).
        if !tookOver, !parked.ended, outputGoneSeen || takeBack.outputGoneTaken {
            outputGoneCarried.insert(parked.player.bundleID)
        }
        return tookOver && outputGoneSeen && !takeBack.pauseHold.outputGone
    }

    /// No start will take the pause back from the parked monitoring (its
    /// access check failed, no player is chosen any more): it stops, its
    /// mutes lifted, as before it was parked. A real pause is still taken
    /// back by the next start (`takesBack`), a call that came into it
    /// with it.
    func endParked() {
        guard let parked else { return }
        self.parked = nil
        pendingHold = Self.left(parked.pauseHold)
        stopParked(parked)
    }

    /// The parked one's pause is over before a start took it (played, the
    /// user's; it found none to take over): nothing is taken back. A press
    /// carried for that take-back, or seen by a monitoring an earlier start
    /// of its player still hands over, was that pause's, and goes with it:
    /// a later pause of the player, taken back or kept again before that
    /// start hands over, isn't pressed as the output went away, ending as
    /// the user's (R7-3 of the 1.4.12 fixes' review).
    private func endParkedPause() {
        guard let bundleID = parked?.player.bundleID else { return }
        pendingTakeBack = nil
        endParked()
        outputGoneCarried.remove(bundleID)
        for (id, back) in handingOver where back.player.bundleID == bundleID { handingOver[id]?.outputGoneSeen = false }
        pruneOutputGoneCarried()
    }

    /// What's left of `hold` once what held it stops (`pendingHold`).
    private static func left(_ hold: PauseHold) -> PauseHold {
        PauseHold(call: hold.call, outputGone: hold.outputGone)
    }

    private func stopParked(_ parked: Parked, handingOver: Bool = false) {
        parked.monitoring.stop(handingOver: handingOver)
        if let releasing = parked.releasing { Task { await releasing.release() } }
    }

    // MARK: - Output-gone presses

    /// `back`, about to be kept again, holds a pause whose real pause was
    /// pressed as the output went away by a monitoring its take-back took
    /// that press from (`TakeBack.outputGoneTaken`), or carried for its
    /// take-back (`outputGoneCarried`), which no take-back's new monitoring
    /// will press again: `back`'s does, as an earlier take-back's start
    /// hands its pause on to it (those of its player still handing over,
    /// `Parked.outputGoneSeen`), or at once with none (R5-1, R6-1 of the
    /// 1.4.12 fixes' review).
    private func giveBackOutputGone(to back: Parked) {
        let earlier = handingOver.filter { $0.value.player.bundleID == back.player.bundleID }.keys
        guard !earlier.isEmpty else {
            back.monitoring.outputGoneWhileHandedOver()
            return
        }
        for id in earlier { handingOver[id]?.outputGoneSeen = true }
    }

    /// Whether a real pause of `bundleID`'s was pressed as the output went
    /// away, after its take-back read its hold, by a monitoring a start took
    /// (`Parked.outputGoneSeen`) or one stopped since (`outputGoneCarried`),
    /// none pressing it again yet: the monitoring of the take-back asking
    /// does, so it's taken (R4-1 of the 1.4.12 fixes' review).
    private func takeOutputGoneSeen(of bundleID: String) -> Bool {
        var seen = outputGoneCarried.remove(bundleID) != nil
        for (id, back) in handingOver where back.player.bundleID == bundleID && back.outputGoneSeen {
            handingOver[id]?.outputGoneSeen = false
            seen = true
        }
        return seen
    }

    /// A press carried is let go of once no take-back of its player is under
    /// way or pending: nothing holds that pause any more, and a later one
    /// is another pause.
    private func pruneOutputGoneCarried() {
        outputGoneCarried = outputGoneCarried.filter { bundleID in
            pendingTakeBack == bundleID || latestTakeBack[bundleID] != nil
                || handingOver.values.contains { $0.player.bundleID == bundleID }
        }
    }

    // MARK: - Keeping

    /// `monitoring` (its updates come with `token`) holds `player` paused,
    /// as `pauseHold` says (see `choose`), or, `awaitingTakeOver`, starts
    /// to take a handed-over pause over: it runs
    /// on, a mute it would keep with no app playing lifted instead once
    /// none plays (not heard over them), since the menu shows only the
    /// chosen player's.
    func keep(_ monitoring: any HeldMonitoring, token: UUID, player: any MusicPlayer, awaitingTakeOver: Bool = false,
              pauseHold: PauseHold = PauseHold(), releasesPlayer: Bool = false, parkedAgain: Bool = false) {
        let bundleID = player.bundleID
        for replaced in held where replaced.bundleID == bundleID { stopHeld(replaced) }
        held.removeAll { $0.bundleID == bundleID }
        held.append(Held(token: token, player: player, monitoring: monitoring, awaitingTakeOver: awaitingTakeOver,
                         pauseHold: pauseHold, releasesPlayer: releasesPlayer))
        // Not chosen, a kept mute has nothing to show it with; one parked
        // again at once for its player chosen keeps what it had (`choose`).
        if !parkedAgain { monitoring.setKeptMuteShown(false) }
    }

    /// A parked one, whose take-back no start finished, holds its player's
    /// pause again as before it was parked, with the settings it missed; a
    /// press of its pause as the output went away awaited from an earlier
    /// take-back's start (`Parked.outputGoneSeen`: given back to it, or
    /// seen after its own take-back read its hold), its resumes held until
    /// that start has handed over (`Held.resumesAfterPress`,
    /// `afterHandOver`; R8-1 of the 1.4.12 fixes' review).
    private func keepAgain(_ back: Parked, resumesHeld: Bool, parkedAgain: Bool = false) {
        let awaitsPress = outputGonePressAwaited(for: back.player.bundleID)
        back.monitoring.holdResumes(resumesHeld || awaitsPress)
        keep(back.monitoring, token: back.token, player: back.player, awaitingTakeOver: back.awaitingTakeOver,
             pauseHold: back.pauseHold, releasesPlayer: back.releasing != nil, parkedAgain: parkedAgain)
        if awaitsPress, let index = held.firstIndex(where: { $0.monitoring === back.monitoring }) {
            held[index].resumesAfterPress = resumesHeld
        }
        if let autoPauseEnabled { back.monitoring.setAutoPauseEnabled(autoPauseEnabled) }
        if let ignoredSources { back.monitoring.setIgnoredSources(ignoredSources) }
        if let configuration { back.monitoring.setConfiguration(Self.own(configuration, for: back.player.bundleID)) }
    }

    /// A kept one stops for good: its player object let go of too, when it's
    /// to be (`Held.releasesPlayer`).
    private func stopHeld(_ stopping: Held) {
        stopping.monitoring.stop()
        guard stopping.releasesPlayer else { return }
        let player = stopping.player
        Task { await player.release() }
    }

    // MARK: - Updates

    /// The monitoring with `token`, started to take a handed-over pause
    /// over, took it over: what it reports from now on counts (G-1 of 11-27).
    func tookOver(_ token: UUID) {
        if parked?.token == token { parked?.awaitingTakeOver = false }
        if let id = handingOverID(token) { handingOver[id]?.awaitingTakeOver = false }
        guard let index = held.firstIndex(where: { $0.token == token }) else { return }
        held[index].awaitingTakeOver = false
    }

    /// The monitoring with `token` found no pause to take over, or its pause
    /// is over: it stops, unless it was stopped already.
    /// Parked, it found none either: nothing is taken back. Taken by a
    /// start, it's marked ended: that start's `handOver`, or `choose`
    /// first, stops it, unless it pauses its player again meanwhile.
    func drop(_ token: UUID) {
        if let id = handingOverID(token) {
            handingOver[id]?.ended = true
            return
        }
        if parked?.token == token {
            endParkedPause()
            return
        }
        guard let index = held.firstIndex(where: { $0.token == token }) else { return }
        let ended = held.remove(at: index)
        stopHeld(ended)
        onEnded(ended.bundleID)
    }

    /// An update from the monitoring with `token`: `true` when it's one kept
    /// or parked here and stays its own (the app applies the others). A
    /// kept one stops once its player is no longer paused by it, as it says
    /// (`MonitoringStatusUpdate.holdsPause`), not as it's shown: with no
    /// app counted yet (a pause just taken over, a resume waiting) it's
    /// shown idle while it still holds the pause (G-1, G-2 of 11-27). What
    /// AntiDot learned is the app's, whichever monitoring learned it.
    func takes(_ update: MonitoringStatusUpdate, from token: UUID) -> Bool {
        if parked?.token == token { return takesWhileParked(update) }
        if let id = handingOverID(token) { return takesWhileHandingOver(id, update) }
        guard let index = held.firstIndex(where: { $0.token == token }) else { return false }
        if held[index].awaitingTakeOver,
           Self.ignoredWhileAwaiting(update, &held[index].awaitingTakeOver) { return true }
        switch update {
        case .holdsPause(false):
            end(index)
            return true
        case .pauseHold(let hold):
            held[index].pauseHold = hold
            return true
        case .learnedAssertions:
            return false
        default:
            return true
        }
    }

    /// An update from the parked monitoring: how its mute stands now is what
    /// the take-back mutes again, and a call that came into its pause what
    /// it keeps paused, so a mute ended meanwhile (silent while
    /// muted as it said it doesn't play: only unmuted) isn't made again;
    /// its pause over before a start took it (played, the user's), nothing
    /// is taken back (K1a-5 of 11-27).
    /// Kept to take a handed-over pause over, what it says before it has
    /// doesn't count, as for a kept one (`takes`).
    private func takesWhileParked(_ update: MonitoringStatusUpdate) -> Bool {
        if var awaiting = parked, awaiting.awaitingTakeOver {
            let ignored = Self.ignoredWhileAwaiting(update, &awaiting.awaitingTakeOver)
            parked = awaiting
            if ignored { return true }
        }
        switch update {
        case .pauseHold(let hold):
            parked?.pauseHold = hold
        case .holdsPause(false):
            endParkedPause()
        case .learnedAssertions:
            return false
        default:
            break
        }
        return true
    }

    /// An update from a monitoring a start took, until its `handOver`:
    /// followed as a parked one's (`takesWhileParked`), so if another
    /// player is chosen first it's kept again as it stands, or stopped if
    /// its pause is over (C-1/R-1 of 1.4.11's review: they were dropped,
    /// so one the user had played meanwhile was kept as still holding it).
    private func takesWhileHandingOver(_ id: UUID, _ update: MonitoringStatusUpdate) -> Bool {
        guard var back = handingOver[id] else { return false }
        defer { handingOver[id] = back }
        if back.awaitingTakeOver, Self.ignoredWhileAwaiting(update, &back.awaitingTakeOver) { return true }
        switch update {
        case .pauseHold(let hold):
            // A press its take-back's read didn't have: begun since, or since
            // one it told of was answered. One in that read, told again as its
            // mute or call changes (its end, a call), isn't (R6-3 of the
            // 1.4.12 fixes' review).
            if hold.outputGone, !back.pauseHold.outputGone { back.outputGoneSeen = true }
            back.pauseHold = hold
        // Paused again since (another app started; dropped, it found one
        // after all): it holds a pause again (R-1 of the fix's diff review).
        case .holdsPause(let holds): back.ended = !holds
        case .learnedAssertions: return false
        default: break
        }
        return true
    }

    /// What one started to take a handed-over pause over says before it has
    /// doesn't count (G-1 of 11-27): `true` when `update` is that. Saying it
    /// holds that pause ends `awaitingTakeOver`, and that update counts.
    private static func ignoredWhileAwaiting(_ update: MonitoringStatusUpdate, _ awaitingTakeOver: inout Bool) -> Bool {
        switch update {
        case .holdsPause(true), .playback(.pausedByMonitor): awaitingTakeOver = false
        case .playback, .holdsPause: return true
        default: break
        }
        return false
    }

    private func handingOverID(_ token: UUID) -> UUID? {
        handingOver.first { $0.value.token == token }?.key
    }

    /// The monitoring at `index` no longer pauses its player: it stops once
    /// the player has faded back in, since stopping cuts a fade short (the
    /// user's volume back at once). It's kept meanwhile, so choosing the
    /// player again, sleep or quitting still stops it at once. It pauses
    /// nothing any more: an app starting during the fade-in would have it
    /// pause a player that isn't chosen, then stop with that pause held.
    private func end(_ index: Int) {
        guard !held[index].isEnding else { return }
        held[index].isEnding = true
        let (token, monitoring) = (held[index].token, held[index].monitoring)
        monitoring.setAutoPauseEnabled(false)
        Task { [weak self] in
            await monitoring.waitForResume()
            self?.drop(token)
        }
    }

    // MARK: - Settings and resumes

    /// The settings a held pause follows, as the chosen player's monitoring
    /// does: Auto-Pause off, or the playing app ignored, ends it at once. One
    /// whose pause is ending keeps Auto-Pause off (`end`). The detection
    /// method too, so AntiDot mode leaves no audio taps behind (a parked
    /// one's included). And the timings and switches (Resume playback, Stay
    /// paused after calls, Pause for VoiceOver, the fades), so a held pause
    /// ends as the user set meanwhile (K1-7, 2026-11-06).
    func setAutoPauseEnabled(_ enabled: Bool) {
        autoPauseEnabled = enabled
        held.filter { !$0.isEnding }.forEach { $0.monitoring.setAutoPauseEnabled(enabled) }
    }
    func setIgnoredSources(_ ids: Set<String>) {
        ignoredSources = ids
        held.forEach { $0.monitoring.setIgnoredSources(ids) }
    }
    func setDetectionMethod(_ method: DetectionMethod) {
        held.forEach { $0.monitoring.setDetectionMethod(method) }
        allParked.forEach { $0.monitoring.setDetectionMethod(method) }
    }
    /// `configuration`, each for its own player, whose audio never counts as
    /// another app playing.
    func setConfiguration(_ configuration: AppConfiguration) {
        self.configuration = configuration
        for each in held { each.monitoring.setConfiguration(Self.own(configuration, for: each.bundleID)) }
    }
    private static func own(_ configuration: AppConfiguration, for bundleID: String) -> AppConfiguration {
        var own = configuration
        own.musicPlayerBundleID = bundleID
        return own
    }
    /// Held, each keeps its player paused, as the chosen player's
    /// monitoring does (`PlayerSession.holdResumes`). A parked one's stay
    /// held until it stops; one waiting for a press given back to it, until
    /// that comes, then as set last (`afterHandOver`).
    func holdResumes(_ held: Bool) {
        for index in self.held.indices {
            if self.held[index].resumesAfterPress != nil {
                self.held[index].resumesAfterPress = held
            } else {
                self.held[index].monitoring.holdResumes(held)
            }
        }
    }

    /// A start of `bundleID`'s has handed its pause over (`handOver`), and
    /// the press with it, if any: one kept again waiting for a press given
    /// back to it (`Held.resumesAfterPress`) has it now, or none comes, once
    /// no take-back of its player is left handing over: its resumes go as
    /// set, behind that press (R8-1 of the 1.4.12 fixes' review).
    func afterHandOver(of bundleID: String) {
        guard !handingOver.values.contains(where: { $0.player.bundleID == bundleID }),
              let index = held.firstIndex(where: { $0.bundleID == bundleID }),
              let resumes = held[index].resumesAfterPress else { return }
        held[index].resumesAfterPress = nil
        held[index].monitoring.holdResumes(resumes)
    }

    // MARK: - Stopping

    /// The Mac goes to sleep: every pause is forgotten. Those kept, and the
    /// one parked for a start still to come, are told of it first, so a
    /// player muted in place of its pause doesn't wake playing out loud
    /// (`HeldMonitoring.stopForSleep`; K1a-4 of 12-23). One whose pause is
    /// ending has none to press, and one a start took is that start's new
    /// monitoring's to end, told of the sleep itself: they stop at once.
    func stopAll() {
        let waiting = parked
        let (kept, parked) = forgetAll()
        for each in parked where each.monitoring !== waiting?.monitoring { stopParked(each) }
        for each in kept where each.isEnding {
            stopHeld(each)
            onEnded(each.bundleID)
        }
        if let waiting { stopForSleep(waiting.monitoring, releasing: waiting.releasing) }
        for each in kept where !each.isEnding {
            stopForSleep(each.monitoring, releasing: each.releasesPlayer ? each.player : nil) { [weak self] in
                self?.onEnded(each.bundleID)
            }
        }
    }

    /// `monitoring` stops as the Mac goes to sleep, `releasing` let go of and
    /// its pause said to be over (`ended`) only once it has.
    private func stopForSleep(_ monitoring: any HeldMonitoring, releasing: (any MusicPlayer)?,
                              ended: @escaping @MainActor () -> Void = {}) {
        let id = UUID()
        stoppingForSleep[id] = Task { [weak self] in
            await monitoring.stopForSleep()
            await releasing?.release()
            ended()
            self?.stoppingForSleep[id] = nil
        }
    }

    /// AutoHush quits: each stops, its player's volume back first (one
    /// fading in, say); a parked one lets go of its player too. Those still
    /// stopping for a sleep are waited for (K1a-4 of 12-23).
    func stopAndRestoreAll() async {
        let (stopping, parked) = forgetAll()
        for sleeping in Array(stoppingForSleep.values) { await sleeping.value }
        for each in stopping {
            await each.monitoring.stopAndRestoreVolume()
            if each.releasesPlayer { await each.player.release() }
        }
        for each in parked {
            await each.monitoring.stopAndRestoreVolume()
            await each.releasing?.release()
        }
    }

    /// Forgets every pause kept or parked, and every take-back: what was
    /// kept and what was parked, for the caller to stop.
    private func forgetAll() -> (held: [Held], parked: [Parked]) {
        let forgotten = (held: held, parked: allParked)
        held = []
        pendingTakeBack = nil
        pendingHold = PauseHold()
        parked = nil
        handingOver = [:]
        latestTakeBack = [:]
        outputGoneCarried = []
        return forgotten
    }
}
