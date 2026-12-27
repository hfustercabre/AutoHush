import Foundation
import Testing
@testable import AutoHushApp
import AutoHushKit
import AutoHushTestSupport
import CheckedPlayers
import WebAppPlayers

extension AddAppModelTests {
    @Test("a finished check is kept until it's used: the window opened again shows it")
    func keptResult() async {
        let world = World()
        let model = await AddAppModel.ready(on: world)
        model.startCheck()
        await TestWait.until { world.panel == ["shown"] }
        world.run.finish(.finished(result))
        await TestWait.until { model.result != nil }
        model.windowClosed()
        let again = AddAppModel(world)
        again.reset()
        #expect(again.result == result && again.chosen?.bundleID == "com.example.player")
        again.use()
        #expect(world.kept.load() == nil && world.used == [usedResult])
    }

    @Test("with Now Playing hidden in the menu bar, Check Again is offered beside Use and checks again")
    func panelHidden() async {
        let world = World()
        let model = await AddAppModel.ready(on: world)
        model.startCheck()
        await TestWait.until { world.panel == ["shown"] }
        world.run.finish(.finished(CheckResult(
            ways: [CheckResult.WayResult(kind: .menu, mark: .works), CheckResult.WayResult(kind: .panel, mark: .menuBarHidden)],
            setup: PlayerSetup(bundleID: "com.example.player", name: "Player", appURL: URL(filePath: "/Applications/Player.app"),
                               ways: [.menu(menuName: "Playback")]))))
        await TestWait.until { model.result != nil }
        #expect(model.offersCheckAgain && model.state(of: .use) == .current && model.nowPlayingHidden)
        model.openMenuBarSettings()
        #expect(world.menuBarSettingsOpened == 1)
        model.checkAgain()
        await TestWait.until { model.stage == .ready }
    }

    @Test("checked with its windows closed, Check Again is offered beside Use only while a way didn't work or wasn't checked",
          arguments: [(CheckResult.Mark.none, true), (.noWindow, true), (.notThere, false)])
    func windowsClosed(other: CheckResult.Mark, offered: Bool) async {
        let world = World()
        let model = await AddAppModel.ready(on: world)
        model.startCheck()
        await TestWait.until { world.panel == ["shown"] }
        world.run.finish(.finished(CheckResult(
            ways: [CheckResult.WayResult(kind: .menu, mark: other), CheckResult.WayResult(kind: .panel, mark: .works)],
            setup: PlayerSetup(bundleID: "com.example.player", name: "Player", appURL: URL(filePath: "/Applications/Player.app"),
                               ways: [.panel(rememberedRow: nil)]),
            windowsClosed: true)))
        await TestWait.until { model.result != nil }
        #expect(model.state(of: .use) == .current && model.offersCheckAgain == offered)
        model.checkAgain()
        if offered { await TestWait.until { model.stage == .ready } } else { #expect(model.stage == .done(model.result!)) }
    }

    @Test("a check that ended early, as the app stopped playing, offers Check Again beside Use (K4b-1); one with a window state it couldn't test doesn't, the last one included (A-1 of 1.4.20's review)",
          arguments: [([CheckResult.WindowState.minimized, .hidden], true), ([.hidden], false), ([.otherDesktop, .otherDesktopCovered, .fullScreen], false),
                      ([], false)])
    func endedEarly(untested: [CheckResult.WindowState], early: Bool) async {
        let world = World()
        let model = await AddAppModel.ready(on: world)
        model.startCheck()
        await TestWait.until { world.panel == ["shown"] }
        let states = CheckResult.WindowState.trip.map { CheckResult.StateResult(state: $0, outcome: untested.contains($0) ? .untested : .worked) }
        world.run.finish(.finished(CheckResult(
            ways: [CheckResult.WayResult(kind: .menu, mark: .works, states: states)],
            setup: PlayerSetup(bundleID: "com.example.player", name: "Player", appURL: URL(filePath: "/Applications/Player.app"),
                               ways: [.menu(menuName: "Playback")]),
            endedEarly: early)))
        await TestWait.until { model.result != nil }
        #expect(model.state(of: .use) == .current && model.offersCheckAgain == early && model.notesEarlyEnd == early)
        model.checkAgain()
        if early { await TestWait.until { model.stage == .ready } } else { #expect(model.stage == .done(model.result!)) }
    }

    @Test("after Check Again beside Use, Back to Result brings the last result back until the new check starts: while it waits to play, and once it's ready")
    func backToResult() async {
        let world = World()
        let model = await AddAppModel.ready(on: world)
        model.startCheck()
        await TestWait.until { world.panel == ["shown"] }
        let closed = CheckResult(
            ways: [CheckResult.WayResult(kind: .menu, mark: .none), CheckResult.WayResult(kind: .panel, mark: .works)],
            setup: PlayerSetup(bundleID: "com.example.player", name: "Player", appURL: URL(filePath: "/Applications/Player.app"),
                               ways: [.panel(rememberedRow: nil)]),
            windowsClosed: true)
        world.run.finish(.finished(closed))
        await TestWait.until { model.result != nil }
        #expect(!model.canGoBackToResult)

        world.playing = false
        model.checkAgain()
        #expect(model.result == nil && model.canGoBackToResult) // waiting for it to play
        model.backToResult()
        #expect(model.result == closed && !model.canGoBackToResult && model.state(of: .use) == .current)

        world.playing = true
        model.checkAgain()
        await TestWait.until { model.stage == .ready }
        #expect(model.canGoBackToResult)
        model.startCheck() // the new check started: no going back but by Stop
        #expect(!model.canGoBackToResult)
    }

    @Test("after Check Again beside Use, Change… asks before forgetting the result Back to Result would bring back; Back to Result is gone with the app moved, and stays once it quits")
    func backToResultEdges() async {
        let world = World()
        let model = await AddAppModel.ready(on: world)
        model.startCheck()
        await TestWait.until { world.panel == ["shown"] }
        world.run.finish(.finished(CheckResult(
            ways: [CheckResult.WayResult(kind: .menu, mark: .none), CheckResult.WayResult(kind: .panel, mark: .works)],
            setup: PlayerSetup(bundleID: "com.example.player", name: "Player", appURL: URL(filePath: "/Applications/Player.app"),
                               ways: [.panel(rememberedRow: nil)]),
            windowsClosed: true)))
        await TestWait.until { model.result != nil }

        world.playing = false
        model.checkAgain()
        #expect(model.result == nil && model.changeAppForgetsCheck)
        world.exists = false
        #expect(!model.canGoBackToResult)
        world.exists = true
        world.running = false
        await TestWait.until { model.appQuit }
        #expect(model.stage == .playTimedOut && model.canGoBackToResult)
    }

    @Test("after Check Again beside Use, the app quitting once it plays shows its quit step, as while it's waited for, Back to Result with it")
    func checkAgainQuitWhenReady() async {
        let world = World()
        let model = await AddAppModel.ready(on: world)
        model.startCheck()
        await TestWait.until { world.panel == ["shown"] }
        world.run.finish(.finished(CheckResult(
            ways: [CheckResult.WayResult(kind: .menu, mark: .none), CheckResult.WayResult(kind: .panel, mark: .works)],
            setup: PlayerSetup(bundleID: "com.example.player", name: "Player", appURL: URL(filePath: "/Applications/Player.app"),
                               ways: [.panel(rememberedRow: nil)]),
            windowsClosed: true)))
        await TestWait.until { model.result != nil }

        world.playing = true
        model.checkAgain()
        await TestWait.until { model.stage == .ready }
        world.running = false
        await TestWait.until { model.appQuit }
        #expect(model.stage == .playTimedOut && model.result == nil && model.canGoBackToResult)
    }

    @Test("after Check Again following a check with its windows closed, the play step waits for a window too, also when it closes again before the check; Back to Result forgets the wait")
    func checkAgainWaitsForWindow() async {
        let world = World()
        let model = await AddAppModel.ready(on: world)
        model.startCheck()
        await TestWait.until { world.panel == ["shown"] }
        world.run.finish(.finished(CheckResult(
            ways: [CheckResult.WayResult(kind: .page, mark: .noWindow), CheckResult.WayResult(kind: .panel, mark: .works)],
            setup: PlayerSetup(bundleID: "com.example.player", name: "Player", appURL: URL(filePath: "/Applications/Player.app"),
                               ways: [.panel(rememberedRow: nil)]),
            windowsClosed: true)))
        await TestWait.until { model.result != nil }

        world.playing = true
        world.windowOpen = false
        model.checkAgain()
        await TestWait.until { model.windowMissing }
        #expect(model.stage != .ready) // playing, but no window yet
        world.windowOpen = true
        await TestWait.until { model.stage == .ready }
        #expect(!model.windowMissing)
        // Its window closed again before the check: the wait for one (WA7), the warning closed.
        model.continueToCheck()
        let closed = world.warningsClosed
        world.windowOpen = false
        await TestWait.until { model.windowMissing }
        #expect(model.stage != .ready && world.warningsClosed == closed + 1)
        world.windowOpen = true
        await TestWait.until { model.stage == .ready }

        model.backToResult()
        #expect(!model.waitsForWindow)
    }

    /// How far a check that ended early got, for `checkAgainAfterEarlyEnd`.
    enum EarlyEndReach: CaseIterable {
        /// A way worked with its window in view.
        case workedInView
        /// The way tried with its window in view failed.
        case failedInView
        /// It stopped before the first try: no window state listed.
        case nothingTried
        /// The way couldn't be tried in any window state.
        case allUntested
        /// A way worked with its windows closed.
        case workedClosed
    }

    @Test("after Check Again following a check that ended early, the play step waits for a window when a way was tried with one: checked with none, a lesser result would replace it; not when none was tried, nor with its windows closed (W-4 of 1.4.22's review)",
          arguments: EarlyEndReach.allCases)
    func checkAgainAfterEarlyEnd(_ reach: EarlyEndReach) async {
        let world = World()
        let model = await AddAppModel.ready(on: world)
        model.startCheck()
        await TestWait.until { world.panel == ["shown"] }
        let worked = reach == .workedInView || reach == .workedClosed
        let states: [CheckResult.StateResult] = switch reach {
        case .workedClosed: [.init(state: .windowsClosed, outcome: .worked)]
        case .nothingTried: []
        case .workedInView, .failedInView, .allUntested:
            CheckResult.WindowState.trip.map {
                .init(state: $0, outcome: $0 != .visible || reach == .allUntested ? .untested : worked ? .worked : .failed)
            }
        }
        world.run.finish(.finished(CheckResult(
            ways: [CheckResult.WayResult(kind: .menu, mark: worked ? .works : reach == .failedInView ? .none : .notTried, states: states)],
            setup: worked ? PlayerSetup(bundleID: "com.example.player", name: "Player", appURL: URL(filePath: "/Applications/Player.app"),
                                        ways: [.menu(menuName: "Playback")]) : nil,
            windowsClosed: reach == .workedClosed, endedEarly: true)))
        await TestWait.until { model.result != nil }

        world.playing = true
        world.windowOpen = false
        model.checkAgain()
        await TestWait.until { model.windowMissing || model.stage == .ready }
        let waits = reach == .workedInView || reach == .failedInView
        #expect(model.windowMissing == waits && (model.stage == .ready) == !waits)
        #expect(model.canGoBackToResult)
        world.windowOpen = true
        await TestWait.until { model.stage == .ready }
        #expect(!model.windowMissing)
    }

    @Test("ready after Check Again with its windows closed, the window is looked for every 2 s, the app's quitting every 0.5 s")
    func readyWindowLooksSlower() async {
        let world = World()
        let model = await AddAppModel.ready(on: world)
        model.startCheck()
        await TestWait.until { world.panel == ["shown"] }
        world.run.finish(.finished(CheckResult(
            ways: [CheckResult.WayResult(kind: .page, mark: .noWindow), CheckResult.WayResult(kind: .panel, mark: .works)],
            setup: PlayerSetup(bundleID: "com.example.player", name: "Player", appURL: URL(filePath: "/Applications/Player.app"),
                               ways: [.panel(rememberedRow: nil)]),
            windowsClosed: true)))
        await TestWait.until { model.result != nil }
        world.playing = true
        model.checkAgain()
        await TestWait.until { model.stage == .ready }
        #expect(model.waitsForWindow)

        // A look at a window off screen reads the app and searches the other
        // desktops: 2 of 8 rounds of the watch, half a second apart.
        let sleep = ManualSleep()
        world.heldSleep = sleep
        await TestWait.until { sleep.sleeping == 1 }
        let looks = world.windowLooks
        for _ in 0..<8 {
            sleep.step()
            await TestWait.until { sleep.sleeping == 1 }
        }
        #expect(world.windowLooks - looks == 2)
        #expect(sleep.durations.allSatisfy { $0 == .milliseconds(500) })
        model.windowClosed() // the watch ends (its sleeps over at once would spin)
    }

    @Test("Check Again for Now Playing hidden waits for a window when a way was tried with one, as after an early end, the panel itself included; not after a check with its windows closed",
          arguments: [(CheckResult.WindowState.visible, true, true), (.visible, false, true), (.windowsClosed, true, false)])
    func checkAgainNowPlayingHidden(tried: CheckResult.WindowState, menuWorked: Bool, waits: Bool) async {
        let world = World()
        let model = await AddAppModel.ready(on: world)
        model.startCheck()
        await TestWait.until { world.panel == ["shown"] }
        let menu = menuWorked ? CheckResult.WayResult(kind: .menu, mark: .works, states: [.init(state: tried, outcome: .worked)])
            : CheckResult.WayResult(kind: .menu, mark: .notThere)
        world.run.finish(.finished(CheckResult(
            ways: [menu, CheckResult.WayResult(kind: .panel, mark: .menuBarHidden, states: [.init(state: tried, outcome: .failed)])],
            setup: menuWorked ? PlayerSetup(bundleID: "com.example.player", name: "Player", appURL: URL(filePath: "/Applications/Player.app"),
                                            ways: [.menu(menuName: "Playback")]) : nil,
            windowsClosed: tried == .windowsClosed)))
        await TestWait.until { model.result != nil }
        world.playing = true
        world.windowOpen = false
        model.checkAgain()
        await TestWait.until { model.windowMissing || model.stage == .ready }
        #expect(model.waitsForWindow == waits && model.windowMissing == waits && (model.stage == .ready) == !waits)
        world.windowOpen = true
        await TestWait.until { model.stage == .ready }
        #expect(!model.windowMissing)
    }

    @Test("Check Again beside Use that doesn't finish (stopped, or failed) brings the kept result back, Use with it", arguments: [true, false])
    func checkAgainUnfinished(stopped: Bool) async {
        let world = World()
        let model = await AddAppModel.ready(on: world)
        model.startCheck()
        await TestWait.until { world.panel == ["shown"] }
        world.run.finish(.finished(CheckResult(
            ways: [CheckResult.WayResult(kind: .menu, mark: .works), CheckResult.WayResult(kind: .panel, mark: .menuBarHidden)],
            setup: PlayerSetup(bundleID: "com.example.player", name: "Player", appURL: URL(filePath: "/Applications/Player.app"),
                               ways: [.menu(menuName: "Playback")]))))
        await TestWait.until { model.result != nil }
        let result = model.result
        world.run = FakeCheckRun()
        model.checkAgain()
        await TestWait.until { model.stage == .ready }
        model.startCheck()
        await TestWait.until { world.runs == 2 }
        world.run.finish(stopped ? .stopped : .failed(1))
        await TestWait.until { model.result != nil }
        #expect(model.result == result && model.state(of: .use) == .current)

        // Gone from the disk meanwhile: no Use for it, but why, with Change….
        world.run = FakeCheckRun()
        model.checkAgain()
        await TestWait.until { model.stage == .ready }
        model.startCheck()
        await TestWait.until { world.runs == 3 }
        world.exists = false
        world.running = false
        world.run.finish(.failed(1))
        await TestWait.until { model.stage == .failed }
        #expect(model.result == nil && model.failureReason == .appNotFound)
    }

    @Test("Check Again beside Use that ends with the app quit (nothing could be tried) brings the kept result back, Use with it, as one that doesn't finish does")
    func checkAgainAppQuit() async {
        let world = World()
        let model = await AddAppModel.ready(on: world)
        model.startCheck()
        await TestWait.until { world.panel == ["shown"] }
        world.run.finish(.finished(CheckResult(
            ways: [CheckResult.WayResult(kind: .menu, mark: .works), CheckResult.WayResult(kind: .panel, mark: .menuBarHidden)],
            setup: PlayerSetup(bundleID: "com.example.player", name: "Player", appURL: URL(filePath: "/Applications/Player.app"),
                               ways: [.menu(menuName: "Playback")]))))
        await TestWait.until { model.result != nil }
        let result = model.result
        world.run = FakeCheckRun()
        model.checkAgain()
        await TestWait.until { model.stage == .ready }
        model.startCheck()
        await TestWait.until { world.runs == 2 }
        world.running = false
        world.run.finish(.finished(CheckResult(ways: [], setup: nil)))
        await TestWait.until { model.result != nil }
        #expect(model.result == result && model.state(of: .use) == .current && model.failureReason == nil)
    }

    /// How a check again went, for `checkAgainEndedEarly`.
    enum EarlyEnd: CaseIterable {
        /// It stopped playing before the first try, after a check with a way that worked.
        case nothingTried
        /// As `nothingTried`, after a check where none worked.
        case nothingWorkedBefore
        /// It stopped once a way had been tried, and failed.
        case oneFailed
        /// It stopped once a way had worked.
        case oneWorked
        /// No way worked, but not because it stopped playing.
        case notEarly
    }

    @Test("Check Again beside Use whose app stops playing before a way works brings the kept result back, Use with it; not one where nothing worked, nor once a way worked (F-2, 2026-12-24)",
          arguments: EarlyEnd.allCases)
    func checkAgainEndedEarly(_ end: EarlyEnd) async {
        let world = World()
        let model = await AddAppModel.ready(on: world)
        model.startCheck()
        await TestWait.until { world.panel == ["shown"] }
        let setup = PlayerSetup(bundleID: "com.example.player", name: "Player", appURL: URL(filePath: "/Applications/Player.app"),
                                ways: [.menu(menuName: "Playback")])
        let before = CheckResult(ways: [CheckResult.WayResult(kind: .menu, mark: end == .nothingWorkedBefore ? .none : .works),
                                        CheckResult.WayResult(kind: .panel, mark: .menuBarHidden)],
                                 setup: end == .nothingWorkedBefore ? nil : setup)
        world.run.finish(.finished(before))
        await TestWait.until { model.result != nil }
        world.run = FakeCheckRun()
        model.checkAgain()
        await TestWait.until { model.stage == .ready }
        model.startCheck()
        await TestWait.until { world.runs == 2 }
        let menu: CheckResult.Mark = switch end {
        case .nothingTried, .nothingWorkedBefore: .notTried
        case .oneFailed, .notEarly: .none
        case .oneWorked: .works
        }
        let new = CheckResult(ways: [CheckResult.WayResult(kind: .menu, mark: menu), CheckResult.WayResult(kind: .panel, mark: .notTried)],
                              setup: end == .oneWorked ? setup : nil, endedEarly: end != .notEarly)
        world.run.finish(.finished(new))
        await TestWait.until { model.result != nil }
        let shown = end == .nothingTried || end == .oneFailed ? before : new
        #expect(model.result == shown && model.state(of: .use) == (shown.setup == nil ? .failed : .current))
        #expect(model.offersCheckAgain && model.resultBeforeCheckAgain == nil)
        #expect(world.kept.load(now: world.now)?.result == shown) // the window opened again shows the same
    }

    @Test("the way and the backup switches chosen in the last step come back with the kept result when Check Again stops, fails, ends with the app quit or ends early with nothing working, and stay with the window opened again; a new result starts without them (2026-12-24)",
          arguments: [(PlayerCheckEnd.stopped, true), (.failed(1), true), (.finished(CheckResult(ways: [], setup: nil)), false),
                      (.finished(CheckResult(ways: [], setup: nil, endedEarly: true)), true)])
    func choicesComeBack(_ end: PlayerCheckEnd, running: Bool) async {
        let world = World()
        let model = await AddAppModel.ready(on: world)
        let before = CheckResult(
            ways: [CheckResult.WayResult(kind: .menu, mark: .works), CheckResult.WayResult(kind: .page, mark: .noWindow),
                   CheckResult.WayResult(kind: .panel, mark: .works)],
            setup: PlayerSetup(bundleID: "com.example.player", name: "Player", appURL: URL(filePath: "/Applications/Player.app"),
                               ways: [.menu(menuName: "Playback"), .panel(rememberedRow: nil)]),
            windowsClosed: true)
        model.startCheck()
        await TestWait.until { world.panel == ["shown"] }
        world.run.finish(.finished(before))
        await TestWait.until { model.result != nil }
        model.choose(.panel) // not the recommended one
        model.backupSwitches = .notDefault

        world.run = FakeCheckRun()
        model.checkAgain()
        await TestWait.until { model.stage == .ready }
        model.startCheck()
        await TestWait.until { world.runs == 2 }
        world.running = running
        world.run.finish(end)
        await TestWait.until { model.result != nil }
        #expect(model.result == before && model.chosenWay == .panel && model.backupSwitches == .notDefault)
        model.windowClosed()
        world.running = true
        model.reset() // the window opened again: still chosen
        #expect(model.result == before && model.chosenWay == .panel && model.backupSwitches == .notDefault)

        // Checked again to its end, the same ways working: the recommended one, both switches on.
        world.run = FakeCheckRun()
        model.checkAgain()
        await TestWait.until { model.stage == .ready }
        model.startCheck()
        await TestWait.until { world.runs == 3 }
        world.run.finish(.finished(before))
        await TestWait.until { model.result != nil }
        #expect(model.chosenWay == .menu && model.backupSwitches == BackupSwitches())
    }

    @Test("permissions read for an app no longer chosen once they come never show: the app chosen meanwhile has its own")
    func permissionsOfAnotherApp() async throws {
        let world = World()
        let model = await AddAppModel.ready(on: world)
        let chosen = try #require(model.chosen)
        let other = try #require(world.apps.first { $0 != chosen })
        world.permissions.accessibility = false
        await model.refreshPermissions(for: other, scriptable: false)
        #expect(model.permissions.accessibility) // the chosen app's, as read before
        await model.refreshPermissions(for: chosen, scriptable: false)
        #expect(!model.permissions.accessibility)
    }

    @Test("after Skip at the Reopen step, Use doesn't ask to reopen it, also once the kept check is restored")
    func skippedReopen() async {
        let world = World()
        world.traits.needsLaunchOption = true
        world.runsWithOption = false
        world.playing = true
        let model = await AddAppModel.opened(on: world)
        model.continueWithApp()
        await TestWait.until { model.stage == .reopenAsked }
        model.skipReopen()
        await TestWait.until { model.stage == .ready }
        model.startCheck()
        await TestWait.until { world.panel == ["shown"] }
        world.run.finish(.finished(result))
        await TestWait.until { model.result != nil }
        model.windowClosed()
        let again = AddAppModel(world)
        again.reset()
        #expect(again.steps.contains(.reopen) && again.reopenOutcome == .skipped)
        again.use()
        #expect(world.asksToReopen == [false])
    }
}
