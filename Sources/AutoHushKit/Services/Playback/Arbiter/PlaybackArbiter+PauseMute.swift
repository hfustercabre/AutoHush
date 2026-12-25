import Foundation

// PlaybackArbiter: its mute of the player in place of a pause (the user,
// 2026-10-24: "If pauses didn't work, you should mute it"); what it is, in
// `MuteState`.
extension PlaybackArbiter {
    /// The mute in place of the pause still stands after a wait: the
    /// monitoring goes on, AutoHush holds its pause, and it's still that
    /// mute (`lookWhileMuted` checks it after each await).
    var muteStillStands: Bool { !isShutDown && pausedByUs && mutedInstead }

    /// The mute kept in place of a pause kept (`MuteState.outlastsApps`)
    /// stands, with no app playing: AutoHush's pause, shown as muted, which
    /// the user's own pause or play in the player ends. A resume pending
    /// keeps it too (D1, `resumeIfStillPending`).
    var keptMuteStands: Bool {
        muteStillStands && mute.outlastsApps && activeSources.isEmpty
    }

    /// AutoHush's pause is looked at (`lookAtPause`, `lookWhileMuted`):
    /// while other apps play, and while a mute kept in place of a kept pause
    /// stands without them, its real pause still tried (C-4), judged by its
    /// own state then (`lookWhileKeptMuted`).
    var pauseLookedAt: Bool { !activeSources.isEmpty || mutedInstead && mute.outlastsApps }

    /// Mutes the player in place of a pause that doesn't take: AutoHush's
    /// pause from then on, ended as any. `true` once it's handled; one that
    /// can't be muted plays on, its pause failed (`failure`). A pause it
    /// held that became the user's while its tap was made (they stopped,
    /// quit or played it) stays theirs: the tap is lifted, not held again as
    /// AutoHush's (engine-5). Other ends meanwhile (the apps stopped) hold
    /// it again, for the resume that follows to end as it ends any mute
    /// (a kept pause paused for real first).
    /// `whileQuiet`: it says it doesn't play (`mutesHeardWhileQuiet`), noted
    /// with the mute, so the app is told both at once (T3 of 11-27).
    func muteInsteadOfPause(_ why: String, failure: MusicPlayerError, whileQuiet: Bool = false) async -> Bool {
        let began = volumeLeveler?.lowerings ?? 0
        let held = pausedByUs // never the user's while held (`pausedByUs`)
        let disconnects = outputGoneWhileHeld
        // A mute lifted just before is lifted first, so it can't lift this one.
        await muteLift?.value
        // Muted already, kept through the pause: only a relaunched process to mute.
        let keptMute = mute.kind == .keptInPause
        let muted: Bool = if keptMute { await playerMute?.followRelaunch() ?? false } else { await playerMute?.mute() ?? false }
        if muted, let playerMute {
            // Things may have changed while its tap was made (the Mac asleep,
            // the apps gone, Auto-Pause off): a mute is never left with
            // nothing to lift it.
            guard !isShutDown else {
                await playerMute.unmute()
                return true
            }
            // Its held pause became the user's as the output went away while
            // the tap was made (`keepPaused`: nothing pressed, not muted yet):
            // paused for real as one playing is, never held again, which the
            // apps' stop would unmute on the next output (A4).
            let wentAway = held && !pausedByUs && outputGoneWhileHeld != disconnects
            if isAsleep || pause.slept || pause.outputGone || wentAway {
                // Asleep (or slept meanwhile), or the output gone: no pause held, so no mute either
                // (what's shown changed with them).
                let outputGone = pause.outputGone || wentAway
                pause.forgetOutputGone()
                mute.end()
                // The output gone: its pause tried once more uncovered (every
                // backup) before the tap is lifted, as one playing is paused then
                // (`handleOutputDisconnected`'s `pauseNow`; K1-1 of 11-11).
                // Not taken while apps still play: its pause failed, "Couldn't
                // pause" with Try Again, as when it can't be muted (C-1 of
                // 1.4.9's review, the user: "Fix it first"); taken, an earlier
                // failure is over (R1). Not while asleep: a sleep clears it (R2).
                if outputGone {
                    let failed = await pauseAsOutputWent()
                    if !isAsleep, !isShutDown {
                        pauseFailure = autoPauseEnabled && !activeSources.isEmpty ? failed : nil
                    }
                }
                await playerMute.unmute()
                return true
            }
            // The user's meanwhile (stopped, quit or played): theirs, its tap
            // lifted here, as their end of the pause found no mute to lift.
            if held, !pausedByUs, pause.leftToUser {
                logger.info("[arbiter] \(self.player.name, privacy: .public) became the user’s while its mute was made: unmuted, theirs")
                await playerMute.unmute()
                return true
            }
            pauseFailure = nil // muted: an earlier failed pause is over
            if whileQuiet { mute.noteMutedWhileQuiet() }
            mute.begin()
            volumeLeveler?.musicPaused(since: began) // the next resume may lower the volume
            playerState = .playing
            // Held, timed from now; a call among the apps, noted as the music
            // faded out, stays noted.
            pause.hold(at: clock())
            logger.info("[arbiter] \(self.player.name, privacy: .public) \(why, privacy: .public) — muted until the apps stop")
            publishPlaybackState()
            // AntiDot mode turned on while its tap was made: no tap may stay,
            // so paused for real and unmuted, as at its turning on.
            if !tapsAllowed() {
                await setTapsAllowed(false)
                guard !isShutDown else { return true }
            }
            if !autoPauseEnabled || activeSources.isEmpty {
                scheduleResume(after: nil) // its resume unmutes it
            } else if tapsAllowed() {
                watchRestart(after: Self.silentRecheckInterval)
            }
            return true
        }
        if keptMute { mute.end() } // a relaunched process heard: no mute stands
        logger.info("[arbiter] \(self.player.name, privacy: .public) \(why, privacy: .public) and can’t be muted — it plays on")
        pause.end()
        if !activeSources.isEmpty { pauseFailure = failure }
        publishPlaybackState()
        return true
    }

    /// Muted in place of the pause: each look mutes a relaunched player
    /// again and listens to it (its sound is measured before the mute).
    /// Silent since the mute or since its pause was pressed (it paused
    /// itself: a trailer in a hidden window), it's paused,
    /// AutoHush's pause from then on, still muted until it plays again
    /// (`PauseMute.keptInPause`). Still heard, its pause is
    /// pressed again, every `mutedPauseRetry` (less often while it fails:
    /// `mutedPauseWait`); the user's input changes
    /// nothing then: it plays already, so nothing of theirs started it (the
    /// user, 2026-10-24: "if at any point it can be paused instead of
    /// muted, it should pause it"). Silent just after their key or click in
    /// it, it's their pause: unmuted, not resumed (the user, 2026-10-25).
    /// A mute kept in place of a kept pause is looked at so with no app
    /// playing too: silent, it's unmuted and left paused, the user's; not
    /// measured, as with no app playing, it's judged by its own state
    /// (`lookWhileKeptMuted`).
    func lookWhileMuted() async {
        guard let pausedAt = pause.pausedAt else { return }
        let stillMuted = await playerMute?.followRelaunch() ?? false
        guard muteStillStands, pauseLookedAt else { return }
        guard stillMuted else {
            // Relaunched, and its new process couldn't be muted: it plays on, heard.
            logger.info("[arbiter] \(self.player.name, privacy: .public) relaunched and can’t be muted — it plays on")
            pause.end()
            if !activeSources.isEmpty { pauseFailure = .playerCommandFailed(.pressIgnored) }
            publishPlaybackState()
            return
        }
        let since = (mute.pausePressed ?? pausedAt).addingTimeInterval(Self.pauseTail)
        let hearing = await hearsPlayer(since)
        logger.debug("[arbiter] muted \(self.player.name, privacy: .public): \(String(describing: hearing), privacy: .public)")
        // Pressed as the output goes away (`realPauseRefused`), even if that
        // began while this look measured: it counts from an older time, so
        // the sound's move to the next output reads as silence (R3-2, R4-2).
        // The watch looks again after the answer.
        guard !outputGoneCheckUnderWay else { return }
        switch hearing {
        case .silent:
            guard muteStillStands else { return }
            // Muted while it said it doesn't play: silent now, it's only
            // unmuted, as it says (no pause of AutoHush's to resume).
            if mute.whileQuiet {
                logger.info("[arbiter] \(self.player.name, privacy: .public) is silent now — unmuted, as it says it doesn’t play")
                playerState = .paused
                pause.end() // the mute is lifted as it's published
                publishPlaybackState()
                return
            }
            // Its pause kept, with no app it was paused for (`outlastsApps`):
            // paused now, it's unmuted and left paused, the user's, never
            // resumed (C-4, the user, 2026-10-24: "if at any point it can be
            // paused instead of muted, it should pause it").
            if mute.outlastsApps {
                logger.info("[arbiter] \(self.player.name, privacy: .public) is silent now — its pause kept: unmuted, left paused")
                playerState = .paused
                pause.end() // the mute is lifted as it's published
                publishPlaybackState()
                return
            }
            // Paused by the user just now (their key or click in it): theirs,
            // unmuted, not resumed (the user, 2026-10-25).
            if userPlayedJustNow(after: pausedAt) {
                await liftPauseMute()
                playerState = .paused
                pause.end(leftToUser: true)
                logger.info("[arbiter] \(self.player.name, privacy: .public) was paused by the user while muted: theirs, it won’t be resumed")
                publishPlaybackState()
                return
            }
            mute.keepInPause()
            playerState = .paused
            pause.keepInPause(at: clock())
            logger.info("[arbiter] \(self.player.name, privacy: .public) is silent now — paused, muted until it plays again")
            publishPlaybackState()
        case .heard:
            // Things may have changed while it was measured.
            guard muteStillStands, pauseLookedAt, clock() >= nextMutedPress else { return }
            await pressPauseWhileMuted()
        case .unknown where keptMuteStands:
            await lookWhileKeptMuted()
        case .measuring, .unknown:
            return // looked at again at the next look
        }
    }

    /// When the player's pause may be pressed again while it's muted: every
    /// `mutedPauseRetry`, less often while it fails (`mutedPauseWait`).
    var nextMutedPress: Date {
        var next = Date.distantPast
        if let pressed = mute.pausePressed { next = max(next, pressed.addingTimeInterval(Self.mutedPauseRetry)) }
        if let failed = mute.pauseFailures {
            next = max(next, failed.last.addingTimeInterval(Self.mutedPauseWait(afterFailures: failed.count)))
        }
        return next
    }

    /// Muted, its pause pressed again by a way that shows nothing
    /// (`pauseQuietly`), noting when, or how many failed in a row. Taking
    /// only once that pause ended with the music playing, it's undone
    /// (`pressPause`; K1a-2 of 12-23).
    func pressPauseWhileMuted() async {
        guard let pressed = await pressPause({ [player] in try await player.pauseQuietly() }) else { return } // no longer due
        if let error = pressed.refusal {
            let failures = mute.notePauseFailed(at: pressed.at)
            logger.debug("[arbiter] muted \(self.player.name, privacy: .public): its pause failed (\(failures, privacy: .public) in a row): \(error)")
            return
        }
        mute.notePauseWorked()
        logger.debug("[arbiter] muted \(self.player.name, privacy: .public): its pause pressed in \(String(format: "%.2f", self.clock().timeIntervalSince(pressed.at)), privacy: .public) s")
        guard muteStillStands else { return }
        mute.notePausePressed(at: pressed.at)
    }

    /// The output gone, no mute left standing for the pause: its pause
    /// tried once more uncovered (every backup; diff-kit-1 and K1-1 of
    /// 11-19 and 11-11). Unchecked, so shown as it reads afterwards: one
    /// that went through without taking plays on (R3 of 1.4.4's fixes'
    /// review; muted, as one not muted, S-3 of the 2026-12-02 check).
    /// Refused, it plays on, shown as before. Either way the failure is
    /// returned: `nil` once paused.
    /// Pressed and read by a monitoring at a time (`OutputGonePresses`; I1
    /// of the race fixes' review), marked AutoHush's own pause
    /// (`pausedAsOutputWentAt`, F2).
    @discardableResult
    func pauseAsOutputWent() async -> MusicPlayerError? {
        pressesAsOutputWent += 1 // from before its turn (R5-1 of the F2 fix's round 5)
        let pressed = await outputGonePresses.run(player.bundleID) { [self] in await self.pressPauseAsOutputWent() }
        await endPressAsOutputWent(took: pressed.refused == nil && pressed.state != .playing)
        if let refused = pressed.refused { return refused }
        if pressed.state == .playing {
            logger.info("[arbiter] the output went away: \(self.player.name, privacy: .public)’s pause by another way didn’t take, and it plays on")
            return .playerCommandFailed(.pressIgnored)
        } else {
            playerState = .paused
            // A page's press may have muted it in place of the pause (K4a-5 of 12-23).
            await forgetPauseAsOutputWent()
            logger.info("[arbiter] the output went away: \(self.player.name, privacy: .public) paused by another way, and stays paused")
            return nil
        }
    }

    /// `pauseAsOutputWent`'s press, in its turn: marked AutoHush's own
    /// (`pausedAsOutputWentAt`), unmarked in that same turn when it plays on,
    /// before a later press marks it (D3 of the fix's round 2); a mark from
    /// before goes too, its pause over as the music played (#6 of round 11).
    private func pressPauseAsOutputWent() async -> (refused: MusicPlayerError?, state: PlayerState) {
        let before = pausedAsOutputWentAt
        pausedAsOutputWentAt = clock()
        if let refused = await pauseForReal(uncovered: true) {
            takeBackPauseMark(before) // it plays on (1 of the fix's review)
            return (refused, .unknown)
        }
        let state = await player.playerState()
        if state == .playing {
            takeBackPauseMark(before)
            playerState = .playing
        }
        return (nil, state)
    }

    /// Muted in place of the pause, paused for real before its mute is
    /// lifted (the Mac asleep, AntiDot mode on, the pause kept): `nil` once
    /// paused, the error when it refused. `uncovered`: the mute goes even
    /// when it's refused (asleep, AntiDot mode), so nothing stands in for it
    /// (`pauseUncovered`); a kept pause stays muted. Not checked to have
    /// taken: a check waits seconds, which kept AntiDot's tap on and let the
    /// other app's stop unmute it meanwhile (engine-2 of 11-19, reverted
    /// after 1.4.4's review: C-1, C-9, X-1).
    func pauseForReal(uncovered: Bool) async -> MusicPlayerError? {
        do {
            if uncovered { try await player.pauseUncovered() } else { try await player.pause() }
            return nil
        } catch {
            logger.info("[arbiter] \(self.player.name, privacy: .public) refused its pause before its mute is lifted: \(error)")
            return error as? MusicPlayerError ?? .playerCommandFailed(.pressFailed)
        }
    }

    /// Unmute on the player card (the menu's or Settings') on a player muted in place of the pause (the user,
    /// 2026-10-25): heard again, the user's until another app starts or none
    /// plays, as an app that can only be muted is after its Unmute.
    func unmuteInstead() {
        guard !isShutDown, pausedByUs, mutedInstead else { return }
        logger.info("[arbiter] \(self.player.name, privacy: .public) unmuted from the player card: the user’s until the other apps stop")
        if !mute.whileQuiet { endedPlaying = pause.generation }
        pause.end(leftToUser: true) // the mute is lifted as it's published
        publishPlaybackState()
    }

    /// AntiDot mode turned on (`allowed` false), which promises no audio taps:
    /// a mute standing for the pause is lifted at once, the player paused
    /// for real first, still AutoHush's pause (the user, 2026-10-25), or,
    /// a pause kept or the output gone during that press, the user's.
    /// Pressed in the player's turn (`pauseMutedForReal`): a disconnect's
    /// real pause pressed meanwhile, both reading it playing, would toggle
    /// it twice and play it on the next output (C-2 of 1.4.13's review).
    /// A player playing silently isn't measured any more: it's paused, as
    /// any that says it plays then (G-5 of 12-23).
    func setTapsAllowed(_ allowed: Bool) async {
        guard !allowed, !isShutDown else { return }
        if playsSilently { pauseNoLongerSilent() }
        guard mute.kind != .off else { return }
        let disconnects = outputGoneWhileHeld, heldPause = pause.generation
        var refused: MusicPlayerError?
        if mutedInstead {
            switch await pauseMutedForReal(uncovered: true) {
            case .failure(let error): refused = error
            case .success: break
            // Not pressed in its turn: kept in its pause once silent
            // meanwhile, its mute is lifted below, as one not muted instead;
            // its mute ended, or a newer pause's (lifted by that pause's own
            // call), nothing of this one is left to lift.
            case nil: guard mute.kind != .off, pause.generation == heldPause else { return }
            }
        }
        guard !isShutDown else { return }
        if let refused {
            // Refused: it plays on, heard once unmuted, its pause failed (the
            // user, 2026-10-25: "Say Couldn't pause").
            pause.end() // the mute is lifted as it's published
            if !activeSources.isEmpty { pauseFailure = refused }
            publishPlaybackState()
            return
        }
        // Its pause kept (`outlastsApps`): paused now, it's left paused, the
        // user's, never resumed, as when its real pause takes while muted
        // (`lookWhileMuted`; F-3).
        let kept = mute.outlastsApps
        await liftPauseMute()
        playerState = .paused
        pause.noteHearing(.silent)
        if kept {
            logger.info("[arbiter] AntiDot mode: \(self.player.name, privacy: .public) paused, its pause kept: unmuted, left paused")
            pause.end()
            publishPlaybackState()
            return
        }
        // The output went away during its press, or as it waited its turn
        // (its mute made by a pause or a look, not by a command, which waits
        // behind a disconnect): that disconnect's check, its press before
        // this one or after, keeps nothing once the mute is lifted, so this
        // pause, taken as the output went, is the user's, never resumed on
        // the next output, ended as `keepPaused` ends one (A4's way in
        // `muteInsteadOfPause`).
        if outputGoneWhileHeld != disconnects, pausedByUs, pause.generation == heldPause {
            logger.info("[arbiter] AntiDot mode: \(self.player.name, privacy: .public) paused as the output went away: unmuted, the user’s")
            outputGoneEndings += 1 // told as a check under way until its end is
            publishPauseHold() // before the wait below: a take-back or quit then reads it (C-3 of 1.4.13's review)
            pause.end()
            if let muting = player as? any MutingMusicPlayer { await muting.forgetPause() }
            publishPlaybackState()
            outputGoneEndings -= 1
            publishPauseHold()
            return
        }
        // Still paused by AutoHush, as shown; the Muted note goes with the mute.
        logger.info("[arbiter] AntiDot mode: \(self.player.name, privacy: .public) paused, and no longer muted")
    }

    /// The player played silently over the apps, and AntiDot mode is on now:
    /// nothing can tell it's silent any more, so it's shown as it says, and
    /// paused for them, unless it's paused already or the user's.
    private func pauseNoLongerSilent() {
        playsSilently = false
        publishPlaybackState()
        guard autoPauseEnabled, !isAsleep, !activeSources.isEmpty, !pausedByUs, !pause.leftToUser else { return }
        cancelPendingPause()
        startPause()
    }

    /// Muted in place of the pause, paused for real (`pauseForReal`) as
    /// AntiDot mode is turned on (`setTapsAllowed`) or the Mac goes to sleep
    /// (`setAsleep`), in the player's turn (`OutputGonePresses`): a press
    /// under way, a look's quiet one too, ends first, or two toggles would
    /// leave it playing. Pressed only while a mute still stands for that
    /// pause, so not once a press before it took and that pause's end lifted
    /// the mute (C-2 of 1.4.13's review); `nil` when it isn't. A disconnect
    /// meanwhile doesn't keep it from being pressed: the player is paused
    /// for real, by its backups at once, before the mute is lifted, whatever
    /// that disconnect's press after it comes to (F1 of the C-2 fix's
    /// review). Nor once monitoring stopped meanwhile: a stop leaves the
    /// music playing, its mute lifted (C-1 of 1.4.19's review).
    func pauseMutedForReal(uncovered: Bool) async -> Result<Void, MusicPlayerError>? {
        let heldPause = pause.generation
        return await outputGonePresses.run(player.bundleID) { [self] in
            await self.pressMutedForReal(heldPause: heldPause, uncovered: uncovered)
        }
    }

    private func pressMutedForReal(heldPause: Int, uncovered: Bool) async -> Result<Void, MusicPlayerError>? {
        guard !isShutDown, mutedInstead, pause.generation == heldPause else { return nil }
        if let refused = await pauseForReal(uncovered: uncovered) { return .failure(refused) }
        return .success(())
    }

    /// Whether the player's pause is a mute of its own: an app added as
    /// Mute It Instead, or a web page muted during an ad. AutoHush's restart
    /// watch and its mute leave such a player to it.
    func pauseIsItsOwnMute() async -> Bool {
        if player.pausesByMuting || pause.heldByMute { return true }
        return await (player as? any MutingMusicPlayer)?.isMutedForPause() ?? false
    }

    /// AutoHush's pause, held by a mute of the player's own (`PauseState.heldByMute`),
    /// ends with nothing played (its resume skipped or given up, or the
    /// player quit or, one that only mutes, unmuted): that mute is lifted, as
    /// nothing else would lift it (N4 of 11-27: a page read playing over its
    /// mute stayed muted). A play lifts it itself.
    func releaseHeldMute() async {
        guard pause.heldByMute, let muting = player as? any MutingMusicPlayer else { return }
        pause.forgetHeldMute()
        await muting.releaseMute()
    }

    /// Ends AutoHush's mute of the player (`MuteState.end`), saying whether
    /// there was one: the caller unmutes it, at once (`liftPauseMute`) or,
    /// as the pause's end is published, without waiting.
    func endPauseMute() -> Bool { mute.end() }

    /// Lifts AutoHush's mute of the player, if any, at once.
    func liftPauseMute() async {
        if endPauseMute() { await playerMute?.unmute() }
    }
}
