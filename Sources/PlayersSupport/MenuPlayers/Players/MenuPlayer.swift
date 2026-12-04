import AppKit
import Foundation
import os
import AutoHushKit

/// Controls an app that can't be scripted through its playback menu (see
/// `PlaybackMenu`), which needs the Accessibility permission. Its state is
/// the menu item's title, told apart with the app's own words
/// (`PlayPauseWords`).
///
/// It never presses the item blindly: pausing presses it only while the app
/// plays, playing only while it's paused. Its volume can't be read, so it
/// pauses and plays without fading.
package actor MenuPlayer: FadelessMusicPlayer, PolledMusicPlayer {
    nonisolated let profile: MenuPlayerProfile

    package nonisolated var bundleID: String { profile.bundleID }
    package nonisolated var name: String { profile.name }
    package nonisolated var iconPlaceholder: PlayerIconPlaceholder? { profile.iconPlaceholder }
    /// It's controlled through its menu, which needs Accessibility.
    package nonisolated var controlPermission: Permission { .accessibility(player: name) }
    /// Whether its words for Play and Pause could be read from its app (read
    /// once per copy and version), as last read; `nil` before the first read.
    /// Diagnostics asks on the main thread, so they're read again on its
    /// queue, never there: the first read of a copy can take a while (an
    /// app.asar of tens of MB). Only the first ask queues a read, also while
    /// that read still runs (P4, the review of 2026-10-31): each reading of
    /// its state reads them again (K7), so the queue its presses wait on
    /// gets no job per Diagnostics refresh.
    package nonisolated var ownWordsRead: Bool? {
        let last = wordsRead.withLock { $0 }
        if last == nil, firstReadQueued.withLock({ queued in defer { queued = true }; return !queued }) {
            queue.async { _ = self.readWords() }
        }
        return last
    }

    private let menu: any PlaybackMenu
    private let processIdentifier: @Sendable () -> pid_t?
    private nonisolated let words: @Sendable () -> PlayPauseWords?
    /// Whether the last read of its words found them (`ownWordsRead`).
    private nonisolated let wordsRead = OSAllocatedUnfairLock<Bool?>(initialState: nil)
    /// Whether `ownWordsRead` queued its one read.
    private nonisolated let firstReadQueued = OSAllocatedUnfairLock(initialState: false)
    /// macOS's request for Accessibility is shown once per launch, not at
    /// every check.
    private var hasAskedForAccess = false
    private let logger = AutoHushLogger(category: "MenuPlayer")
    /// Accessibility calls block: they run here, one at a time.
    private nonisolated let queue: DispatchQueue

    package init(
        profile: MenuPlayerProfile,
        menu: any PlaybackMenu = AccessibilityPlaybackMenu(),
        processIdentifier: (@Sendable () -> pid_t?)? = nil,
        words: (@Sendable () -> PlayPauseWords?)? = nil
    ) {
        self.profile = profile
        self.menu = menu
        // Only a running app is ever controlled, so AutoHush never launches it.
        self.processIdentifier = processIdentifier ?? { [bundleID = profile.bundleID] in
            NSRunningApplication.running(bundleID)?.processIdentifier
        }
        self.words = words ?? { [bundleID = profile.bundleID, read = profile.readWords] in
            PlayPauseWords.installed(bundleID: bundleID, read: read)
        }
        queue = DispatchQueue(label: "AutoHush.\(profile.name)", qos: .userInitiated)
    }

    package func verifyControlAccess() async throws {
        guard let pid = processIdentifier() else { throw MusicPlayerError.playerNotRunning }
        let prompt = !hasAskedForAccess
        hasAskedForAccess = true
        let menu = menu
        guard await queue.run({ menu.isTrusted(prompt: prompt) }) else { throw MusicPlayerError.accessibilityPermissionDenied }
        guard await queue.run({ menu.toggle(pid: pid) }) != nil else {
            logger.error("\(self.name, privacy: .public)’s \(self.profile.menuName, privacy: .public) menu wasn’t found")
            throw MusicPlayerError.playerCommandFailed(.menuItemNotFound)
        }
    }

    package func playerState() async -> PlayerState {
        guard let pid = processIdentifier() else { return .notRunning }
        let menu = menu
        guard await queue.run({ menu.isTrusted(prompt: false) }) else { return .unknown }
        // Its words first: the menu reads a remembered item again only while
        // its title is one of them; without them, any title.
        let (words, toggle) = await queue.run { () -> (PlayPauseWords?, MenuToggle?) in
            let words = self.readWords()
            return (words, menu.toggle(pid: pid) { title in words?.contains(title) ?? true })
        }
        guard let toggle else { return .unknown }
        guard let enabled = toggle.isEnabled else { return .unknown } // unreadable: says nothing
        guard enabled else { return .stopped } // nothing to play
        guard let words else { return .unknown }
        return Self.state(of: toggle, words: words)
    }

    /// Its words, read on its queue, and whether they were found kept for
    /// `ownWordsRead`.
    private nonisolated func readWords() -> PlayPauseWords? {
        let found = words()
        wordsRead.withLock { $0 = found != nil }
        return found
    }

    package func pause() async throws {
        try await press(from: .playing)
    }

    package func play() async throws {
        try await press(from: .paused)
    }

    /// What the Play/Pause item says: "Pause" while the app plays, "Play"
    /// while it's paused. A title in both lists, or neither, says nothing.
    package static func state(of toggle: MenuToggle, words: PlayPauseWords) -> PlayerState {
        state(ofTitle: toggle.title, words: words)
    }

    /// What an item titled `title` says (`state(of:words:)`), exactly, case
    /// and all: Player Check judges a menu by this too.
    package static func state(ofTitle title: String, words: PlayPauseWords) -> PlayerState {
        switch (words.pause.contains(title), words.play.contains(title)) {
        case (true, false): .playing
        case (false, true): .paused
        default: .unknown
        }
    }

    /// Presses Play/Pause if the app is in `state`; does nothing if it's
    /// already in the other one.
    private func press(from state: PlayerState) async throws {
        guard try await playerState().needsToggle(from: state) else { return }
        guard let pid = processIdentifier() else { throw MusicPlayerError.playerNotRunning }
        let menu = menu
        guard await queue.run({ menu.pressToggle(pid: pid) }) else {
            logger.error("Pressing \(self.name, privacy: .public)’s Play/Pause failed")
            throw MusicPlayerError.playerCommandFailed(.pressFailed)
        }
    }
}
