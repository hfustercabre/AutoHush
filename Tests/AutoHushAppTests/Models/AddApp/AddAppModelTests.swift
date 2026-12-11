import Foundation
import Testing
@testable import AutoHushApp
import AutoHushKit
import AutoHushTestSupport
import CheckedPlayers
import WebAppPlayers

@MainActor
@Suite("AddAppModel", .waitsTimeLimit)
struct AddAppModelTests {
    let result = CheckResult(
        ways: [CheckResult.WayResult(kind: .menu, mark: .none), CheckResult.WayResult(kind: .panel, mark: .works)],
        setup: PlayerSetup(bundleID: "com.example.player", name: "Player", appURL: URL(filePath: "/Applications/Player.app"),
                           ways: [.panel(rememberedRow: nil)]))
    /// `result` as Use keeps it: the panel, with how it did in the check.
    var usedResult: CheckResult {
        var used = result
        used.setup?.wayResults = [CheckResult.WayResult(kind: .panel, mark: .works)]
        return used
    }

    @Test("the app playing in Now Playing is picked, or the only one there; the others that can play come after those in Now Playing")
    func choosing() async {
        let world = World()
        let model = await AddAppModel.opened(on: world)
        #expect(model.selectedID == "com.example.player")
        #expect(model.shownApps.inNowPlaying.map(\.name) == ["Player"])
        #expect(model.shownApps.others.map(\.name) == ["Other"])
        model.search = "oth"
        #expect(model.shownApps.inNowPlaying.isEmpty && model.shownApps.others.map(\.name) == ["Other"])
        #expect(model.steps == [.choose, .allow, .play, .check, .use] && model.number(of: .play) == 3)
        #expect(model.state(of: .choose) == .current && model.state(of: .allow) == .todo)
        #expect(!model.canChangeApp) // nothing chosen yet

        // In the list's order, those in Now Playing first: the only one there is picked, playing or not.
        let paused = World()
        paused.apps[0].nowPlaying = false
        #expect(await AddAppModel.opened(on: paused).selectedID == "com.example.player")
        let none = World()
        none.apps[0].nowPlaying = nil
        #expect(await AddAppModel.opened(on: none).selectedID == nil)
    }

    @Test("↑ and ↓ in the search move the selection among the apps shown, staying at the ends, and say which app for VoiceOver (N10)")
    func movingTheSelection() async {
        let world = World()
        let model = await AddAppModel.opened(on: world)
        #expect(model.selectedID == "com.example.player")
        #expect(model.moveSelection(1)?.name == "Other" && model.selectedID == "com.example.other")
        #expect(model.moveSelection(1) == nil && model.selectedID == "com.example.other") // the last: it stays, nothing said
        #expect(model.moveSelection(-1)?.name == "Player")
        model.search = "oth" // only Other shown: from an app not shown, ↑ selects the last
        #expect(model.moveSelection(-1)?.name == "Other")
        // What VoiceOver hears: the row's words, its name first.
        let web = CheckableApp(bundleID: "com.example.web", name: "Sounds", url: URL(filePath: "/Applications/Sounds.app"),
                               nowPlaying: true, browserName: "Google Chrome")
        #expect(AddAppText.chooserSelection(web) == "Sounds, Google Chrome web app, Playing")
        #expect(AddAppText.chooserSelection(world.apps[1]) == "Other")
    }

    @Test("choosing in the list, or an app picked on the disk, goes on; Change… starts over with the list")
    func chooser() async {
        let world = World()
        let model = await AddAppModel.opened(on: world)
        model.openChooser()
        #expect(world.choosers == 1)
        model.chooseOther(at: URL(filePath: "/Applications/AutoHush.app"))
        #expect(model.otherAppProblem == .autoHush && model.stage == .choosing)
        model.chooseOther(at: URL(filePath: "/Applications/Picked.app"))
        #expect(model.chosen?.bundleID == "com.example.picked" && model.apps.contains { $0.bundleID == "com.example.picked" })
        await TestWait.until { model.canChangeApp } // past opening it
        model.changeApp()
        #expect(model.stage == .choosing && model.chosen == nil && world.choosers == 2)
        model.choose(world.apps[1])
        #expect(model.chosen?.bundleID == "com.example.other")
    }

    @Test("Fine-Tuning's Check Again… starts over on its app from another app's steps or result, that result still kept; on its own app, or while a check is under way, it stays (W-3)")
    func startOverOnApp() async {
        let picked = URL(filePath: "/Applications/Picked.app")
        // Its list open on another app: it's chosen there.
        let choosing = await AddAppModel.opened(on: World())
        choosing.openChooser()
        choosing.startOver(onAppAt: picked)
        #expect(choosing.chosen?.bundleID == "com.example.picked")

        // Another app's result, not yet used: from the first step on this one.
        let world = World()
        world.kept.save(KeptCheck(app: world.apps[0], result: result, at: world.now))
        let model = await AddAppModel.opened(on: world)
        #expect(model.result == result)
        model.startOver(onAppAt: picked)
        #expect(model.chosen?.bundleID == "com.example.picked" && model.result == nil && world.warningsClosed == 1)
        #expect(world.kept.load(now: world.now)?.app.bundleID == "com.example.player")
        // On this one already: as it is.
        await TestWait.until { model.canChangeApp }
        model.startOver(onAppAt: picked)
        #expect(model.chosen?.bundleID == "com.example.picked" && world.warningsClosed == 1)

        // Another app's steps, its warning open: closed, and on this one.
        let steps = World()
        let ready = await AddAppModel.ready(on: steps)
        ready.startOver(onAppAt: picked)
        #expect(ready.chosen?.bundleID == "com.example.picked" && steps.warningsClosed == 1)

        // A check under way: as it is.
        let checking = World()
        let running = await AddAppModel.ready(on: checking)
        running.startCheck()
        await TestWait.until { checking.panel == ["shown"] }
        running.startOver(onAppAt: picked)
        #expect(running.stage == .checking && running.chosen?.bundleID == "com.example.player" && checking.warningsClosed == 0)
    }

    @Test("Fine-Tuning's Check Again… on an app it can't read (moved or deleted since) starts over at the first step, its list open with why (F-7)")
    func startOverOnAppItCantRead() async {
        let world = World()
        world.kept.save(KeptCheck(app: world.apps[0], result: result, at: world.now))
        let model = await AddAppModel.opened(on: world)
        #expect(model.result == result)
        model.startOver(onAppAt: URL(filePath: "/Applications/AutoHush.app"))
        #expect(model.stage == .choosing && model.chosen == nil && model.otherAppProblem == .autoHush)
        #expect(world.choosers == 1 && world.warningsClosed == 1)
        #expect(world.kept.load(now: world.now)?.app.bundleID == "com.example.player") // still kept, as for another app
    }

    @Test("Check Again… on an app moved or deleted since, from the first step with its list closed, opens the list with why (N1)")
    func checkAgainOnMovedAppFromFirstStep() async {
        let moved = URL(filePath: "/Applications/Moved.app")
        for fromRelaunch in [false, true] { // Check Again…, or AutoHush reopened for it after Audio Recording
            let world = World()
            let model = await AddAppModel.opened(on: world)
            #expect(world.choosers == 0)
            if fromRelaunch { model.chooseOrListWhy(at: moved) } else { model.startOver(onAppAt: moved) }
            #expect(model.stage == .choosing && model.chosen == nil && model.otherAppProblem == .notFound)
            #expect(world.choosers == 1)
        }
    }

    @Test("the note stays when the apps, read as the window opens, are read after it and an app is picked for being in Now Playing (the 1.3.1 review's N-1)")
    func noteOutlastsAppsBeingRead() async {
        let world = World() // its first app is in Now Playing
        let model = AddAppModel(world)
        model.reset() // the window opened: its apps read later
        #expect(model.selectedID == nil)
        model.startOver(onAppAt: URL(filePath: "/Applications/Moved.app"))
        let shown = model.otherAppNote
        await model.loadApps()
        #expect(model.selectedID == world.apps[0].id && model.otherAppProblem == .notFound)
        #expect(model.otherAppNote == shown) // the same note, not heard again
        model.selectedID = world.apps[1].id // the user's pick still drops it
        #expect(model.otherAppProblem == nil)
    }

    @Test("the same note twice is a new note each time, so VoiceOver hears it again (the 1.3.1 review's WA-2)")
    func sameNoteTwice() async throws {
        let model = await AddAppModel.opened(on: World())
        let moved = URL(filePath: "/Applications/Moved.app")
        model.startOver(onAppAt: moved)
        let first = try #require(model.otherAppNote)
        model.startOver(onAppAt: moved) // its list cancelled, Check Again… again
        let second = try #require(model.otherAppNote)
        #expect(second.problem == .notFound && second.id != first.id)
        model.chooseOther(at: URL(filePath: "/Applications/AutoHush.app"))
        #expect(model.otherAppProblem == .autoHush && model.otherAppNote?.id != second.id)
    }

    @Test("Choose an App… opens the list without the note a cancelled pick left, and keeps the note of a list still open (the 1.3.2 review's C-2)")
    func chooseClearsOldNote() async {
        let world = World()
        let model = await AddAppModel.opened(on: world)
        model.openChooser()
        model.chooseOther(at: URL(filePath: "/Applications/AutoHush.app"))
        model.openChooser() // the list still open: only brought forward
        #expect(model.otherAppProblem == .autoHush)
        world.isChooserShown = false // Cancel
        model.openChooser()
        #expect(model.otherAppNote == nil && model.stage == .choosing)
    }

    @Test("an app picked on the disk stays listed and selected when the apps are read after it, an open that failed coming back to the list (the diff review's finding 1)")
    func pickOnDiskOutlastsAppsBeingRead() async throws {
        let world = World()
        world.running = false
        world.opens = false
        let model = AddAppModel(world)
        model.reset() // AutoHush reopened for the app: the window opens, its apps read later
        model.chooseOrListWhy(at: URL(filePath: "/Applications/Picked.app"))
        await model.loadApps()
        await TestWait.until { model.openFailed }
        #expect(model.stage == .choosing && model.selectedID == "com.example.picked")
        #expect(model.apps.contains { $0.id == "com.example.picked" })
        // Gone from the disk since: no longer listed.
        world.exists = false
        await model.loadApps()
        #expect(!model.apps.contains { $0.id == "com.example.picked" })
        // Picked again in a later opening, whose list still holds it from the
        // last one (Check Again…): kept when the apps are read (the 1.3.2
        // review's C-1).
        world.exists = true
        model.reset()
        model.chooseOther(at: URL(filePath: "/Applications/Picked.app"))
        await model.loadApps()
        model.reset() // closed and opened again by Check Again…: its old list kept until read
        #expect(model.apps.contains { $0.id == "com.example.picked" })
        model.startOver(onAppAt: URL(filePath: "/Applications/Picked.app"))
        await TestWait.until { model.openFailed }
        await model.loadApps()
        #expect(model.selectedID == "com.example.picked" && model.apps.contains { $0.id == "com.example.picked" })

        // Picked from the last opening's list while the apps are read again
        // (the 1.3.2 diff review's R-1).
        model.reset()
        model.isLoadingApps = true
        model.choose(try #require(model.apps.first { $0.id == "com.example.picked" }))
        await TestWait.until { model.openFailed }
        await model.loadApps()
        #expect(model.selectedID == "com.example.picked" && model.apps.contains { $0.id == "com.example.picked" })

        // There again, but the window opened again: only the apps read.
        world.exists = true
        model.reset()
        await model.loadApps()
        #expect(!model.apps.contains { $0.id == "com.example.picked" })
    }

    @Test("another app selected in the list drops Other App…'s warning, which was about the app picked on the disk")
    func selectionDropsOtherAppWarning() async {
        let world = World()
        let model = await AddAppModel.opened(on: world)
        model.openChooser()
        model.chooseOther(at: URL(filePath: "/Applications/AutoHush.app"))
        #expect(model.otherAppProblem == .autoHush)
        model.selectedID = world.apps[1].id
        #expect(model.otherAppProblem == nil)
    }

    @Test("an app that isn't open is opened, with its launch option when it needs one; one that doesn't open says so, back at the first step")
    func opening() async {
        let world = World()
        world.running = false
        world.traits.needsLaunchOption = true
        let model = await AddAppModel.opened(on: world)
        model.continueWithApp()
        #expect(model.stage == .opening && !model.canChangeApp)
        await TestWait.until { model.currentStep != .choose }
        #expect(world.opened.map(\.1) == [true])
        #expect(!model.needsReopen)

        let failing = World()
        failing.running = false
        failing.opens = false
        let unopened = await AddAppModel.opened(on: failing)
        unopened.continueWithApp()
        await TestWait.until { unopened.openFailed }
        #expect(unopened.stage == .choosing && failing.opened.count == 1 && unopened.canContinueWithApp)
    }

    @Test("an app's opening called off by Check Again… on another app: its late answer about the launch option asks no Reopen for the other (app-models-2)")
    func calledOffOpeningAsksNoReopen() async {
        let world = World()
        world.traits.needsLaunchOption = true
        world.runsWithOption = false // running without it
        let held = ManualSleep()
        world.heldLaunchOptionRead = held
        let model = await AddAppModel.opened(on: world)
        model.continueWithApp()
        await TestWait.until { held.sleeping == 1 }
        world.traits.needsLaunchOption = false // the next app needs none
        model.startOver(onAppAt: URL(filePath: "/Applications/Picked.app"))
        held.timeIsUp()
        await TestWait.until { world.launchOptionAnswers == 1 }
        await TestWait.until { if case .waitingToPlay = model.stage { true } else { false } }
        for _ in 0..<5 { await Task.yield() }
        #expect(model.chosen?.bundleID == "com.example.picked")
        #expect(!model.needsReopen)
    }

    @Test("permissions are watched until all are allowed; then it waits for the app to play, and it's ready once it plays")
    func permissionsThenPlaying() async {
        let world = World()
        world.permissions.accessibility = false
        let model = await AddAppModel.opened(on: world)
        model.continueWithApp()
        await TestWait.until { model.stage == .allowing && model.permissions.accessibility == false }
        #expect(model.state(of: .allow) == .current)
        world.permissions.accessibility = true
        await TestWait.until { model.currentStep == .play }
        #expect(model.state(of: .allow) == .done)
        world.playing = true
        await TestWait.until { model.stage == .ready }
        #expect(model.state(of: .check) == .current)
    }

    @Test("without Audio Recording it waits, then Continue goes on; without Accessibility it can't")
    func optionalPermissions() async {
        let world = World()
        world.permissions = CheckPermissions(accessibility: false, audio: .denied)
        let model = await AddAppModel.opened(on: world)
        model.continueWithApp()
        await TestWait.until { model.stage == .allowing && model.permissions.audio == .denied }
        #expect(!model.permissions.neededAllowed && model.permissions.missingOptional(antiDot: false) == [.audioRecording])
        model.continueWithoutAll()
        #expect(model.stage == .allowing)
        world.permissions.accessibility = true
        await TestWait.until { model.permissions.neededAllowed }
        #expect(model.stage == .allowing) // not everything is allowed: it waits for Continue
        model.continueWithoutAll()
        #expect(model.currentStep == .play)
    }

    @Test("an app that can be scripted needs Automation too")
    func automation() async {
        let world = World()
        world.traits.scriptable = true
        let model = await AddAppModel.opened(on: world)
        model.continueWithApp()
        await TestWait.until { model.permissions.automation == .notAsked }
        #expect(model.stage == .allowing)
        world.permissions.automation = .allowed
        await TestWait.until { model.currentStep == .play }
    }

    @Test("an Electron app opened without its option asks before reopening, again when it didn't quit; Skip goes on without")
    func reopening() async {
        let world = World()
        world.traits.needsLaunchOption = true
        world.runsWithOption = false
        let model = await AddAppModel.opened(on: world)
        model.continueWithApp()
        await TestWait.until { model.stage == .reopenAsked }
        #expect(model.steps.contains(.reopen) && world.reopened == 0)
        #expect(model.number(of: .reopen) == 3 && model.number(of: .play) == 4 && model.canChangeApp)
        world.reopens = false // it didn't quit
        model.reopen()
        #expect(model.stage == .reopening && !model.canChangeApp)
        await TestWait.until { model.reopenFailed }
        #expect(model.stage == .reopenAsked && world.reopened == 1)
        world.reopens = true
        model.reopen()
        #expect(!model.reopenFailed)
        await TestWait.until { model.currentStep == .play }
        #expect(world.reopened == 2 && model.reopenOutcome == .reopened)

        let other = World()
        other.traits.needsLaunchOption = true
        other.runsWithOption = false
        let skipping = await AddAppModel.opened(on: other)
        skipping.continueWithApp()
        await TestWait.until { skipping.stage == .reopenAsked }
        skipping.skipReopen()
        #expect(skipping.reopenOutcome == .skipped && skipping.currentStep == .play && other.reopened == 0)
    }

    @Test("its wait for the app to play is timed by SteadyClock unless it's given a clock; the kept check's dates stay the wall clock's (L-1 of the 1.4.17 review's fixes)")
    func playWaitOnSteadyClock() {
        let world = World()
        let model = AddAppModel(reader: world, helper: world, host: world, presenter: world, keptChecks: world.kept)
        SteadyClock.$testShift.withValue({ 86_400 }) { // a day ahead of the wall clock
            #expect(abs(model.waitClock().timeIntervalSinceNow - 86_400) < 60)
            #expect(abs(model.now().timeIntervalSinceNow) < 60)
            // The countdown reads the wait's clock: a full wait left at its start (R2-1).
            #expect(abs(model.playTimeLeft(since: model.waitClock()) - AddAppModel.playWait) < 5)
        }
    }

    @Test("it gives up waiting for the app to play after 2 minutes, as the window says; Try Again waits again")
    func playTimeout() async {
        let world = World()
        let model = await AddAppModel.opened(on: world)
        model.continueWithApp()
        await TestWait.until { model.currentStep == .play }
        world.now = world.now.addingTimeInterval(AddAppModel.playWait)
        await TestWait.until { model.stage == .playTimedOut }
        #expect(model.state(of: .play) == .failed)
        let minutes = "\(Int(AddAppModel.playWait / 60)) minutes"
        #expect(AddAppText.playWaits.contains(minutes) && AddAppText.didNotPlay("Player").contains(minutes))
        world.playing = true
        model.waitForPlaying()
        await TestWait.until { model.stage == .ready }
    }
}
