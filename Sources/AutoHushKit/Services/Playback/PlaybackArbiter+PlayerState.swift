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
    /// `.unknown` carries no information and is ignored.
    func handlePlayerStateChange(_ state: PlayerState) async {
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
                if pausing { playingReportedWhilePausing = true }
                let live = await livePlayerState()
                guard !isShutDown else { return }
                if pausing || pausingAsOutputWent {
                    // Its end, during the read, has checked it already.
                    if pausingAsOutputWent { playingReportedWhilePausing = true }
                    publishPlaybackState()
                    return
                }
                if live == .paused || live == .stopped || live == .notRunning {
                    publishPlaybackState()
                    return
                }
                if live == .unknown { readAgainWhilePausedAsOutputWent() } // the report stands, unchecked (L1)
            }
            playerState = state
            publishPlaybackState()
            if state == .playing, was != .playing, !pausedByUs { await playerStartedDuringApps() }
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
    /// One read at a time (L1-c of the F2 fix's round 9); with no answer,
    /// read again, `triesLeft` times in all (L1-b).
    func readAgainWhilePausedAsOutputWent(triesLeft: Int = PlaybackArbiter.readAgainTries) {
        guard pausedAsOutputWentAt != nil, !readingAgainAsOutputWent else { return }
        readingAgainAsOutputWent = true
        let wait = debounceScheduler.scheduleDebounce(after: Self.resumeConfirmDelay)
        Task { [weak self] in
            _ = await wait.value
            await self?.confirmPlayingAfterPauseAsOutputWent(triesLeft: triesLeft)
        }
    }

    private func confirmPlayingAfterPauseAsOutputWent(triesLeft: Int) async {
        readingAgainAsOutputWent = false
        guard !isShutDown, pausedAsOutputWentAt != nil else { return }
        let was = playerState
        let state = await livePlayerState() // playing, with no such pause under way: the mark ends
        guard !isShutDown else { return } // stopped meanwhile (L1-d)
        publishPlaybackState()
        if state == .unknown, triesLeft > 1 {
            readAgainWhilePausedAsOutputWent(triesLeft: triesLeft - 1)
        } else if state == .playing, playerState == .playing, was != .playing, !pausedByUs {
            // The first to see it start: a start while apps play, as its
            // report, coming after, finds it playing already (L1-a).
            await playerStartedDuringApps()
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
