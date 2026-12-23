import Foundation

// PlaybackArbiter: the apps that start or stop playing, and their calls.
extension PlaybackArbiter {
    /// Records that a source started or stopped. Returns without waiting for
    /// the pause it may start (`waitForPause()` does). A stop counts for a
    /// source playing, even one that would no longer start (Pause for
    /// VoiceOver turned off while VoiceOver plays).
    func handleSourceChange(sourceID: String, isPlaying: Bool, heardSince: Date? = nil) async {
        guard !isShutDown,
              isPlaying ? configuration.isMediaSource(sourceID) : activeSources.contains(sourceID) else { return }

        if isPlaying {
            resumeFailure = nil // a new pause for this app, if any
            if let heardSince { latestStart = (heardSince, clock()) }
            // With auto-pause off, music we paused comes back regardless.
            if autoPauseEnabled { forgetPendingResume() }
            cancelPendingPause() // this app pauses the music now
            if activeSources.isEmpty {
                appsPlayingSince = clock()
                // An older pause's floor is behind it, unless a clock set
                // back dates it later (R20-1 of the F2 fix's round 20).
                pauseFloorTakenBack = nil
            }
            pause.takeBackFromUser() // a new app: the player is paused for it, as any
            activeSources.insert(sourceID)
            logActiveSources(after: "\(sourceID) started playing")
            noteCalls()
            guard !isAsleep else {
                publishPlaybackState()
                return
            }
            // Muted in place of the pause, it's heard by no one already: its
            // looks go on (`lookWhileMuted`), its pause pressed quietly as
            // their wait allows (`nextMutedPress`), not faded out and pressed
            // for each app that starts (K1a-6 of 11-27, the user's pick). The
            // first app after a kept mute's quiet looks them up again at the
            // pace of a mute beside an app (`nextLookDelay`).
            if autoPauseEnabled, pausedByUs, mutedInstead {
                publishPlaybackState()
                if lookUnderWay == nil, restartWatch == nil || activeSources.count == 1, tapsAllowed() {
                    watchRestart(after: Self.silentRecheckInterval)
                }
                return
            }
            // The music may be coming back up after a cancelled fade-out: stop
            // that, so the pause in progress fades out again.
            if isFadingOut { await fader.stopComeback() }
            startPause() // publishes the outcome
        } else {
            activeSources.remove(sourceID)
            logActiveSources(after: "\(sourceID) stopped playing")
            if isAsleep {
                // Playing silently only beside other apps, as below (G-5 of 12-23).
                if activeSources.isEmpty { playsSilently = false }
                publishPlaybackState()
            } else if activeSources.isEmpty {
                pauseFailure = nil // nothing to pause for any more
                appsPlayingSince = nil
                pause.takeBackFromUser()
                heardWhileQuietSince = nil
                // Measured no more: a player playing silently is what it says
                // it is again, playing (the user, 2026-10-26).
                let wasSilent = playsSilently
                playsSilently = false
                // Stopped during the fade-out: the music comes back up unpaused.
                if isFadingOut { await fader.cancel() }
                scheduleResume(after: nil)
                if wasSilent { publishPlaybackState() }
            } else {
                publishPlaybackState()
            }
        }
    }

    func handleCallChange(sourceID: String, inCall: Bool) async {
        guard !isShutDown else { return }
        if inCall { callSources.insert(sourceID) } else { callSources.remove(sourceID) }
        logger.info("[arbiter] \(sourceID, privacy: .public) \(inCall ? "is in a call (its microphone is on)" : "is no longer in a call", privacy: .public)")
        noteCalls()
    }

    /// Notes a call among the apps playing while the music is paused by us,
    /// or fades out to be.
    func noteCalls() {
        guard pausedByUs || isFadingOut, !pause.call, !callSources.isDisjoint(with: activeSources) else { return }
        pause.noteCall()
        logger.info("[arbiter] a call came during the pause")
    }

    /// Pauses and resumes, and why, are kept in AutoHush's log (info and
    /// up); the steps between them are only for a live `log stream` (debug).
    private func logActiveSources(after change: String) {
        logger.info("[arbiter] \(change, privacy: .public) (playing now: \(self.playingApps, privacy: .public))")
    }

    /// The apps playing now, for the log: their bundle IDs, or "none".
    var playingApps: String {
        activeSources.isEmpty ? "none" : activeSources.sorted().joined(separator: ", ")
    }
}
