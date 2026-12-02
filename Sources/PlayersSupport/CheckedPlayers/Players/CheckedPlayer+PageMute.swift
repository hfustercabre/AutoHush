import os
import WebAppPlayers

// CheckedPlayer: its page's mute in place of a pause.
extension CheckedPlayer {
    /// Not in AntiDot mode, which taps no sound: then it isn't listened to,
    /// its page can't mute it in place of a pause, and a mute under way is
    /// lifted (by the page's own `allowTaps`).
    package nonisolated func allowTaps(_ allowed: Bool) {
        tapsAllowed.withLock { $0 = allowed }
        parts.page?.allowTaps(allowed)
    }

    /// Its page's mute, standing for a pause.
    package func isMutedForPause() async -> Bool {
        await parts.page?.isMutedForPause() ?? false
    }

    /// Its page's (an ad its site won't pause, its button saying "Play"
    /// meanwhile); a backup page's only while its backups are on, as it's
    /// read and pressed only then. A mute it made stays its own to lift.
    package func muteIfPlayingAnyway() async -> Bool {
        guard let page = parts.page, !parts.pageIsBackup || usesBackups || chosenMain == .page else { return false }
        return await page.muteIfPlayingAnyway()
    }

    /// AutoHush no longer holds the pause its page's mute stands for (kept,
    /// or the Mac slept): lifted once the page is paused for real, or
    /// silent, as it's read (`readMutedPage`). Its observer reads it about
    /// once a second; one whose script announces each change reads nothing,
    /// and nothing else may read it before an app starts (the app played on
    /// muted meanwhile, its script saying "playing" throughout: V1 of the
    /// 2026-12-02 check), so its page is read as often while that mute lasts.
    package func forgetPause() async {
        await parts.page?.forgetPause()
        // No wait between the look and the start: one reading at a time.
        guard parts.announcing != nil, await isMutedForPause(), forgottenMuteReading == nil else { return }
        forgottenMuteReading = Task { [weak self] in await self?.readWhileMuted() }
    }

    /// Reads its page about once a second until its mute is lifted (paused
    /// for real, silent, or released as its monitoring stops) or it quits.
    /// Lifted, it looks once more: a mute forgotten while its last look was
    /// under way found this reading still on (`forgetPause`) and started
    /// none, so it's read from here (R5 of the 2026-12-02 fixes' review).
    private func readWhileMuted() async {
        var lifted = false
        while !Task.isCancelled, processIdentifier() != nil {
            guard await isMutedForPause() else {
                lifted = true
                break
            }
            try? await Task.sleep(for: .seconds(1)) // as its observer would (`PolledStateObserver`)
            _ = await readMutedPage()
        }
        forgottenMuteReading = nil
        // No wait between the look and the start, as in `forgetPause`.
        guard lifted, !Task.isCancelled, await parts.page?.isMuteForgotten() == true, forgottenMuteReading == nil else { return }
        forgottenMuteReading = Task { [weak self] in await self?.readWhileMuted() }
    }
}
