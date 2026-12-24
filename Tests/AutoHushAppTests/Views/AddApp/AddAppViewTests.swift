import AppKit
import SwiftUI
import Testing
@testable import AutoHushApp
import AutoHushTestSupport
import CheckedPlayers

/// Add an App's window at its steps, drawn as the window draws it on
/// `World`'s stand-ins: no other test draws its Allow, Reopen and Use steps
/// (B4, the full check, 2026-10-27). `NSApp` gives the window its icon.
@Suite("Add an App's steps, drawn", .waitsTimeLimit, .application)
@MainActor
struct AddAppViewTests {
    /// The window's content drawn at the model's step.
    private func draws(_ model: AddAppModel) -> Bool {
        drawn(AddAppView(model: model, close: {}), width: AddAppView.width, height: 1000).height > 0
    }

    @Test("the Allow step draws Accessibility missing, then the others missing with Continue; an app that can't be scripted with its note, one that can (in AntiDot mode, Audio Recording not needed) with Automation's row",
          arguments: [(false, false), (true, true)])
    func allowStep(_ antiDot: Bool, _ scriptable: Bool) async {
        let world = World()
        world.antiDot = antiDot
        world.traits.scriptable = scriptable
        world.permissions = CheckPermissions(accessibility: false, audio: .denied)
        let model = await AddAppModel.opened(on: world)
        defer { model.windowClosed() } // its watch ends
        model.continueWithApp()
        await TestWait.until { model.stage == .allowing && model.permissions.audio == .denied }
        #expect(!model.permissions.neededAllowed && draws(model))
        world.permissions.accessibility = true
        await TestWait.until { model.permissions.neededAllowed }
        #expect(model.stage == .allowing && !model.permissions.missingOptional(antiDot: antiDot).isEmpty) // waits for Continue
        #expect(draws(model))
    }

    @Test("the Allow step draws Audio Recording allowed in System Settings, waiting for AutoHush to reopen")
    func allowStepAwaitsReopen() async {
        let world = World()
        world.permissions = CheckPermissions(accessibility: true, audio: .denied)
        world.heldSleep = ManualSleep() // the permissions read again only after the request
        let model = await AddAppModel.opened(on: world)
        defer { model.windowClosed() } // its watch ends
        model.continueWithApp()
        await TestWait.until { model.stage == .allowing && model.permissions.audio == .denied }
        model.request(.audioRecording)
        await TestWait.until { model.audioAwaitsReopen }
        #expect(draws(model))
    }

    @Test("the Reopen step draws asking, after a reopen that didn't go, and skipped, the app then waited for")
    func reopenStep() async {
        let world = World()
        world.traits.needsLaunchOption = true
        world.runsWithOption = false
        world.reopens = false // it didn't quit
        let model = await AddAppModel.opened(on: world)
        defer { model.windowClosed() }
        model.continueWithApp()
        await TestWait.until { model.stage == .reopenAsked }
        #expect(draws(model))
        model.reopen()
        await TestWait.until { model.reopenFailed }
        #expect(model.stage == .reopenAsked && draws(model))
        model.skipReopen()
        #expect(model.reopenOutcome == .skipped && model.currentStep == .play && draws(model))
    }

    @Test("the Use step draws the ways to choose, the recommended one that works only partly with its note in orange; or, none worked, Mute It Instead; with a line saying so when the check ended early",
          arguments: [true, false])
    func useStep(_ worked: Bool) async {
        let whole = await useStepHeight(worked: worked, endedEarly: false)
        let early = await useStepHeight(worked: worked, endedEarly: true)
        #expect(whole > 0 && early > whole)
    }

    /// The window's height once a check with a way that worked, or none, is done.
    private func useStepHeight(worked: Bool, endedEarly: Bool) async -> CGFloat {
        let found = CheckResult(
            ways: [CheckResult.WayResult(kind: .script, mark: .notThere), CheckResult.WayResult(kind: .menu, mark: .some, failedStates: [.hidden]),
                   CheckResult.WayResult(kind: .page, mark: .none), CheckResult.WayResult(kind: .panel, mark: .works)],
            setup: PlayerSetup(bundleID: "com.example.player", name: "Player", appURL: URL(filePath: "/Applications/Player.app"),
                               ways: [.menu(menuName: "Playback"), .panel(rememberedRow: nil)]), endedEarly: endedEarly)
        let none = CheckResult(ways: [CheckResult.WayResult(kind: .page, mark: .none)], setup: nil, endedEarly: endedEarly)
        let world = World()
        world.playing = true
        let model = await AddAppModel.opened(on: world)
        defer { model.windowClosed() }
        model.continueWithApp()
        await TestWait.until { model.stage == .ready }
        model.startCheck()
        await TestWait.until { world.panel == ["shown"] }
        if !worked { world.permissions.audio = .denied } // nothing to use, and it can't be muted yet either
        world.run.finish(.finished(worked ? found : none))
        await TestWait.until { model.result != nil }
        if worked {
            #expect(model.choosableWays == [.menu, .panel]) // the menu recommended, though it works only partly
        } else {
            await TestWait.until { !model.canMute }
            #expect(model.choosableWays.isEmpty && model.offersCheckAgain)
        }
        #expect(model.notesEarlyEnd == endedEarly) // the app stopped playing: said above the buttons, whether a way worked or not
        #expect(model.state(of: .use) == (worked ? .current : .failed))
        return drawn(AddAppView(model: model, close: {}), width: AddAppView.width, height: 1000).height
    }

    /// A step that went wrong, as the model leaves it (B-6 of 2026-11-27:
    /// no test drew these).
    enum Failure: CaseIterable {
        case appNotFound, appQuit, appQuitWithResult, didNotPlay, noWindow, waitsForWindow
        case stopped, checkFailed, checkFailedAppGone, stopping
    }

    @Test("the Play and Check steps draw each way they go wrong: the app gone (Change…), quit (Open, with Back to Result), not played or no window (Try Again), the check stopped (Check Again), failed (Show Log) or failed with the app gone (Change…), and Stop pressed",
          arguments: Failure.allCases)
    func failedSteps(_ failure: Failure) async {
        let world = World()
        world.hasLog = true
        let model = await AddAppModel.ready(on: world)
        defer { model.windowClosed() }
        let kept = KeptCheck(app: world.apps[0], result: CheckResult(ways: [CheckResult.WayResult(kind: .menu, mark: .works)], setup: nil),
                             at: world.now)
        switch failure {
        case .appNotFound:
            model.stage = .playTimedOut
            model.appQuit = true
            model.appNotFound = true
        case .appQuit:
            model.stage = .playTimedOut
            model.appQuit = true
        case .appQuitWithResult:
            model.stage = .playTimedOut
            model.appQuit = true
            model.checkAgainState = AddAppModel.CheckAgainState(resultBefore: kept, waitsForWindow: false)
        case .didNotPlay:
            model.stage = .playTimedOut
        case .noWindow:
            model.stage = .playTimedOut
            model.checkAgainState = AddAppModel.CheckAgainState(resultBefore: kept, waitsForWindow: true, windowMissing: true)
        case .waitsForWindow:
            model.stage = .waitingToPlay(since: world.now)
            model.checkAgainState = AddAppModel.CheckAgainState(resultBefore: kept, waitsForWindow: true, windowMissing: true)
        case .stopped:
            model.stage = .stopped
        case .checkFailed:
            model.stage = .failed
            model.failureReason = .other
        case .checkFailedAppGone:
            model.stage = .failed
            model.failureReason = .appNotFound
        case .stopping:
            model.stage = .checking
            model.isStopping = true
        }
        let step: AddAppModel.Step = switch failure {
        case .appNotFound, .appQuit, .appQuitWithResult, .didNotPlay, .noWindow, .waitsForWindow: .play
        default: .check
        }
        #expect(model.currentStep == step)
        #expect(model.state(of: step) == (failure == .waitsForWindow || failure == .stopping ? .current : .failed))
        if failure == .appQuitWithResult || failure == .noWindow { #expect(model.canGoBackToResult) }
        #expect(draws(model))
    }
}

