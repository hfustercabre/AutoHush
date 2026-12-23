import Foundation

// PlaybackArbiter: taking over the pause of the AutoHush before this one.
extension PlaybackArbiter {
    /// Takes over the pause of the AutoHush that ran before this one, which
    /// quit to install an update while holding the music paused, or of the
    /// monitoring before this one, whose pause is taken back (the player
    /// chosen again, checked again, or its permission back): if the player
    /// is still paused, it counts as paused by this arbiter, so the music
    /// comes back once no other app plays. Paused by a mute of its own (a
    /// page's, an app only ever muted), that mute is this arbiter's to lift
    /// (`PauseState.heldByMute`), and the player heard through it is left to it, as in
    /// the pause it was made for (`handleRestart`). Found playing (or, for
    /// a tap, not answering, or saying anything when that tap was made as
    /// it said it doesn't play; for a page, heard though it says it's
    /// paused) while the one before held its pause by a mute
    /// (`pauseHold`'s `mute`), it's muted again at once, the same way
    /// (`takeOverMute`). Apps still
    /// playing are found again first; when none is, the music resumes after
    /// the longest start the monitor applies (3 s for sound without video
    /// in AntiDot mode) plus `takeOverMargin`. A call came into that pause
    /// (`pauseHold`'s `call`): with Stay paused after calls, it's kept, not
    /// resumed, as the one before would have (C-1 of 1.4.7's review).
    /// Its real pause pressed as the output went away, not answered yet
    /// (`pauseHold`'s `outputGone`): taken over all the same, then pressed
    /// and answered again once the monitoring runs
    /// (`handleOutputGoneTakenBack`), not resumed till then (R-1 of 1.4.12's
    /// review).
    /// Not answering, it's read again as a resume does (`resumeRetries`), so
    /// a pause isn't lost to one timed-out read (G-4 of 12-23); a tap's mute
    /// is made again whatever it says, so at once.
    /// `false` when there was no pause to take over: the player isn't
    /// paused, nor muted again.
    @discardableResult
    func takeOverPause(pauseHold hold: PauseHold = PauseHold()) async -> Bool {
        outputGoneTakenBack = hold.outputGone
        let taken = await takeOver(hold)
        if !taken, outputGoneTakenBack {
            outputGoneTakenBack = false
            publishPauseHold()
        }
        return taken
    }

    private func takeOver(_ hold: PauseHold) async -> Bool {
        // Handed over while the Mac sleeps: forgotten, as any pause then.
        guard !isShutDown, !isAsleep else { return false }
        var state = await livePlayerState(), triesLeft = Self.resumeRetries
        while state == .unknown, triesLeft > 0, !hold.isMutedByTap {
            triesLeft -= 1
            _ = await debounceScheduler.scheduleDebounce(after: Self.resumeRetryDelay).value
            guard !isShutDown, !isAsleep else { return false }
            state = await livePlayerState()
        }
        guard !isShutDown else { return false }
        if hold.mute != nil, let taken = await takeOverMute(hold, found: state) { return taken }
        guard state == .paused else { return false }
        return await adoptPause(.found, call: hold.call)
    }

    /// How the pause taken over came to be.
    private enum TakenOver {
        /// The player found paused, as the one before left it.
        case found
        /// Paused by this arbiter's press just now (`takeOverMute`).
        case pressed
        /// Muted by its own mute just now, heard as it says it's paused
        /// (`muteIfPlayingAnyway`): that mute is the pause.
        case muted
    }

    /// The player paused: its pause is this arbiter's, a mute of its own
    /// included. Pressed just now (`.pressed`), it's played again if the
    /// monitoring stopped meanwhile, as nobody would resume it
    /// (`pauseMusicIfNeeded`), or the Mac went to sleep, since no pause is
    /// held then; a pause found is forgotten then, as any (`setAsleep`).
    private func adoptPause(_ how: TakenOver, call: Bool) async -> Bool {
        var ownMute = how == .muted
        // The player alone, not `pauseIsItsOwnMute()`: this sets `heldByMute`.
        if !ownMute { ownMute = await (player as? any MutingMusicPlayer)?.isMutedForPause() ?? false }
        // Never so for `.muted`: nothing is awaited since `takeOverMute`
        // checked the same, so its mute is never left with nothing to lift it.
        guard !isShutDown, !isAsleep else {
            if how == .pressed { try? await player.play() }
            return false
        }
        // Pressed just now, it's this arbiter's pause, timed as any it
        // pressed (N2 of 11-27); one found, or its own mute, has no time
        // (`PauseState.forgetEarlier`): heard through its own mute, it's left
        // to it all the same (`handleRestart`).
        pause.hold(byMute: ownMute, call: call, at: how == .pressed ? clock() : nil)
        logger.info("[arbiter] took over the pause of the previous AutoHush")
        startTakenOverPause()
        return true
    }

    /// Found as `state` as the monitoring before held its pause by a mute,
    /// which still stands (`PauseHold.mute`): muted again at once, the same
    /// way, before that one lets go of its own, so the music isn't heard
    /// until the apps are counted again. By this arbiter's tap, playing or
    /// not answering (a tap mutes whatever it says), or anything but not
    /// running when that mute was made as it was heard while it said it
    /// doesn't play (its resume then only unmutes it, as before: N1 of
    /// 11-27), muted in place of the pause from then on; by the player's
    /// own pause (another player object
    /// of the app, checked again, whose pause is a mute), paused by it; said
    /// paused or stopped while heard (a page's ad, its button saying Play),
    /// by its own mute (`muteIfPlayingAnyway`), which is the pause then.
    /// Found paused with its pause kept, it's the user's. `false` then, or
    /// when it can't be (AntiDot mode, no Audio Recording, a
    /// refused pause): the one before lifts its mute, and the apps, once
    /// counted, pause it as any. `nil` with nothing to mute again (paused
    /// under that mute, silent, or its own mute not possible): taken over
    /// as any pause, if it's paused.
    private func takeOverMute(_ hold: PauseHold, found state: PlayerState) async -> Bool? {
        let call = hold.call, kept = hold.kept
        switch (hold.mute, state) {
        // Not every paused one: one that paused for real under its tap is
        // silent, a real pause (that mute turns into one at its next look,
        // `keptInPause`), whose resume plays it.
        case (.tap(let whileQuiet)?, _) where state == .playing || state == .unknown || whileQuiet && state != .notRunning:
            guard let playerMute, await playerMute.mute() else { return false }
            // A page's own mute holding it too (an ad's, as an app started)
            // is this arbiter's now, as the one before hands it over (K1a-3
            // of 11-27). The player alone, not `pauseIsItsOwnMute()`: this sets `heldByMute`.
            let ownMute = await (player as? any MutingMusicPlayer)?.isMutedForPause() ?? false
            // Stopped, or the Mac asleep, while its tap was made: a mute is
            // never left with nothing to lift it.
            guard !isShutDown, !isAsleep else {
                await playerMute.unmute()
                return false
            }
            pause.hold(byMute: ownMute, call: call, at: clock())
            if whileQuiet { mute.noteMutedWhileQuiet() } // told with the mute, at once
            mute.begin()
            // Kept in place of a kept pause, it stays kept: never resumed
            // (D1, K1a-1 of 11-27).
            if kept { mute.noteOutlastsApps() }
            logger.info("[arbiter] \(self.player.name, privacy: .public) is \(state.rawValue, privacy: .public), muted in place of the pause taken back: muted again\(kept ? ", its pause kept" : "", privacy: .public)")
            // AntiDot mode turned on while its tap was made: no tap may stay,
            // so paused for real and unmuted, still AutoHush's pause, as at
            // its turning on (K1a-4 of 11-27, as `muteInsteadOfPause`);
            // refused, or its pause kept, it's the user's, nothing taken over.
            // Its pause published first, so that end lifts the tap and
            // what came with it (R1 of the 11-27 fixes' review).
            if !tapsAllowed() {
                publishPlaybackState()
                await setTapsAllowed(false)
                guard !isShutDown, pausedByUs else { return false }
            }
            startTakenOverPause()
            return true
        // Its pause kept, found paused (by the user, or its real pause
        // taken): the user's, never resumed, as `keepPaused` and
        // `lookWhileKeptMuted` leave it; nothing taken over (K1a-1 of
        // 11-27, R2 of its fixes' review).
        case (.tap?, .paused) where kept:
            logger.info("[arbiter] \(self.player.name, privacy: .public) is paused, its pause kept: the user’s, nothing taken over")
            return false
        case (.own?, .playing):
            do { try await player.pauseQuietly() } catch {
                logger.info("[arbiter] \(self.player.name, privacy: .public) couldn’t be muted again for the pause taken back: \(error)")
                return false
            }
            let pressed = await livePlayerState()
            guard !isAsleep else {
                // No pause held while asleep, nor its mute.
                if pressed == .paused { try? await player.play() } else { await liftMuteLeftByPress() }
                return false
            }
            guard pressed == .paused else {
                await liftMuteLeftByPress()
                return false
            }
            return await adoptPause(.pressed, call: call)
        case (.own?, .paused), (.own?, .stopped):
            // The player alone: `heldByMute` isn't set until `adoptPause`.
            guard let muting = player as? any MutingMusicPlayer, !(await muting.isMutedForPause()),
                  await muting.muteIfPlayingAnyway() else { return nil }
            // Stopped, or the Mac asleep, while it was measured: a mute is
            // never left with nothing to lift it.
            guard !isShutDown, !isAsleep else {
                await muting.releaseMute()
                return false
            }
            logger.info("[arbiter] \(self.player.name, privacy: .public) is \(state.rawValue, privacy: .public) but can be heard, as the pause taken back was a mute: muted again")
            return await adoptPause(.muted, call: call)
        default:
            return nil
        }
    }

    /// Its quiet pause muted it (a page that refused it), yet no pause is
    /// held (it reads as playing, or doesn't answer, or the Mac slept): that
    /// mute is lifted, nothing played, so it isn't left silent with no
    /// pause to end it.
    private func liftMuteLeftByPress() async {
        // The player alone: no pause is held, so `heldByMute` says nothing.
        guard let muting = player as? any MutingMusicPlayer, await muting.isMutedForPause() else { return }
        logger.info("[arbiter] \(self.player.name, privacy: .public)’s pause muted it, but no pause is held: unmuted")
        await muting.releaseMute()
    }

    /// A pause taken over: shown, and resumed once the monitor, starting
    /// afresh, has had time to find an app still playing. A mute kept in
    /// place of a kept pause is never resumed: it stands, its real pause
    /// still tried, as `keepPaused` left it, or, with nothing to show it (a
    /// player not chosen), it ends as there (D2; K1a-1 of 11-27).
    private func startTakenOverPause() {
        publishPlaybackState()
        guard activeSources.isEmpty else { return }
        if keptMuteStands {
            if !keptMuteShown {
                endUnshownKeptMute()
            } else if restartWatch == nil, tapsAllowed() {
                watchRestart(after: Self.silentRecheckInterval)
            }
        } else if autoPauseEnabled {
            scheduleTakenOverResume(from: clock())
        } else {
            scheduleResume(after: nil)
        }
    }

    /// The monitor says how long an app must play, at most, before it
    /// counts. A pause taken over before it said (it starts after the
    /// takeover) waits that long for apps still playing.
    func handleStartConfirmationChange(_ longest: TimeInterval) {
        guard !isShutDown else { return }
        let known = startConfirmation
        longestStartConfirmation = longest
        if longest != known, let takenOver, takenOver.resume == pendingResumeID {
            scheduleTakenOverResume(from: takenOver.at)
        }
    }

    /// How long an app must play, at most, before the monitor counts it, as
    /// far as known: until it says, the user's start confirmation.
    var startConfirmation: TimeInterval {
        longestStartConfirmation ?? configuration.sourceStartConfirmation
    }

    /// Resumes a pause taken over at `takenOverAt` once the monitor, starting
    /// afresh, has had `startConfirmation` plus `takeOverMargin` to find an
    /// app still playing.
    private func scheduleTakenOverResume(from takenOverAt: Date) {
        let wait = startConfirmation + Self.takeOverMargin - clock().timeIntervalSince(takenOverAt)
        scheduleResume(after: max(wait, 0))
        takenOver = pendingResumeID.map { (takenOverAt, $0) }
    }
}
