/// The fixes the player card offers under its line, in the menu and in
/// Settings → General alike (`AppStatus.cardFixes`): Reopen, Unmute, Try
/// Again and Learn Controls….
struct PlayerCardFixes: Equatable, Sendable {
    /// The chosen player needs reopening.
    var reopen = false
    /// The chosen player is muted for other apps, whatever Auto-Pause says:
    /// a mute kept in place of a refused pause stays while it's off or
    /// snoozed, and Unmute ends it (D-2, the user, 2026-12-01).
    var unmute = false
    /// A resume was given up: Try Again.
    var retryResume = false
    /// The chosen web app's controls aren't learned.
    var learnControls = false

    /// Whether the card offers any of them.
    var any: Bool { reopen || unmute || retryResume || learnControls }
}
