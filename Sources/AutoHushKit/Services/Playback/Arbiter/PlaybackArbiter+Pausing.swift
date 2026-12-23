import Foundation

// PlaybackArbiter: pausing the music, and when.
extension PlaybackArbiter {
    /// A pause tried again as the player doesn't answer (an added app told
    /// by its report, while macOS's log is first read; a script that didn't
    /// answer once): nothing else would pause it for this app where its
    /// sound isn't measured (P-1 of 1.4.20's review).
    struct UnansweredPause: Sendable {
        var triesLeft = PlaybackArbiter.pauseRetries
        /// When the first try began. Nothing says whether the player played
        /// then: once the user pressed something in it since, it's left to
        /// them, whatever it does and answers.
        let since: Date
    }

    /// Pauses the music in a task of its own, unless a pause is already
    /// under way: that one sees the new sources too (asked again at its
    /// end). Not while AutoHush pauses it as the output went away
    /// (`pausingAsOutputWent`): a pause of its own first would leave
    /// that press nothing to pause, and be resumed on the next output once
    /// the apps stop; checked again once that press ends without pausing
    /// it (RB-1 of the F2 fix's round 10). One under way already stops
    /// before its fade-out (`pauseMusicIfNeeded`, R3-2 of round 13), or, held
    /// by then, is kept as the output went away should that press find it
    /// paused (`handleOutputDisconnected`).
    /// `unanswered`: the pause tried again, the player not having answered.
    func startPause(again unanswered: UnansweredPause? = nil) {
        guard pauseTask == nil else {
            pauseAskedAgain = true
            return
        }
        guard !pausingAsOutputWent else {
            pauseLeftWhilePausing = true
            return
        }
        pauseTask = Task {
            await pauseMusicIfNeeded(again: unanswered)
            // The Mac slept during it: a pause it came to is forgotten, and,
            // awake again by now, the player is told at once.
            let slept = pause.slept
            if slept, !isAsleep { await tellForgottenPause() }
            pauseTask = nil
            let askedAgain = pauseAskedAgain
            pauseAskedAgain = false
            // Cleared only now: a sleep while the player was told set it again,
            // and the next pause must start without it (F1, 2026-11-10). No
            // pause came of it (the fade-out called off, the pause failed,
            // the player still learning): a call during its fade-out is forgotten.
            pause.endAttempt()
            publishPlaybackState()
            // Awake again, apps still playing: paused again now, as the wake
            // would have done had this one not been under way (R4 of the
            // engine-4 fix's review, 2026-11-10: a mute lifted for the sleep
            // let the music play over a call still going).
            if slept, !isAsleep, !isShutDown, autoPauseEnabled, !activeSources.isEmpty {
                startPause()
            } else if askedAgain, !isAsleep, !isShutDown, autoPauseEnabled, !activeSources.isEmpty,
                      !pausedByUs, !pause.leftToUser, pauseFailure == nil, pendingPauseTask == nil,
                      playerState == .playing {
                // Asked for again while it ran (an app started during the
                // output-gone retry, begun with no app left), it ended with
                // the music shown playing over apps, nothing held, failed or
                // scheduled: paused again now, once, as that app's start would
                // have (C-3 of 1.4.4's review).
                startPause()
            }
        }
    }

    /// Pauses after `delay` if other apps are still playing then. A newer
    /// pause, an app starting or auto-pause going off calls it off.
    func schedulePause(after delay: TimeInterval, again unanswered: UnansweredPause? = nil) {
        cancelPendingPause()
        let id = UUID()
        pendingPauseID = id
        let wait = debounceScheduler.scheduleDebounce(after: delay)
        pendingPauseWait = wait
        pendingPauseTask = Task { [weak self] in
            _ = await wait.value
            await self?.pauseIfStillPending(id: id, again: unanswered)
        }
    }

    private func pauseIfStillPending(id: UUID, again unanswered: UnansweredPause?) {
        defer { pendingTaskEnded(id) }
        guard pendingPauseID == id else { return }
        pendingPauseTask = nil
        pendingPauseWait = nil
        pendingPauseID = nil
        if !activeSources.isEmpty { startPause(again: unanswered) }
    }

    /// Try Again in the alert after the menu's "Couldn't pause" (U2a, the
    /// user's pick, 2026-11-02): the pause once more, while apps still play
    /// and Auto-Pause is on. Its failure stands until a pause works.
    func retryPause() {
        guard !isShutDown, pauseFailure != nil, autoPauseEnabled, !isAsleep, !activeSources.isEmpty else { return }
        logger.info("[arbiter] the user asked to try pausing \(self.player.name, privacy: .public) again")
        cancelPendingPause()
        startPause()
    }

    func cancelPendingPause() {
        if let pendingPauseID, let pendingPauseTask { calledOff[pendingPauseID] = (pendingPauseTask, pendingPauseWait) }
        pendingPauseTask?.cancel()
        pendingPauseTask = nil
        pendingPauseWait = nil
        pendingPauseID = nil
        pauseForJudgedStart = false
    }

    /// `heardAlready`: a fade-out called off left the music down, and an
    /// app started again: it was heard before that fade-out, and at that
    /// low volume its sound would tell of the fade, not the player (it
    /// reads silent), so it isn't measured again: it fades out from there
    /// and pauses, never set back up over the app first (S2).
    /// `unanswered`: tried again, the player not having answered: not once
    /// the user may have started it since, nor is a pause found now an app's
    /// doing (it may be the user's, made since). In doubt it's left as it is.
    private func pauseMusicIfNeeded(heardAlready: Bool = false, again unanswered: UnansweredPause? = nil) async {
        guard autoPauseEnabled, !isAsleep, unanswered == nil || !pause.leftToUser else { return }
        let checked = clock(), taken = pausesAsOutputWentTaken
        let judgedStart = pauseForJudgedStart // its start judged not the user's already (R5-2)
        pauseForJudgedStart = false
        pause.begin(lowerings: volumeLeveler?.lowerings ?? 0)
        guard playsLocally else {
            // A player paused here closes its output a few seconds later,
            // maybe before the app that paused it counts as playing.
            if unanswered == nil, mayBeStartingAppsPause(checkedAt: checked),
               takeOverPauseOfStartingApp(await livePlayerState(), checkedAt: checked) {
                return
            }
            logger.info("[arbiter] \(self.player.name, privacy: .public) isn’t playing on this Mac — not pausing")
            return
        }
        let wasIdle = [PlayerState.paused, .stopped, .notRunning].contains(playerState) // before the read
        var again = unanswered ?? UnansweredPause(since: checked)
        let state = await livePlayerState()
        // Tried again after no answer, and the user pressed something in it
        // since: neither paused nor muted, playing by now or not.
        if let unanswered, !pausedByUs, !isShutDown, userStartedIt(startedWithin: unanswered.since...max(unanswered.since, clock())) {
            heardWhileQuietSince = nil
            if state == .playing || state == .unknown { pause.leaveToUser() }
            logger.info("[arbiter] \(self.player.name, privacy: .public) didn’t answer, and the user pressed something in it since — left as it is")
            return
        }
        guard state == .playing else {
            if await muteIfPlayingAnyway(saying: state, taken: taken) { return }
            if unanswered == nil, takeOverPauseOfStartingApp(state, checkedAt: checked) { return }
            if state != .notRunning, await mutesHeardWhileQuiet(state, again: state == .unknown ? again : unanswered) { return }
            if state == .unknown, again.triesLeft > 0, !pausedByUs, !isShutDown, autoPauseEnabled, !isAsleep, !activeSources.isEmpty {
                logger.info("[arbiter] \(self.player.name, privacy: .public) didn’t answer — trying the pause again")
                again.triesLeft -= 1
                schedulePause(after: Self.silentRecheckInterval, again: again)
                return
            }
            logger.info("[arbiter] \(self.player.name, privacy: .public) is \(state.rawValue, privacy: .public) — not pausing")
            return
        }
        // Found playing: a pause from now on (the user's, during the fade-out)
        // is no app's doing.
        latestStart = nil
        heardWhileQuietSince = nil
        // Things may have changed while the player answered.
        guard !isShutDown, autoPauseEnabled, !isFadingOut, !activeSources.isEmpty else { return }
        // Not playing as this pause began, playing as it reads it: started
        // meanwhile, judged as any start while apps play, the user's left
        // playing (R5-2; `playerStartedDuringApps` waits for a pause under way).
        // Not during AutoHush's own pause: a restart then is judged as one
        // (`handleRestart`, silent during the pause first; D1 of its review).
        if wasIdle, !judgedStart, !pausedByUs, userStartedIt(startedWithin: checked...max(checked, clock())) {
            pause.leaveToUser()
            logger.info("[arbiter] \(self.player.name, privacy: .public) was started by the user as its pause read it — left playing")
            return
        }
        // Not heard (a muted trailer, a silent preview): nothing to pause.
        // Read from the levels the monitor measures, so nothing waits; asked
        // again every second while apps play, so it's paused once heard.
        let hearing: PlayerHearing = if heardAlready { .heard } else { await hearsPlayer(nil) }
        if case .measuring(let remaining) = hearing {
            // Its tap was made with the other app's: not heard yet, but not
            // long enough to tell. A sound meanwhile tells at once.
            schedulePause(after: min(remaining, Self.silentRecheckInterval))
            return
        }
        // Unknown once the other app's output closes (nothing is measured
        // then): what was silent stays so, with nothing left to pause for.
        // Not in AntiDot mode, turned on while it was asked or since: nothing
        // would tell once it's heard, so it's paused as any (G-5 of 12-23).
        if tapsAllowed(), hearing == .silent || (hearing == .unknown && playsSilently) {
            guard !isShutDown, autoPauseEnabled, !activeSources.isEmpty else { return }
            if !playsSilently {
                logger.info("[arbiter] \(self.player.name, privacy: .public) says it plays but isn’t heard — not pausing")
                // Only its open output said so: shown as not playing.
                silentWithoutState = !(await player.statesItself())
                guard !isShutDown, autoPauseEnabled, !activeSources.isEmpty else { return }
            }
            playsSilently = true // shown once this pause ends (`startPause`)
            schedulePause(after: Self.silentRecheckInterval)
            return
        }
        playsSilently = false
        guard !isShutDown, autoPauseEnabled, !isFadingOut, !activeSources.isEmpty else { return }
        // AutoHush pausing it as the output went away, or paused so, since
        // it was read: no fade-out and pause of its own on top, which would
        // be resumed on the next output once the apps stop; one still to
        // come is checked again at its end (R3-2 of the F2 fix's round 13),
        // one taken at this pause's end, a start meanwhile left to it (R4-2
        // of round 14).
        guard !pausingAsOutputWent, pausesAsOutputWentTaken == taken else {
            if pausingAsOutputWent { pauseLeftWhilePausing = true } else { pauseAskedAgain = true }
            return
        }
        isFadingOut = true
        noteCalls()
        let paused: Bool
        do {
            paused = try await fader.fadeOutAndPause()
        } catch MusicPlayerError.stillLearning {
            isFadingOut = false
            await fader.restoreAfterRefusal()
            logger.info("[arbiter] \(self.player.name, privacy: .public)’s controls aren’t learned yet — not pausing")
            return
        } catch {
            isFadingOut = false
            logger.error("[arbiter] pausing \(self.player.name, privacy: .public) failed: \(error)")
            // Unless every app stopped meanwhile: then there's nothing to say.
            guard !activeSources.isEmpty, autoPauseEnabled, !isAsleep, !isShutDown else {
                // The output gone during the fade-out, no app left to mute it
                // for: its pause tried once more uncovered (every backup), as
                // one playing is paused then (diff-kit-1 of 11-19), shown as
                // it reads afterwards (`pauseAsOutputWent`).
                if pause.outputGone, autoPauseEnabled, !isAsleep, !isShutDown { await pauseAsOutputWent() }
                await fader.restoreAfterRefusal()
                return
            }
            // The user's rule (2026-10-24): "If pauses didn't work, you should mute it".
            _ = await muteInsteadOfPause("refused to pause", failure: error as? MusicPlayerError ?? .playerCommandFailed(.pressFailed))
            // Its volume set back only now, behind the mute (or, unmutable,
            // as it plays on): no blip at full volume before it (K1-3 of 11-11).
            await fader.restoreAfterRefusal()
            return
        }
        isFadingOut = false
        // Its monitoring stopped as its pause was pressed (another player
        // chosen, AutoHush quitting): nobody would resume it, so it plays
        // again, as before AutoHush touched it (the user, 2026-11-02).
        if paused, isShutDown {
            logger.info("[arbiter] \(self.player.name, privacy: .public) paused as its monitoring stopped — played again")
            do { try await fader.playAndFadeIn() } catch {
                logger.error("[arbiter] playing \(self.player.name, privacy: .public) again failed: \(error)")
            }
            return
        }
        if paused { pauseFailure = nil }
        guard paused else {
            logger.info("[arbiter] pause called off during the fade-out (playing now: \(self.playingApps, privacy: .public))")
            // Another app may have started while the music came back up.
            // Still down from the fade-out, it pauses from there (S2).
            if !activeSources.isEmpty, !isShutDown { await pauseMusicIfNeeded(heardAlready: await fader.isLeftDown) }
            // Stopped before it was back up, and no pause faded it since
            // (the player found not playing, the apps gone or Auto-Pause off
            // meanwhile): the user's volume again (R1 of 11-19's diff review).
            await fader.restoreIfLeftDown()
            return
        }
        volumeLeveler?.musicPaused(since: pause.began) // the next resume may lower the volume
        playerState = .paused
        pause.notePressed(at: clock())
        logger.info("[arbiter] \(self.player.name, privacy: .public) paused, because these apps play: \(self.playingApps, privacy: .public)")
        let outputGone = pause.outputGone
        guard holdPause() else {
            // A page's press may have muted it in place of the pause: told
            // it's forgotten, as in `muteIfPlayingAnyway`, or nothing would
            // lift that mute (K4a-5 of 12-23).
            if outputGone { await forgetPauseAsOutputWent() }
            return
        }
        if !autoPauseEnabled {
            // Auto-pause was turned off while we were pausing: undo it.
            scheduleResume(after: nil)
        } else if activeSources.isEmpty, !isShutDown {
            // Every app stopped while we were pausing, too late to call it off.
            scheduleResume(after: nil)
        } else if await hearsPlayer(nil) != .unknown, !(await pauseIsItsOwnMute()), pausedByUs, !isShutDown,
                  !activeSources.isEmpty {
            // Watched where its sound is measured (not in AntiDot mode), unless
            // its pause is a mute of its own.
            watchRestart(after: Self.restartWatchDelay)
        }
    }

    /// A player that says it's paused or stopped while it plays here (a web
    /// app's ad, during which its button reads "Play") is muted instead, if it
    /// can be: that's our pause, and resuming lifts the mute. `taken`: the
    /// pauses as the output went away taken as this pause began.
    private func muteIfPlayingAnyway(saying state: PlayerState, taken: Int) async -> Bool {
        // The player alone: `heldByMute` isn't set until `noteHeldByMute()` below.
        guard state == .paused || state == .stopped, let muting = player as? any MutingMusicPlayer,
              await muting.muteIfPlayingAnyway() else { return false }
        // Its monitoring stopped while it was measured: a pause would be kept
        // (the user plays it again), but a mute nothing will ever lift is
        // lifted now (the user, 2026-10-20).
        guard !isShutDown else {
            await muting.releaseMute()
            return true
        }
        pauseFailure = nil
        volumeLeveler?.musicPaused(since: pause.began) // the next resume may lower the volume
        playerState = .paused
        logger.info("[arbiter] \(self.player.name, privacy: .public) is \(state.rawValue, privacy: .public) but can be heard — muted, because these apps play: \(self.playingApps, privacy: .public)")
        pause.forgetEarlier()
        // Held only when the pause is (not with the Mac asleep meanwhile).
        // Not held as the output went away during it, the page is told its
        // pause is forgotten, as a pause kept is (`keepPaused`): paused for
        // real once it can be, its mute lifted then; nothing else would ever
        // lift that mute (the output-gone page mute of the 2026-12-02 check).
        // Not `releaseMute`, which would let an ad be heard while the pause
        // stays the user's. The Mac asleep meanwhile, it's told once awake,
        // as a pause forgotten in a sleep is (`tellForgottenPause`).
        // Nor, as the output went away, while AutoHush pauses it so, or
        // paused so since this pause began: its read may have crossed that
        // press (a page's ignored press muting it), and held on top it would
        // be resumed on the next output once the apps stop; still pausing
        // so, that pausing's end checks it again (R-2 of 1.4.13's review).
        let crossed = pausingAsOutputWent || pausesAsOutputWentTaken != taken
        let outputGone = pause.outputGone || crossed
        guard !crossed, holdPause() else {
            if outputGone {
                if !isAsleep, !pause.slept, pausingAsOutputWent { pauseLeftWhilePausing = true }
                await forgetPauseAsOutputWent()
            }
            return true
        }
        pause.noteHeldByMute()
        // Things may have changed while it was measured.
        if !isShutDown, !autoPauseEnabled || activeSources.isEmpty { scheduleResume(after: nil) }
        return true
    }

    /// The music paused as the output went away, no pause held: the player
    /// is told that pause is forgotten, at once, or, the Mac asleep
    /// meanwhile, once it's awake, as a pause forgotten in a sleep is
    /// (`tellForgottenPause`). Not once its monitoring stopped handing its
    /// pause over: a page's mute is the new one's then (`keepPaused`).
    func forgetPauseAsOutputWent() async {
        guard !shutDownHandingOver else { return }
        guard !isAsleep, !pause.slept else {
            forgotPauseInSleep = true
            return
        }
        await (player as? any MutingMusicPlayer)?.forgetPause()
    }

    /// A player heard while it says it's paused or stopped, as other apps
    /// play, is muted in place of a pause (the user, 2026-10-24: "If the
    /// selected player is producing sound … first you should try to pause it.
    /// If pauses didn't work, you should mute it"; its pause is pressed again
    /// while it's muted). Heard just now, it's looked at again a moment
    /// later, past a pause's tail, so a pause of the user's just before isn't
    /// taken for sound.
    private func mutesHeardWhileQuiet(_ state: PlayerState, again unanswered: UnansweredPause?) async -> Bool {
        if let since = heardWhileQuietSince {
            heardWhileQuietSince = nil
            guard await hearsPlayer(since.addingTimeInterval(Self.pauseTail)) == .heard,
                  !isShutDown, autoPauseEnabled, !isFadingOut, !activeSources.isEmpty else { return false }
            return await muteInsteadOfPause("is heard while it says it’s \(state.rawValue)",
                                            failure: .playerCommandFailed(.pressIgnored), whileQuiet: true)
        }
        guard await hearsPlayer(nil) == .heard, !isShutDown, autoPauseEnabled, !activeSources.isEmpty else { return false }
        heardWhileQuietSince = clock()
        schedulePause(after: Self.silentRecheckInterval, again: unanswered)
        return true
    }

    /// The player was found paused by the check an app's start called for,
    /// having stopped playing as that app started: the app paused it (some
    /// players pause others by default as they start). That pause counts as
    /// ours, so the music comes back once the apps stop, as if AutoHush had
    /// paused it. A pause from before the app was heard, or more than
    /// `startPauseWindow` after, is the user's, and stays.
    func takeOverPauseOfStartingApp(_ state: PlayerState, checkedAt checked: Date) -> Bool {
        guard state == .paused, !isShutDown, autoPauseEnabled, mayBeStartingAppsPause(checkedAt: checked) else {
            return false
        }
        pauseFailure = nil
        volumeLeveler?.musicPaused(since: pause.began) // the next resume may lower the volume
        logger.info("[arbiter] \(self.player.name, privacy: .public) stopped as another app started — it comes back once the apps stop (playing now: \(self.playingApps, privacy: .public))")
        pause.forgetEarlier()
        // Things may have changed while the player answered.
        if holdPause(), !isShutDown, activeSources.isEmpty { scheduleResume(after: nil) }
        return true
    }

    /// Whether, by timing alone, the player's stop could be the doing of the
    /// latest app to start, in a check `checked` at most `startCheckWindow`
    /// after it counted as playing: the stop came surely after the app was
    /// first heard (give or take `hearingDelay`) and at most
    /// `startPauseWindow` after. Its report may come late
    /// (`MusicPlayer.stateReportDelay`), so a stop reported by a player read
    /// once a second can't be placed that precisely, and never counts.
    private func mayBeStartingAppsPause(checkedAt checked: Date) -> Bool {
        guard !pausedByUs, let start = latestStart, let stopped = stoppedPlayingAt,
              checked.timeIntervalSince(start.counted) <= Self.startCheckWindow else { return false }
        // AutoHush's own pause as the output went away stands: any stop
        // since is that pause, the player taken as playing since none
        // (F2 of the race fixes' review, 4 of its fix's review).
        guard pausedAsOutputWentAt == nil else { return false }
        let earliest = stopped.addingTimeInterval(-player.stateReportDelay)
        return earliest.timeIntervalSince(start.heard) >= -Self.hearingDelay
            && stopped.timeIntervalSince(start.heard) <= Self.startPauseWindow
    }

    /// The music is paused, or muted, by us now. When the Mac went to sleep
    /// while that was under way (the fade-out or the listening took that
    /// long), the pause is forgotten at once, as any pause held then (see
    /// `setAsleep`), even when it's awake again by now: `false`.
    private func holdPause() -> Bool {
        if pause.outputGone {
            pause.forgetOutputGone()
            logger.info("[arbiter] paused as the output went away: \(self.player.name, privacy: .public) stays paused")
            return false
        }
        guard isAsleep || pause.slept else {
            pause.hold()
            // A call already playing counts too: a pause taken over, or a
            // mute, has no fade-out that noted it.
            noteCalls()
            return true
        }
        forgotPauseInSleep = true
        logger.info("[arbiter] paused as the Mac went to sleep: \(self.player.name, privacy: .public) stays paused")
        return false
    }
}
