import Foundation
import os

// PlaybackArbiter: a press of the player's pause for one it holds already
// (muted in place of it, or playing again by itself), which may take only
// once that pause is over.
extension PlaybackArbiter {
    /// Presses the player's pause (`press`) for the one held. That one may
    /// end meanwhile with the music left playing, as the player still reads
    /// playing until the press takes (the apps stopped, Auto-Pause off, the
    /// menu's Unmute): then the press stopped music nobody would play again,
    /// and it's played again (`undoLatePress`; K1a-2, K1a-6 of 12-23).
    func pressPause(_ press: @escaping @Sendable () async throws -> Void) async throws {
        let pressedFor = pause.generation, pressedAt = clock()
        let id = UUID()
        let pressing = Task { try await press() }
        // Noted from before it's pressed, so a resume meanwhile isn't over before it.
        pausePresses[id] = Task {
            let pressed = await pressing.result
            // No wait from here to the look's start: one or the other is
            // always there for who waits for them (`waitForResume`).
            pausePresses[id] = nil
            guard case .success = pressed else { return }
            // Took late: the player may have ignored it, and the user paused it (`latePressWindow`).
            if clock().timeIntervalSince(pressedAt) <= Self.latePressWindow { lookAtLatePress(for: pressedFor, pressedAt: pressedAt) }
        }
        try await pressing.value
    }

    /// A press for the pause `pressedFor` went through. That pause over
    /// meanwhile, what it did is looked at in a task of its own: its caller
    /// may be a command, which the ones after it wait for.
    private func lookAtLatePress(for pressedFor: Int, pressedAt: Date) {
        guard !(pausedByUs && pause.generation == pressedFor), !isShutDown else { return }
        let id = UUID()
        pausePresses[id] = Task {
            await undoLatePress(for: pressedFor, pressedAt: pressedAt)
            pausePresses[id] = nil
        }
    }

    /// The player found paused by a press that took after its pause
    /// (`pressedFor`) ended with the music playing: AutoHush's pause again
    /// where one is due (an app plays now, or resumes are held), else played
    /// again. Left as it is once anything else may have stopped it, or it's
    /// to stay so: a newer pause, AutoHush's own play since, the output gone,
    /// the Mac asleep, the monitoring stopped, or the user's key or click in it.
    private func undoLatePress(for pressedFor: Int, pressedAt: Date) async {
        // A pause or resume under way reads it, and does what's due, itself.
        while let underWay = pauseTask ?? resumeTask { await underWay.value }
        guard stoppedByLatePress(for: pressedFor, pressedAt: pressedAt), await livePlayerState() == .paused,
              stoppedByLatePress(for: pressedFor, pressedAt: pressedAt), pauseTask == nil, resumeTask == nil else { return }
        if resumesHeld || autoPauseEnabled && !activeSources.isEmpty, !pause.leftToUser {
            logger.info("[arbiter] \(self.player.name, privacy: .public) took its pause late, with one due again: AutoHush’s pause")
            pause.hold(at: clock())
            noteCalls() // one already playing: no fade-out of this pause noted it
            publishPlaybackState()
            if !activeSources.isEmpty, tapsAllowed() { watchRestart(after: Self.restartWatchDelay) }
            return
        }
        let id = UUID(), outputGone = OSAllocatedUnfairLock(initialState: false)
        resumesOutputGone[id] = (outputGone, autoPauseEnabled)
        let pausedAsOutputWent = await playAgain(after: pressedFor, unless: outputGone, why: "its pause took only once it was over") { _ in
            guard !isShutDown, !isAsleep, pendingResumeID == nil, !pausedByUs, activeSources.isEmpty || !autoPauseEnabled else { return }
            pause.hold()
            scheduleResume(after: Self.resumeRetryDelay)
        }
        publishPlaybackState()
        await endPlaying(id, unless: outputGone, pausedAsOutputWent: pausedAsOutputWent)
    }

    /// Nothing but that press can have stopped the player, nor is it to stay so.
    private func stoppedByLatePress(for pressedFor: Int, pressedAt: Date) -> Bool {
        endedPlaying == pressedFor && pause.generation == pressedFor && !pausedByUs && !isShutDown && !isAsleep
            && !pausingAsOutputWent && !inputToPlayer(pressedAt)
    }
}
