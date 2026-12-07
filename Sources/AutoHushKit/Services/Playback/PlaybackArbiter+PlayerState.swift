import Foundation

// PlaybackArbiter: what the player says it does, and where it plays.
extension PlaybackArbiter {
    /// Called whenever the player reports a new state. While other apps play,
    /// a report that it plays again during our pause is judged by its sound
    /// (`handleRestart`: the user's only after their input, else muted); one
    /// that it stopped or quit ends our pause, but for one held by a mute of
    /// its own, which only quitting ends then. Once no other app plays,
    /// nothing is judged the user's: the resume decides. A mute kept in
    /// place of a pause kept, though, is ended by the user's own pause or
    /// play (`reportWhileKeptMuted`).
    ///
    /// A report can be stale, though: some players post the state they had
    /// just before the new one (one, right after our pause: "Playing", then
    /// "Paused"). So a report that would end our pause is checked with the
    /// player first, and ignored while it's still paused.
    ///
    /// `.unknown` carries no information and is ignored. `reportedAt`: when
    /// the report came, if it waited before it's handled here (behind a
    /// press that takes seconds): a start it tells of is judged by the
    /// user's input before then (N1 of the F2 fix's round 12); one only the
    /// player's read shows, after a pause as the output went away, by the
    /// input from the report up to that read, none from before that pause
    /// (R3-1, R4-1, R5-1 of rounds 13 to 15).
    func handlePlayerStateChange(_ state: PlayerState, reportedAt: Date? = nil) async {
        guard !isShutDown, state != .unknown else { return }
        notePlayerReport()
        resumeFailure = nil // it answers: the user may have played or paused it
        if state != .playing { playsSilently = false }
        noteStoppedPlaying(state)
        if state != .playing { pauseFailure = nil } // the user paused or stopped it
        if keptMuteStands {
            await reportWhileKeptMuted()
            return
        }
        guard pausedByUs, state != .paused else {
            let was = playerState // before the check below reads it again (R3-1 of the F2 fix's round 3)
            var readLive = false, markedAt: Date?
            // Just after AutoHush's pause as the output went away, a
            // "Playing" may be stale, posted just before the "Paused":
            // checked with the player, ignored while it's still paused, so
            // that pause stays AutoHush's (D1 of the F2 fix's round 2). While
            // that pause is still to come or pressed (`pausingAsOutputWent`),
            // a report read playing, or with no answer, is from before it: no
            // start to pause (or take over) on top of it, the press's end
            // says how it stands (R4-1, R5-1, R5-2 of its rounds 4 and 5).
            if state == .playing, pausedAsOutputWentAt != nil || pausingAsOutputWent {
                let pausing = pausingAsOutputWent
                // Checked again if nothing's pressed (R6-3), noted before the
                // read, as that pausing may end during it (R7-1).
                if pausing { notePlayingWhilePausing(at: reportedAt) }
                markedAt = pausedAsOutputWentAt // before the read, which may end it
                let live = await livePlayerState()
                guard !isShutDown else { return }
                if pausing || pausingAsOutputWent {
                    // Its end, during the read, has checked it already.
                    if pausingAsOutputWent { notePlayingWhilePausing(at: reportedAt) }
                    publishPlaybackState()
                    return
                }
                if live == .paused || live == .stopped || live == .notRunning {
                    publishPlaybackState()
                    return
                }
                if live == .unknown { readAgainWhilePausedAsOutputWent() } // the report stands, unchecked (L1)
                readLive = live == .playing // a start after that pause, maybe after the report
            }
            playerState = state
            publishPlaybackState()
            if state == .playing, was != .playing, !pausedByUs {
                let now = clock(), reported = reportedAt ?? now
                let waited = now.timeIntervalSince(reported) >= Self.reportWaitCounted
                let started = readLive ? min(reported, now)...now : waited ? reported...reported : nil
                await playerStartedDuringApps(startedWithin: started, notBefore: markedAt)
            }
            return
        }
        let live = await livePlayerState()
        guard !isShutDown else { return }
        if live == .paused {
            logger.debug("[arbiter] \(self.player.name, privacy: .public) reported \(state.rawValue, privacy: .public) but is paused — keeping pausedByUs")
        } else {
            if live == .unknown { playerState = state } // no answer: the report stands
            // With no other app playing, nothing is judged the user's (the
            // user, 2026-10-24): the resume to come decides.
            if activeSources.isEmpty, !resumesHeld {
                publishPlaybackState()
                return
            }
            if playerState == .playing, await handleRestart(reported: true) {
                publishPlaybackState()
                return
            }
            // The user's, but one held by a mute of its own that reads
            // stopped over it (a script read before its page), or is so
            // reported with no answer: that's what its mute was made for
            // (`muteIfPlayingAnyway`), no sign of the user. It stays paused,
            // muted, as one heard through it does, and the resume's skip
            // lifts the mute once the apps stop (T1 of 11-27: lifted at once,
            // an ad was heard over the video). Quit, it's over now.
            if pausedByUs, !(pause.heldByMute && playerState == .stopped) {
                logger.info("[arbiter] \(self.player.name, privacy: .public) is \(self.playerState.rawValue, privacy: .public): the user took it over, it won’t be resumed")
                pause.end(leftToUser: true)
                await releaseHeldMute()
            }
        }
        publishPlaybackState()
    }

    /// A report while a mute kept in place of a kept pause stands
    /// (`keptMuteStands`), checked with the player, as a report can be
    /// stale. Found paused, stopped or quit, or playing again after that,
    /// it's the user's doing (or the player's own): unmuted, theirs, not
    /// resumed (K1-2, the user, 2026-11-07). Still playing (a stale report,
    /// or the next track), or no answer, it stays muted.
    private func reportWhileKeptMuted() async {
        let was = playerState
        let live = await livePlayerState()
        guard !isShutDown else { return }
        // No answer: the report can't be checked, and may be stale (a
        // "Paused" around its refused pause), so the mute stays (C-3).
        guard live != .unknown else { return }
        // Still standing (no app started meanwhile), and not a report that
        // it plays on: the user's.
        if keptMuteStands, playerState != .playing || was != .playing {
            logger.info("[arbiter] \(self.player.name, privacy: .public) is \(self.playerState.rawValue, privacy: .public) while muted, with no app playing: the user’s, unmuted, it won’t be resumed")
            pause.end(leftToUser: true) // the mute is lifted as it's published
        }
        publishPlaybackState()
    }

    func handleLocalPlaybackChange(_ isLocal: Bool) async {
        guard !isShutDown, isLocal != playsLocally else { return }
        playsLocally = isLocal
        playsSilently = false // a new output, or none: what was heard no longer stands
        if !isLocal { pauseFailure = nil } // it isn't heard here any more
        publishPlaybackState()
        if isLocal, playerState == .playing { await playerStartedDuringApps() } // its sound on this Mac now
    }

    /// Queries the player's live state, caches it and publishes the resulting
    /// playback state. Used once as monitoring starts, to seed the cache. A
    /// report from its observer that came during the query is newer, and
    /// stands (`playerReports`).
    @discardableResult
    func refreshPlaybackState() async -> PlayerState {
        let reports = playerReports
        let state = await player.playerState()
        if playerReports == reports, state != .unknown {
            noteStoppedPlaying(state)
            playerState = state
        }
        publishPlaybackState()
        return state
    }

    func livePlayerState() async -> PlayerState {
        let pausing = pausingAsOutputWent, taken = pausesAsOutputWentTaken
        let state = await player.playerState()
        // Read playing across a pause as the output went away taking: it may
        // be from before it, and the press's end has said how it stands
        // (R6-1, R7-2 of the F2 fix's rounds 6 and 7).
        if state == .playing, pausesAsOutputWentTaken != taken { return playerState }
        if state != .unknown {
            noteStoppedPlaying(state)
            playerState = state
            // Seen playing, with no pause as the output went away under way
            // as it was read (which the read may come before): that pause is over.
            if state == .playing, !pausing, !pausingAsOutputWent { pausedAsOutputWentAt = nil }
        }
        return state
    }

    /// The music taken as playing while AutoHush's pause as the output went
    /// away is marked (`pausedAsOutputWentAt`), but not read so (no answer,
    /// or only heard): read again a moment later, so a real play ends that
    /// mark, as only an answered read may (a report or a sound can be from
    /// before that pause). Else a starting app's pause would never be taken
    /// over, the music not back after it (L1 of the F2 fix's round 8).
    /// One read at a time for a mark (L1-c of the F2 fix's round 9), a
    /// newer mark's in its place (RA-2 of round 10); with no answer, read
    /// again, `triesLeft` times in all (L1-b). `since`: when it was taken
    /// as playing, the user's input judged from then, should the read be
    /// the first to see it start (RA-3 of round 10).
    func readAgainWhilePausedAsOutputWent(triesLeft: Int = PlaybackArbiter.readAgainTries, since: Date? = nil) {
        let mark = pauseAsOutputWentMarks
        guard pausedAsOutputWentAt != nil, readingAgainAsOutputWent != mark else { return }
        readingAgainAsOutputWent = mark
        let since = since ?? clock()
        let wait = debounceScheduler.scheduleDebounce(after: Self.resumeConfirmDelay)
        Task { [weak self] in
            _ = await wait.value
            await self?.confirmPlayingAfterPauseAsOutputWent(mark: mark, triesLeft: triesLeft, since: since)
        }
    }

    private func confirmPlayingAfterPauseAsOutputWent(mark: Int, triesLeft: Int, since: Date) async {
        guard readingAgainAsOutputWent == mark else { return } // a newer mark's read took its place
        readingAgainAsOutputWent = nil
        guard !isShutDown, let markedAt = pausedAsOutputWentAt else { return }
        let was = playerState
        let state = await livePlayerState() // playing, with no such pause under way: the mark ends
        guard !isShutDown else { return } // stopped meanwhile (L1-d)
        publishPlaybackState()
        if state == .unknown, triesLeft > 1 {
            readAgainWhilePausedAsOutputWent(triesLeft: triesLeft - 1, since: since)
        } else if state == .playing, playerState == .playing, was != .playing, !pausedByUs {
            // The first to see it start: a start while apps play, as its
            // report, coming after, finds it playing already (L1-a).
            // Started some time since it was taken as playing (a clock set
            // back: just now).
            let now = clock()
            await playerStartedDuringApps(startedWithin: min(since, now)...now, notBefore: markedAt)
        }
    }

    /// Notes when the player stops playing here (`stoppedPlayingAt`), from a
    /// state just learned and the one known until then. A pause on another
    /// device (the player's own remote playback) isn't noted: it's no concern here.
    private func noteStoppedPlaying(_ state: PlayerState) {
        switch state {
        case .paused:
            if playerState == .playing { stoppedPlayingAt = playsLocally ? clock() : nil }
        case .playing, .stopped, .notRunning:
            stoppedPlayingAt = nil
        case .unknown:
            break
        }
    }
}
