import Foundation

/// What the engine reports for the menu and Settings.
package enum MonitoringStatusUpdate: Sendable {
    case playback(PlaybackState)
    case activeSources([AudioSource])
    case detection(DetectionMode)
    /// AntiDot mode learned how an app tells macOS it plays.
    case learnedAssertions(String, AnnouncedAssertions)
    /// Why the music couldn't be paused, then `nil` once that's over.
    case pauseFailure(MusicPlayerError?)
    /// The player is muted in place of AutoHush's pause (one that didn't
    /// take, a start by itself, or a refused one), then `false` once the
    /// mute is lifted. `whileQuiet`: muted so as it was heard while it said
    /// it doesn't play (`PlaybackArbiter.mutesHeardWhileQuiet`), so its
    /// resume only unmutes it; a pause taken back is muted again by tap
    /// whatever it says then (`TakenBackMute.byTap`). `kept`: muted so as
    /// its pause was kept, its real pause refused (`MuteState.outlastsApps`),
    /// so it's never resumed; taken back, it stays kept (K1a-1 of 11-27).
    case mutedInstead(Bool, whileQuiet: Bool = false, kept: Bool = false)
    /// Whether AutoHush holds the player's pause, or its mute in place of
    /// one (the arbiter's `pausedByUs`), shown or not: `.playback` says
    /// `.pausedByMonitor` only while an app plays (or resumes are held, or a
    /// kept mute stands), so a pause just taken over or back, or a resume
    /// still waiting, is told only here. What a quit hands over, a player
    /// chosen meanwhile keeps, and the updater's quiet moment counts
    /// (G-1, G-2 of 11-27).
    case holdsPause(Bool)
    /// A call came during the pause AutoHush holds (or the fade-out
    /// before it), then `false` once that pause is over: with Stay paused
    /// after calls, it isn't resumed. A pause taken back, or handed over at
    /// a quit, keeps it (`PlaybackArbiter.takeOverPause`; C-1 of 1.4.7's
    /// review).
    case callDuringPause(Bool)
    /// The last resume was given up (no answer, or its play failed),
    /// then `nil` once that's over.
    case resumeFailure(MusicPlayerError?)
}
