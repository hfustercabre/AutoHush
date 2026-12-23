import AppKit
import AutoHushKit
import CheckedPlayers

// AppDelegate: launching, quitting, sleep and wake, the clock changing.
extension AppDelegate {
    /// AutoHush opened again while it runs (Finder or Spotlight):
    /// Settings → General, as other menu bar apps open their settings, and
    /// its way in when the menu bar icon is hidden, which General then says
    /// (R2 with R3's note, the user, 2026-10-26). With one of its windows
    /// showing, AppKit brings it forward as usual; with one only minimized,
    /// that one comes back as it was (`minimizedWindows`).
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard !flag else { return true }
        if let bringBack = minimizedWindows.first {
            bringBack()
        } else {
            openSettings(page: .general)
        }
        return false
    }

    /// How to bring back each of AutoHush's windows that's open but not
    /// showing (minimized), those waiting on the user first: Settings keeps
    /// its page (N1, the user, 2026-10-27: it switched to General, and a
    /// minimized welcome or Add an App window stayed in the Dock).
    private var minimizedWindows: [() -> Void] {
        var bringBack: [() -> Void] = []
        if let chooser = playerChooser, chooser.isOpen { bringBack.append { chooser.show() } }
        if let window = addApp?.window, window.isOpen { bringBack.append { window.show() } }
        if addWebApp?.isOpen == true { bringBack.append { [weak self] in self?.addWebApp.show() } }
        if let learning = learningWindow, learning.isOpen { bringBack.append { learning.show() } }
        if settingsWindowController?.window?.isOpen == true { bringBack.append { [weak self] in self?.openSettings() } }
        if let logs = logsWindowController, logs.window?.isOpen == true { bringBack.append { logs.show() } }
        return bringBack
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Shown while a window is open: the Mac's standard menus and keys.
        NSApp.mainMenu = MainMenu.make(about: { [weak self] in self?.openSettings(page: .about) },
                                       settings: { [weak self] in self?.openSettings() },
                                       find: { [weak self] in self?.find() },
                                       canFind: { [weak self] in self?.findTarget != nil })
        showStatusMenu()
        quitOnTerminationSignal()
        registerPlayerLaunchObserver()
        ignoreVolumeSoundApps(NSWorkspace.shared.runningApplications.compactMap(\.audioSource))
        registerSleepObservers()
        registerClockObservers()
        followFocusAtLaunch()
        Task { await launchAfterOtherCopies() }
        updates.noteLaunch()
        updates.scheduleAutomaticChecks()
    }

    /// Opened last, this copy is the one that runs: any opened before it
    /// quits first, handing over a pause it held, so they never both pause
    /// and resume the music, and putting back what it changed for a moment
    /// (its check's mute of the Mac's output, the volume it lowered). Only
    /// then is what's left put back (`putBackWhatWasLeft`): a crashed copy's,
    /// not one a running copy still uses.
    func launchAfterOtherCopies() async {
        let others = await otherInstances.quitAll()
        if !others.isEmpty { logger.notice("Quit \(others.count) other running AutoHush") }
        putBackWhatWasLeft()
        session.launch()
        if player == nil { showPlayerChooser() }
        reopenAddAppIfAsked()
    }

    /// At launch, what AutoHush changed for a moment and didn't put back,
    /// should it have quit or crashed meanwhile: Now Playing shown for a
    /// press while the user hid it, the Mac's output muted for a check, the
    /// disk image an update was copied out of. An
    /// older version's record of a volume lowered for the music is
    /// forgotten: the volume stays as it is (Level the volume never raises it).
    func putBackWhatWasLeft() {
        NowPlayingSetting.restoreIfLeft(defaults: nowPlayingDefaults, setting: nowPlayingSetting)
        addApp.putBackWhatWasLeft()
        updates.putBackWhatWasLeft()
        volumeLeveler.forgetLeft()
    }

    /// Follows the Focus filter macOS reports now, which catches a Focus's
    /// start or end missed while AutoHush was quit (macOS doesn't open it for
    /// either). A failed read leaves Auto-Pause as it is.
    private func followFocusAtLaunch() {
        Task {
            do {
                focusAutoPause.followAtLaunch(try await AutoPauseFocusFilter.currentChoice())
            } catch {
                logger.error("Couldn’t read the Focus filter: \(error)")
            }
        }
    }

    /// Puts AutoHush's menu in the menu bar, its icon placed first
    /// (`MenuBarIconPlace`): it shows the status, and its items go to the
    /// user's settings, the player session, the updates and AppDelegate.
    func showStatusMenu() {
        MenuBarIconPlace(defaults: defaults).prepare()
        statusMenu = StatusMenuController(status: status, settings: userSettings, session: session,
                                          updates: updates, actions: self, settingsModel: settingsModel)
        statusMenu?.followItemMoves()
    }

    /// Waits (briefly) for a fade in progress to give the player its volume
    /// back, so quitting never leaves the music faded down.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        shouldTerminate { sender.reply(toApplicationShouldTerminate: true) }
    }

    /// Quits at once when nothing runs. Otherwise the quit goes on (`reply`,
    /// once) when the player has its volume back and a pause AutoHush is
    /// holding is handed over (see `PlayerSession.quit`), or after `wait`.
    func shouldTerminate(wait: TimeInterval = 1, reply: @escaping @MainActor () -> Void) -> NSApplication.TerminateReply {
        guard let stopping = session.quit() else { return .terminateNow }
        var replied = false
        let replyOnce: @MainActor () -> Void = {
            guard !replied else { return }
            replied = true
            reply()
        }
        quitting = Task { @MainActor in
            await stopping.value
            replyOnce()
        }
        // Never hang the quit. A timer, not the main queue: it also fires when
        // the quit was asked for from inside a main-actor job.
        let fallback = Timer(timeInterval: wait, repeats: false) { _ in MainActor.assumeIsolated { replyOnce() } }
        RunLoop.main.add(fallback, forMode: .common)
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        NowPlayingSetting.restoreIfLeft(defaults: nowPlayingDefaults, setting: nowPlayingSetting)
        addApp.quit()
        // Its `log stream` would otherwise outlive AutoHush, until
        // mediaremoted next writes.
        CheckedPlayer.sharedReports.stop()
        unregisterPlayerLaunchObserver()
        sleepObservers.forEach { workspaceCenter.removeObserver($0) }
        sleepObservers = []
        clockObservers.forEach { clockCenter.removeObserver($0) }
        clockObservers = []
    }

    /// The Mac going to sleep and waking up, for the player session (see
    /// `PlayerSession.setAsleep`). The screens waking count as awake too, so
    /// a wake macOS didn't announce can't leave AutoHush deciding nothing.
    /// On waking, Auto-Pause is applied again: a snooze may have ended
    /// during sleep (`UserSettings.refreshAutoPause`).
    func registerSleepObservers() {
        let center = workspaceCenter
        sleepObservers = [
            (NSWorkspace.willSleepNotification, true),
            (NSWorkspace.didWakeNotification, false),
            (NSWorkspace.screensDidWakeNotification, false),
        ].map { name, asleep in
            center.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.session.setAsleep(asleep)
                    if !asleep { self?.userSettings.refreshAutoPause() }
                }
            }
        }
    }

    /// The clock or the time zone changing: a snooze's end, and the menu's
    /// words for it ("until tomorrow 8:00"), follow at once.
    func registerClockObservers() {
        let center = clockCenter
        clockObservers = [Notification.Name.NSSystemClockDidChange, .NSSystemTimeZoneDidChange].map { name in
            center.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in
                Task { @MainActor [weak self] in self?.userSettings.refreshAutoPause() }
            }
        }
    }
}
