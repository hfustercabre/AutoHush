import Foundation

// PlaybackArbiter: resuming it, and when.
extension PlaybackArbiter {
    /// Calls off the pending resume: a source started, Auto-Pause went off,
    /// the Mac sleeps, resumes are held, or the arbiter shuts down.
    func cancelPendingResume() {
        forgetPendingResume()
    }

    /// Forgets the pending resume, for a newer one to take its place.
    private func forgetPendingResume() {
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
        let muted = mute.generation
        let refused: Bool? = mutedInstead ? await realPauseRefused(mute: muted, bySound: outputGone) : false
        guard let refused else { return } // ended or changed while its sound was measured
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
        pause.end()
        // A mute standing in for the pause: the player is paused for real
        // and the mute lifted, as when the Mac slept (`forgetPause`).
        if let muting = player as? any MutingMusicPlayer { await muting.forgetPause() }
        publishPlaybackState()
    }

    /// Muted in place of the pause, paused for real as the pause is kept
    /// (`keepPaused`): whether that pause was refused. One muted while it
    /// said it doesn't play (`mute.whileQuiet`) reads as paused whatever it
    /// does, so as the output went away (`bySound`) its pause gone through
    /// is judged by its sound since, past the pause's tail: still heard,
    /// it's refused; silent, or not measured (no app playing beside it,
    /// AntiDot mode), it took (C-2 of 1.4.4's review, the user's pick,
    /// 2026-12-04, for the output going away: kept for another reason,
    /// Resume playback off or a call, it's taken as paused, as before).
    /// `nil`: the mute ended (the apps' stop, a look reading it silent, a
    /// quit) or another began while its sound was measured (`generation`),
    /// so there's nothing of this pause left to keep.
    private func realPauseRefused(mute generation: Int, bySound: Bool) async -> Bool? {
        let pressed = clock()
        if await pauseForReal(uncovered: false) != nil { return true }
        guard bySound, mute.whileQuiet, mutedInstead, mute.generation == generation else { return false }
        let since = pressed.addingTimeInterval(Self.pauseTail)
        var looksLeft = Self.quietPauseLooks
        while true {
            switch await hearsPlayer(since) {
            case .heard:
                return true
            case .silent, .unknown:
                return false
            case .measuring(let remaining):
                looksLeft -= 1
                // Never measured long enough: as one that took (silent so
                // far, past the tail).
                guard looksLeft > 0 else { return false }
                _ = await debounceScheduler.scheduleDebounce(after: remaining).value
                guard mute.generation == generation, !isShutDown else { return nil }
            }
        }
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
        pause.end()
        // Muted through the pause, or in place of it (found paused before a
        // look turned the mute into a pause): heard as it plays and fades in.
        await liftPauseMute()
        do {
            try await fader.playAndFadeIn()
            playerState = .playing
            logger.info("[arbiter] \(self.player.name, privacy: .public) resumed, because \(self.autoPauseEnabled ? "no other app plays" : "Auto-Pause is off", privacy: .public)")
            confirmResumeLater()
        } catch {
            logger.error("[arbiter] resume failed: \(error)")
            // Still ours to resume, unless something called it off meanwhile.
            if retriesLeft > 0, !isShutDown, !isAsleep, pendingResumeID == nil,
               activeSources.isEmpty || !autoPauseEnabled {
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
        if resumeTask == resuming { resumeTask = nil } // unless a newer resume started meanwhile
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
