import Foundation
import AutoHushKit
import ScriptablePlayers
import WebAppPlayers

/// What a check found for an app that isn't a supported player: the ways to
/// pause and play it (kept, the one the user chose, and the others that
/// worked as its backups), and what reads its state. Kept (`PlayerSetupStore`), so the app is offered as a player from
/// then on (the user, 2026-10-15: apps are added through Player Check).
package struct PlayerSetup: Codable, Equatable, Sendable {
    /// A way to pause and play it, as the check tried them.
    package enum Way: Codable, Equatable, Sendable {
        /// Its AppleScript commands (`ScriptedAppPlayer`).
        case script(ScriptSetup)
        /// Its playback menu's first item (`MenuPlayer`), found as AutoHush
        /// finds any; `menuName` for the log.
        case menu(menuName: String)
        /// Its page's Play/Pause (`SafariWebAppPlayer` with `PageAccess`); the
        /// button the check learned is kept as a web app's is.
        case page(PageAccess)
        /// Its row in the menu bar's Now Playing panel; the row it changed
        /// with last.
        case panel(rememberedRow: String?)
        /// Muting it while other apps play, never pausing it: chosen in Add
        /// an App when no way worked (the user, 2026-10-15). It keeps playing,
        /// silent, and is heard again when they stop.
        case mute

        /// Which of the check's ways it is; none for muting.
        package var kind: CheckResult.WayKind? {
            switch self {
            case .script: .script
            case .menu: .menu
            case .page: .page
            case .panel: .panel
            case .mute: nil
            }
        }
    }

    package var bundleID: String
    package var name: String
    /// Where the app was when it was checked.
    var appURL: URL
    /// The surest first, the panel, if any, last: in a check's result, the
    /// ways that worked; kept, only the one the user chose at Use (an older
    /// setup may hold several, tried in that order).
    package var ways: [Way]
    /// Kept, the other ways that worked, in the check's order (the panel
    /// last), as backups of the one chosen (the user, 2026-11-04); not yet
    /// pressed. Empty in a check's result, where `ways` holds them all, and
    /// in a setup kept before.
    package var backups: [Way]
    /// Kept, how each of its ways and backups did in the check, in each
    /// window state (`CheckResult.WayResult.states`), so the way pressed can
    /// follow the window's state. Empty in a check's result, which holds
    /// them itself, and in a setup kept before 2026-11-04 (Check Again adds
    /// them).
    package var wayResults: [CheckResult.WayResult]
    /// Both switches and the main control's choice together, kept as keys
    /// of the setup's own, as before they were held together (`encode(to:)`).
    package var switches: BackupSwitches
    /// Whether its backups are used when the chosen way can't pause or play
    /// it (on unless the user turns it off; the user, 2026-11-04).
    package var usesBackups: Bool {
        get { switches.usesBackups }
        set { switches.usesBackups = newValue }
    }
    /// Whether, with its backups on, the Now Playing panel may be pressed
    /// while the app is muted in place of a pause, which no other way
    /// shows on screen (the user, 2026-11-04; off unless the user turns it
    /// on, from 2026-11-06).
    package var panelWhileMuted: Bool {
        get { switches.panelWhileMuted }
        set { switches.panelWhileMuted = newValue }
    }
    /// The control chosen as its main one in Settings; `nil` for the way
    /// chosen at Use (`ways`) (the user, 2026-11-05).
    package var mainControl: MainControl? {
        get { switches.mainControl }
        set { switches.mainControl = newValue }
    }
    /// The notification that announced its pauses and plays in the check.
    var stateNotification: String?
    /// An Electron app that takes presses while covered or on another desktop
    /// only when opened with `--disable-backgrounding-occluded-windows`: the
    /// user is asked before AutoHush reopens it so (2026-10-15).
    var needsLaunchOption: Bool
    /// Its Now Playing row shows a state it doesn't follow (Qobuz's always
    /// shows paused, 2026-10-16), as its check found: when its sound says
    /// otherwise, the row is pressed as a toggle (`PanelWay`), so only its
    /// sound tells, and AntiDot mode, which hears none, can't control it.
    package var panelRowIsStale: Bool?
    /// Where its song shows besides its windows' titles, as its check found
    /// it, which tells its Now Playing row (`PanelWay`); `nil` without the
    /// panel, or with nothing more than its titles.
    var panelClues: PanelClues?

    package init(bundleID: String, name: String, appURL: URL, ways: [Way], backups: [Way] = [],
                 wayResults: [CheckResult.WayResult] = [], usesBackups: Bool = BackupSwitches().usesBackups,
                 panelWhileMuted: Bool = BackupSwitches().panelWhileMuted,
                 stateNotification: String? = nil, needsLaunchOption: Bool = false, panelRowIsStale: Bool? = nil,
                 panelClues: PanelClues? = nil) {
        self.bundleID = bundleID
        self.name = name
        self.appURL = appURL
        self.ways = ways.sorted { ($0.isPanel ? 1 : 0) < ($1.isPanel ? 1 : 0) }
        self.backups = backups.sorted { ($0.isPanel ? 1 : 0) < ($1.isPanel ? 1 : 0) }
        self.wayResults = wayResults
        self.switches = BackupSwitches(usesBackups: usesBackups, panelWhileMuted: panelWhileMuted)
        self.stateNotification = stateNotification
        self.needsLaunchOption = needsLaunchOption
        self.panelRowIsStale = panelRowIsStale
        self.panelClues = panelClues
    }

    private enum CodingKeys: String, CodingKey {
        case bundleID, name, appURL, ways, backups, wayResults, usesBackups, panelWhileMuted, mainControl, stateNotification,
             needsLaunchOption, panelRowIsStale, panelClues
    }

    /// A setup kept before 2026-11-04 reads with no backups, no window-state
    /// results and the switches' defaults (`BackupSwitches()`: its backups on
    /// and the panel while muted off); the rest reads as it always has. Its
    /// backups and results that can't be read (a way or a window state of a
    /// later AutoHush, after going back to this one) read as none, so the
    /// app isn't lost for them: it's still pressed by its ways.
    package init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        bundleID = try values.decode(String.self, forKey: .bundleID)
        name = try values.decode(String.self, forKey: .name)
        appURL = try values.decode(URL.self, forKey: .appURL)
        ways = try values.decode([Way].self, forKey: .ways)
        backups = (try? values.decodeIfPresent([Way].self, forKey: .backups)) ?? []
        wayResults = (try? values.decodeIfPresent([CheckResult.WayResult].self, forKey: .wayResults)) ?? []
        let defaults = BackupSwitches()
        switches = BackupSwitches(
            usesBackups: try values.decodeIfPresent(Bool.self, forKey: .usesBackups) ?? defaults.usesBackups,
            panelWhileMuted: try values.decodeIfPresent(Bool.self, forKey: .panelWhileMuted) ?? defaults.panelWhileMuted,
            mainControl: try values.decodeIfPresent(String.self, forKey: .mainControl).map(MainControl.init(rawValue:)))
        stateNotification = try values.decodeIfPresent(String.self, forKey: .stateNotification)
        needsLaunchOption = try values.decode(Bool.self, forKey: .needsLaunchOption)
        panelRowIsStale = try values.decodeIfPresent(Bool.self, forKey: .panelRowIsStale)
        panelClues = try values.decodeIfPresent(PanelClues.self, forKey: .panelClues)
    }

    /// Written as it always was, the switches as keys of their own (an
    /// earlier AutoHush, gone back to, reads them so).
    package func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(bundleID, forKey: .bundleID)
        try values.encode(name, forKey: .name)
        try values.encode(appURL, forKey: .appURL)
        try values.encode(ways, forKey: .ways)
        try values.encode(backups, forKey: .backups)
        try values.encode(wayResults, forKey: .wayResults)
        try values.encode(switches.usesBackups, forKey: .usesBackups)
        try values.encode(switches.panelWhileMuted, forKey: .panelWhileMuted)
        try values.encodeIfPresent(switches.mainControl?.rawValue, forKey: .mainControl)
        try values.encodeIfPresent(stateNotification, forKey: .stateNotification)
        try values.encode(needsLaunchOption, forKey: .needsLaunchOption)
        try values.encodeIfPresent(panelRowIsStale, forKey: .panelRowIsStale)
        try values.encodeIfPresent(panelClues, forKey: .panelClues)
    }
}

extension PlayerSetup {
    /// The option an Electron app is opened with so its page takes presses
    /// while its window is covered or on another desktop.
    package static let launchOption = "--disable-backgrounding-occluded-windows"
}

extension PlayerSetup.Way {
    package var isPanel: Bool { if case .panel = self { true } else { false } }
}
