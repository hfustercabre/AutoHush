import Foundation
import AutoHushKit
import CheckedPlayers

/// A player's controls (the user, 2026-11-05: B1, "Backup controls",
/// Details… in Settings; F4 + F5, its main control chosen in Fine-Tuning):
/// Settings → Fine-Tuning's card and Media Player's row to it, Add an App's
/// last step, the Details sheet and Diagnostics.
enum BackupText {
    static var uses: String {
        String(localized: "Use backup controls",
               table: "Settings", comment: "Switch in Settings → Fine-Tuning (the player's card) and Add an App's last step, and a row in Settings → Diagnostics: when the player's main control fails, AutoHush tries its other ways to pause and play it (its menu, its page, the keyboard's Play/Pause key, the menu bar's Now Playing panel)")
    }
    static var usesSubtitle: String {
        String(localized: "Tries another one when one fails",
               table: "Settings", comment: "Under the switch “Use backup controls”: AutoHush tries another of the player's controls when one fails to pause or play it")
    }
    static var panelWhileMuted: String {
        String(localized: "Use the Now Playing panel while muted",
               table: "Settings", comment: "Switch under “Use backup controls”, and a row in Settings → Diagnostics: while AutoHush mutes the player because it didn't pause, it may also press its row in the menu bar's Now Playing panel, once")
    }
    static var panelSubtitle: String {
        String(localized: "Opens on screen for a moment",
               table: "Settings", comment: "Under the switch “Use the Now Playing panel while muted”: the Now Playing panel shows on screen briefly when it's pressed")
    }
    static var off: String {
        String(localized: "Use backup controls is off",
               table: "Settings", comment: "Settings → Fine-Tuning, the player's card: note under the dimmed “Use the Now Playing panel while muted” while the switch above it is off")
    }
    static func checkAgain(_ app: String) -> String {
        String(localized: "Check \(app) again to use backup controls.",
               table: "Settings", comment: "Settings → Fine-Tuning, the player's card: note for an app added with Add an App before backup controls were kept; a check gives it some. %@ is the app's name")
    }
    static var details: String {
        String(localized: "Details…",
               table: "Settings", comment: "Button in Settings → Fine-Tuning, the player's card: opens the list of the player's main control and backup controls, and how each works")
    }
    static var mainControl: String {
        String(localized: "Main Control",
               table: "Settings", comment: "Heading in the controls' Details sheet: the way AutoHush pauses and plays the player first")
    }
    static var backupControls: String {
        String(localized: "Backup Controls",
               table: "Settings", comment: "Heading in the controls' Details sheet: the player's other ways to pause and play it, tried when the main one fails")
    }
    static var key: String {
        String(localized: "The Play/Pause key",
               table: "Settings", comment: "A backup control: the keyboard's Play/Pause key (the controls' Details sheet, Settings → Diagnostics under “Controlled by”)")
    }
    static func keyNote(_ app: String) -> String {
        String(localized: "Only while \(app) is Now Playing",
               table: "Settings", comment: "The controls' Details sheet, under “The Play/Pause key”: AutoHush presses it only while macOS counts the player as Now Playing. %@ is the player's name")
    }

    // MARK: - Settings → Fine-Tuning's card, and Media Player's row to it

    /// The card's first row: a pop-up of the controls that can be its main
    /// one, or its one control, read only.
    static var mainControlRow: String {
        String(localized: "Main control",
               table: "Settings", comment: "Settings → Fine-Tuning, the player's card: title of its first row, beside a pop-up of the controls AutoHush can pause and play the player by first (or beside its only one)")
    }
    /// An item of the pop-up: a control, with how its check found it in
    /// words (VO7b, the a11y audit's VO7, the user's pick, 2026-11-06: the
    /// item's mark alone said it, which VoiceOver doesn't read).
    static func found(_ control: String, _ result: String) -> String {
        // A key of its own: "%@ (%@)" also serves Diagnostics' texts, which a
        // language may word apart (the 2026-11-06 full check's B-9).
        String(localized: "fineTuning.controlFound", defaultValue: "\(control) (\(result))",
               table: "Settings", comment: "Settings → Fine-Tuning, the player's card: an item of the “Main control” pop-up, a control and how the check found it. %1$@ is the control (AppleScript, Its playback menu…), %2$@ is “works”, “works in some states”, “didn’t work” or “not tried”")
    }
    /// The same for the control AutoHush recommends.
    static func recommended(_ control: String, _ result: String) -> String {
        String(localized: "\(control) (Recommended, \(result))",
               table: "Settings", comment: "Settings → Fine-Tuning, the player's card: an item of the “Main control” pop-up, the control AutoHush recommends (the player's own, or the one chosen in Add an App) and how the check found it. %1$@ is the control (AppleScript, Its playback menu…), %2$@ is “works”, “works in some states”, “didn’t work” or “not tried”")
    }
    /// How a check found a control, in the pop-up's items (VO7b).
    static func result(_ mark: CheckResult.Mark) -> String {
        switch mark {
        case .works: works
        case .some: worksInSomeStates
        case .none, .notThere: didNotWork
        case .notTried, .notChecked, .noWindow, .noAutomation, .noAccessibility, .menuBarHidden, .toggleOnly: notTried
        }
    }
    static var works: String {
        String(localized: "works",
               table: "Settings", comment: "Settings → Fine-Tuning, the player's card, in brackets after a control in the “Main control” pop-up (“AppleScript (Recommended, works)”): the check found it pauses and plays the player in every window state. Lowercase, as a part of a list")
    }
    static var worksInSomeStates: String {
        String(localized: "works in some states",
               table: "Settings", comment: "Settings → Fine-Tuning, the player's card, in brackets after a control in the “Main control” pop-up (“Its page’s Play/Pause (works in some states)”): the check found it pauses and plays the player in some window states only (not with its window minimized or hidden, say). Lowercase, as a part of a list")
    }
    static var didNotWork: String {
        String(localized: "didn’t work",
               table: "Settings", comment: "Settings → Fine-Tuning, the player's card, in brackets after a control in the “Main control” pop-up: the check tried it and it didn't pause and play the player. Lowercase, as a part of a list")
    }
    static var notTried: String {
        String(localized: "not tried",
               table: "Settings", comment: "Settings → Fine-Tuning, the player's card, in brackets after a control in the “Main control” pop-up: no check tried it (a built-in player's own control, or one kept from before checks tried it). Lowercase, as a part of a list")
    }
    /// An item of the pop-up, dimmed: a control that can be the main one
    /// once AutoHush has learned it (a built-in player's page, 2026-11-05).
    static func notLearnedYet(_ control: String) -> String {
        String(localized: "\(control) (not learned yet)",
               table: "Settings", comment: "Settings → Fine-Tuning, the player's card: a dimmed item of the “Main control” pop-up, a control that can't be chosen until AutoHush has learned its Play/Pause button (it learns it the first time it pauses the player another way). %@ is the control (Its page’s Play/Pause)")
    }
    /// A pop-up item's title: the control's name and, in brackets, how its
    /// check found it ("AppleScript (Recommended, works)", "Its playback
    /// menu (works)"), so VoiceOver reads what its mark shows (VO7b, the
    /// a11y audit's VO7, the user's pick, 2026-11-06: a menu item's image
    /// isn't read, its description neither); one not learned yet, "… (not
    /// learned yet)".
    static func item(_ control: PlayerControls.Control, recommended: Bool, notYet: Bool) -> String {
        let name = WayText.control(control.kind)
        if notYet { return notLearnedYet(name) }
        let outcome = result(control.found?.mark ?? .notTried)
        return recommended ? Self.recommended(name, outcome) : found(name, outcome)
    }
    /// Media Player's row to the card: the word of a web app's Controls row.
    static var controls: String { LearnControlsText.controlsTitle }
    static var backupsOn: String {
        String(localized: "backups on",
               table: "Settings", comment: "Settings → Media Player, the “Controls” row's value after the main control's name (“AppleScript · backups on”): the switch “Use backup controls” is on. Lowercase, as a part of a list")
    }
    static var backupsOff: String {
        String(localized: "backups off",
               table: "Settings", comment: "Settings → Media Player, the “Controls” row's value after the main control's name (“AppleScript · backups off”): the switch “Use backup controls” is off. Lowercase, as a part of a list")
    }
    /// The menu, under its "Allow … Access…" row while backups stand in:
    /// also how else that ends, another main control (W-4, the release
    /// review, 2026-11-07).
    static var standingIn: String {
        let page = SettingsPage.fineTuning.title
        return String(localized: "Its backup controls are used until then, or until you choose another main control in \(page).",
                      table: "Settings", comment: "The menu, under “Allow <player> Automation Access…” (or Accessibility): the player's own way to be controlled isn't allowed, so AutoHush pauses and plays it by its other ways (backup controls) until it's allowed, or until the user picks another “Main control” (the pop-up in Settings → Fine-Tuning's player card). %@ is that Settings page, “Fine-Tuning”")
    }
    static var panelOn: String {
        String(localized: "panel while muted on",
               table: "Settings", comment: "Settings → Media Player, the “Controls” row's value, last (“AppleScript · backups on · panel while muted on”): the switch “Use the Now Playing panel while muted” is on. Lowercase, as a part of a list")
    }
    static var panelOff: String {
        String(localized: "panel while muted off",
               table: "Settings", comment: "Settings → Media Player, the “Controls” row's value, last (“AppleScript · backups on · panel while muted off”): the switch “Use the Now Playing panel while muted” is off. Lowercase, as a part of a list")
    }

    /// Media Player's Controls row's value (F5, the user's pick,
    /// 2026-11-05): the main control's name, whether the backups are used,
    /// and the panel's switch while it shows and counts, as the card shows
    /// them ("AppleScript · backups on · panel while muted on"): an app to
    /// check again, or a web app not learned yet, with its switch off.
    static func summary(_ controls: PlayerControls) -> String {
        let shown = !controls.needsCheckAgain && !controls.notLearned
        let usesBackups = shown && controls.switches.usesBackups
        var parts = [WayText.control(controls.main.kind), usesBackups ? backupsOn : backupsOff]
        if usesBackups, controls.hasPanelBackup { parts.append(controls.switches.panelWhileMuted ? panelOn : panelOff) }
        return parts.joined(separator: " · ")
    }

    // MARK: - Diagnostics, under “Controlled by”

    static func backup(_ control: String) -> String {
        String(localized: "\(control) (backup)",
               table: "Settings", comment: "Settings → Diagnostics, under “Controlled by”: one of the player's backup controls. %@ is the control (Its playback menu…)")
    }
    static func marked(_ control: String, _ mark: String) -> String {
        String(localized: "diagnostics.controlMarked", defaultValue: "\(control) (\(mark))",
               table: "Settings", comment: "Settings → Diagnostics, under “Controlled by”: the player's main control, and when it was last used. %1$@ is the control (AppleScript…), %2$@ is “paused last”, “played last” or “paused and played last”")
    }
    static func backupMarked(_ control: String, _ mark: String) -> String {
        String(localized: "\(control) (backup, \(mark))",
               table: "Settings", comment: "Settings → Diagnostics, under “Controlled by”: a backup control, and when it was last used. %1$@ is the control (Its playback menu…), %2$@ is “paused last”, “played last” or “paused and played last”")
    }
    static var pausedLast: String {
        String(localized: "paused last",
               table: "Settings", comment: "Settings → Diagnostics, under “Controlled by”, in brackets after a control: it paused the player last")
    }
    static var playedLast: String {
        String(localized: "played last",
               table: "Settings", comment: "Settings → Diagnostics, under “Controlled by”, in brackets after a control: it played the player last")
    }
    static var pausedAndPlayedLast: String {
        String(localized: "paused and played last",
               table: "Settings", comment: "Settings → Diagnostics, under “Controlled by”, in brackets after a control: it paused and played the player last")
    }
}
