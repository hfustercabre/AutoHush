import Foundation
import AutoHushKit
import CheckedPlayers

/// What the menu's card and the menu bar icon show of the status: their
/// lines, titles and status line.
extension AppStatus {
    var isReady: Bool { health == .ready }

    /// The health's look until ready, the playback state's once ready.
    private var presentation: StatePresentation {
        health.presentation ?? (playerNeedsReopen ? .needingAttention(Self.needsReopenLine(playerName))
            : showsResumeFailure ? .needingAttention(Self.resumeFailedLine(playerName))
            : controlsNotLearned ? .needingAttention(Self.controlsNotLearnedLine)
            : mutesNow && playback == .pausedByMonitor ? .muted(playing: pausingSources.map(\.name), microphone: onlyMicrophone,
                                                                onlyMutes: playerMutes)
            : playerHeldForCheck && playback == .pausedByMonitor ? .heldForCheck
            : playback.presentation(playing: pausingSources.map(\.name), microphone: onlyMicrophone))
    }

    /// The one app that pauses the music counts only for its microphone.
    private var onlyMicrophone: Bool {
        pausingSources.count == 1 && pausingSources[0].isMicrophoneOnly
    }

    /// The card offers Unmute: the player is muted for other apps (one that
    /// can only be muted, or one muted in place of its pause: the user,
    /// 2026-10-25).
    var offersUnmute: Bool { isReady && mutesNow && playback == .pausedByMonitor }

    /// The player card's fixes, decided here once for the menu's card and
    /// Settings' (D-2).
    var cardFixes: PlayerCardFixes {
        PlayerCardFixes(reopen: isReady && playerNeedsReopen, unmute: offersUnmute, retryResume: showsResumeFailure,
                        learnControls: controlsNotLearned)
    }

    /// The status line once a resume was given up.
    static func resumeFailedLine(_ player: String) -> String {
        String(localized: "Couldn’t resume — \(player) didn’t answer",
               table: "Menu", comment: "Status line at the top of the menu (orange, with an info button and Try Again under it) and on Settings → General's player card: AutoHush tried to resume the media player once the other apps stopped, and it didn't answer (or its play failed); %@ is the player")
    }

    /// The status line while the chosen player's controls aren't learned
    /// (`controlsNotLearned`).
    static var controlsNotLearnedLine: String {
        String(localized: "Controls not learned",
               table: "Menu", comment: "Status line at the top of the menu (orange, with “Learn Controls…” under it) and on Settings → General's player card: AutoHush hasn't learned the chosen web app's controls (its Play/Pause button), so it can't pause it; the line goes under the web app's name")
    }

    /// The status line while the player needs reopening.
    static func needsReopenLine(_ player: String) -> String {
        String(localized: "\(player) needs reopening",
               table: "Menu", comment: "Status line: the media player (an app added through a check) was opened without an option it needs, so AutoHush can pause it only while its window can be seen; a button under it reopens it; %@ is the player")
    }

    /// The chip under `needsReopenLine` in the menu's card and on Settings →
    /// General's player card: the line names the player, so it doesn't.
    static var reopenPlayerTitle: String {
        String(localized: "Reopen",
               table: "Menu", comment: "Button in the menu's card and on Settings → General's player card, under the status line that says the media player needs reopening (“Jukebox needs reopening”): quits it (an app added with Add an App) and opens it again with the option it needs")
    }

    /// The chip under the status line in the menu's card and on Settings →
    /// General's player card while the player is muted (`offersUnmute`).
    static var unmuteTitle: String {
        String(localized: "Unmute",
               table: "Menu", comment: "Button in the menu's card and on Settings → General's player card, under the status line, while the media player (one that can only be muted) is muted for another app: it's heard again until the other apps stop")
    }

    /// The card's title at the top of the menu: the chosen player, or
    /// AutoHush while none is chosen.
    var cardTitle: String { chosenPlayer?.name ?? "AutoHush" }

    /// Whether something keeps AutoHush from working: the status line says
    /// what, and the card shows it.
    var needsAttention: Bool {
        switch health {
        case .starting, .playerClosed:                           return false
        case .ready:                                             return playerNeedsReopen || (playback == .pauseFailed && autoPause == .on)
                                                                    || showsResumeFailure || controlsNotLearned
        case .needsPlayer, .degraded, .retrying, .needsPermission, .failed: return true
        }
    }

    var icon: MenuBarIcon { presentation.icon }
    /// The icon shows the update badge while an update waits: from when it's
    /// found until it's installed, as long as the menu offers it.
    var iconShowsUpdate: Bool { updateOffer != nil }
    /// While Auto-Pause is off, the icon is dimmed: VoiceOver says so
    /// ("AutoHush: Auto-Pause is off"), the player closed too. The
    /// update badge adds that an update is available.
    var iconAccessibilityLabel: String {
        // Ready, the status line (Auto-Pause's, unless a reopen or a given-up
        // resume says more); the player closed, Auto-Pause's line.
        let label = dimsIcon ? StatePresentation.iconLabel(isReady ? statusLine : autoPauseLine ?? statusLine) : presentation.label
        guard iconShowsUpdate else { return label }
        return Self.withUpdate(label)
    }

    /// `label` with "update available" after it, for VoiceOver: the menu bar
    /// icon's and the menu's Updates button while an update waits.
    static func withUpdate(_ label: String) -> String {
        String(localized: "\(label), update available",
               table: "Menu", comment: "VoiceOver label of the menu bar icon, and of the menu's Updates button, while an update waits; %@ is its usual label, e.g. “AutoHush: Jukebox isn’t running” or “Updates”")
    }

    /// The menu bar icon is dimmed, and slashed, while auto-pause is off and
    /// the player is ready, whatever it needs then (its attention glyph
    /// dimmed too: a player to reopen, a given-up resume; K2-3, the full
    /// check, 2026-11-27), or closed (K2-4 of 11-11, the user, 2026-11-17),
    /// so it shows at a glance. Any other state (starting, a permission or
    /// a player missing, a failure) keeps it solid.
    var dimsIcon: Bool { autoPause != .on && (isReady || playerIsClosed) }

    /// The line under the card's title: what's happening. Needing reopening
    /// and a given-up resume say so whatever Auto-Pause is: Reopen and Try
    /// Again stay under the line. A mute kept while Auto-Pause is off or
    /// snoozed says so, over Unmute (N-2 of 1.4.8's review, the user's M1).
    var statusLine: String {
        guard isReady, !playerNeedsReopen, !showsResumeFailure else { return presentation.line }
        if cardFixes.unmute, let muted = mutedAutoPauseLine { return muted }
        return autoPauseLine ?? presentation.line
    }

    private var playerIsClosed: Bool {
        if case .playerClosed = health { true } else { false }
    }

    /// "Muted — Auto-Pause is off" (until when, snoozed), for a player kept
    /// muted then; `nil` while Auto-Pause is on.
    var mutedAutoPauseLine: String? {
        switch autoPause {
        case .off:
            String(localized: "Muted — Auto-Pause is off",
                   table: "Menu", comment: "Status line at the top of the menu and on Settings → General's player card, over Unmute: Auto-Pause is off, and the media player is still muted for another app (one that can only be muted, or one muted in place of a pause)")
        case .snoozed(let until):
            String(localized: "Muted — Auto-Pause is off \(until)",
                   table: "Menu", comment: "Status line at the top of the menu and on Settings → General's player card, over Unmute: Auto-Pause is snoozed, and the media player is still muted for another app (one that can only be muted, or one muted in place of a pause); %@ says until when, e.g. “until 15:30”")
        case .on:
            nil
        }
    }

    /// "Auto-Pause is off" (until when, snoozed); `nil` while it's on.
    var autoPauseLine: String? {
        switch autoPause {
        case .off:
            String(localized: "Auto-Pause is off", table: "Menu", comment: "Status line at the top of the menu")
        case .snoozed(let until):
            String(localized: "Auto-Pause is off \(until)",
                   table: "Menu", comment: "Status line at the top of the menu; %@ says until when, e.g. “until 15:30”")
        case .on:
            nil
        }
    }

    /// Why the card's line says so, for a line that surprises (its help tag
    /// and VoiceOver hint, no visible text: U12, the user's pick, 2026-11-02);
    /// none while `statusLine` says something else (Auto-Pause off), but
    /// for a mute it keeps then (`mutedAutoPauseLine`; the user's H1).
    var statusLineHelp: String? {
        if statusLine == mutedAutoPauseLine {
            return String(localized: "It couldn’t be paused, so it stays muted until you unmute it.",
                          table: "Menu", comment: "Help tag and VoiceOver hint of the menu's status line “Muted — Auto-Pause is off”: Auto-Pause is off or snoozed, and the media player (one that can only be muted, or one that refused its pause) is still muted; Unmute is the button under the line")
        }
        guard isReady, autoPause == .on else { return nil }
        return presentation.help
    }

    /// The permission the player needs, said on the card's line with Allow…
    /// (or Reopen AutoHush) under it, never in a row too.
    var missingPermission: Permission? {
        if case .needsPermission(let permission) = health { return permission }
        return nil
    }

    /// A missing permission the user can grant: the card's (`missingPermission`),
    /// or Audio Recording while monitoring runs, a row under Media Player.
    var warning: Permission? {
        if case .needsPermission(let permission) = health { return permission }
        if isReady, detection == .unavailable { return .systemAudioRecording }
        return nil
    }

    /// Whether the warning's menu item reopens AutoHush rather than asking
    /// for the permission: see `awaitsReopenForAudioRecording`.
    var offersReopen: Bool {
        warning == .systemAudioRecording && awaitsReopenForAudioRecording
    }

    /// Whether the menu offers Try Again: only after a failed start that nothing
    /// announces the end of. AutoHush tries again by itself then too, but
    /// waits up to a minute between tries.
    var canRetry: Bool {
        switch health {
        case .retrying, .failed:                                  return true
        case .starting, .ready, .needsPlayer, .degraded, .playerClosed, .needsPermission: return false
        }
    }
}
