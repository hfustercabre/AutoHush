import Foundation
import AutoHushKit

/// A `MockMusicPlayer` that taps its own sound, as a web app does: it mutes
/// itself through a tap, which `allowTaps` turns off. Every other member is
/// its mock's, so what a test sets there (it checks its presses, it can't
/// fade, as the real muting players) holds for it too (T-2 of 2026-11-27).
package actor MockMutingMusicPlayer: MutingMusicPlayer {
    package let mock: MockMusicPlayer
    private let tapsAllowed = Locked(true)

    package init(_ mock: MockMusicPlayer) {
        self.mock = mock
    }

    package nonisolated var bundleID: String { mock.bundleID }
    package nonisolated var name: String { mock.name }
    package nonisolated var stateReportDelay: TimeInterval { mock.stateReportDelay }
    package nonisolated var iconPlaceholder: PlayerIconPlaceholder? { mock.iconPlaceholder }
    package nonisolated var controlPermission: Permission { mock.controlPermission }
    package nonisolated var kind: MusicPlayerKind { mock.kind }
    package nonisolated var installedURL: URL? { mock.installedURL }
    package nonisolated var isUntested: Bool { mock.isUntested }
    package nonisolated var ownWordsRead: Bool? { mock.ownWordsRead }
    package nonisolated var checksItsPresses: Bool { mock.checksItsPresses }
    package nonisolated var volumeCurve: VolumeCurve { mock.volumeCurve }
    package nonisolated var canFade: Bool { mock.canFade }
    package nonisolated var releasesOnQuit: Bool { mock.releasesOnQuit }
    package nonisolated var pausesByMuting: Bool { mock.pausesByMuting }
    package nonisolated var needsAudioLevels: Bool { mock.needsAudioLevels }
    package nonisolated var tapsAreAllowed: Bool { tapsAllowed.value }

    package nonisolated func allowTaps(_ allowed: Bool) { tapsAllowed.value = allowed }

    /// Runs inside every check before muting, so a test can hold one there
    /// while it changes something.
    private var beforeMute: (@Sendable () async -> Void)?
    package func setBeforeMute(_ hook: (@Sendable () async -> Void)?) { beforeMute = hook }

    package func muteIfPlayingAnyway() async -> Bool {
        if let beforeMute { await beforeMute() }
        return await mock.muteIfPlayingAnyway()
    }
    /// Runs as its pause is forgotten (`forgetPause`), before its mock is told.
    private var whileForgetting: (@Sendable () async -> Void)?
    package func setWhileForgetting(_ hook: (@Sendable () async -> Void)?) { whileForgetting = hook }
    package func forgetPause() async {
        if let whileForgetting { await whileForgetting() }
        await mock.forgetPause()
    }
    /// Whether its pause is a mute of its own now (`isMutedForPause`).
    package var mutedForPause = false
    package func setMutedForPause(_ muted: Bool) { mutedForPause = muted }
    /// Runs as it's asked whether its pause is its own mute, before it answers.
    private var beforeMutedForPause: (@Sendable () async -> Void)?
    package func setBeforeMutedForPause(_ hook: (@Sendable () async -> Void)?) { beforeMutedForPause = hook }
    package func isMutedForPause() async -> Bool {
        if let beforeMutedForPause { await beforeMutedForPause() }
        return mutedForPause
    }
    /// How many times a mute was lifted for good (`releaseMute`).
    package private(set) var releasedMutes = 0
    package func releaseMute() async {
        releasedMutes += 1
        if let whileReleasing {
            self.whileReleasing = nil
            await whileReleasing()
        }
    }
    /// Runs once, as the next mute is released.
    private var whileReleasing: (@Sendable () async -> Void)?
    package func setWhileReleasing(_ hook: (@Sendable () async -> Void)?) { whileReleasing = hook }
    package func verifyControlAccess() async throws { try await mock.verifyControlAccess() }
    package func playerState() async -> PlayerState { await mock.playerState() }
    package func pause() async throws { try await mock.pause() }
    package func play() async throws { try await mock.play() }
    package func statesItself() async -> Bool { await mock.statesItself() }
    package func pauseQuietly() async throws { try await mock.pauseQuietly() }
    package func pauseUncovered() async throws { try await mock.pauseUncovered() }
    package func release() async { await mock.release() }
    // Through the protocol: called on the mock itself from here, Swift
    // picks the protocol's `async` defaults over its own plain ones.
    package func needsReopen() async -> Bool { await (mock as any MusicPlayer).needsReopen() }
    package func reopen() async -> Bool { await (mock as any MusicPlayer).reopen() }
    package func volume() async -> Int? { await mock.volume() }
    package func setVolume(_ volume: Int) async throws { try await mock.setVolume(volume) }

    /// Its inner mock's observer, so `userSets` on the mock reaches it too.
    @MainActor
    package func makeStateObserver(onChange: @escaping @MainActor (PlayerState) -> Void) -> any PlayerStateObserving {
        mock.makeStateObserver(onChange: onChange)
    }
}
