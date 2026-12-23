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
    /// How AutoHush holds its pause (`PauseHold`): muted by its tap in
    /// place of the pause (one that didn't take, a start by itself, or a
    /// refused one), so while quiet or kept, and a call in it; told as any
    /// part changes, then with none once the mute is lifted and the pause
    /// is over. A pause taken back keeps it; one handed over at a quit
    /// keeps only its call (`PlaybackArbiter.takeOverPause`,
    /// `PauseHandover`; K1a-1 of 11-27, C-1 of 1.4.7's review).
    case pauseHold(PauseHold)
    /// Whether AutoHush holds the player's pause, or its mute in place of
    /// one (the arbiter's `pausedByUs`), shown or not: `.playback` says
    /// `.pausedByMonitor` only while an app plays (or resumes are held, or a
    /// kept mute stands), so a pause just taken over or back, or a resume
    /// still waiting, is told only here, after `.playback`. What a quit
    /// hands over, a player chosen meanwhile keeps, and the updater's quiet
    /// moment counts (G-1, G-2 of 11-27).
    case holdsPause(Bool)
    /// Whether the player is the user's while other apps play (played over
    /// them, or unmuted from the card): left alone until another app starts
    /// or none plays. Only this AutoHush knows it, so it's no moment to
    /// restart for an update: the next would pause the player for those
    /// apps (G-2 of 12-23).
    case leftToUser(Bool)
    /// The last resume was given up (no answer, or its play failed),
    /// then `nil` once that's over.
    case resumeFailure(MusicPlayerError?)
}
