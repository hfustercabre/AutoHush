import Foundation

/// A player pressed as the output went away, by one monitoring at a time:
/// all of a session's share one (`PlayerSession.pipelines`). Every such
/// press takes its turn: a muted pause's real pause (`realPauseRefused`),
/// the pause at once of music playing then or of a resume's
/// (`pauseAtOnceAsOutputWent`), a muted pause tried once more uncovered
/// (`pauseAsOutputWent`; I1 of the race fixes' review). Taken back during
/// such a press, the pause is pressed again by the monitoring that took it
/// over (`handleOutputGoneTakenBack`) while the one it was taken from,
/// stopped, may still be pressing: a stop ends no press, and two toggles (the
/// Play/Pause key, the Now Playing panel, a script that only toggles) both
/// reading it as playing would play it on the next output, the second
/// check taking the first toggle for its own. So a press waits for the one
/// before it to end, and runs in a task of its own: cancelled with the task
/// that asked for it, as a monitoring's stop cancels its commands, its
/// check's waits would end at once, a press only slow to show taken as
/// ignored and the next way pressed over it (R5 of the 1.4.12 fixes' review).
package actor OutputGonePresses {
    /// When a press began, on the arbiter's clock and on `Uptime`'s, and its
    /// refusal: `nil` once paused.
    typealias Pressed = (at: Date, up: TimeInterval, refusal: MusicPlayerError?)

    /// Each player's latest press, under way or waiting, by its bundle ID,
    /// until it ends: the next one waits for it.
    private var latest: [String: Task<Void, Never>] = [:]
    /// How many presses it was asked for: tests see one waiting its turn.
    private(set) var asked = 0

    package init() {}

    /// `press`, of the player `bundleID`, once its press before has ended.
    func press(_ bundleID: String, _ press: @escaping @Sendable () async -> Pressed) async -> Pressed {
        await run(bundleID, press)
    }

    /// `body`, a press of the player `bundleID` as the output went away
    /// (its state read again inside, when it's pressed only if playing),
    /// once its press before has ended, whatever it returns: the pause at
    /// once of music playing then, or a resume's, and a muted pause tried
    /// once more uncovered take their turn too, so no two monitorings toggle
    /// it at once (I1 of the race fixes' review).
    func run<T: Sendable>(_ bundleID: String, _ body: @escaping @Sendable () async -> T) async -> T {
        asked += 1
        let before = latest[bundleID]
        let running = Task {
            _ = await before?.value
            return await body()
        }
        let ended = Task { _ = await running.value }
        latest[bundleID] = ended
        let result = await running.value
        if latest[bundleID] == ended { latest[bundleID] = nil }
        return result
    }
}
