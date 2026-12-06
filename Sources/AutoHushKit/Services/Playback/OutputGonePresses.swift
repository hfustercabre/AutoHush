import Foundation

/// A player's real pause pressed as the output went away
/// (`PlaybackArbiter.realPauseRefused`), by one monitoring at a time: all of
/// a session's share one (`PlayerSession.pipelines`). Taken back during such
/// a press, the pause is pressed again by the monitoring that took it over
/// (`handleOutputGoneTakenBack`) while the one it was taken from, stopped,
/// may still be pressing: a stop ends no press, and two toggles (the
/// Play/Pause key, the Now Playing panel, a script that only toggles) both
/// reading it as playing would play it on the next output, the second
/// check taking the first toggle for its own. So a press waits for the one
/// before it to end, and runs in a task of its own: cancelled with the task
/// that asked for it, as a monitoring's stop cancels its commands, its
/// check's waits would end at once, a press only slow to show taken as
/// ignored and the next way pressed over it (R5 of the 1.4.12 fixes' review).
package actor OutputGonePresses {
    /// When a press began, and its refusal: `nil` once paused.
    typealias Pressed = (at: Date, refusal: MusicPlayerError?)

    /// Each player's latest press, under way or waiting, by its bundle ID,
    /// until it ends: the next one waits for it.
    private var latest: [String: Task<Pressed, Never>] = [:]
    /// How many presses it was asked for: tests see one waiting its turn.
    private(set) var asked = 0

    package init() {}

    /// `press`, of the player `bundleID`, once its press before has ended.
    func press(_ bundleID: String, _ press: @escaping @Sendable () async -> Pressed) async -> Pressed {
        asked += 1
        let before = latest[bundleID]
        let pressing = Task {
            _ = await before?.value
            return await press()
        }
        latest[bundleID] = pressing
        let pressed = await pressing.value
        if latest[bundleID] == pressing { latest[bundleID] = nil }
        return pressed
    }
}
