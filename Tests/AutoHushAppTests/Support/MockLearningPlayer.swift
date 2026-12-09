import Foundation
import os
import AutoHushKit
import AutoHushTestSupport
@testable import AutoHushApp

/// A player that must learn, whose learning the test moves along; it can't
/// be controlled (Accessibility is missing) unless a test says otherwise,
/// so a start stops at once.
actor MockLearningPlayer: LearningMusicPlayer, FadelessMusicPlayer, PolledMusicPlayer {
    nonisolated let bundleID: String
    nonisolated let name: String
    nonisolated let installedURL: URL?
    nonisolated let isUntested: Bool
    nonisolated var kind: MusicPlayerKind { .safariWebApp }
    nonisolated var controlPermission: Permission { .accessibility(player: name) }

    private struct State {
        var status: LearningStatus
        var listeners: [AsyncStream<LearningStatus>.Continuation] = []
        var learnAgainCount = 0
        var keepLearnedCount = 0
        var restartCount = 0
        var markPlayingCount = 0
        /// It's Paused comes as the minute ends: learned instead of restarted.
        var learnedAtTheLastMoment = false
        /// Holds each start over until it opens, as the player's queue may.
        var restartGate: Gate?
        var selfPause = SelfPause.didntTake
        /// What It's Playing and It's Paused answer; `.noted` moves it on.
        var playingMark = LearningMark.noted
        var pausedMark = LearningMark.noted
        /// Why AutoHush may not control it; `nil` once it may.
        var verifyError: MusicPlayerError? = .accessibilityPermissionDenied
    }

    private nonisolated let state: OSAllocatedUnfairLock<State>

    init(bundleID: String, name: String, status: LearningStatus, installedURL: URL? = nil, isUntested: Bool = false) {
        self.bundleID = bundleID
        self.name = name
        self.installedURL = installedURL
        self.isUntested = isUntested
        state = OSAllocatedUnfairLock(initialState: State(status: status))
    }

    nonisolated var learningStatus: LearningStatus { state.withLock { $0.status } }

    nonisolated func learningUpdates() -> AsyncStream<LearningStatus> {
        let (stream, continuation) = AsyncStream.makeStream(of: LearningStatus.self)
        let current = state.withLock { state in
            state.listeners.append(continuation)
            return state.status
        }
        continuation.yield(current)
        return stream
    }

    nonisolated func set(_ status: LearningStatus) {
        let listeners = state.withLock { state in
            state.status = status
            return state.listeners
        }
        listeners.forEach { $0.yield(status) }
    }

    /// How many times it was asked to learn again.
    nonisolated var learnAgainCount: Int { state.withLock { $0.learnAgainCount } }

    /// Learned, it keeps what it learned until It's Playing (`.relearning`).
    func learnAgain() async {
        let learned = state.withLock { state in
            state.learnAgainCount += 1
            return state.status.isLearned
        }
        set(learned ? .relearning : .learning(hasPlayed: false))
    }

    /// How many times it was told to keep what it learned.
    nonisolated var keepLearnedCount: Int { state.withLock { $0.keepLearnedCount } }

    func keepLearned() async {
        let relearning = state.withLock { state in
            state.keepLearnedCount += 1
            return state.status == .relearning
        }
        if relearning { set(.learned) }
    }

    /// What It's Playing and It's Paused answer from now on.
    nonisolated func answer(playing: LearningMark = .noted, paused: LearningMark = .noted) {
        state.withLock {
            $0.playingMark = playing
            $0.pausedMark = paused
        }
    }

    /// How many times learning started over (the pause didn't come in time).
    nonisolated var restartCount: Int { state.withLock { $0.restartCount } }

    /// How many times It's Playing (or Pause It Yourself) looked at it.
    nonisolated var markPlayingCount: Int { state.withLock { $0.markPlayingCount } }

    func markPlaying() async -> LearningMark {
        let mark = state.withLock { state in
            state.markPlayingCount += 1
            return state.playingMark
        }
        if mark == .noted { set(.learning(hasPlayed: true)) }
        return mark
    }

    /// Whether AutoHush's own pause (the Play/Pause key) takes; it doesn't
    /// unless a test says so.
    nonisolated func pausesByItself(_ pauses: Bool) {
        state.withLock { $0.selfPause = pauses ? .paused : .didntTake }
    }

    /// Another app is Now Playing: the key isn't pressed.
    nonisolated func keyGoesElsewhere() {
        state.withLock { $0.selfPause = .keyGoesElsewhere }
    }

    func pauseByItself() async -> SelfPause {
        let pause = state.withLock { $0.selfPause }
        if pause == .paused { set(.learned) }
        return pause
    }

    func markPaused() async -> LearningMark {
        let mark = state.withLock { $0.pausedMark }
        if mark == .noted { set(.learned) }
        if mark == .tooLate || mark == .cantSeePage { set(.learning(hasPlayed: false)) }
        return mark
    }

    func restartLearning() async -> Bool {
        if let gate = state.withLock({ $0.restartGate }) { await gate.waitThroughCancel() }
        if state.withLock({ $0.learnedAtTheLastMoment }) {
            set(.learned)
            try? await Task.sleep(for: .milliseconds(50)) // the app hears of it first
            return false
        }
        state.withLock { $0.restartCount += 1 }
        set(.learning(hasPlayed: false))
        return true
    }

    nonisolated func learnAtTheLastMoment() {
        state.withLock { $0.learnedAtTheLastMoment = true }
    }

    /// Each start over waits at `gate` from now on.
    nonisolated func holdRestarts(at gate: Gate) {
        state.withLock { $0.restartGate = gate }
    }

    /// Why a start stops at its check from now on; `nil`: it goes on.
    nonisolated func setFailVerify(_ error: MusicPlayerError?) {
        state.withLock { $0.verifyError = error }
    }

    func verifyControlAccess() async throws {
        if let error = state.withLock({ $0.verifyError }) { throw error }
    }
    func playerState() async -> PlayerState { .unknown }
    func pause() async throws {}
    func play() async throws {}

    @MainActor
    func makeStateObserver(onChange: @escaping @MainActor (PlayerState) -> Void) -> any PlayerStateObserving {
        MockStateObserver()
    }
}
