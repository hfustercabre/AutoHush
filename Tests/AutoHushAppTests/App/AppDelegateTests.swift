import AppKit
import CheckedPlayers
import Foundation
import os
import SwiftUI
import Testing
@testable import AutoHushApp
import AutoHushKit
import AutoHushTestSupport
import PlayersTestSupport

@Suite("AppDelegate", .waitsTimeLimit)
struct AppDelegateTests {
    /// In-memory preferences, the choices kept beside them in memory too,
    /// the apps added with Add an App in memory, and a downloads folder
    /// of its own, so tests never write AutoHush's preference files or touch
    /// its real Caches. Two stand-in music players to choose from, which may
    /// be controlled, which of them are installed (the second in a folder
    /// inside /Applications), folder watches the test fires, and monitorings
    /// that stand in for the engine, so a start never taps real audio processes.
    @MainActor
    final class Scratch {
        var preferences = Preferences(store: InMemoryPreferenceStore())
        let defaults: UserDefaults = MemoryDefaults()
        let addedSetups = MemorySetupStore()
        lazy var checkedPlayers = CheckedPlayers(store: addedSetups, locate: { _ in nil })
        let launchAtLogin = MockLaunchAtLoginController(isEnabled: false)
        private let downloadsFolder = TemporaryFolder("AppDelegateTests", create: false)
        var downloads: URL { downloadsFolder.url }
        let notifier = MockUpdateNotifier()
        let first = MockMusicPlayer(bundleID: Players.first, name: "First")
        let second = MockMusicPlayer(bundleID: Players.second, name: "Second", canFade: false)
        let monitorings = FakeMonitorings()
        /// The Mac's outputs, muted for a check, and its volume, lowered for the music.
        let outputs = MockOutputMuting()
        let volume = MockSystemVolume([0: -10])
        /// The menu bar's Now Playing setting, shown for a press and hidden again.
        let nowPlaying = NowPlayingSettingInMemory()
        lazy var players = MusicPlayerCatalog(players: [first, second], formerDefault: Players.first)
        var installed: Set<String> = [Players.first, Players.second]
        let chooser = FakePlayerChooser()
        /// The supported apps open as the welcome window opens, and those of
        /// them playing (`PlayerSignalsReader`): none unless a test says.
        let signals = Locked(PlayerSignals())
        var signalsReader: PlayerSignalsReader {
            let signals = signals
            return PlayerSignalsReader(
                open: { ids in Dictionary(uniqueKeysWithValues: ids.filter(signals.value.open.contains).map { ($0, pid_t(4242)) }) },
                playing: { open in signals.value.playing.intersection(open.keys) }
            )
        }
        let learningWindow = FakeLearningWindow()
        /// How many learning windows AutoHush made (each Learn Again makes a new one).
        var learningWindowsMade = 0
        let addWindow = FakeAddWebAppWindow()
        var maker = FakeWebAppMaker(.failure(.notAWebAddress))
        /// The web apps macOS lists beside First once `makesWebApp`'s is made.
        let webAppsFound = Locked<[any MusicPlayer]>([])
        var opened: [URL] = []
        /// The permissions as the stand-in system reports them, and what was asked of it.
        var trusted = true
        var automationStatus: OSStatus = noErr
        var running: Set<String> = []
        var audio: AudioCapturePermission? = .granted
        var asked: [String] = []
        /// Holds the Automation queries while closed, as a busy player does.
        let automationGate = Gate(open: true)
        /// The clock a player's reopens are stamped by.
        let clock = ManualClock()
        /// The window watch's wait between rounds: none ends until a test
        /// steps it (`watchUntil`), so no test waits for its real second
        /// (the 2026-11-06 full check's T-11).
        let windowWatch = ManualSleep()
        /// Where macOS's notices (apps opening, the Mac sleeping and waking)
        /// come, as NSWorkspace's: the test posts them, and no real one comes.
        let workspaceCenter = NotificationCenter()
        /// Where macOS's notices of the clock or the time zone changing come,
        /// as the default center's: the test posts them.
        let clockCenter = NotificationCenter()
        /// Whether one of AutoHush's windows is open, for an update's quiet
        /// moment: as if one were, so no test's update restarts the tests' own
        /// process, unless a test says none is.
        var windowOpen = true
        lazy var permissionCenter = PermissionCenter(system: .init(
            isTrusted: { [unowned self] in self.trusted },
            promptAccessibility: { [unowned self] in self.asked.append("prompt accessibility") },
            automation: { [status = automationStatus, gate = automationGate] _, ask in
                await Self.pass(gate)
                return ask ? noErr : status
            },
            runningPID: { [unowned self] in self.running.contains($0) ? 4242 : nil },
            audio: { [unowned self] in self.audio },
            requestAudio: { [unowned self] _ in self.asked.append("ask audio") },
            openPane: { [unowned self] in self.asked.append("open \($0.rawValue)") }
        ))

        private var onFolderChange: (@MainActor () -> Void)?

        /// Waits at `gate`. A function of its own: a call to an actor written
        /// in a property's initializer, even inside a closure, is refused as
        /// isolated to that actor beside the main actor (Swift 6.4).
        private nonisolated static func pass(_ gate: Gate) async { await gate.wait() }

        /// The apps looked up, in turn.
        var located: [String] = []

        func locate(_ bundleID: String) -> URL? {
            located.append(bundleID)
            guard installed.contains(bundleID) else { return nil }
            let folder = bundleID == Players.second ? "/Applications/Players" : "/Applications"
            return URL(fileURLWithPath: "\(folder)/\(bundleID).app")
        }

        /// The watches started, by folder, each able to say its folder went away.
        private(set) var watches: [String: [StandInWatch]] = [:]

        func watch(_ folder: URL, onChange: @escaping @MainActor () -> Void) -> AnyObject? {
            onFolderChange = onChange
            let watch = StandInWatch()
            watches[folder.path, default: []].append(watch)
            return watch
        }

        final class StandInWatch: FolderWatching {
            var isGone = false
        }

        func changeFolder() {
            onFolderChange?()
        }

        /// Moves the window watch on round by round until `condition` holds.
        func watchUntil(sourceLocation: SourceLocation = #_sourceLocation, _ condition: () -> Bool) async {
            await TestWait.until(sourceLocation: sourceLocation) {
                windowWatch.step()
                return condition()
            }
        }

        /// A web app AutoHush must learn, installed and offered beside First.
        func offerWebApp(_ status: LearningStatus) -> MockLearningPlayer {
            let webApp = MockLearningPlayer(bundleID: "com.apple.Safari.WebApp.TEST", name: "Yodel Music", status: status)
            players = MusicPlayerCatalog(players: [first], found: { [webApp] })
            installed.insert(webApp.bundleID)
            return webApp
        }

        /// A web app Add a Web App makes from its address (`maker`), in
        /// ~/Applications, installed and listed beside First once it's made
        /// (`webAppsFound`). Returns it and where it's made.
        func makesWebApp(named name: String, status: LearningStatus = .learning(hasPlayed: false))
            -> (webApp: MockLearningPlayer, url: URL) {
            let url = URL(fileURLWithPath: "/Users/test/Applications/\(name).app")
            let webApp = MockLearningPlayer(bundleID: "com.apple.Safari.WebApp.NEW", name: name, status: status, installedURL: url)
            let found = webAppsFound
            players = MusicPlayerCatalog(players: [first], found: { found.value })
            installed.insert(webApp.bundleID)
            maker = FakeWebAppMaker(.success(MadeWebApp(bundleID: webApp.bundleID, name: name, url: url, alreadyThere: false)))
            maker.onMake = { found.value = [webApp] }
            return (webApp, url)
        }
    }

    typealias Players = ChoosablePlayers

    /// `chosenPlayer`: the player already chosen before this launch, if any;
    /// `addApp`: stand-ins for the apps on the Mac and the check's helper,
    /// which Add an App then works through. Returns the monitorings its
    /// starts made, too.
    @MainActor
    func makeSUT(
        _ scratch: Scratch = Scratch(),
        chosenPlayer: String? = Players.first,
        updateChecker: UpdateChecker = UpdateChecker { _ in throw URLError(.notConnectedToInternet) },
        updateInstaller: MockUpdateInstaller = MockUpdateInstaller(),
        windowWatchSleep: (@Sendable (Duration) async -> Void)? = nil,
        madeWebAppWait: Duration = .zero,
        madeWebAppSleep: @escaping @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0) },
        addApp: World? = nil,
        otherInstances: OtherInstances = OtherInstances(list: { [] }, send: { _, _ in }, isRunning: { _ in false })
    ) -> (AppDelegate, FakeMonitorings) {
        if let chosenPlayer { scratch.preferences.musicPlayer = chosenPlayer }
        let sut = AppDelegate(system: .init(
            preferences: scratch.preferences,
            defaults: scratch.defaults,
            launchAtLoginController: scratch.launchAtLogin,
            updateSystem: UpdateController.System(checker: updateChecker, installer: updateInstaller, notifier: scratch.notifier,
                                                  downloadsFolder: scratch.downloads, currentVersion: AppVersion("0.2.0")),
            players: scratch.players,
            checkedPlayers: scratch.checkedPlayers,
            addAppSystem: AddAppFeature.System(outputMute: OutputMute(outputs: scratch.outputs, defaults: scratch.defaults, sleep: { _ in }),
                                               standIns: addApp.map { (reader: $0, helper: $0) }, desktopShortcutsOn: { true }),
            volumeLeveler: SystemVolumeLeveler(volume: scratch.volume, defaults: scratch.defaults),
            nowPlayingDefaults: scratch.defaults,
            nowPlayingSetting: scratch.nowPlaying.setting,
            makeMonitoring: scratch.monitorings.make,
            locateApp: { scratch.locate($0) },
            makePlayerChooser: { _ in scratch.chooser },
            playerSignalsReader: scratch.signalsReader,
            makeLearningWindow: { _ in
                scratch.learningWindowsMade += 1
                return scratch.learningWindow
            },
            webAppMaker: scratch.maker,
            makeAddWebAppWindow: { _, _ in scratch.addWindow },
            openApp: { scratch.opened.append($0) },
            learnedWindowDelay: .zero,
            madeWebAppWait: madeWebAppWait,
            madeWebAppSleep: madeWebAppSleep,
            otherInstances: otherInstances,
            retries: PlayerSession.Retries(permissionInterval: 0.05, delays: 0.02...0.08),
            watchFolder: { scratch.watch($0, onChange: $1) },
            installCheckDelay: .zero,
            permissionCenter: scratch.permissionCenter,
            windowWatchSleep: windowWatchSleep ?? scratch.windowWatch.sleep,
            workspaceCenter: scratch.workspaceCenter,
            clockCenter: scratch.clockCenter,
            clock: { scratch.clock.now },
            hasOpenWindow: { scratch.windowOpen }
        ))
        return (sut, scratch.monitorings)
    }

    /// Starts monitoring the chosen player, as at launch, and waits until it runs.
    @MainActor
    func start(_ sut: AppDelegate) async {
        sut.session.launch()
        await TestWait.until { sut.status.health == .ready }
    }
}
