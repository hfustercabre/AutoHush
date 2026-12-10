import CoreAudio
import Foundation

// AudioMonitor: whether the media player is heard, measured alongside
// other apps (`playerHearing`), and which of those apps aren't measured yet.
extension AudioMonitor {
    /// Whether the media player is heard, from the levels measured while
    /// another app plays (the player is tapped alongside it): instant, so
    /// a pause waits for nothing. `.unknown` when levels aren't measured
    /// (AntiDot mode, Open audio streams only, no Audio Recording) or the
    /// player's processes aren't yet; `.silent` with no output of its own.
    /// With `since`, only its sound after then counts (what came before
    /// AutoHush's pause doesn't), and its silence is measured from then.
    func playerHearing(since: Date? = nil) async -> PlayerHearing {
        await queue.run { self.currentPlayerHearing(since: since) }
    }

    private func currentPlayerHearing(since: Date? = nil) -> PlayerHearing {
        guard detectionMethod == .audioLevels, detectionMode == .audioLevel else { return .unknown }
        guard !playerProcesses.isEmpty else { return .silent }
        // As of the latest look: what was measured, however long ago it ran.
        guard let playerMeasuredSince, let playerMeasuredAt else { return .unknown }
        // Timed on `uptime`: `since`, a time on the arbiter's clock, is read
        // as that clock reads now, so a step of it (a test's; the app's
        // `SteadyClock` has none) doesn't shift what counts (C2-REF-3).
        let sinceUp = since.map { uptime() - clock().timeIntervalSince($0) }
        let from = max(playerMeasuredSince, sinceUp ?? -.infinity)
        if let playerHeardAt, playerHeardAt >= from,
           playerMeasuredAt - playerHeardAt < Self.playerSilenceWindow { return .heard }
        let measured = playerMeasuredAt - from
        return measured >= Self.playerSilenceWindow ? .silent : .measuring(remaining: Self.playerSilenceWindow - measured)
    }

    /// The apps playing that count only by their open output, though their
    /// sound can be measured: started while levels weren't needed (the music
    /// idle), and not heard since they started nor telling macOS they play
    /// (one measured silent stays until it stops). A player starting among
    /// them waits for their measure before it's paused
    /// (`PlaybackArbiter.playerStartedDuringApps`).
    func appsNotMeasuredYet() async -> Set<String> {
        await queue.run { self.unmeasuredSourceIDs }
    }

    /// Notes since when the player's processes are measured and when it was
    /// last heard (`playerHearing`); forgotten once they aren't measured.
    func notePlayerHearing(levels: [AudioObjectID: AudioLevel]) {
        let peaks = playerProcesses.compactMap { levels[$0]?.peak }
        guard detectionMode == .audioLevel, !peaks.isEmpty else {
            playerMeasuredSince = nil
            playerMeasuredAt = nil
            playerHeardAt = nil
            return
        }
        let up = uptime()
        let wasHeard = playerHeardAt.map { up - $0 < Self.playerSilenceWindow } ?? false
        playerMeasuredSince = playerMeasuredSince ?? up
        playerMeasuredAt = up
        guard peaks.contains(where: { $0 >= configuration.audibleThreshold }) else { return }
        playerHeardAt = up
        if !wasHeard { events.yield(.playerHeard) } // heard again: the arbiter looks at once
    }
}
