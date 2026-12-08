import Foundation

// PlaybackArbiter: what its mute of the player is, and where it stands.
extension PlaybackArbiter {
    /// AutoHush's mute of the player, standing for its pause (the user,
    /// 2026-10-24: "If pauses didn't work, you should mute it").
    enum PauseMute: Sendable {
        /// Not muted by AutoHush.
        case off
        /// Muted in place of the pause: the player plays on through it, or
        /// started again by itself, so the mute stands for the pause until
        /// it's over.
        case insteadOfPause
        /// Muted in place of the pause, then paused once it went silent: the
        /// mute is kept until it plays again, the resume or the user's play
        /// (the user, 2026-10-24: "unmute it for the playback"), so a restart
        /// by itself is never heard.
        case keptInPause
    }

    /// Where AutoHush's mute of the player stands, and what its looks
    /// (`lookWhileMuted`) keep about it: changed only through its methods,
    /// so each step resets what it must.
    struct MuteState: Sendable {
        private(set) var kind = PauseMute.off
        /// While muted in place of the pause: when its pause was pressed,
        /// once its own state said it plays again, to be unmuted once it's
        /// silent since (`lookWhileMuted`).
        private(set) var pausePressed: Date?
        /// While muted in place of the pause: how many presses of its pause
        /// failed in a row, and when the last did (`mutedPauseWait`).
        private(set) var pauseFailures: (count: Int, last: Date)?
        /// Muted while it said it doesn't play (`mutesHeardWhileQuiet`): its
        /// mute is only lifted, never followed by a play, since nothing of
        /// it was playing to resume. Kept until AutoHush's pause is over.
        private(set) var whileQuiet = false
        /// Muted in place of the pause, which was kept rather than resumed
        /// (or as the output went away) while its real pause was refused
        /// (`keepPaused`): the mute stands with no app playing, until the
        /// user's own pause or play in the player, or the menu's Unmute
        /// (K1-2, the user, 2026-11-07).
        private(set) var outlastsApps = false
        /// Which mute this is: changed as one begins or ends, so a step that
        /// waited tells the same mute from a new one (F-4).
        private(set) var generation = 0

        var isInsteadOfPause: Bool { kind == .insteadOfPause }
        /// Muted in place of the pause, which is kept (`outlastsApps`).
        var isInsteadKept: Bool { isInsteadOfPause && outlastsApps }

        /// Muted in place of the pause, its looks starting afresh. Muted so
        /// again (an app started while it was kept), its kept pause stays
        /// kept: never resumed once the apps stop (D1).
        mutating func begin() {
            generation += 1
            kind = .insteadOfPause
            pausePressed = nil
            pauseFailures = nil
        }

        /// Paused once it went silent: still muted until it plays again.
        mutating func keepInPause() {
            kind = .keptInPause
            pausePressed = nil
            outlastsApps = false
        }

        /// Its pause kept while its real pause was refused: muted on with no
        /// app playing.
        mutating func noteOutlastsApps() {
            outlastsApps = true
        }

        /// Another press of its pause failed at `date`: how many in a row.
        mutating func notePauseFailed(at date: Date) -> Int {
            let failures = (pauseFailures?.count ?? 0) + 1
            pauseFailures = (failures, date)
            return failures
        }

        /// A press of its pause went through: no failures in a row.
        mutating func notePauseWorked() {
            pauseFailures = nil
        }

        /// Its pause was pressed at `date`.
        mutating func notePausePressed(at date: Date) {
            pausePressed = date
        }

        /// Muted while it said it doesn't play (`mutesHeardWhileQuiet`).
        mutating func noteMutedWhileQuiet() {
            whileQuiet = true
        }

        /// AutoHush's pause is over: so is what a mute while quiet kept.
        mutating func notePauseOver() {
            whileQuiet = false
        }

        /// Not muted by AutoHush any more, saying whether it was.
        @discardableResult
        mutating func end() -> Bool {
            guard kind != .off else { return false }
            generation += 1
            kind = .off
            pausePressed = nil
            pauseFailures = nil
            outlastsApps = false
            return true
        }
    }
}
