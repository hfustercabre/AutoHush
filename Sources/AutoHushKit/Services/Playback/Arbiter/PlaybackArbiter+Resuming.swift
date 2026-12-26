import Foundation
import os

// PlaybackArbiter: resuming it, and when.
extension PlaybackArbiter {
    /// Calls off the pending resume: a source started, Auto-Pause went off,
    /// the Mac sleeps, resumes are held, the arbiter shuts down, or a newer
    /// one takes its place.
    func forgetPendingResume() {
        if let pendingResumeID, let pendingResumeTask { calledOff[pendingResumeID] = (pendingResumeTask, pendingResumeWait) }
        pendingResumeTask?.cancel()
        pendingResumeTask = nil
        pendingResumeWait = nil
        pendingResumeID = nil
    }

    /// Resumes the music in a task of its own: after `delay`, or right away
    /// when it is `nil`. A newer resume or a source starting calls it off.
    func scheduleResume(after delay: TimeInterval?, retriesLeft: Int = PlaybackArbiter.resumeRetries) {
        forgetPendingResume()
        let id = UUID()
        pendingResumeID = id
        let debounceTask = delay.map { debounceScheduler.scheduleDebounce(after: $0) }
        pendingResumeWait = debounceTask
        pendingResumeTask = Task { [weak self] in
            _ = await debounceTask?.value
            await self?.resumeIfStillPending(id: id, retriesLeft: retriesLeft)
        }
    }

    private func resumeIfStillPending(id: UUID, retriesLeft: Int) async {
        defer { pendingTaskEnded(id) }
        if takenOver?.resume == id { takenOver = nil } // its wait is over
        guard pendingResumeID == id, !isShutDown, !isAsleep else { return }
        // With auto-pause off, music we paused comes back even while others play.
        guard activeSources.isEmpty || !autoPauseEnabled else {
            return
        }
        guard pausedByUs else {
            publishPlaybackState()
            return
        }
        // Its real pause pressed as the output went away (`realPauseRefused`;
        // judged by its sound only when muted while quiet): its answer keeps
        // the mute or ends the pause, the user's, so the apps' stop (often
        // the disconnect's own) waits for it (R3-1, C2-R-2).
        guard !outputGoneCheckUnderWay else {
            logger.info("[arbiter] \(self.player.name, privacy: .public) stays muted until its pause is judged")
            return
        }
        guard !resumesHeld else {
            logger.info("[arbiter] \(self.player.name, privacy: .public) stays paused: its resumes are held")
            publishPlaybackState()
            return
        }
        // A mute kept in place of a kept pause (its real pause refused) is
        // never resumed, unmuted on whatever output plays now: kept again,
        // its real pause tried once more (D1, the user's pick, 2026-11-07).
        guard !mute.outlastsApps else {
            logger.info("[arbiter] \(self.player.name, privacy: .public) stays paused: its pause was kept")
            await keepPaused()
            return
        }
        guard configuration.resumesPlayback else {
            logger.info("[arbiter] \(self.player.name, privacy: .public) stays paused: Resume playback is off")
            await keepPaused()
            return
        }
        guard !(configuration.staysPausedAfterCalls && pause.call) else {
            logger.info("[arbiter] \(self.player.name, privacy: .public) stays paused: a call came during the pause (Stay paused after calls)")
            await keepPaused()
            return
        }
        await resumeNow(id: id, retriesLeft: retriesLeft)
    }

    /// Our pause, kept instead of resumed (or as the output went away:
    /// `outputGone`), becomes the user's.
    func keepPaused(outputGone: Bool = false) async {
        // Muted while it plays on (its pause didn't take, or it started again
        // by itself): paused for real before the mute is lifted, as it's to
        // stay paused. Refused, it stays muted, still AutoHush's pause, as
        // any mute in place of a pause: lifting it would play the music out
        // loud (the user, 2026-11-02). Shown as muted, with Unmute, until
        // the user pauses or plays it themselves (K1-2, the user, 2026-11-07).
        // Still the same mute once the real pause answers: the menu's Unmute
        // during that wait ended the mute, and marking it then would keep
        // every later pause from being resumed; a new app's refused pause
        // may have muted it again since, a pause of its own (F-4). One muted
        // while it said it doesn't play is judged by its sound as the output
        // went away (`realPauseRefused`; C-2 of 1.4.4's review).
        let muted = mute.generation, heldPause = pause.generation
        // Held as the output went away, by any way in (the disconnect, its
        // press finding the pause held meanwhile, a take-back): a restart
        // mute whose tap is made meanwhile isn't held again (A4; C-1 of
        // 1.4.13's review).
        if outputGone, pausedByUs { outputGoneWhileHeld += 1 }
        // An output-gone check's end is told with its answer (the mute kept,
        // the pause ended), or here when there's none: told before it, a
        // take-back in between would take it as neither (R-1 of 1.4.12's
        // review).
        defer { publishPauseHold() }
        let refused: Bool? = mutedInstead ? await realPauseRefused(mute: muted, outputGone: outputGone) : false
        guard let refused else { return } // ended or changed while its sound was measured
        // Stopped during the press, its pause handed over: a page's own mute
        // is the new monitoring's, which presses this real pause again when
        // it knows of the press, so it isn't told the pause is forgotten
        // from here; stopped plainly, it is, the only thing that would lift
        // a mute the press made (R-4 of 1.4.12's review, the user: "Add the
        // guard anyway"). Not before its stop runs: a press answered
        // between the new monitoring's take-over and this stop still
        // forgets it, kept as is (G-1 of its review, the user, 2026-12-07):
        // a page's mute is lifted only once the page is paused or silent,
        // so nothing is heard, and it ends as the new monitoring would.
        guard !shutDownHandingOver else { return }
        if refused, mutedInstead {
            guard mute.generation == muted else { return }
            // Nothing to show it with (a player not chosen): unmuted once no
            // app plays; until then, kept muted, not heard over them (D2, F-2).
            guard keptMuteShown || !activeSources.isEmpty else {
                endUnshownKeptMute()
                return
            }
            logger.info("[arbiter] \(self.player.name, privacy: .public) refused its pause: it stays muted")
            mute.noteOutlastsApps()
            publishPlaybackState() // shown as muted, with Unmute (C-1)
            // Its real pause still tried, as while muted, also once no app
            // plays (C-4, the user, 2026-10-24: "if at any point it can be
            // paused instead of muted, it should pause it").
            if restartWatch == nil, tapsAllowed() { watchRestart(after: Self.silentRecheckInterval) }
            return
        }
        // A newer pause began while its real pause was pressed (the menu's
        // Unmute, then a new app's pause): that one stands, not ended here
        // (C2-REF-2).
        guard pause.generation == heldPause else { return }
        // Ending as the output went away: told as a check still under way
        // until its end is (R1 of the 1.4.12 fixes' review).
        if outputGone { outputGoneEndings += 1 }
        // Muted while it said it doesn't play, its pause taken: shown as
        // paused, not as the playing it was heard as (N-1).
        if mutedInstead, mute.whileQuiet, mute.generation == muted { playerState = .paused }
        pause.end()
        // A mute standing in for the pause: the player is paused for real
        // and the mute lifted, as when the Mac slept (`forgetPause`).
        if let muting = player as? any MutingMusicPlayer { await muting.forgetPause() }
        publishPlaybackState()
        if outputGone { outputGoneEndings -= 1 }
    }

    /// Muted in place of the pause, paused for real as the pause is kept
    /// (`keepPaused`): whether that pause was refused. As the output went
    /// away (`outputGone`), nothing else lifts the mute from the press to
    /// its answer (`outputGoneChecks`): the apps' stop, often the
    /// disconnect's own, may come during a press that takes seconds (an
    /// added app's refusal) and would resume it on the next output (R4-2;
    /// C2-R-2, the user's pick, 2026-12-04). Refused, it's held until its
    /// sound could be judged, `outputMoveAllowance` and a silence window
    /// from the press: the sound's move to the next output reads as silence
    /// for about 1 s, which the watch's look would take as its pause
    /// (C2-REF-1; R10-I1, the user's pick, 2026-12-05). One muted while it
    /// said it doesn't play (`mute.whileQuiet`) reads as paused whatever it
    /// does, so its pause gone through is judged by its sound from
    /// `outputMoveAllowance` after the press, once it has had time to reach
    /// the next output: still heard, it's refused; silent, or not measured
    /// (no app playing beside it, AntiDot mode), it took, though never
    /// sooner than a silence window after then (F1 of round 5) (C-2 of
    /// 1.4.4's review, the user's pick, 2026-12-04; kept for another reason,
    /// Resume playback off or a call, it's taken as paused, as before).
    /// `nil`: held or judged by its sound, the mute ended anyway (AutoHush
    /// stopping, a relaunch the watch couldn't mute again; during a refused
    /// press, nothing is held for it, R11-2) or another began while its
    /// sound was measured (`generation`), so there's nothing of this pause
    /// left to keep; kept for another reason, an output-gone press began
    /// during its press, and that one's answer decides (F3 of round 5,
    /// R6-1), or it wasn't pressed, its pause over by its turn
    /// (`pressKeptPause`). Commands (the user's Unmute, AntiDot mode, the
    /// player's own reports) wait behind it (`MonitoringPipeline`), and a
    /// pause kept for another reason isn't begun during one
    /// (`resumeIfStillPending`).
    private func realPauseRefused(mute generation: Int, outputGone: Bool) async -> Bool? {
        let judged = outputGone && mute.whileQuiet, heldPause = pause.generation
        let begunBefore = outputGoneChecksBegun
        if outputGone {
            outputGoneChecks.append(generation)
            outputGoneChecksBegun += 1
            publishPauseHold() // a take-back presses it again (R-1 of 1.4.12's review)
            // Shown as paused, with the mute's Unmute, from the check's start,
            // not only once it ends (C2-INT-1).
            if outputGoneCheckUnderWay { publishPlaybackState() }
        }
        defer {
            if outputGone {
                if let check = outputGoneChecks.firstIndex(of: generation) { outputGoneChecks.remove(at: check) }
                lastOutputGoneCheck = (generation, clock()) // its end (R2-2 of 1.4.12's review)
                realPauseMark = nil
            }
        }
        // Pressed once nothing else presses the player's pause, a look's
        // quiet press or another monitoring's, in a task its monitoring's
        // stop doesn't cut short, and timed from that press
        // (`OutputGonePresses`, R5 of the 1.4.12 fixes' review).
        let pressed: OutputGonePresses.Pressed
        if outputGone {
            // Counted as such a press, from before its turn, so a read of
            // the player playing meanwhile (a read again, a look) doesn't
            // end its mark (`pausingAsOutputWent`; R1 of D4's review).
            pressesAsOutputWent += 1
            pressed = await outputGonePresses.run(player.bundleID) { [self] in await self.pressRealPauseAsOutputWent() }
            await endPressAsOutputWent(took: pressed.refusal == nil)
        } else {
            let kept = await outputGonePresses.run(player.bundleID) { [self] in
                await self.pressKeptPause(heldPause)
            }
            guard let kept else { return nil }
            pressed = kept
        }
        let refusal = pressed.refusal, answered = uptime()
        if !outputGone, outputGoneChecksBegun != begunBefore { return nil } // refused or not (C2-R-1)
        // Timed on `uptime`, which a wall-clock step (a time sync) doesn't
        // move: the hold and the check last as long whatever the Mac's
        // clock does meanwhile (R13-I1, C2-REF-3).
        let since = pressed.up + Self.outputMoveAllowance
        // Silent or not measured sooner is the move's own gap (an output off
        // for a look, the app beside it untapped), not a verdict.
        let judgedFrom = since + AudioMonitor.playerSilenceWindow
        if refusal != nil {
            // Refused: held as long all the same, quiet or not, so the watch's
            // look doesn't read the move's gap as its pause and unmute it as
            // it plays on (C2-REF-1, R10-I1); never longer (R11-1).
            guard outputGone else { return true }
            let longest = Self.outputMoveAllowance + AudioMonitor.playerSilenceWindow
            let gap = min(judgedFrom - uptime(), longest)
            if gap > 0 {
                // Ended during the press: nothing left to hold (R11-2).
                guard mute.generation == generation, !isShutDown else { return nil }
                _ = await debounceScheduler.scheduleDebounce(after: gap).value
                guard mute.generation == generation, !isShutDown else { return nil }
            }
            return true
        }
        guard judged, mute.whileQuiet, mutedInstead, mute.generation == generation else { return false }
        // A slow press played on until it answered: its sound up to then,
        // and a tail after, isn't a refusal (C2-REF-4).
        let heardFrom = max(since, answered + Self.pauseTail)
        var looksLeft = Self.quietPauseLooks, earlyLookFree = true
        while true {
            var hearing = await hearsPlayer(clockTime(ofUptime: heardFrom))
            let early = judgedFrom - uptime()
            if hearing == .silent || hearing == .unknown, early > 0 {
                hearing = .measuring(remaining: early)
                // The move's gap waited out once without using a look: a gap
                // longer than the allowance would use them all (R7-I1).
                if earlyLookFree { earlyLookFree = false; looksLeft += 1 }
            }
            switch hearing {
            case .heard:
                // It plays on: its mark goes, unless a newer press's stands
                // (D4; told apart by number, not time, #6).
                if realPauseMark == pauseAsOutputWentMarks { pausedAsOutputWentAt = nil }
                return true
            case .silent, .unknown:
                return false
            case .measuring(let remaining):
                looksLeft -= 1
                // Never measured long enough: as one that took (silent so
                // far, since then).
                guard looksLeft > 0 else { return false }
                // As long as the monitor says, not capped: a tick's lag
                // makes it longer than the hold, and the looks would run out
                // before it's heard (R12-1).
                _ = await debounceScheduler.scheduleDebounce(after: remaining).value
                guard mute.generation == generation, !isShutDown else { return nil }
            }
        }
    }

    /// `realPauseRefused`'s real pause of one kept for another reason, in
    /// its turn: `nil`, not pressed, once that pause ended meanwhile (the
    /// menu's Unmute) or the monitoring stopped, the music playing on. Not
    /// pressed either, but taken, when the press before it paused it for
    /// real and unmuted it, its pause still held (AntiDot mode's): it's kept.
    private func pressKeptPause(_ heldPause: Int) async -> OutputGonePresses.Pressed? {
        guard !isShutDown, pausedByUs, pause.generation == heldPause else { return nil }
        return (clock(), uptime(), mutedInstead ? await pauseForReal(uncovered: false) : nil)
    }

    /// `realPauseRefused`'s real pause as the output went away, in its turn:
    /// marked AutoHush's own (`pausedAsOutputWentAt`), so an app starting
    /// just then doesn't take it over and resume it on the next output;
    /// unmarked in that same turn when it's refused, before a later press
    /// marks it (D4 of the race fixes' review; D3, 1 of its fix's). A mark
    /// from before goes too: the muted player played meanwhile, so that
    /// pause was over already (#6 of the round-11 review).
    private func pressRealPauseAsOutputWent() async -> OutputGonePresses.Pressed {
        let at = clock(), up = uptime()
        pausedAsOutputWentAt = at
        realPauseMark = pauseAsOutputWentMarks
        let refusal = await pauseForReal(uncovered: false)
        if refusal != nil { pausedAsOutputWentAt = nil }
        return (at, up, refusal)
    }

    /// The time on `clock` that `uptime` read `up` at, as `clock` reads
    /// now: what the monitor is asked with (`hearsPlayer`).
    private func clockTime(ofUptime up: TimeInterval) -> Date {
        clock().addingTimeInterval(up - uptime())
    }

    /// How many times a quiet mute's real pause is looked at while its sound
    /// is measured (`realPauseRefused`): the first, then once after each
    /// `measuring` wait, a tick's lag allowed for; the last look isn't
    /// waited after.
    static let quietPauseLooks = 3

    /// Resumes the player after re-checking its live state: if the user manually
    /// paused, resumed, or quit it while the source was active, respect
    /// that and do not override their intent. Gives up when the pending
    /// resume `id` was cancelled or replaced while the player was queried.
    private func resumeNow(id: UUID, retriesLeft: Int) async {
        // An app that went quiet with its sound kept open (a game) is
        // listened to first: playing again, it may soon count as playing,
        // so the resume waits as long as an app takes to count, then looks
        // again (R2, the user, 2026-10-27). Not on a retry's way, nor with
        // Auto-Pause off, which brings the music back though apps play.
        if retriesLeft == Self.resumeRetries, autoPauseEnabled, await quietAppPlaysAgain() {
            guard !isShutDown, pendingResumeID == id else { return }
            logger.info("[arbiter] resume waits — an app that went quiet plays again")
            scheduleResume(after: startConfirmation + Self.takeOverMargin)
            return
        }
        guard !isShutDown, pendingResumeID == id else { return }
        let currentState = await livePlayerState()
        guard !isShutDown, pendingResumeID == id else { return }
        if currentState == .unknown, retriesLeft > 0 {
            logger.info("[arbiter] \(self.player.name, privacy: .public) didn’t answer — trying the resume again")
            scheduleResume(after: Self.resumeRetryDelay, retriesLeft: retriesLeft - 1)
            return
        }
        // Muted while it said it doesn't play: only unmuted, never played.
        if mute.whileQuiet {
            logger.info("[arbiter] \(self.player.name, privacy: .public) unmuted, not played: it said it doesn’t play")
            pause.end() // the mute is lifted as it's published
            publishPlaybackState()
            return
        }
        if mutedInstead, currentState == .playing {
            logger.info("[arbiter] \(self.player.name, privacy: .public) unmuted, because \(self.autoPauseEnabled ? "no other app plays" : "Auto-Pause is off", privacy: .public)")
            endedPlaying = pause.generation
            pause.end() // the mute is lifted as it's published
            publishPlaybackState()
            return
        }
        // Still no answer after its tries: given up, and the menu says so
        // with Try Again (the user, 2026-10-25).
        if currentState == .unknown {
            logger.info("[arbiter] \(self.player.name, privacy: .public) didn’t answer — the resume is given up")
            pause.end()
            resumeFailure = .playerNotResponding
            await releaseHeldMute()
            publishPlaybackState()
            return
        }
        // Said playing, yet not heard through the pause (a player's trailers
        // that report no state and keep its output open): it's still paused.
        let pausedUnheard = currentState == .playing && pause.hearing == .silent
        guard currentState == .paused || pausedUnheard else {
            // Playing: nothing to resume, whoever started it (nothing is
            // judged the user's once no other app plays: the user, 2026-10-24).
            if currentState == .playing {
                logger.info("[arbiter] resume skipped — \(self.player.name, privacy: .public) plays already")
                endedPlaying = pause.generation
            } else {
                logger.info("[arbiter] resume skipped — \(self.player.name, privacy: .public) is \(currentState.rawValue, privacy: .public) (user interaction detected)")
            }
            pause.end()
            await releaseHeldMute()
            publishPlaybackState()
            return
        }

        // After quieter apps, the Mac's volume lowered to their level first,
        // while nothing plays (Settings → Behavior), and left so. A try
        // again, or another monitoring resuming for the same quiet, finds
        // it lowered already since the pause (`ResumeLeveling`). Not while
        // an app still plays (Auto-Pause off): it would drop with it
        // (engine-4 of 11-19, the user, 2026-11-19).
        if configuration.levelsMusic, activeSources.isEmpty, let volumeLeveler, let offset = await resumeOffset() {
            guard !isShutDown, pendingResumeID == id else { return }
            volumeLeveler.lower(by: offset)
        }

        // Forget the pending resume without cancelling it: this may be running
        // inside it, and a cancelled task would rush the fade-in's steps.
        let resuming = pendingResumeTask
        resumeTask = resuming
        pendingResumeTask = nil
        pendingResumeWait = nil
        pendingResumeID = nil
        // From its pause's end it reads paused until its play takes: the
        // output going away meanwhile is this resume's to answer
        // (`handleOutputDisconnected`; R-3 of 1.4.12's review), a held
        // player's too, its Auto-Pause turned off only once this has begun
        // (`HeldPauses.end`, told this pause's end). One Auto-Pause off
        // brings only once Auto-Pause is on again: Pause on disconnect
        // follows Auto-Pause (F1 of the R-3 fix's review, A1 of its round 2,
        // N3-1 of the race fixes' review).
        let outputGone = OSAllocatedUnfairLock(initialState: false)
        resumesOutputGone[id] = (outputGone, autoPauseEnabled)
        let ended = pause.generation
        pause.end()
        // Muted through the pause, or in place of it (found paused before a
        // look turned the mute into a pause): heard as it plays and fades in.
        await liftPauseMute()
        let pausedAsOutputWent = await playAgain(
            after: ended, unless: outputGone, why: autoPauseEnabled ? "no other app plays" : "Auto-Pause is off"
        ) { error in
            if retriesLeft > 0, !isShutDown, !isAsleep, pendingResumeID == nil, activeSources.isEmpty || !autoPauseEnabled {
                // Still ours to resume, unless something called it off meanwhile.
                pause.hold()
                scheduleResume(after: Self.resumeRetryDelay, retriesLeft: retriesLeft - 1)
            } else {
                // Its tries done, with nothing playing to pause it again: the menu says so.
                if retriesLeft == 0, !isShutDown, !isAsleep, activeSources.isEmpty || !autoPauseEnabled {
                    resumeFailure = error as? MusicPlayerError ?? .playerCommandFailed(.pressFailed)
                }
            }
        }
        publishPlaybackState()
        await endPlaying(id, unless: outputGone, pausedAsOutputWent: pausedAsOutputWent) {
            if resumeTask == resuming { resumeTask = nil } // unless a newer resume started meanwhile
        }
    }

    /// Plays the music again, fading it in, a pause of AutoHush's just over
    /// (`ended`, its `generation`): a resume's, or one a press took after its
    /// end (`pressPause`). The output gone meanwhile (`outputGone`, in
    /// `resumesOutputGone`), it stays paused, the user's
    /// (`stayPausedAsOutputWent`): `true` once a pause at once took the music
    /// down then. `failed`: its play refused otherwise.
    func playAgain(after ended: Int, unless outputGone: OSAllocatedUnfairLock<Bool>, why: String,
                   failed: (any Error) -> Void) async -> Bool {
        do {
            let played = try await fader.playAndFadeIn(unless: { outputGone.withLock { $0 } })
            if outputGone.withLock({ $0 }) { return await stayPausedAsOutputWent(played: played) }
            // Paused again meanwhile, at once (no fade-out), for an app that
            // started: that pause says how it stands (K1a-7 of 12-23).
            if pause.generation == ended {
                playerState = .playing
                pausedAsOutputWentAt = nil // played again: that pause is over
                // Played by AutoHush: a stop from now on isn't a press's
                // for that pause, but the user's (C-1 of 1.4.20's review).
                endedPlaying = nil
            }
            logger.info("[arbiter] \(self.player.name, privacy: .public) resumed, because \(why, privacy: .public)")
            confirmResumeLater()
        } catch {
            logger.error("[arbiter] resume failed: \(error)")
            if outputGone.withLock({ $0 }) {
                // Not played as the output went away: neither tried again
                // nor said to have failed, it stays paused, the user's (R-3).
                _ = await stayPausedAsOutputWent(played: false)
            } else {
                failed(error)
            }
        }
        return false
    }

    /// The play `id` (`playAgain`) is over, as shown: the output going away
    /// from now on isn't its to answer. `cleared` runs once that's told.
    func endPlaying(_ id: UUID, unless outputGone: OSAllocatedUnfairLock<Bool>, pausedAsOutputWent: Bool,
                    cleared: () -> Void = {}) async {
        resumesOutputGone[id] = nil
        publishPauseHold() // its stop as the output went away over (R-3's residual)
        cleared()
        // Its stop for the output going away over: a report that the player
        // plays meanwhile is checked again unless it paused the music (R7-3
        // of the F2 fix's round 7; a press that failed too, RB-2 of round 10).
        if outputGone.withLock({ $0 }) { await endPausingAsOutputWent(paused: pausedAsOutputWent) }
    }

    /// The output went away during the resume (`resumesOutputGone`): the
    /// music stays paused, the user's from then on, as a pause of ours does
    /// then (`keepPaused`): its play not pressed, or, `played`, paused at
    /// once, as music playing then is (`handleOutputDisconnected`), never
    /// played on through the next output (R-3 of 1.4.12's review).
    /// `true` once that pause at once took the music down.
    private func stayPausedAsOutputWent(played: Bool) async -> Bool {
        latestStart = nil // no app's doing, to be taken over and resumed (F2 of the race fixes' review)
        if played {
            if case .failure(let error) = await pauseAtOnceAsOutputWent(ifPlaying: false) {
                logger.error("[arbiter] pausing \(self.player.name, privacy: .public) as the output went away failed: \(error)")
                playerState = .playing // it plays on, shown so
                return false
            }
            playerState = .paused
        }
        logger.info("[arbiter] the output went away during the resume: \(self.player.name, privacy: .public) stays paused")
        // A mute of its own its play would have lifted goes once it's paused
        // for real, as with a pause kept then (`keepPaused`).
        if let muting = player as? any MutingMusicPlayer { await muting.forgetPause() }
        return played
    }

    /// A player whose state is read by polling (`stateReportDelay`) reports
    /// only changes from its last read, the pause before the resume: one
    /// that didn't start after all (its window closed during the fade-in,
    /// 2026-10-22) would read paused again and say nothing, and
    /// stay shown as playing, on another device since nothing is heard
    /// here. So it's asked once more a moment after the resume.
    private func confirmResumeLater() {
        guard player.stateReportDelay > 0 else { return }
        let wait = debounceScheduler.scheduleDebounce(after: Self.resumeConfirmDelay)
        Task { [weak self] in
            _ = await wait.value
            await self?.confirmResumed()
        }
    }

    /// Still taken as playing, and no newer pause or resume: what the player
    /// says now stands.
    func confirmResumed() async {
        guard !isShutDown, playerState == .playing, !pausedByUs, !isFadingOut, pendingResumeID == nil else { return }
        let state = await livePlayerState()
        guard state != .playing, state != .unknown else { return }
        logger.info("[arbiter] \(self.player.name, privacy: .public) is \(state.rawValue, privacy: .public) after the resume")
        publishPlaybackState()
    }

    /// Try Again on the menu's "Couldn't resume": the resume once more, with
    /// its tries, as long as no other app plays.
    func retryResume() {
        guard !isShutDown, resumeFailure != nil else { return }
        resumeFailure = nil
        guard !isAsleep, activeSources.isEmpty || !autoPauseEnabled else { return }
        logger.info("[arbiter] the user asked to try resuming \(self.player.name, privacy: .public) again")
        pause.hold()
        publishPlaybackState()
        scheduleResume(after: nil)
    }
}
