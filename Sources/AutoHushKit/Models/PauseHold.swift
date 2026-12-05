import Foundation

/// How AutoHush holds a pause it made (see GLOSSARY.md): muted in its place,
/// the mute kept after the apps stop, a call in it. The engine tells it
/// whenever a part changes (`MonitoringStatusUpdate.pauseHold`); the app
/// keeps it whole, for the chosen player (`PlayerSession.State`) and each
/// held pause (`HeldPauses`), and gives it back to the next start that takes
/// the pause back or over (`MonitoringPipeline.start`), the hand-over's call
/// merged into it. Whether a pause is held at all is told on its own
/// (`MonitoringStatusUpdate.holdsPause`): a call can come during the
/// fade-out, before the pause is held.
package struct PauseHold: Sendable, Equatable {
    /// What mutes the player in place of the pause.
    package enum Mute: Sendable, Equatable {
        /// AutoHush's own tap, in place of a pause that didn't take, a start
        /// by itself or a refused one: the menu says Muted. `whileQuiet`:
        /// muted so as it was heard while it said it doesn't play
        /// (`PlaybackArbiter.mutesHeardWhileQuiet`), so its resume only
        /// unmutes it; taken back, it's muted again by tap whatever it says
        /// then (but not running: N1 of 11-27).
        case tap(whileQuiet: Bool)
        /// The player's own mute (an app added as Mute It Instead, a page's
        /// mute), as another player object of the same app (checked again)
        /// still mutes it: the new object's pause mutes it, found playing;
        /// found paused or stopped while heard (a page's ad), its own mute
        /// does. Only a take-back says so (`PlayerSession.takenBackHold`):
        /// the engine tells its tap's mute alone.
        case own
    }

    /// `nil`: not muted in place of the pause (paused for real, or none held).
    package var mute: Mute?
    /// The tap's mute is kept in place of a kept pause, its real pause
    /// refused (`MuteState.outlastsApps`), so it's never resumed; taken
    /// back, it stays kept (D1, K1a-1 of 11-27). Only with `.tap`.
    package var kept: Bool
    /// A call came during the pause (or the fade-out before it), until that
    /// pause is over: with Stay paused after calls, it isn't resumed, taken
    /// back or handed over at a quit too (C-1 of 1.4.7's review).
    package var call: Bool
    /// Its real pause is pressed as the output went away, its answer not in
    /// yet (`PlaybackArbiter.outputGoneCheckUnderWay`): taken back, the new
    /// monitoring presses and judges it again once it runs, as what held it
    /// stops before its answer; at a quit, it isn't handed over, the
    /// user's then (R-1, R-2 of 1.4.12's review).
    package var outputGone: Bool

    package init(mute: Mute? = nil, kept: Bool = false, call: Bool = false, outputGone: Bool = false) {
        self.mute = mute
        self.kept = kept
        self.call = call
        self.outputGone = outputGone
    }

    /// Muted by AutoHush's tap in place of the pause: the menu says Muted.
    package var isMutedByTap: Bool {
        if case .tap = mute { true } else { false }
    }

    /// Muted by AutoHush's tap while it said it doesn't play.
    package var isMutedWhileQuiet: Bool { mute == .tap(whileQuiet: true) }
}
