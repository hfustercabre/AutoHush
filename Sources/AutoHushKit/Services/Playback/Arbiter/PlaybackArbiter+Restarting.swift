import Foundation

// PlaybackArbiter: the player heard while AutoHush holds its pause, or
// starting while other apps play.
extension PlaybackArbiter {
    /// Looks, after `delay` and then every `silentRecheckInterval` while
    /// AutoHush holds its pause and other apps play (or a mute kept with
    /// none, `pauseLookedAt`, as often as its pause can be pressed:
    /// `nextLookDelay`), whether the pause took
    /// and stays (or, muted, whether it can be paused now). The monitor also
    /// tells the moment the player is heard again (`handlePlayerHeard`); this
    /// is for what it can't tell: a sound that never stopped (a pause that
    /// didn't take), and a state that changed.
    func watchRestart(after delay: TimeInterval) {
        callOffRestartWatch()
        let wait = debounceScheduler.scheduleDebounce(after: delay)
        let task = Task { [weak self, debounceScheduler] in
            _ = await wait.value
            debounceScheduler.lookPassedWait() // tests only
            await self?.lookForRestart(after: wait)
        }
        restartWatch = (task, wait)
    }

    /// The pending look is called off: a newer one takes its place, or the
    /// pause it was for is over (`publishPlaybackState`), so it doesn't
    /// judge the next one, which may be a starting app's, taken over, with
    /// no look of its own (K1a-5 of 12-23).
    func callOffRestartWatch() {
        guard let restartWatch else { return }
        self.restartWatch = nil
        // Its wait ends at once, so the called-off watch is over now, not
        // when its time would have come; its look then gives way, no longer
        // the one pending (B-4 of 11-11: cancelling its task did nothing,
        // the wait it awaits running on).
        restartWatch.wait.cancel()
        let id = UUID()
        calledOffWatches[id] = restartWatch
        Task { [weak self] in
            await restartWatch.task.value
            await self?.watchEnded(id)
        }
    }

    private func watchEnded(_ id: UUID) { calledOffWatches[id] = nil }

    /// The look its watch (`wait`) was for, unless that watch was called off
    /// or replaced meanwhile: told on the actor, as this task runs off it
    /// until now, so a newer watch is never taken for its own (engine-7).
    private func lookForRestart(after wait: Task<Void, Never>) async {
        guard let watch = restartWatch, watch.wait == wait else { return }
        let look = watch.task
        lookUnderWay = look
        restartWatch = nil
        await lookAtPause()
        if lookUnderWay == look { lookUnderWay = nil }
    }

    private func lookAtPause() async {
        // Not while asleep (a kept mute outlasts it): looked at on waking.
        guard !isShutDown, !isAsleep, pausedByUs, pauseLookedAt else { return }
        if mutedInstead {
            await lookWhileMuted()
        } else if await handleRestart(reported: false) == false {
            letUserHaveIt()
        }
        // Watched while its sound is measured: not once AntiDot mode is on.
        if pausedByUs, pauseLookedAt, restartWatch == nil, tapsAllowed() { watchRestart(after: nextLookDelay) }
    }

    /// The monitor heard the player again while other apps play: looked at
    /// at once, held by AutoHush or not. A mute it makes is awaited here, so
    /// the monitor's next event waits for its tap (a moment): their order is
    /// kept.
    func handlePlayerHeard() async {
        guard !isShutDown, autoPauseEnabled, !isAsleep, !activeSources.isEmpty else { return }
        guard pausedByUs else {
            await playerStartedDuringApps()
            return
        }
        guard !mutedInstead, await handleRestart(reported: false) == false else { return }
        letUserHaveIt()
    }

    /// AutoHush's pause becomes the user's: they played the player.
    private func letUserHaveIt() {
        guard pausedByUs else { return }
        logger.info("[arbiter] \(self.player.name, privacy: .public) is heard again, played by the user: theirs, it won’t be resumed")
        pause.end(leftToUser: true) // a mute standing for it is lifted as it's published
        playerState = .playing
        pausedAsOutputWentAt = nil // heard playing: a pause as the output went away is over
        publishPlaybackState()
    }

    /// The player starts, or is heard, while other apps play and AutoHush
    /// holds no pause in it (it wasn't playing when they started, or it was
    /// silent): paused as at an app's start, unless the user started it
    /// (input to the player just before, `userPlayedJustNow`: the user,
    /// 2026-10-25), it's theirs already, its pause failed, or a pause is
    /// under way. Apps that count only by their open output, not measured
    /// yet (nothing was while the music was idle), are measured first, as
    /// when Auto-Pause comes back on: it's paused once their stop grace is
    /// over only if one still plays, heard (the user, 2026-11-02).
    /// `startedWithin`: when it started, if known only roughly (a start left
    /// to a pause as the output went away, seen first then; or read again,
    /// some time since it was taken as playing): the user's input judged
    /// for that span, not just now (RB-3, RA-3 of the F2 fix's round 10).
    func playerStartedDuringApps(startedWithin: ClosedRange<Date>? = nil, notBefore: Date? = nil) async {
        guard mayPauseStartedPlayer, !leftToPauseAsOutputWent(startedWithin: startedWithin) else { return }
        if userStartedIt(startedWithin: startedWithin, notBefore: notBefore) {
            pause.leaveToUser()
            readAgainWhilePausedAsOutputWent(since: startedWithin?.lowerBound) // taken as playing, maybe not read so (L1)
            logger.info("[arbiter] \(self.player.name, privacy: .public) was started by the user while other apps play — left playing")
            return
        }
        let notMeasured = await appsNotMeasuredYet()
        guard mayPauseStartedPlayer, !leftToPauseAsOutputWent(startedWithin: startedWithin) else { return } // things may have changed meanwhile
        if activeSources.isSubset(of: notMeasured) {
            logger.info("[arbiter] \(self.player.name, privacy: .public) plays while apps not measured yet do — pausing if they’re heard")
            schedulePause(after: configuration.sourceStopGrace + Self.remeasureMargin)
            pauseForJudgedStart = true
            return
        }
        logger.info("[arbiter] \(self.player.name, privacy: .public) plays while other apps do — pausing")
        cancelPendingPause()
        pauseForJudgedStart = true
        startPause()
    }

    /// Whether the user started the player while apps play: input to it
    /// just before (`userPlayedJustNow`), from no earlier than the apps'
    /// start and AutoHush's pauses as the output went away
    /// (`playerStartedDuringApps`; R5-2: also as a pause reads it).
    func userStartedIt(startedWithin: ClosedRange<Date>? = nil, notBefore: Date? = nil) -> Bool {
        // No input from before AutoHush's pause as the output went away: the
        // press read it playing, so that input was for the start it paused
        // (R5-1 of the F2 fix's round 15). `notBefore`: that pause's mark as
        // it stood before the read that saw this start, which may end it
        // (R6-1, R7-2, R8-3 of rounds 16 to 18), or one a later press that
        // failed took back (`pauseFloorTakenBack`, R8-1). A time after now
        // (a clock set back since: a test's, the app's never steps back)
        // says nothing: left out, the window alone judges (R6-2, R7-1).
        let now = clock()
        // That floor after now stands for no moment any more (input is timed
        // back from now): dropped, so it doesn't count again once the clock
        // passes it (R19-3 of round 19).
        if let taken = pauseFloorTakenBack, taken > now { pauseFloorTakenBack = nil }
        let floor = [appsPlayingSince, pausedAsOutputWentAt, notBefore, pauseFloorTakenBack]
            .compactMap { $0 }.filter { $0 <= now }.max()
        return !playsSilently && appsPlayingSince != nil
            && userPlayedJustNow(after: floor ?? .distantPast, startedWithin: startedWithin)
    }

    /// Nothing stops a pause of the player that started while apps play: no
    /// pause of AutoHush's or failed one, nor one under way, and not the user's.
    private var mayPauseStartedPlayer: Bool {
        !isShutDown && !pausedByUs && !pause.leftToUser && pauseFailure == nil && pauseTask == nil && !isFadingOut
            && autoPauseEnabled && !isAsleep && !activeSources.isEmpty
    }

    /// While AutoHush's pause as the output went away is still to come or
    /// pressed (`pausingAsOutputWent`), a start (read again, heard, or on
    /// this Mac now) is left to it, as an app's pause is (`startPause`): no
    /// pause of AutoHush's on top of it, which, once its apps stopped, would
    /// play the music on the next output. Noted, so that pausing's end
    /// checks the player again when it didn't pause the music
    /// (`endPausingAsOutputWent`; RA-1, RB-1 of the F2 fix's round 10).
    /// `startedWithin`: when it started, if known (a start an earlier such
    /// pausing left noted): noted as that span, so the user's input is still
    /// judged from its first report, not from now (R-3 of 1.4.13's review).
    func leftToPauseAsOutputWent(startedWithin: ClosedRange<Date>? = nil) -> Bool {
        guard pausingAsOutputWent else { return false }
        if let startedWithin {
            notePlayingWhilePausing(at: startedWithin.lowerBound)
            notePlayingWhilePausing(at: startedWithin.upperBound)
        } else {
            notePlayingWhilePausing()
        }
        return true
    }

    /// A start left to AutoHush's pausing as the output went away
    /// (`playingReportedWhilePausing`), noted at `date` (when its report
    /// came; now by default), the span from the first such to the latest.
    func notePlayingWhilePausing(at date: Date? = nil) {
        let now = clock(), at = min(date ?? now, now)
        guard let noted = playingReportedWhilePausing else {
            playingReportedWhilePausing = at...at
            return
        }
        playingReportedWhilePausing = min(noted.lowerBound, at)...max(noted.upperBound, at)
    }

    /// Keeps what the player's sound said during the pause, for the resume:
    /// what was measured stands once nothing is (the other app's output closed).
    private func noteHearingDuringPause(_ hearing: PlayerHearing) {
        switch hearing {
        case .heard, .silent: pause.noteHearing(hearing)
        case .measuring, .unknown: break
        }
    }

    /// The player says it plays (`reported`), or may be heard, while
    /// AutoHush holds its pause: its sound since the pause decides (what's
    /// heard up to `pauseTail` after it may be from before it). Not heard,
    /// it's a report that's late or a silent start, and the pause stands
    /// (`true`). Heard again after it was silent, and the user played it
    /// just before (`userPlayedJustNow`), it's theirs (`false`); so is a
    /// reported play with nothing measured (AntiDot mode) after their input,
    /// while without it it's paused again; a look that can't measure it (the
    /// other app's output closed) tells nothing.
    /// Otherwise the pause didn't take, or it started again by itself: muted
    /// until the pause is over; one that can't be muted plays on, its pause
    /// failed.
    func handleRestart(reported: Bool) async -> Bool {
        guard pausedByUs else { return false }
        // Muted in place of the pause, it plays on, silent, as expected.
        guard !mutedInstead else { return true }
        // Its pause is a mute of its own: heard through it, as any muted
        // player, and left to it (the user, 2026-10-25). One that only mutes,
        // said to play, was unmuted (the menu's Unmute): the user's. Asked
        // before its time: a mute it made as it said it was paused has none
        // (`PauseState.forgetEarlier`; P1 of 11-27: taken for the user's, it stayed muted).
        if await pauseIsItsOwnMute() { return !(reported && player.pausesByMuting) }
        guard let pausedAt = pause.pausedAt else { return false }
        let hearing = await hearsPlayer(pausedAt.addingTimeInterval(Self.pauseTail))
        guard !isShutDown, pausedByUs, !mutedInstead else { return true }
        // Only a player that was silent can be played again (the user, 2026-10-24).
        let wasSilent = pause.hearing == .silent
        noteHearingDuringPause(hearing)
        switch hearing {
        case .silent:
            if playerState == .playing {
                logger.info("[arbiter] \(self.player.name, privacy: .public) says it plays but isn’t heard — still paused")
                playerState = .paused
            }
            return true
        case .measuring(let remaining):
            watchRestart(after: remaining) // looked at again once it's known
            return true
        case .unknown:
            // Nothing measured (AntiDot mode, no Audio Recording): a play it
            // reports is the user's only after their key or click in it just
            // before (the user, 2026-10-25); otherwise it's paused again.
            guard reported else { return true }
            if userPlayedJustNow(after: pausedAt) { return false }
            return await pauseAgain()
        case .heard:
            break
        }
        if wasSilent, userPlayedJustNow(after: pausedAt) { return false }
        return await muteInsteadOfPause("plays on through the pause, or started again by itself",
                                        failure: .playerCommandFailed(.pressIgnored))
    }

    /// Said to play again during AutoHush's pause with nothing measured, and
    /// not by the user: paused again (nothing to mute it by without its
    /// sound); refused, it's muted where it can be, else its pause failed.
    /// Taking only once that pause ended with the music playing, it's undone
    /// (`pressPause`; K1a-6 of 12-23).
    private func pauseAgain() async -> Bool {
        logger.info("[arbiter] \(self.player.name, privacy: .public) says it plays again during the pause, not by the user — paused again")
        do {
            try await pressPause { [player] in try await player.pause() }
        } catch {
            return await muteInsteadOfPause("refused to pause again",
                                            failure: error as? MusicPlayerError ?? .playerCommandFailed(.pressFailed))
        }
        return true // its report of the pause says it's paused
    }

    /// Whether the user played the player just now: a key or click in it
    /// after `date`, from `playInputWindow` before it started to when it was
    /// seen to (`startedWithin`; just now by default), so an input long
    /// before the player starts again isn't taken for its play, nor one
    /// after it was seen to start (#5 of the F2 fix's round 11). Only each
    /// kind of input's latest is known: one after that span hides one in it.
    func userPlayedJustNow(after date: Date, startedWithin: ClosedRange<Date>? = nil) -> Bool {
        // A span after now (the clock set back since it was noted: a test's,
        // the app's never steps back) is taken as now (R8-2 of the F2 fix's round 18).
        let now = clock(), started = startedWithin.map { min($0.lowerBound, now)...min($0.upperBound, now) } ?? now...now
        guard inputToPlayer(max(date, started.lowerBound.addingTimeInterval(-Self.playInputWindow))) else { return false }
        return started.upperBound >= now || !inputToPlayer(started.upperBound)
    }
}
