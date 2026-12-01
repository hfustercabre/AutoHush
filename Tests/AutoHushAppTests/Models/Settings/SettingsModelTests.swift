import AppKit
import Observation
import Testing
@testable import AutoHushApp
@testable import AutoHushKit
import AutoHushTestSupport
import CheckedPlayers

@Suite("SettingsModel", .waitsTimeLimit)
@MainActor
struct SettingsModelTests {
    /// What Settings asked of AppDelegate and the updates; the user's
    /// settings show their own changes.
    private let log = CallLog()
    let actions: FakeAppActions
    let updates: FakeUpdateCommands

    init() {
        actions = FakeAppActions(log: log)
        updates = FakeUpdateCommands(log: log)
    }

    func makeModel(_ controller: MockLaunchAtLoginController,
                   settings: UserSettings = .inMemory()) -> SettingsModel {
        SettingsModel(settings: settings, updates: updates, actions: actions, launchAtLoginController: controller)
    }

    /// The apps as the app's state has them.
    private func show(_ model: SettingsModel, seen: [AudioSource], ignored: [AudioSource]) {
        model.state.status.seenApps = seen
        model.state.status.ignoredApps = ignored
    }

    @Test("the version shows with its build number for About and Diagnostics, alone without one, and not at all while unknown")
    func fullVersion() {
        let model = makeModel(MockLaunchAtLoginController(isEnabled: false))
        #expect(model.fullVersion == nil && model.fullVersion(build: "19") == nil)
        updates.currentVersion = AppVersion("1.2.3")
        #expect(model.fullVersion(build: "19") == "1.2.3 (19)")
        #expect(model.fullVersion(build: nil) == "1.2.3")
        #expect(model.fullVersion?.hasPrefix("1.2.3") == true) // this copy's build, whichever it is
    }

    @Test("a login item macOS waits to have allowed shows as such, followed when refreshed")
    func loginItemNeedsApproval() {
        let controller = MockLaunchAtLoginController(isEnabled: false)
        let model = makeModel(controller)
        #expect(!model.launchAtLoginNeedsApproval)
        controller.needsApproval = true
        model.refreshLaunchAtLogin()
        #expect(model.launchAtLoginNeedsApproval)
    }

    @Test("keeping the menu bar icon beside the system's icons moves it there at once; letting it go doesn't move it")
    func menuBarIconKept() {
        let defaults = MemoryDefaults()
        let model = SettingsModel(settings: .inMemory(), updates: updates, actions: actions,
                                  launchAtLoginController: MockLaunchAtLoginController(isEnabled: false),
                                  menuBarIcon: MenuBarIconPlace(defaults: defaults))
        #expect(!model.keepsMenuBarIconNearSystemIcons)
        model.setKeepsMenuBarIconNearSystemIcons(true)
        #expect(model.keepsMenuBarIconNearSystemIcons && MenuBarIconPlace(defaults: defaults).keepsNearSystemIcons)
        #expect(log.calls == ["moveMenuBarIcon"])
        model.setKeepsMenuBarIconNearSystemIcons(false)
        #expect(!MenuBarIconPlace(defaults: defaults).keepsNearSystemIcons)
        #expect(log.calls == ["moveMenuBarIcon"])
    }

    @Test("General says the menu bar icon is hidden as it's read again (Settings opening), and no longer once it was moved beside the system's icons")
    func menuBarIconHidden() {
        let defaults = MemoryDefaults()
        let model = SettingsModel(settings: .inMemory(), updates: updates, actions: actions,
                                  launchAtLoginController: MockLaunchAtLoginController(isEnabled: false),
                                  menuBarIcon: MenuBarIconPlace(defaults: defaults))
        #expect(!model.menuBarIconHidden)
        actions.menuBarIconIsHidden = true // behind the notch
        #expect(!model.menuBarIconHidden) // not read yet
        model.refreshMenuBarIcon()
        #expect(model.menuBarIconHidden)
        model.setKeepsMenuBarIconNearSystemIcons(true) // moved: it shows
        #expect(!model.menuBarIconHidden)
    }

    @Test("AntiDot mode is the way past Audio Recording; Back returns to the welcome window's players")
    func permissionActions() {
        let model = makeModel(MockLaunchAtLoginController(isEnabled: false))
        model.useAntiDotMode()
        #expect(model.detectionMethod == .playbackSignals)
        #expect(model.settings.state.detection == .playbackSignals)
        model.welcomeAsksPermissions = true
        model.showWelcomePlayers()
        #expect(!model.welcomeAsksPermissions)
    }

    @Test("AntiDot mode keeps its way: turned off and on again, or used past Audio Recording, it's the way chosen last")
    func antiDotKeepsItsWay() {
        let model = makeModel(MockLaunchAtLoginController(isEnabled: false))
        model.setAntiDotMode(true)
        #expect(model.detectionMethod == .playbackSignals) // none chosen yet
        model.setDetectionMethod(.openStreams)
        model.setAntiDotMode(false)
        #expect(model.detectionMethod == .audioLevels)
        model.setAntiDotMode(true)
        #expect(model.detectionMethod == .openStreams)
        model.setAntiDotMode(false)
        model.useAntiDotMode()
        #expect(model.detectionMethod == .openStreams)
    }

    @Test("AntiDot mode can't be turned on while the player can only be muted: its switch is off, saying why")
    func antiDotUnavailable() {
        let model = makeModel(MockLaunchAtLoginController(isEnabled: false))
        var muted = PlayerOption(bundleID: "com.example.muted", name: "Muted", appURL: URL(fileURLWithPath: "/Applications/Muted.app"),
                                 kind: .checkedApp)
        muted.pausesByMuting = true
        muted.needsAudioLevels = true
        model.state.status.playerOptions = [muted]
        #expect(model.antiDotUnavailableFor == nil) // not the player
        model.state.status.chosenPlayerID = muted.bundleID
        #expect(model.antiDotUnavailableFor == "Muted")
        model.setAntiDotMode(true)
        model.useAntiDotMode()
        #expect(!model.isAntiDotMode)
        #expect(AntiDotText.onlyMuted("Muted") == "AutoHush can only mute Muted, and muting needs Audio Recording, which AntiDot mode doesn’t use.")
    }

    @Test("the chosen player's traits come from its option")
    func chosenPlayerTraits() {
        let model = makeModel(MockLaunchAtLoginController(isEnabled: false))
        model.state.status.choosePlayer(named: "Radio")
        #expect(model.antiDotUnavailableFor == nil && model.playerCanFade && !model.state.status.playerMutes)
    }

    @Test("Sound Sources' apps say “Mutes your player” while the chosen player is muted in place of the pause")
    func playerMutesNow() {
        let model = makeModel(MockLaunchAtLoginController(isEnabled: false))
        model.state.status.choosePlayer(named: "Radio")
        model.state.status.playback = .pausedByMonitor
        #expect(!model.playerMutesNow)
        let followed = Locked(0)
        withObservationTracking { _ = model.playerMutesNow } onChange: { followed.increment() }
        model.state.status.playerMutedInstead = true
        #expect(followed.value == 1)
        #expect(model.playerMutesNow)
    }

    @Test("the chosen player checked again to be muted (the same app) has AntiDot mode's switch off at once")
    func chosenPlayerTraitsFollowed() {
        let model = makeModel(MockLaunchAtLoginController(isEnabled: false))
        model.state.status.choosePlayer(named: "Radio")
        let antiDot = Locked(0) // how many times what it follows changed (`withObservationTracking`)
        withObservationTracking { _ = model.antiDotUnavailableFor } onChange: { antiDot.increment() }
        model.state.status.playerOptions[0].needsAudioLevels = true
        #expect(antiDot.value == 1)
        model.state.status.playerOptions[0].pausesByMuting = true
        #expect(model.antiDotUnavailableFor == "Radio")
        #expect(model.state.status.playerMutes && model.state.status.playerNeedsLevels)
    }

    @Test("the chosen player's controls are followed: a switch turned redraws its card at once")
    func chosenControlsFollowed() {
        let model = makeModel(MockLaunchAtLoginController(isEnabled: false))
        model.state.status.choosePlayer(named: "Radio")
        let controls = PlayerControls(main: .init(kind: .menu, result: nil), backups: [.init(kind: .panel, result: nil)],
                                      switches: BackupSwitches())
        model.state.status.chosenControls = controls
        let changes = Locked(0)
        withObservationTracking { _ = model.chosenControls } onChange: { changes.increment() }
        model.state.status.chosenControls = PlayerControls(main: controls.main, backups: controls.backups,
                                                           switches: BackupSwitches(usesBackups: false))
        #expect(changes.value == 1)
        #expect(model.chosenControls?.switches.usesBackups == false && !model.isDefault(.playerControls))
    }

    @Test("choosing the main control keeps the user's choice, none for the recommended one, with the switches as they are; one that isn't a choice, or the main one already, changes nothing")
    func chooseMainControl() {
        let model = makeModel(MockLaunchAtLoginController(isEnabled: false))
        model.state.status.choosePlayer(named: "Radio")
        model.state.status.chosenControls = .choosing(switches: .notDefault) // as they are: kept
        actions.setsBackupSwitches = { [model] switches in
            model.state.status.chosenControls = model.chosenControls?.with(switches)
        }
        #expect(model.chosenControls?.choices.map(\.kind) == [.script, .menu, .page, .panel]) // never the key
        model.chooseMainControl(.page)
        #expect(log.calls.last == "backups off panel on main page")
        #expect(model.chosenControls?.main.kind == .page && model.chosenControls?.mainChanged == true)
        #expect(!model.isDefault(.playerControls))

        model.chooseMainControl(.script) // the recommended one: none kept
        #expect(log.calls.last == "backups off panel on")
        #expect(model.chosenControls?.switches.mainControl == nil && model.chosenControls?.main.kind == .script)

        log.calls = []
        model.chooseMainControl(.script) // already the main one
        model.chooseMainControl(.mediaKey) // never a main control
        #expect(log.calls.isEmpty)
    }

    @Test("a main control kept that can't be one any more counts as the player's own: Restore Defaults has nothing to do")
    func staleMainControlIsDefault() {
        let model = makeModel(MockLaunchAtLoginController(isEnabled: false))
        model.state.status.choosePlayer(named: "Radio")
        // The key kept as its main control: the player presses its own
        // (`WayOrder.mainIndex`), and reports it as its main one.
        model.state.status.chosenControls = .choosing(switches: BackupSwitches(mainControl: "mediaKey"))
        #expect(model.chosenControls?.main.kind == .script && model.isDefault(.playerControls))
    }

    @Test("Restore Defaults leaves the panel's switch alone while the panel is the player's own main control (its switch hidden), and turns it off where the panel is a backup once its own main control is back")
    func restoreLeavesHiddenPanelSwitch() {
        let model = makeModel(MockLaunchAtLoginController(isEnabled: false))
        model.state.status.choosePlayer(named: "Radio")
        // The panel is its own (recommended) main control: "the panel while
        // muted", on from before, doesn't show.
        model.state.status.chosenControls = PlayerControls(main: .init(kind: .panel, result: nil), backups: [.init(kind: .menu, result: nil)],
                                                           switches: BackupSwitches(panelWhileMuted: true))
        #expect(model.isDefault(.playerControls))
        // Another chosen as the main control: back to its own, the panel is
        // the main one again.
        model.state.status.chosenControls = PlayerControls(main: .init(kind: .menu, result: nil), backups: [.init(kind: .panel, result: nil)],
                                                           switches: BackupSwitches(panelWhileMuted: true, mainControl: "menu"),
                                                           recommended: .panel)
        model.restoreDefaults(.playerControls)
        #expect(log.calls.last == "backups on panel on")
        // The panel a backup of its own main control: its switch goes off.
        model.state.status.chosenControls = PlayerControls(main: .init(kind: .page, result: nil), backups: [.init(kind: .panel, result: nil)],
                                                           switches: BackupSwitches(panelWhileMuted: true))
        #expect(!model.isDefault(.playerControls))
    }

    @Test("the chosen player's fades follow its option")
    func chosenPlayerFadesFollowed() {
        let model = makeModel(MockLaunchAtLoginController(isEnabled: false))
        model.state.status.choosePlayer(named: "Radio")
        let fades = Locked(0)
        withObservationTracking { _ = model.playerCanFade } onChange: { fades.increment() }
        model.state.status.playerOptions[0].canFade = false
        #expect(fades.value == 1)
        #expect(!model.playerCanFade)
    }

    @Test("a switch that can't be changed shows off, whatever is saved, and shows the saved value again once it can")
    func unavailableSwitchShowsOff() {
        let model = makeModel(MockLaunchAtLoginController(isEnabled: false))
        model.setTimings(TimingSettings(fadesEnabled: true, levelsMusic: true))
        #expect(SettingsSwitch.fades.isOn(model) && SettingsSwitch.levelsMusic.isOn(model))
        model.state.status.choosePlayer(named: "Jukebox")
        model.state.status.playerOptions[0].canFade = false
        model.setAntiDotMode(true)
        #expect(SettingsSwitch.fades.isUnavailable(model) && !SettingsSwitch.fades.isOn(model))
        #expect(SettingsSwitch.levelsMusic.isUnavailable(model) && !SettingsSwitch.levelsMusic.isOn(model))
        #expect(model.timings.fadesEnabled && model.timings.levelsMusic) // kept
        model.state.status.playerOptions[0].canFade = true
        model.setAntiDotMode(false)
        #expect(SettingsSwitch.fades.isOn(model) && SettingsSwitch.levelsMusic.isOn(model))
    }

    @Test("with Resume playback off, leveling and Stay paused after calls are dimmed, saying why; the latter still shows its own value")
    func resumeOffDimsResumeSettings() {
        let model = makeModel(MockLaunchAtLoginController(isEnabled: false))
        model.setTimings(TimingSettings(resumesPlayback: false, levelsMusic: true, staysPausedAfterCalls: true))
        #expect(SettingsSwitch.levelsMusic.isUnavailable(model) && !SettingsSwitch.levelsMusic.isOn(model))
        #expect(model.levelingUnavailableNote == SettingsSwitch.resumeOffNote)
        #expect(SettingsSwitch.staysPausedAfterCalls.isUnavailable(model) && SettingsSwitch.staysPausedAfterCalls.isOn(model))
        #expect(!SettingsSwitch.resumesPlayback.isOn(model) && !SettingsSwitch.resumesPlayback.isUnavailable(model))
        model.setAntiDotMode(true) // AntiDot mode's reason first
        #expect(model.levelingUnavailableNote == AntiDotText.featureOff)
        model.setAntiDotMode(false)
        SettingsSwitch.resumesPlayback.set(true, in: model)
        #expect(model.timings.resumesPlayback && SettingsSwitch.levelsMusic.isOn(model))
        #expect(!SettingsSwitch.staysPausedAfterCalls.isUnavailable(model))
        #expect(model.levelingUnavailableNote == nil)
    }

    @Test("reflects the login item's state")
    func reflectsLaunchAtLogin() {
        #expect(makeModel(MockLaunchAtLoginController(isEnabled: true)).launchAtLoginEnabled)
        #expect(!makeModel(MockLaunchAtLoginController(isEnabled: false)).launchAtLoginEnabled)
    }

    @Test("turning launch at login on registers the login item")
    func enableLaunchAtLogin() {
        let controller = MockLaunchAtLoginController(isEnabled: false)
        let model = makeModel(controller)
        model.setLaunchAtLogin(true)
        #expect(controller.setEnabledCalls == [true])
        #expect(model.launchAtLoginEnabled)
        #expect(model.launchAtLoginError == nil)
    }

    @Test("a failed change keeps the real state and shows the error inline")
    func failedLaunchAtLogin() {
        let controller = MockLaunchAtLoginController(isEnabled: false)
        controller.setEnabledResult = .failure(StubError.failed)
        let model = makeModel(controller)
        model.setLaunchAtLogin(true)
        #expect(!model.launchAtLoginEnabled)
        #expect(model.launchAtLoginError == "Couldn’t change the login item: stub failed")

        controller.setEnabledResult = .success(())
        model.setLaunchAtLogin(true)
        #expect(model.launchAtLoginError == nil)
    }

    @Test("the error of a failed change goes once the login item is changed elsewhere (System Settings), not before")
    func launchAtLoginErrorClears() {
        let controller = MockLaunchAtLoginController(isEnabled: false)
        controller.setEnabledResult = .failure(StubError.failed)
        let model = makeModel(controller)
        model.setLaunchAtLogin(true)
        model.refreshLaunchAtLogin()
        #expect(model.launchAtLoginError != nil) // nothing changed yet
        controller.isEnabled = true // turned on in System Settings
        model.refreshLaunchAtLogin()
        #expect(model.launchAtLoginEnabled && model.launchAtLoginError == nil)

        // Only approved meanwhile (it was on, waiting for approval): the error goes too.
        controller.needsApproval = true
        model.refreshLaunchAtLogin()
        model.setLaunchAtLogin(true)
        #expect(model.launchAtLoginError != nil)
        controller.needsApproval = false
        model.refreshLaunchAtLogin()
        #expect(model.launchAtLoginError == nil)
    }

    @Test("opening Login Items settings is delegated")
    func openLoginItems() {
        let controller = MockLaunchAtLoginController(isEnabled: false)
        makeModel(controller).openLoginItemsSettings()
        #expect(controller.openSystemSettingsCallCount == 1)
    }

    @Test("what the menu shows too comes from the app's state, and follows it")
    func readsTheAppState() {
        let model = makeModel(MockLaunchAtLoginController(isEnabled: false))
        let streamer = PlayerOption(bundleID: "com.example.streamer", name: "Streamer",
                                    appURL: URL(fileURLWithPath: "/Applications/Streamer.app"), kind: .app)
        model.state.status.playerOptions = [streamer]
        model.state.status.chosenPlayerID = streamer.bundleID
        #expect(model.playerOptions == [streamer])
        #expect(model.chosenPlayerID == streamer.bundleID && model.chosenPlayerName == "Streamer")
        #expect(!model.canLearnControlsAgain)

        model.state.status.setHealth(.needsPermission(.automation(player: "Streamer")))
        #expect(!model.statusLine.isEmpty && model.statusLine == model.state.status.statusLine)
        #expect(model.statusNeedsAttention)

        model.state.status.autoPause = .snoozed("until 15:30")
        #expect(!model.isAutoPauseOn)
        #expect(model.autoPauseNote == "Turned off until 15:30.")

        model.state.status.learning = .learned
        #expect(model.learning == .learned && model.canLearnControlsAgain)
    }

    @Test("in AntiDot mode, Settings and the welcome window offer an app that can only be muted as one that can't be chosen")
    func offeredPlayersInAntiDotMode() {
        let model = makeModel(MockLaunchAtLoginController(isEnabled: false))
        var muted = PlayerOption(bundleID: "com.example.muted", name: "Muted", appURL: URL(fileURLWithPath: "/Applications/Muted.app"),
                                 kind: .checkedApp)
        muted.pausesByMuting = true
        muted.needsAudioLevels = true
        let streamer = PlayerOption(bundleID: "com.example.streamer", name: "Streamer",
                                    appURL: URL(fileURLWithPath: "/Applications/Streamer.app"), kind: .app)
        model.state.status.playerOptions = [muted, streamer]
        #expect(model.offeredPlayers.map(\.name) == ["Streamer", "Muted"])
        #expect(model.offeredPlayers.map(\.isClickable) == [true, true])

        model.setAntiDotMode(true)
        #expect(model.offeredPlayers.map(\.isClickable) == [true, false])
        #expect(model.playerOptions == [muted, streamer]) // as the app's state has them
    }

    @Test("the player card offers Reopen and Unmute as the menu's card does, following the status as it changes")
    func reopenAndUnmute() {
        let model = makeModel(MockLaunchAtLoginController(isEnabled: false))
        model.state.status.choosePlayer(named: "Jukebox")
        model.state.status.setHealth(.ready)
        model.state.status.playback = .musicPlaying
        #expect(!model.cardFixes.reopen && !model.cardFixes.unmute)

        let reopen = Locked(0)
        withObservationTracking { _ = model.cardFixes.reopen } onChange: { reopen.increment() }
        model.state.status.playerNeedsReopen = true
        #expect(reopen.value == 1)
        #expect(model.cardFixes.reopen)
        model.state.status.playerNeedsReopen = false

        let unmute = Locked(0)
        withObservationTracking { _ = model.cardFixes.unmute } onChange: { unmute.increment() }
        model.state.status.playerOptions[0].pausesByMuting = true
        model.state.status.setActiveSources([AudioSource(id: "com.apple.Safari", name: "Safari")])
        model.state.status.playback = .pausedByMonitor
        #expect(unmute.value == 1)
        #expect(model.cardFixes.unmute && !model.cardFixes.reopen)
        model.state.status.playback = .musicPlaying
        #expect(!model.cardFixes.unmute)
    }

    @Test("the player card offers Unmute for a mute that stays while Auto-Pause is off or snoozed, as the menu's card does (D-2)")
    func unmuteWithAutoPauseOff() {
        let model = makeModel(MockLaunchAtLoginController(isEnabled: false))
        model.state.status.choosePlayer(named: "Jukebox")
        model.state.status.setHealth(.ready)
        model.state.status.playback = .pausedByMonitor
        model.state.status.playerMutedInstead = true
        for autoPause: AppStatus.AutoPause in [.on, .off, .snoozed("until 15:30")] {
            model.state.status.autoPause = autoPause
            #expect(model.cardFixes.unmute)
        }
    }

    private let viewer = AudioSource(id: "org.example.viewer", name: "Viewer")
    private let chrome = AudioSource(id: "com.google.Chrome", name: "Google Chrome")

    /// Settings' model with Viewer among the apps, the player ready, and the
    /// music paused for Chrome if `paused`.
    private func showingAnApp(paused: Bool) -> SettingsModel {
        let model = makeModel(MockLaunchAtLoginController(isEnabled: false))
        show(model, seen: [viewer], ignored: [])
        model.state.status.setHealth(.ready)
        if paused {
            model.state.status.playback = .pausedByMonitor
            model.state.status.setActiveSources([chrome])
        }
        return model
    }

    @Test("a window showing the apps isn't told of the music's state")
    func followsPartByPart() {
        let model = showingAnApp(paused: false)
        let apps = Locked(0)
        withObservationTracking { _ = model.appList.apps } onChange: { apps.increment() }
        model.state.status.playback = .pausedByMonitor
        model.state.status.setActiveSources([chrome])
        #expect(apps.value == 0)
    }

    @Test("a window showing the status line isn't told of the apps, only of the music's state")
    func statusLineLeavesTheApps() {
        let model = showingAnApp(paused: true)
        let line = Locked(0)
        withObservationTracking { _ = model.statusLine } onChange: { line.increment() }
        show(model, seen: [viewer, chrome], ignored: [viewer])
        #expect(line.value == 0)
        model.state.status.playback = .musicPlaying
        #expect(line.value == 1)
    }

    @Test("a window showing the apps is told as they change")
    func appsFollowed() {
        let model = showingAnApp(paused: true)
        let apps = Locked(0)
        withObservationTracking { _ = model.appList.apps } onChange: { apps.increment() }
        show(model, seen: [viewer, chrome], ignored: [viewer])
        #expect(apps.value == 1)
        #expect(model.appList.apps.map(\.id) == [viewer.id, chrome.id])
    }

    @Test("the apps are ordered again as their order changes")
    func appsOrderedAgain() {
        let model = showingAnApp(paused: true)
        show(model, seen: [viewer, chrome], ignored: [viewer])
        model.state.status.playback = .musicPlaying
        let order = Locked(0)
        withObservationTracking { _ = model.appList.apps } onChange: { order.increment() }
        model.appList.setOrder(AppListOrder(criterion: .name))
        #expect(order.value == 1)
        #expect(model.appList.apps.map(\.id) == [chrome.id, viewer.id])
    }

    @Test("Settings' own setters store through the user's settings, the timings clamped first")
    func storesThroughUserSettings() {
        let model = makeModel(MockLaunchAtLoginController(isEnabled: false))
        model.setTimings(TimingSettings(startConfirmation: 99))
        model.setDetectionMethod(.openStreams)
        #expect(model.timings.startConfirmation == 5)
        #expect(model.settings.state.timings.startConfirmation == 5)
        #expect(model.detectionMethod == .openStreams)
        #expect(model.settings.state.detection == .openStreams)
        #expect(log.calls.isEmpty)
    }

    @Test("AntiDot mode switches between audio levels and playback signals, and keeps the way chosen")
    func antiDotMode() {
        let model = makeModel(MockLaunchAtLoginController(isEnabled: false))
        #expect(!model.isAntiDotMode)

        model.setAntiDotMode(true)
        #expect(model.isAntiDotMode && model.detectionMethod == .playbackSignals)
        model.setDetectionMethod(.openStreams)
        model.setAntiDotMode(true) // already on: keeps the chosen method
        #expect(model.detectionMethod == .openStreams)
        model.setAntiDotMode(false)
        #expect(!model.isAntiDotMode && model.detectionMethod == .audioLevels)
        #expect(model.settings.state.detection == .audioLevels)
    }

    @Test("each card's Restore Defaults restores the settings it shows only: Behavior's its switches, Fine-Tuning's its sliders and ways")
    func restoreDefaults() {
        let model = makeModel(MockLaunchAtLoginController(isEnabled: false))
        let changed = TimingSettings(startConfirmation: 2, stopGrace: 7, silenceThresholdDB: -40,
                                     fadeOutDuration: 3, fadeInDuration: 4, fadesEnabled: false,
                                     pausesOnOutputDisconnect: true,
                                     levelsMusic: true, levelingMaxCutDB: 14, levelingMinCutDB: 5,
                                     pausesForMicrophone: true, staysPausedAfterCalls: true, pausesForVoiceOver: false)
        model.setTimings(changed)
        #expect(!model.isDefault(.pausing) && !model.isDefault(.resuming) && !model.isDefault(.fades) && !model.isDefault(.volume))
        #expect(!model.isDefault(.timing) && !model.isDefault(.volumeLimits) && !model.isDefault(.detection))
        #expect(model.isDefault(.fadeLengths)) // greyed out: the fades are off

        // Behavior's cards: their switches only.
        model.restoreDefaults(.pausing)
        var expected = changed
        expected.pausesForMicrophone = false
        expected.pausesOnOutputDisconnect = false
        #expect(model.timings == expected && model.isDefault(.pausing) && !model.isDefault(.timing))

        model.setTimings(changed)
        model.restoreDefaults(.resuming)
        expected = changed
        expected.staysPausedAfterCalls = false
        #expect(model.timings == expected && model.isDefault(.resuming))

        model.setTimings(changed)
        model.restoreDefaults(.fades)
        expected = changed
        expected.fadesEnabled = true
        #expect(model.timings == expected && model.isDefault(.fades) && !model.isDefault(.fadeLengths))

        model.setTimings(changed)
        model.restoreDefaults(.volume)
        expected = changed
        expected.levelsMusic = false
        #expect(model.timings == expected && model.isDefault(.volume) && model.isDefault(.volumeLimits)) // the limits greyed out now

        // Fine-Tuning's cards: their sliders only.
        model.setTimings(changed)
        model.restoreDefaults(.timing)
        expected = changed
        expected.startConfirmation = TimingSettings.defaults.startConfirmation
        expected.stopGrace = TimingSettings.defaults.stopGrace
        #expect(model.timings == expected && model.isDefault(.timing) && !model.isDefault(.pausing))

        var fading = changed
        fading.fadesEnabled = true
        model.setTimings(fading)
        model.restoreDefaults(.fadeLengths)
        expected = fading
        expected.fadeOutDuration = TimingSettings.defaults.fadeOutDuration
        expected.fadeInDuration = TimingSettings.defaults.fadeInDuration
        #expect(model.timings == expected && model.isDefault(.fadeLengths))

        model.setTimings(changed)
        model.restoreDefaults(.volumeLimits)
        expected = changed
        expected.levelingMaxCutDB = TimingSettings.defaults.levelingMaxCutDB
        expected.levelingMinCutDB = TimingSettings.defaults.levelingMinCutDB
        #expect(model.timings == expected && model.isDefault(.volumeLimits) && !model.isDefault(.volume))

        model.setTimings(changed)
        model.restoreDefaults(.detection)
        expected = changed
        expected.silenceThresholdDB = TimingSettings.defaults.silenceThresholdDB
        expected.pausesForVoiceOver = true
        #expect(model.timings == expected && model.isDefault(.detection))
    }

    @Test("a Behavior row opens Fine-Tuning at its card, the highlight with it when pressed by a key")
    func showFineTuning() {
        let model = makeModel(MockLaunchAtLoginController(isEnabled: false))
        model.showFineTuning(.volumeLimits)
        #expect(model.fineTuningFocus == .volumeLimits && log.calls.last == "fineTuning" && !model.fineTuningFocusTakesHighlight)
        model.showFineTuning(.detection, byKeyboard: true) // Return on the row: the highlight goes there too
        #expect(model.fineTuningFocus == .detection && model.fineTuningFocusTakesHighlight)
    }

    @Test("General's row under the Auto-Pause switch shows Sound Sources (A1), and Change… Media Player; pressed by a key or VoiceOver, the page's first control lights up (N8)")
    func showSoundSources() {
        let model = makeModel(MockLaunchAtLoginController(isEnabled: false))
        model.showSoundSources()
        #expect(log.calls.last == "soundSources" && !model.shownPageTakesHighlight)
        model.showSoundSources(byKeyboard: true)
        #expect(log.calls.last == "soundSources" && model.shownPageTakesHighlight)
        model.showPage(.mediaPlayer)
        #expect(log.calls.last == "mediaPlayer" && !model.shownPageTakesHighlight)
        model.showPage(.mediaPlayer, byKeyboard: true)
        #expect(model.shownPageTakesHighlight)
    }

    @Test("greyed out, a Fine-Tuning setting is left as it is: the fade lengths while the fades are off, the fade-in and the wait to resume while nothing resumes, the threshold in AntiDot mode, where Detection restores the way")
    func fineTuningRestoresWhatShows() {
        let model = makeModel(MockLaunchAtLoginController(isEnabled: false))
        model.setTimings(TimingSettings(startConfirmation: 2, stopGrace: 7, silenceThresholdDB: -40,
                                        fadeOutDuration: 3, fadesEnabled: false, resumesPlayback: false))
        model.restoreDefaults(.fadeLengths)
        #expect(model.timings.fadeOutDuration == 3)
        #expect(model.isDefault(.timing) == false)
        model.restoreDefaults(.timing)
        #expect(model.timings.startConfirmation == TimingSettings.defaults.startConfirmation && model.timings.stopGrace == 7)
        #expect(model.isDefault(.timing))

        // The fades on, nothing resuming: the fade-in is greyed out alone.
        model.setTimings(TimingSettings(startConfirmation: model.timings.startConfirmation, stopGrace: 7, silenceThresholdDB: -40,
                                        fadeInDuration: 4, fadesEnabled: true, resumesPlayback: false))
        #expect(model.isDefault(.fadeLengths))
        model.setTimings(TimingSettings(startConfirmation: model.timings.startConfirmation, stopGrace: 7, silenceThresholdDB: -40,
                                        fadeOutDuration: 3, fadeInDuration: 4, fadesEnabled: true, resumesPlayback: false))
        #expect(!model.isDefault(.fadeLengths))
        model.restoreDefaults(.fadeLengths)
        #expect(model.timings.fadeOutDuration == TimingSettings.defaults.fadeOutDuration && model.timings.fadeInDuration == 4)
        #expect(model.isDefault(.fadeLengths))

        model.setAntiDotMode(true)
        model.setDetectionMethod(.openStreams)
        #expect(!model.isDefault(.detection))
        model.restoreDefaults(.detection)
        #expect(model.detectionMethod == .playbackSignals && model.timings.silenceThresholdDB == -40 && model.isDefault(.detection))
    }

    @Test("Modes' Restore Defaults turns AntiDot mode off; Startup and Menu Bar's no longer keeps the icon beside the system's, leaving it where it is, and leaves launch at login alone, which doesn't count; Updates' checks daily and installs")
    func restoreDefaultsOfTheOtherCards() {
        let icon = MenuBarIconPlace(defaults: MemoryDefaults())
        let model = SettingsModel(settings: .inMemory(), updates: updates, actions: actions,
                                  launchAtLoginController: MockLaunchAtLoginController(isEnabled: false), menuBarIcon: icon)
        #expect(model.isDefault(.modes) && model.isDefault(.startup) && model.isDefault(.updates))

        model.setAntiDotMode(true)
        #expect(!model.isDefault(.modes))
        model.restoreDefaults(.modes)
        #expect(!model.isAntiDotMode && model.isDefault(.modes))

        // Launch at login is the user's Mac setup: on, the card is still at
        // its defaults (I1, the user, 2026-10-27).
        model.setLaunchAtLogin(true)
        #expect(model.isDefault(.startup))
        model.setKeepsMenuBarIconNearSystemIcons(true)
        #expect(!model.isDefault(.startup))
        model.restoreDefaults(.startup)
        #expect(model.launchAtLoginEnabled && !model.keepsMenuBarIconNearSystemIcons && model.isDefault(.startup))

        updates.checksAutomatically = false
        updates.mode = .notify
        #expect(!model.isDefault(.updates))
        model.restoreDefaults(.updates)
        #expect(updates.log.calls.suffix(2) == ["autoUpdate true", "updates install"])

        updates.checksAutomatically = true
        updates.mode = .install
        updates.getsReleaseCandidates = true
        #expect(!model.isDefault(.updates))
        model.restoreDefaults(.updates)
        #expect(updates.log.calls.last == "releaseCandidates false")
    }

    @Test("a card greyed out has nothing for Restore Defaults to change: the fades with a player AutoHush can't fade, Volume in AntiDot mode or with Resume playback off")
    func restoreDefaultsWhileDimmed() {
        let model = makeModel(MockLaunchAtLoginController(isEnabled: false))
        model.setTimings(TimingSettings(fadesEnabled: false, levelsMusic: true))
        model.state.status.choosePlayer(named: "Radio")
        #expect(!model.isDefault(.fades) && !model.isDefault(.volume))
        model.state.status.playerOptions[0].canFade = false
        #expect(model.isDefault(.fades))
        model.setAntiDotMode(true)
        #expect(model.isDefault(.volume))
        model.setAntiDotMode(false)
        #expect(!model.isDefault(.volume))
        model.setTimings(TimingSettings(fadesEnabled: false, resumesPlayback: false, levelsMusic: true))
        #expect(model.isDefault(.volume))
    }
}
