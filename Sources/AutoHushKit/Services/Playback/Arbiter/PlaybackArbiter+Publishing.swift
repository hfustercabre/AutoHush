import Foundation

// PlaybackArbiter: what it tells the app.
extension PlaybackArbiter {
    func publishPlaybackState() {
        onStatusUpdate(.playback(mapPlaybackState()))

        let needed = audioLevelsNeeded
        if needed != publishedAudioLevelsNeeded {
            publishedAudioLevelsNeeded = needed
            onAudioLevelsNeededChange(needed)
        }
        if pausedByUs != publishedPausedByUs {
            publishedPausedByUs = pausedByUs
            if !pausedByUs { // that pause is over, and so is its look
                pause.notePauseOver()
                mute.notePauseOver()
                callOffRestartWatch()
            }
            // A mute standing for it, or kept through it, is lifted: the
            // player plays on, heard, or can be played.
            if !pausedByUs, endPauseMute() {
                let lifted = playerMute
                // A mute made next awaits this one's lifting (`muteInsteadOfPause`).
                muteLift = Task { await lifted?.unmute() }
            }
            onStatusUpdate(.holdsPause(pausedByUs)) // after `.playback`, in order
            onPausedByUsChange(pausedByUs)
        }
    }

    /// How it holds its pause, as the app is told (`MonitoringStatusUpdate.pauseHold`):
    /// its tap's mute in place of the pause (so while it said it doesn't
    /// play, or kept), a call in it, and its real pause pressed as the
    /// output went away, not answered yet, or ending so, not told yet
    /// (`outputGoneEndings`), or a resume stopping so (`resumeStoppedAsOutputWent`).
    var pauseHold: PauseHold {
        PauseHold(mute: mutedInstead ? .tap(whileQuiet: mute.whileQuiet) : nil, kept: mute.isInsteadKept,
                  call: pause.call, outputGone: outputGoneCheckUnderWay || outputGoneEndings > 0 || resumeStoppedAsOutputWent)
    }

    /// Tells the app how it holds its pause, once any part of it changed.
    func publishPauseHold() {
        let hold = pauseHold
        guard hold != publishedPauseHold else { return }
        publishedPauseHold = hold
        onStatusUpdate(.pauseHold(hold))
    }

    /// Tells the app whether the player is the user's while other apps play,
    /// once that changed: that's lost with this AutoHush, so it doesn't
    /// restart for an update then (G-2 of 12-23).
    func publishLeftToUser() {
        let left = pause.leftToUser && !activeSources.isEmpty
        guard left != publishedLeftToUser else { return }
        publishedLeftToUser = left
        onStatusUpdate(.leftToUser(left))
    }

    /// Audio levels only matter while they can change a decision: whether to
    /// pause a player playing on this Mac, or when to resume one we paused.
    /// Otherwise the monitor captures nothing (no recording indicator).
    private var audioLevelsNeeded: Bool {
        guard autoPauseEnabled, !isShutDown else { return false }
        return pausedByUs || (playerState == .playing && playsLocally)
    }

    private func mapPlaybackState() -> PlaybackState {
        // Held, our pause lasts while no app plays too (see `holdResumes`),
        // as does a mute kept in place of a pause kept (`keptMuteStands`),
        // or one whose real pause is pressed as the output goes away (R4-3).
        if pausedByUs, !activeSources.isEmpty || resumesHeld || keptMuteStands || outputGoneCheckUnderWay {
            return .pausedByMonitor
        }
        if pauseFailure != nil, !activeSources.isEmpty { return .pauseFailed }
        if playerState == .playing, !playsLocally { return .playingElsewhere }
        if playerState == .playing, playsSilently { return silentWithoutState ? .musicIdle : .playingSilently }

        switch playerState {
        case .playing:                       return .musicPlaying
        case .paused, .stopped, .notRunning: return .musicIdle
        case .unknown:                       return .unknown
        }
    }
}
