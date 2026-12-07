import Foundation
import os
import AutoHushKit

// WebAppControl: muting in place of a pause.
extension WebAppControl {
    /// Mutes the web app since it refused to pause (unless refusals are left
    /// to the caller, `mutesRefusals`), or plays during an ad; `false` when
    /// it couldn't.
    func mute(pid: pid_t, reason: MuteReason) -> Bool {
        guard reason == .playsAnyway || mutesRefusals(), mayMute(), muter.mute(appPID: pid) else { return false }
        muted = (pid, reason)
        if reason == .playsAnyway {
            logger.notice("\(self.name, privacy: .public) plays while its button says it’s paused: muted instead")
        } else {
            logger.notice("\(self.name, privacy: .public) refused to pause: muted instead")
        }
        return true
    }

    /// Muted while its site wouldn't pause: once the button lets it (the ad
    /// is over, the music plays), pauses it for real and lifts the mute, so
    /// playing it later goes on from there. A press that doesn't take leaves
    /// it muted, as for any press ignored.
    ///
    /// A pause AutoHush no longer holds (`.forgotten`) keeps it muted only
    /// while that can still end in a real pause: the mute is lifted once the
    /// page is silent, its button found or not (its window closed: U2 of
    /// 11-27, that mute stayed for good), and when a press fails.
    func pauseOnceItCan(pid: pid_t) {
        let forgotten = muted?.reason == .forgotten
        guard let recipe, case .found(let found) = lookup(recipe, pid: pid, now: clock()) else {
            if forgotten, !page.isPlayingSound(pid: pid) { releaseMute() }
            return
        }
        guard found.isEnabled, recipe.state(of: found) == .playing else {
            if forgotten, !page.isPlayingSound(pid: pid) { releaseMute() }
            return
        }
        guard page.press(found.handle) else {
            if forgotten { releaseMute() }
            return
        }
        guard follows(found.handle, recipe: recipe, from: .playing, pid: pid) else {
            if forgotten { releaseMute() } else { muted = (pid, .pressIgnored) }
            return
        }
        logger.notice("\(self.name, privacy: .public) can be paused now: paused, and no longer muted")
        releaseMute()
    }

    /// AntiDot mode turned on, which keeps no mute: it's lifted at once. One
    /// standing in for a refused pause gets that pause pressed once first,
    /// as `pauseOnceItCan` does, so the web app isn't heard over the other
    /// app; refused again, it's lifted anyway, as AutoHush's own mute is
    /// then. An ignored one only while its page's words are current: out of
    /// sight they lag, and a second press could undo the first one, landing
    /// late (the diff review of the known small bugs, 2026-12-07). One during
    /// an ad, or for a pause AutoHush no longer holds, is lifted as it is.
    /// `pid`: the app's now.
    func releaseMuteWithoutTaps(pid: pid_t?) {
        if let muted, muted.pid == pid,
           muted.reason == .pressFailed || muted.reason == .pressIgnored && page.wordsAreCurrent(pid: muted.pid) {
            pauseOnceItCan(pid: muted.pid)
        }
        releaseMute()
    }

    /// Whether the button's words changed from `state` within
    /// `pressConfirmation`; gone, the learned button found again tells.
    func follows(_ button: ButtonHandle, recipe: PlayPauseRecipe, from state: PlayerState, pid: pid_t) -> Bool {
        let deadline = clock().addingTimeInterval(Self.pressConfirmation)
        repeat {
            if let now = page.button(button) {
                if let shown = recipe.state(of: now), shown != state { return true }
            } else if case .found(let found) = lookup(recipe, pid: pid, now: clock()),
                      let shown = recipe.state(of: found), shown != state {
                // The site put a new button in its place (YouTube Music's Pause,
                // on macOS 14.4): the learned one, found again, tells.
                return true
            }
            sleep(Self.pressCheckInterval)
        } while clock() < deadline
        return false
    }

    /// Lets the web app be heard again. If the press that didn't take paused
    /// the page after all, it's played again; if the user paused it during an
    /// ad, it's left paused. Out of sight, as `press(from:pid:outOfSight:)`.
    func unmute(pid: pid_t) throws -> PressOutcome {
        guard let muted else { return .done }
        releaseMute()
        guard muted.reason == .pressIgnored, muted.pid == pid, state(pid: pid) == .paused else { return .done }
        return try press(from: .paused, pid: pid, outOfSight: outOfSight)
    }
}
