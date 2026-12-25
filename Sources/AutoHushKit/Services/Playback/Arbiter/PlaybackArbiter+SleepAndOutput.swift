import Foundation
import os

// PlaybackArbiter: the output going away, and the Mac going to sleep.
extension PlaybackArbiter {
    /// The output the sound played through went away (headphones unplugged
    /// or out of range, AirPods moved to another device): with Pause on
    /// disconnect (Settings → Behavior) and Auto-Pause on, the music pauses at once, without a fade, rather than moving to the next
    /// output, and stays paused: a pause of ours, or one fading out, is the
    /// user's from then on, as after a sleep (the user, 2026-10-21); a resume
    /// under way stays paused too (R-3 of 1.4.12's review).
    /// A pause of ours whose output-gone check just ended here is that same
    /// disconnect, seen again (another monitoring's watcher across a
    /// hand-over, after a take-back's replay): its answer stands, not pressed
    /// again (`outputGoneCheckJustEnded`; R2-2 of 1.4.12's review).
    /// While the Mac sleeps nothing can be pressed: noted, and handled as it
    /// wakes (`setAsleep`; G-1 of 12-23).
    func handleOutputDisconnected() async {
        guard !isShutDown, configuration.pausesOnOutputDisconnect else { return }
        guard !isAsleep else {
            if autoPauseEnabled { outputGoneAsleep = true }
            return
        }
        // A resume under way, past its pause's end, reads paused until its
        // play takes, and would play on through the next output: called
        // off, its play isn't pressed, or the music is paused at once once it
        // was, and stays paused, the user's (`resumeNow`; R-3 of 1.4.12's
        // review). Also once Auto-Pause is off since it began: a held
        // player's monitoring stops pausing as its resume starts
        // (`HeldPauses.end`; F1 of the R-3 fix's review). A resume Auto-Pause
        // off brings is one only once Auto-Pause is on again (`resumeNow`;
        // N3-1 of the race fixes' review).
        // Told at once, so a quit or take-back during it leaves it paused
        // (R-3's residual).
        for resume in resumesOutputGone.values where resume.withAutoPause || autoPauseEnabled {
            resume.gone.withLock { $0 = true }
        }
        publishPauseHold()
        guard autoPauseEnabled else { return }
        endedPlaying = nil // stopped from here on, it stays so (`pressPause`)
        // A resume still pending is called off: it would unmute a player
        // whose real pause is refused, and play it on the next output (K1-3).
        if pausedByUs {
            outputGoneWhileHeld += 1 // a restart mute under way isn't held again (A4)
            forgetPendingResume()
            pause.forgetCall()
            guard !outputGoneCheckJustEnded else {
                logger.info("[arbiter] the output went away: the same disconnect as the check that just ended, \(self.player.name, privacy: .public) not pressed again")
                return
            }
            logger.info("[arbiter] the output went away: \(self.player.name, privacy: .public) stays paused")
            // Playing again by itself, it's being paused anew for another
            // app: that one, not held either, pauses where its fade-out got
            // to, or, not come to it yet, the music is paused at once below,
            // as when it plays (K1a-3 of 12-23).
            let pausedAnew = pauseTask != nil && !mutedInstead
            if pauseTask != nil { pause.noteOutputGone() }
            var cutShort = false
            if isFadingOut {
                cutShort = await fader.cutFadeOutShort()
                if !cutShort { pause.forgetOutputGone() }
            }
            await keepPaused(outputGone: true)
            guard pausedAnew, !cutShort, !pausedByUs, !isShutDown, !isAsleep else { return }
        }
        // A fade-out under way pauses where it got to, rather than fading
        // on through the next output (the user, 2026-10-21), and isn't held.
        // Called off, the music coming back up, it's paused at once below,
        // as when it plays.
        if isFadingOut {
            pause.noteOutputGone()
            if await fader.cutFadeOutShort() { return }
            pause.forgetOutputGone()
        }
        // Paused from here instead, that resume's check of its play would
        // press it again: the pause is left to it.
        guard resumesOutputGone.isEmpty else { return }
        guard playsLocally else { return }
        switch await pauseAtOnceAsOutputWent(ifPlaying: true) {
        case .success(false):
            // A pause of AutoHush's held meanwhile, begun before the press
            // waited its turn (`startPause` waits for it since): the press
            // found it paused, so it's this disconnect's, the user's, never
            // resumed on the next output (RB-1 of the F2 fix's round 10).
            guard pausedByUs, !isShutDown, !isAsleep else { return }
            forgetPendingResume()
            pause.forgetCall()
            logger.info("[arbiter] the output went away: \(self.player.name, privacy: .public), paused meanwhile, stays paused")
            await keepPaused(outputGone: true)
            return
        case .success(true): break
        case .failure(let error):
            logger.error("[arbiter] pausing \(self.player.name, privacy: .public) as the output went away failed: \(error)")
            return
        }
        playerState = .paused
        // A page's press may have muted it in place of the pause, which
        // nothing holds: only this lifts that mute (K4a-5 of 12-23).
        await forgetPauseAsOutputWent()
        logger.info("[arbiter] the output went away: \(self.player.name, privacy: .public) paused at once, and stays paused")
        publishPlaybackState()
    }

    /// The music paused at once as the output went away, by a monitoring
    /// at a time (`OutputGonePresses`): another one pressing the player so,
    /// a toggle pressed twice would play it on the next output (I1 of the
    /// race fixes' review). `ifPlaying`: read again once it's this one's
    /// turn, and pressed only while it plays, Auto-Pause on. Marked
    /// AutoHush's own before it's pressed (`pausedAsOutputWentAt`, F2).
    /// `true` once pressed, `false` when it wasn't.
    func pauseAtOnceAsOutputWent(ifPlaying: Bool) async -> Result<Bool, any Error> {
        pressesAsOutputWent += 1 // from before its turn (R5-1 of the F2 fix's round 5)
        let pressed = await outputGonePresses.run(player.bundleID) { [self] in await self.pressPauseAtOnce(ifPlaying: ifPlaying) }
        if case .success(true) = pressed { await endPressAsOutputWent(took: true) } else { await endPressAsOutputWent(took: false) }
        return pressed
    }

    /// A press as the output went away has ended: `took`, the music paused
    /// (`pausesAsOutputWentTaken`); not, it wasn't pressed (not playing in
    /// its turn, or Auto-Pause off), or the press failed or didn't take.
    func endPressAsOutputWent(took: Bool) async {
        pressesAsOutputWent -= 1
        if took { pausesAsOutputWentTaken += 1 }
        await endPausingAsOutputWent(paused: took)
    }

    /// A press as the output went away, or a resume stopping for it, has
    /// ended. Once AutoHush no longer pauses so (`pausingAsOutputWent`), a
    /// report meanwhile that the player plays, taken as from before that
    /// pause, a start seen otherwise, or an app's pause left to it (RA-1,
    /// RB-1 of round 10), is checked again unless the music was `paused`:
    /// nothing pressed, or a press that failed (RB-2), and still playing, an
    /// app's pause is begun, as at its start, a start noted too (#4 of round
    /// 11, N3 of 12); else a start is one while apps play, the user's input
    /// judged for when it was noted (RB-3; #5, N2; R6-3, R7-3 of the F2
    /// fix's rounds 6 and 7).
    /// Paused, it's the user's, as the press's end says.
    func endPausingAsOutputWent(paused: Bool) async {
        guard !pausingAsOutputWent else { return }
        let noted = playingReportedWhilePausing, pauseLeft = pauseLeftWhilePausing
        playingReportedWhilePausing = nil
        pauseLeftWhilePausing = false
        guard noted != nil || pauseLeft, !paused, !isShutDown, !pausedByUs else { return }
        let markedAt = pausedAsOutputWentAt // before the read, which may end it (R6-1 of round 16)
        guard await livePlayerState() == .playing, !isShutDown, !pausedByUs else { return }
        publishPlaybackState()
        if pauseLeft {
            if autoPauseEnabled, !isAsleep, !activeSources.isEmpty { startPause() }
        } else if let noted {
            await playerStartedDuringApps(startedWithin: noted, notBefore: markedAt)
        }
    }

    private func pressPauseAtOnce(ifPlaying: Bool) async -> Result<Bool, any Error> {
        if ifPlaying {
            let state = await livePlayerState()
            guard !isShutDown, autoPauseEnabled, state == .playing else {
                // Read playing in its turn, no other press on it, and not
                // pressed (Auto-Pause off): a pause as the output went away
                // before is over (L1 of the F2 fix's round 8).
                if state == .playing { pausedAsOutputWentAt = nil }
                return .success(false)
            }
        }
        // No app's doing, to be taken over and resumed: an app that counted
        // before the press (`latestStart`) or stops it after (F2).
        latestStart = nil
        let before = pausedAsOutputWentAt
        pausedAsOutputWentAt = clock()
        do {
            try await fader.pauseNow()
        } catch {
            takeBackPauseMark(before) // it plays on (1 of the fix's review)
            return .failure(error)
        }
        return .success(true)
    }

    /// A press as the output went away failed or didn't take: its mark
    /// goes, the music plays on; the mark it replaced, if any, stays the
    /// floor for judging a start (`pauseFloorTakenBack`; R8-1 of the F2
    /// fix's round 18), in place of an older one: marks are set one after
    /// another, so it's the newest, though a clock set back since (a test's:
    /// the app's never steps back) may date the older after it (R19-2 of
    /// round 19).
    func takeBackPauseMark(_ before: Date?) {
        pausedAsOutputWentAt = nil
        if let before { pauseFloorTakenBack = before }
    }

    /// A pause taken back while its real pause was pressed as the output
    /// went away (`outputGoneTakenBack`), once this monitoring runs
    /// (`MonitoringPipeline.start`): that disconnect is handled again, its
    /// real pause pressed and answered as there (`keepPaused`), as what
    /// held it stopped before its answer: refused, it stays muted; taken,
    /// it's the user's, never resumed on the next output (R-1 of 1.4.12's
    /// review). The settings, as they were then: the output went away.
    /// `handedOver`: such a check began, in a monitoring that held it
    /// before, after its take-back read how it held its pause, or this one
    /// kept again given back a press a take-back took, none pressing it
    /// again since (`MonitoringPipeline.outputGoneWhileHandedOver`; R4,
    /// R4-1, R5-1, R6-1 of the fixes' review).
    /// Not while the Mac sleeps (a sleep handled since the take-over), as at
    /// a disconnect then: nothing is pressed, the check is let go of, and a
    /// mute kept through the sleep is looked at again on waking (`setAsleep`;
    /// R6 of the 1.4.12 fixes' review).
    /// Nor once that disconnect's check just ended here, this monitoring's
    /// own watcher having seen it first: its answer stands, not pressed
    /// again (`outputGoneCheckJustEnded`; R2-2 of 1.4.12's review).
    func handleOutputGoneTakenBack(handedOver: Bool = false) async {
        guard outputGoneTakenBack || handedOver else { return }
        guard !isShutDown, !isAsleep, pausedByUs else {
            outputGoneTakenBack = false
            publishPauseHold()
            return
        }
        guard !outputGoneCheckJustEnded else {
            logger.info("[arbiter] \(self.player.name, privacy: .public) was taken back as the output went away: that disconnect's check just answered here, not pressed again")
            outputGoneTakenBack = false
            publishPauseHold()
            return
        }
        forgetPendingResume()
        pause.forgetCall()
        logger.info("[arbiter] \(self.player.name, privacy: .public) was taken back as the output went away: it stays paused")
        // Cleared only now, nothing told in between: its check, or its
        // pause's end, is told as still under way (R2 of the fixes' review).
        outputGoneTakenBack = false
        await keepPaused(outputGone: true)
    }

    /// The Mac goes to sleep (`true`) or is awake again (`false`).
    ///
    /// The other apps' sound stops as the Mac falls asleep, which isn't them
    /// ending: a pause AutoHush holds is forgotten, so the music stays paused
    /// after waking, as media players keep it after a sleep; but a mute kept
    /// in place of a kept pause whose real pause is refused again stays
    /// (K1-2 of 11-11), not looked at until the Mac wakes. While asleep
    /// nothing is paused or resumed (a web page can't be pressed then); once
    /// awake, music playing is paused at once if the output went away
    /// meanwhile and isn't back (G-1 of 12-23), and apps playing pause it as
    /// usual, unless it's muted in place of that pause already (its looks
    /// press it, as when an app starts: K1a-10).
    ///
    /// `change` numbers the changes as they happened, when they can arrive
    /// by more than one way: one older than the latest applied comes late,
    /// and is ignored.
    func setAsleep(_ asleep: Bool, change: Int? = nil) async {
        if let change {
            guard acceptsSleepChange(change) else { return }
        }
        guard !isShutDown, asleep != isAsleep else { return }
        isAsleep = asleep
        if asleep {
            // A pause under way may end only after the Mac wakes (frozen
            // mid-fade): it's forgotten all the same.
            if pauseTask != nil { pause.noteSlept() }
            pauseFailure = nil
            endedPlaying = nil // stopped from here on, it stays so (`pressPause`)
            cancelPendingPause()
            forgetPendingResume()
            if pausedByUs {
                // Muted in place of the pause: paused for real first, so it
                // wakes paused, as any pause held then (the user, 2026-10-25);
                // refused, it plays on, its pause failed. A mute kept in place
                // of a kept pause stays, as when its real pause was refused
                // before (`keepPaused`): lifted, the music would wake out loud
                // (K1-2 of 11-11, the user, 2026-11-17); looked at again on waking.
                // Kept too when an app started meanwhile (muted again, D1;
                // R1, the user, 2026-11-17).
                let kept = muteStillStands && mute.outlastsApps, muted = mute.generation
                var refused: MusicPlayerError?
                if mutedInstead, case .failure(let refusal) = await pauseMutedForReal(uncovered: !kept) { refused = refusal }
                // Read again: a kept pause's press before it, refused too, kept the mute meanwhile.
                if refused != nil, muteStillStands, mute.outlastsApps, mute.generation == muted {
                    logger.info("[arbiter] the Mac sleeps: \(self.player.name, privacy: .public) refused its pause, it stays muted")
                } else if let refused {
                    pause.end()
                    if !activeSources.isEmpty { pauseFailure = refused }
                } else {
                    pause.end()
                    forgotPauseInSleep = true
                    logger.info("[arbiter] the Mac sleeps: \(self.player.name, privacy: .public) stays paused")
                }
            }
        } else {
            logger.info("[arbiter] the Mac is awake")
            await tellForgottenPause()
            if outputGoneAsleep {
                outputGoneAsleep = false
                if await goneOutputIsBack() {
                    logger.info("[arbiter] the output that went away while the Mac slept is back")
                } else {
                    await handleOutputDisconnected()
                }
            }
            // A kept mute, not looked at while asleep: looked at again.
            if pausedByUs, pauseLookedAt, restartWatch == nil, tapsAllowed() { watchRestart(after: nextLookDelay) }
            if autoPauseEnabled, !activeSources.isEmpty, !(pausedByUs && mutedInstead) { startPause() }
        }
        publishPlaybackState()
    }

    /// Its monitoring stops as the Mac goes to sleep (a held player's,
    /// `MonitoringPipeline.stopForSleep`): a mute of the player's own that
    /// held its pause has nothing left to lift it once the page is paused
    /// (`tellForgottenPause` comes only on waking), so it's lifted now, as
    /// `shutdown` lifts one still held (K1a-4 of 12-23).
    func releaseMuteForgottenInSleep() async {
        guard forgotPauseInSleep else { return }
        forgotPauseInSleep = false
        await (player as? any MutingMusicPlayer)?.releaseMute()
    }

    /// A pause forgotten in a sleep is told to the player, once the Mac is
    /// awake: it can act then.
    func tellForgottenPause() async {
        if forgotPauseInSleep, let muting = player as? any MutingMusicPlayer { await muting.forgetPause() }
        forgotPauseInSleep = false
    }
}
