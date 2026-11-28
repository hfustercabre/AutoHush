import Foundation
import AutoHushKit

// PlayerSession: held pauses and the hand-over.
extension PlayerSession {
    /// AutoHush holds the chosen player's pause, or its mute in place of
    /// one, as its monitoring says (`State.holdsPause`): shown as paused by
    /// AutoHush, or not shown so while no app plays (a pause just taken
    /// over or back, a resume still waiting: G-2 of 11-27).
    var holdsChosenPause: Bool {
        state.holdsPause || state.playback == .pausedByMonitor
    }

    /// The user chooses `chosen`, or it's started again (`checkAccess`):
    /// see `choose(_:)`.
    func holdPause(for chosen: any MusicPlayer) {
        if heldPauses.choose(chosen, leaving: player, current: monitoring, token: monitoringToken,
                             holdsPause: holdsChosenPause, mutedInstead: state.mutedInstead,
                             mutedWhileQuiet: state.mutedWhileQuiet, mutedKept: state.mutedKept,
                             callDuringPause: state.callDuringPause) {
            monitoring = nil // left running by the next start
        }
    }

    /// How the pause `takeBack` takes back was muted, for `player`'s new
    /// monitoring to mute it again the same way if it finds it playing
    /// (`MonitoringPipeline.start`): by AutoHush's tap (whatever it says,
    /// made while it said it doesn't play; kept, never resumed), or, held through
    /// another object of the app (checked again), by that one's own mute (an
    /// app added as Mute It Instead, a page's), while it still mutes it: an
    /// app only ever muted that the user played meanwhile is theirs (R6 of
    /// 11-27; it reads as playing then, its mute lifted). The same object
    /// still mutes itself, and reads as paused.
    func mutedBefore(_ takeBack: HeldPauses.TakeBack, for player: any MusicPlayer) async -> TakenBackMute? {
        if takeBack.mutedInstead { return .byTap(whileQuiet: takeBack.mutedWhileQuiet, kept: takeBack.mutedKept) }
        guard let old = takeBack.heldBy, !Self.isSame(old, player) else { return nil }
        if old.pausesByMuting { return await old.playerState() == .paused ? .byPlayer : nil }
        return await (old as? any MutingMusicPlayer)?.isMutedForPause() == true ? .byPlayer : nil
    }

    /// Hands the pauses AutoHush holds over to the AutoHush opened next: the
    /// chosen player's, and those of players held paused when another was
    /// chosen, with those a call came into (C-1 of 1.4.7's review).
    func handOverPauses(now: Date) {
        let holdsChosen = holdsChosenPause
        guard holdsChosen || !heldPauses.isEmpty else { return }
        let chosen = holdsChosen ? player?.bundleID : nil
        let chosenAfterCall = state.callDuringPause ? chosen.map { [$0] } ?? [] : []
        preferences.pauseHandover = PauseHandover(at: now, player: chosen, holdsChosen: holdsChosen, held: heldPauses.bundleIDs,
                                                  callDuringPause: chosenAfterCall + heldPauses.bundleIDsAfterCalls)
    }

    /// At launch: the players held paused when the AutoHush before this one
    /// quit, recently, other than the chosen one, whose own monitoring takes
    /// its pause back (`takesOverPause`); read once. Each with whether a
    /// call came into its pause.
    func handedOverHeldPlayers(now: Date) -> [(bundleID: String, callDuringPause: Bool)] {
        guard let handover = preferences.pauseHandover, !handover.held.isEmpty,
              (0...Self.pauseHandoverMaxAge).contains(now.timeIntervalSince(handover.at)) else { return [] }
        let chosen = player?.bundleID
        preferences.pauseHandover = PauseHandover(at: handover.at, player: handover.player, holdsChosen: handover.holdsChosen,
                                                  held: handover.held.filter { $0 == chosen },
                                                  callDuringPause: handover.callDuringPause)
        return handover.held.filter { $0 != chosen }.map { ($0, handover.callDuringPause.contains($0)) }
    }

    /// Players held paused get their monitoring again, whatever the chosen
    /// player's does: it takes their pause over and ends it as it would have.
    /// What they turn on in their app goes back off once it's over, as for a
    /// player left with its pause held (`releaseLeft`). One a call came into
    /// is taken over as such.
    func startHeldPauses(_ handedOver: [(bundleID: String, callDuringPause: Bool)]) {
        for (bundleID, callDuringPause) in handedOver {
            guard let held = players.player(bundleID: bundleID) else { continue }
            if held.releasesOnQuit { leftPlayers[bundleID] = held }
            let token = UUID()
            let monitoring = makeMonitoring(for: held, token: token)
            heldPauses.keep(monitoring, token: token, player: held, awaitingTakeOver: true,
                            callDuringPause: callDuringPause) // handed over again if AutoHush quits before the take-over ends
            Task { [weak self, isAsleep] in
                // Played or quit by the user meanwhile: nothing to end. Taken
                // over, what it reports counts from now on, though it's shown
                // idle until an app is counted (G-1 of 11-27).
                if await monitoring.start(takingOverPause: true, mutedBefore: nil, callDuringPause: callDuringPause,
                                          asleep: isAsleep) {
                    self?.heldPauses.tookOver(token)
                } else {
                    self?.heldPauses.drop(token)
                }
            }
        }
    }

    /// A pause handed over by the AutoHush before this one that the chosen
    /// player's monitoring takes over (`takesOverPause`).
    struct HandedOverPause {
        /// A call came into it (`PauseHandover.callDuringPause`).
        let callDuringPause: Bool
    }

    /// The pause handed over by the AutoHush before this one that monitoring
    /// takes over, if any: at most `pauseHandoverMaxAge` before `now`, and
    /// for the player chosen now: the player may have changed meanwhile
    /// (one that didn't say, from AutoHush 0.8.2 and earlier, counts). Only
    /// the first monitoring asks; it starts after other copies have quit,
    /// so their hand-over is in by then.
    func takesOverPause(now: Date = Date()) -> HandedOverPause? {
        guard !pauseHandoverChecked else { return nil }
        pauseHandoverChecked = true
        guard let handover = preferences.pauseHandover else { return nil }
        preferences.pauseHandover = nil
        guard (0...Self.pauseHandoverMaxAge).contains(now.timeIntervalSince(handover.at)) else { return nil }
        let chosen = player?.bundleID
        let taken = HandedOverPause(callDuringPause: chosen.map(handover.callDuringPause.contains) ?? false)
        // Held paused then, and chosen now: its own pause, back.
        if let chosen, handover.held.contains(chosen) { return taken }
        guard handover.holdsChosen else { return nil }
        if let paused = handover.player, paused != chosen { return nil }
        return taken
    }
}
