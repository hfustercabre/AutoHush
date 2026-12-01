import AppKit
import Foundation
import SwiftUI
import Testing
@testable import AutoHushApp
import AutoHushKit
import AutoHushTestSupport

extension AppDelegateTests {
    // MARK: - Players that learn

    @MainActor
    @Test("choosing a web app AutoHush must learn asks for it in a window, which shows the steps and closes once learned")
    func learningWindow() async {
        let scratch = Scratch()
        let webApp = scratch.offerWebApp(.learning(hasPlayed: false))
        let (sut, _) = makeSUT(scratch)
        #expect(sut.status.learning == nil)
        #expect(sut.status.playerOptions.map(\.kind) == [.app, .safariWebApp])

        sut.choosePlayer(webApp.bundleID)
        #expect(scratch.learningWindow.isOpen)
        #expect(sut.status.learning == .learning(hasPlayed: false))
        #expect(sut.settingsModel.learning == .learning(hasPlayed: false))

        webApp.set(.learning(hasPlayed: true))
        await TestWait.until { sut.settingsModel.learning == .learning(hasPlayed: true) }

        webApp.set(.learned)
        await TestWait.until { !scratch.learningWindow.isOpen }
        #expect(sut.status.learning == .learned)
        #expect(!scratch.learningWindow.isOpen && sut.status.canLearnControlsAgain)

        sut.choosePlayer(Players.first)
        #expect(sut.status.learning == nil)
        sut.choosePlayer(webApp.bundleID) // learned already: no window
        #expect(scratch.learningWindow.shownCount == 1)
    }

    @MainActor
    @Test("Learn Again while Add a Web App adds one asks first: Cancel keeps the add, Stop Adding stops it and learns", arguments: [false, true])
    func learnAgainWhileAdding(stops: Bool) async {
        let scratch = Scratch()
        let webApp = scratch.offerWebApp(.learned)
        scratch.maker = FakeWebAppMaker(.success(MadeWebApp(bundleID: "com.apple.Safari.WebApp.NEW", name: "Quartet",
                                                            url: URL(fileURLWithPath: "/Users/test/Applications/Quartet.app"), alreadyThere: false)))
        let (sut, _) = makeSUT(scratch)
        sut.choosePlayer(webApp.bundleID)
        await TestWait.until { sut.status.learning == .learned }
        let asked = CallLog()
        sut.runAlert = { alert in
            asked.calls.append(alert.messageText)
            return stops ? .alertFirstButtonReturn : .alertSecondButtonReturn
        }
        sut.addWebApp.show()
        sut.addWebApp.model.address = "play.quartet.example"
        sut.addWebApp.model.continueTapped()
        await TestWait.until { sut.addWebApp.model.phase == .readyToAdd(site: "play.quartet.example") } // waits for Add to Dock

        sut.learnControlsAgain()
        await TestWait.until { asked.calls == ["Stop Adding play.quartet.example?"] }
        if stops {
            await TestWait.until { scratch.learningWindow.isOpen && !scratch.addWindow.isOpen }
        } else {
            #expect(scratch.addWindow.isOpen && sut.addWebApp.adding != nil && !scratch.learningWindow.isOpen)
            sut.addWebApp.close()
        }
    }

    @MainActor
    @Test("Learn Again's Stop Adding, once Add a Web App's web app is made and looked for, stops the add: listed later, it isn't chosen")
    func learnAgainStopsAddOnceMade() async {
        let scratch = Scratch()
        let webApp = scratch.offerWebApp(.learned)
        let url = URL(fileURLWithPath: "/Users/test/Applications/Quartet.app")
        let made = MockLearningPlayer(bundleID: "com.apple.Safari.WebApp.NEW", name: "Quartet", status: .learned, installedURL: url)
        let found = scratch.webAppsFound
        found.value = [webApp] // macOS doesn't list the one made yet
        scratch.players = MusicPlayerCatalog(players: [scratch.first], found: { found.value })
        scratch.installed.insert(made.bundleID)
        scratch.maker = FakeWebAppMaker(.success(MadeWebApp(bundleID: made.bundleID, name: "Quartet", url: url, alreadyThere: true)))
        let (sut, _) = makeSUT(scratch, madeWebAppWait: .milliseconds(200))
        sut.choosePlayer(webApp.bundleID)
        await TestWait.until { sut.status.learning == .learned }
        sut.runAlert = { _ in .alertFirstButtonReturn } // Stop Adding
        sut.addWebApp.show()
        sut.addWebApp.model.address = "play.quartet.example"
        sut.addWebApp.model.continueTapped()
        await TestWait.until { sut.addWebApp.model.madeBundleID == made.bundleID } // made: looked for until listed
        let adding = sut.addWebApp.adding

        sut.learnControlsAgain()
        await TestWait.until { scratch.learningWindow.isOpen }
        found.value = [webApp, made] // listed now: a look still under way would choose it
        await adding?.value
        #expect(sut.status.chosenPlayerID == webApp.bundleID)
        #expect(sut.addWebApp.adding == nil)
    }

    @MainActor
    @Test("an add cancelled while its web app just made waits to be looked for again doesn't choose it, though it's listed by then")
    func cancelledWhileLookingForWebApp() async {
        let scratch = Scratch()
        let (webApp, _) = scratch.makesWebApp(named: "Quartet", status: .learned)
        scratch.maker.onMake = {} // macOS doesn't list it yet
        let sleep = ManualSleep()
        let (sut, _) = makeSUT(scratch, madeWebAppWait: .seconds(30), madeWebAppSleep: sleep.sleep)
        sut.addWebApp.show()
        sut.addWebApp.model.address = "play.quartet.example"
        sut.addWebApp.model.continueTapped()
        await TestWait.until { sut.addWebApp.model.phase == .readyToAdd(site: "play.quartet.example") }
        sut.addWebApp.model.addTapped()
        await TestWait.until { !scratch.opened.isEmpty } // made and opened: chosen once, then looked for again
        await TestWait.until { sleep.sleeping == 1 } // its next look, half a minute away
        #expect(sleep.durations == [.seconds(30)])
        let adding = sut.addWebApp.adding

        scratch.webAppsFound.value = [webApp] // listed now
        sut.addWebApp.cancel() // the window's Cancel: the wait ends at once
        await adding?.value
        #expect(sut.status.chosenPlayerID == Players.first)
    }

    @MainActor
    @Test("a web app's controls are learned afresh in a new window, which replaces an open one; closed before It's Playing, what it learned stays")
    func learnControlsAgain() async {
        let scratch = Scratch()
        let webApp = scratch.offerWebApp(.learned)
        let (sut, _) = makeSUT(scratch)
        sut.choosePlayer(webApp.bundleID)
        await TestWait.until { sut.status.learning == .learned }
        #expect(!scratch.learningWindow.isOpen)
        #expect(sut.status.canLearnControlsAgain)
        #expect(sut.settingsModel.canLearnControlsAgain)

        sut.learnControlsAgain()
        await TestWait.until { scratch.learningWindow.isOpen && sut.status.learning == .relearning }
        #expect(webApp.learnAgainCount == 1)
        #expect(scratch.learningWindowsMade == 1)
        #expect(sut.status.canLearnControlsAgain)
        #expect(sut.settingsModel.learning == .relearning) // still learned: the Controls row says so

        // Later, or the close button, before It's Playing: what it learned stays.
        scratch.learningWindow.close()
        await scratch.watchUntil { sut.status.learning == .learned }
        #expect(webApp.keepLearnedCount == 1)

        // Again, and It's Playing taken (the player forgets then); then again
        // while the window is open: it closes, a new one starts over, and
        // closing the old one keeps nothing.
        sut.learnControlsAgain()
        await TestWait.until { scratch.learningWindow.isOpen && sut.status.learning == .relearning }
        webApp.set(.learning(hasPlayed: true))
        await TestWait.until { sut.settingsModel.learning == .learning(hasPlayed: true) }
        sut.learnControlsAgain()
        #expect(!scratch.learningWindow.isOpen) // the old one, closed at once
        // The new window and the player's new status come by separate tasks, in either order.
        await TestWait.until { scratch.learningWindow.isOpen && sut.settingsModel.learning == .learning(hasPlayed: false) }
        #expect(webApp.learnAgainCount == 3)
        #expect(scratch.learningWindowsMade == 3)
        #expect(webApp.keepLearnedCount == 1)
        #expect(sut.settingsModel.learning == .learning(hasPlayed: false))

        sut.choosePlayer(Players.first) // a player that learns nothing
        #expect(!sut.status.canLearnControlsAgain)
        #expect(!sut.settingsModel.canLearnControlsAgain)
    }

    @MainActor
    @Test("learning a web app's controls opens it when it isn't running, as adding it does; a running one is left as it is")
    func learningOpensWebApp() async {
        let scratch = Scratch()
        let webApp = scratch.offerWebApp(.learned)
        let (sut, _) = makeSUT(scratch)
        sut.choosePlayer(webApp.bundleID)
        await TestWait.until { sut.status.learning == .learned }
        #expect(scratch.opened.isEmpty)

        sut.learnControlsAgain()
        await TestWait.until { scratch.learningWindow.isOpen && scratch.opened.count == 1 }
        #expect(scratch.opened.count == 1)

        scratch.learningWindow.close()
        scratch.running.insert(webApp.bundleID)
        sut.learnControlsAgain()
        await scratch.watchUntil { scratch.learningWindow.isOpen }
        // Closed again, and not running: opened, after any open the running
        // one could have asked for, which would make it three.
        scratch.learningWindow.close()
        scratch.running.remove(webApp.bundleID)
        sut.learnControlsAgain()
        await scratch.watchUntil { scratch.opened.count >= 2 }
        #expect(scratch.opened.count == 2) // running: not opened again
    }

    @MainActor
    @Test("learning again closes Add a Web App, which floats in the same corner, whatever its step")
    func learnAgainClosesAdd() async {
        let scratch = Scratch()
        let webApp = scratch.offerWebApp(.learned)
        let (sut, _) = makeSUT(scratch)
        sut.choosePlayer(webApp.bundleID)
        await TestWait.until { sut.status.learning == .learned }
        sut.addWebApp.show() // another site's address being typed
        #expect(scratch.addWindow.isOpen)

        sut.learnControlsAgain()
        #expect(!scratch.addWindow.isOpen)
        await TestWait.until { scratch.learningWindow.isOpen }
    }

    @MainActor
    @Test("learning again, the window closed while the web app's button was missing still keeps what it learned")
    func keepLearnedWhileButtonMissing() async {
        let scratch = Scratch()
        let webApp = scratch.offerWebApp(.learned)
        let (sut, _) = makeSUT(scratch)
        sut.choosePlayer(webApp.bundleID)
        await TestWait.until { sut.status.learning == .learned }
        sut.learnControlsAgain()
        await TestWait.until { scratch.learningWindow.isOpen && sut.status.learning == .relearning }

        webApp.set(.learning(hasPlayed: false)) // its button went missing meanwhile
        await TestWait.until { sut.status.learning == .learning(hasPlayed: false) }
        scratch.learningWindow.close() // Later
        await scratch.watchUntil { webApp.keepLearnedCount == 1 } // the player decides: it was learning again
    }

    @MainActor
    @Test("while a permission is missing, the learning window asks for it first, and the card's Controls row stays")
    func learningWaitsForPermission() async {
        let scratch = Scratch()
        let webApp = scratch.offerWebApp(.learning(hasPlayed: false))
        let (sut, _) = makeSUT(scratch)
        sut.session.launch()

        sut.choosePlayer(webApp.bundleID)
        await TestWait.until { sut.status.health == .needsPermission(.accessibility(player: "Yodel Music")) }
        #expect(scratch.learningWindow.isOpen) // with the permission as its first step
        #expect(sut.status.canLearnControlsAgain) // the card's Controls row stays

        webApp.setFailVerify(nil) // allowed: the retry starts monitoring
        await TestWait.until { sut.status.health == .ready }
        #expect(sut.settingsModel.learning == .learning(hasPlayed: false))
        #expect(scratch.learningWindow.shownCount == 1)
    }

    @MainActor
    @Test("a web app that isn't running yet still opens the learning window, which says to play it")
    func learningWindowForPlayerNotRunning() async {
        let scratch = Scratch()
        let webApp = scratch.offerWebApp(.learning(hasPlayed: false))
        webApp.setFailVerify(.playerNotRunning)
        let (sut, _) = makeSUT(scratch)
        sut.session.launch()

        sut.choosePlayer(webApp.bundleID)
        await TestWait.until { sut.status.health == .playerClosed("Yodel Music isn’t running") }
        #expect(scratch.learningWindow.isOpen)
    }

    @MainActor
    @Test("a web app's controls not learned: calm while the learning window shows the steps, orange with Learn Controls… once it's closed")
    func controlsNotLearned() async {
        let scratch = Scratch()
        let webApp = scratch.offerWebApp(.learning(hasPlayed: false))
        webApp.setFailVerify(nil) // it can be controlled
        let (sut, _) = makeSUT(scratch)
        sut.session.launch()
        sut.choosePlayer(webApp.bundleID)
        await TestWait.until { sut.status.isReady }
        #expect(scratch.learningWindow.isOpen && sut.status.learningStepsShown)
        #expect(!sut.status.controlsNotLearned && !sut.settingsModel.cardFixes.learnControls && sut.settingsModel.showsControlsRow)

        scratch.learningWindow.close() // Later: the window watch's next round sees it closed
        await scratch.watchUntil { !sut.status.learningStepsShown }
        #expect(sut.status.controlsNotLearned && sut.status.statusLine == "Controls not learned")
        #expect(sut.settingsModel.cardFixes.learnControls && !sut.settingsModel.showsControlsRow)

        sut.learnControlsAgain() // the chip: a new learning window
        await TestWait.until { scratch.learningWindow.isOpen }
        #expect(sut.status.learningStepsShown && !sut.status.controlsNotLearned)
    }

    @MainActor
    @Test("a web app added from its address is chosen and opened, its steps shown in the add window, which closes once learned")
    func addWebApp() async {
        let scratch = Scratch()
        let (webApp, appURL) = scratch.makesWebApp(named: "Quartet")
        let (sut, _) = makeSUT(scratch)

        sut.addWebApp.show()
        #expect(scratch.addWindow.isOpen)
        sut.addWebApp.model.address = "play.quartet.example"
        sut.addWebApp.model.continueTapped()
        await TestWait.until { sut.addWebApp.model.phase == .readyToAdd(site: "play.quartet.example") }
        #expect(scratch.webAppsFound.value.isEmpty) // nothing's added before the user clicks Add to Dock
        sut.addWebApp.model.addTapped()
        await TestWait.until { sut.status.chosenPlayerID == webApp.bundleID && !scratch.opened.isEmpty }
        #expect(sut.status.chosenPlayerID == webApp.bundleID)
        #expect(sut.addWebApp.model.phase == .learning(name: "Quartet", alreadyThere: false))
        #expect(scratch.opened == [appURL])
        #expect(!scratch.learningWindow.isOpen) // the add window shows the steps
        #expect(sut.status.learningStepsShown && !sut.status.controlsNotLearned)

        webApp.set(.learned)
        await TestWait.until { !scratch.addWindow.isOpen }
    }

    @MainActor
    @Test("while Safari's dialog shows, the add window moves off it, and back once the web app is made")
    func addWindowOffTheDialog() async {
        let scratch = Scratch()
        let (webApp, _) = scratch.makesWebApp(named: "Quartet")
        let dialog = CGRect(x: 600, y: 120, width: 480, height: 300)
        scratch.maker.dialog = dialog
        let (sut, _) = makeSUT(scratch)

        sut.addWebApp.show()
        sut.addWebApp.model.address = "play.quartet.example"
        sut.addWebApp.model.continueTapped()
        await TestWait.until { sut.addWebApp.model.phase == .readyToAdd(site: "play.quartet.example") }
        sut.addWebApp.model.addTapped()
        await TestWait.until { sut.status.chosenPlayerID == webApp.bundleID && scratch.addWindow.moves.count == 2 }
        #expect(scratch.addWindow.obstacles == [dialog])
        #expect(scratch.addWindow.moves == ["aside", "back"])
    }

    @MainActor
    @Test("an add cancelled that ends late leaves the window off the dialog of the add under way since; a cancel brings it back at once")
    func cancelledAddEndsLate() async throws {
        let scratch = Scratch()
        _ = scratch.makesWebApp(named: "Quartet")
        let dialog = CGRect(x: 600, y: 120, width: 480, height: 300)
        scratch.maker.dialog = dialog
        let endAfterCancel = Gate(), whileDialogShows = Gate()
        scratch.maker.endAfterCancel = endAfterCancel
        scratch.maker.whileDialogShows = whileDialogShows
        let (sut, _) = makeSUT(scratch)
        defer { Task { await endAfterCancel.open(); await whileDialogShows.open() } }

        sut.addWebApp.show()
        sut.addWebApp.model.address = "play.quartet.example"
        sut.addWebApp.model.continueTapped()
        await TestWait.until { sut.addWebApp.model.phase == .readyToAdd(site: "play.quartet.example") }
        // Stopped for a suggested web app's tile, as its alert asks; its browser step ends late.
        sut.addWebApp.cancel()
        sut.addWebApp.show(address: "play.quartet.example")
        await TestWait.until { await endAfterCancel.waiting == 1 }

        sut.addWebApp.model.continueTapped() // the next add
        await TestWait.until { sut.addWebApp.model.phase == .readyToAdd(site: "play.quartet.example") }
        sut.addWebApp.model.addTapped()
        await TestWait.until { await whileDialogShows.waiting == 1 }
        #expect(scratch.addWindow.moves == ["aside"])

        await endAfterCancel.open() // the cancelled add ends now
        await TestWait.until { scratch.maker.wasCancelled }
        try await Task.sleep(for: .milliseconds(100)) // its end, on the main actor
        #expect(scratch.addWindow.moves == ["aside"]) // still off the dialog

        sut.addWebApp.cancel()
        #expect(scratch.addWindow.moves == ["aside", "back"]) // at once
    }

    /// What the user does while the add window says the web app made isn't found.
    enum WhileNotFound: CaseIterable, Sendable {
        case addressChanged, windowClosed
    }

    /// Quartet made as a web app from the add window, which macOS doesn't list
    /// yet: looked for a few times, then said to be missing. `listNow` has
    /// macOS list it, making it again finds it there, and AutoHush looks
    /// again, as the window watch does each second meanwhile.
    @MainActor
    private func webAppNotListed() async
        -> (scratch: Scratch, sut: AppDelegate, webApp: MockLearningPlayer, listNow: @MainActor () -> Void) {
        let scratch = Scratch()
        let (webApp, appURL) = scratch.makesWebApp(named: "Quartet")
        scratch.maker.onMake = {} // macOS doesn't list it
        let (sut, _) = makeSUT(scratch)

        sut.openAddWebApp() // the menu's Add a Web App…
        sut.addWebApp.model.address = "play.quartet.example"
        sut.addWebApp.model.continueTapped()
        await TestWait.until { sut.addWebApp.model.phase == .readyToAdd(site: "play.quartet.example") }
        sut.addWebApp.model.addTapped()
        await TestWait.until { sut.addWebApp.model.problem != nil }
        return (scratch, sut, webApp, {
            scratch.webAppsFound.value = [webApp]
            scratch.maker.result = .success(MadeWebApp(bundleID: webApp.bundleID, name: "Quartet", url: appURL, alreadyThere: true))
            sut.refreshPlayerOptions()
        })
    }

    @MainActor
    @Test("a web app made but not listed yet is looked for a few times; still missing, the add window says so and Continue tries again")
    func addedWebAppNotFound() async {
        let (scratch, sut, webApp, _) = await webAppNotListed()
        #expect(sut.addWebApp.model.problem == .notFound(name: "Quartet"))
        #expect(sut.addWebApp.model.phase == .entering)
        #expect(sut.addWebApp.model.address == "play.quartet.example") // Continue tries again
        #expect(sut.status.chosenPlayerID != webApp.bundleID)
        #expect(scratch.addWindow.isOpen)
    }

    @MainActor
    @Test("a web app made but said to be missing is added by itself once listed, which finds it there and chooses it")
    func addedWebAppFoundLater() async {
        let (_, sut, webApp, listNow) = await webAppNotListed()
        listNow()
        // Chosen, then the window moves on to learning: the two land a moment apart.
        await TestWait.until {
            sut.status.chosenPlayerID == webApp.bundleID && sut.addWebApp.model.phase == .learning(name: "Quartet", alreadyThere: true)
        }
        #expect(sut.addWebApp.model.problem == nil)
        #expect(sut.addWebApp.model.phase == .learning(name: "Quartet", alreadyThere: true),
                "learning: \(String(describing: sut.status.learning)), window open: \(sut.addWebApp.isOpen)")
    }

    @MainActor
    @Test("a web app made but said to be missing is no longer looked for once the address is changed or the window closed",
          arguments: WhileNotFound.allCases)
    func addedWebAppNoLongerLookedFor(meanwhile: WhileNotFound) async {
        let (scratch, sut, _, listNow) = await webAppNotListed()
        switch meanwhile {
        case .addressChanged: sut.addWebApp.model.address = "discs.example"
        case .windowClosed: scratch.addWindow.close()
        }
        listNow()
        #expect(sut.addWebApp.awaitingListing == nil) // no longer looked for
        sut.refreshPlayerOptions()
        await sut.session.waitUntilIdle()
        #expect(sut.status.chosenPlayerID == Players.first)
        #expect(sut.addWebApp.model.problem == .notFound(name: "Quartet"))
    }

    @MainActor
    @Test("a player chosen while a web app just made is looked for stays chosen, and nothing says the web app is missing")
    func playerChosenWhileLookingForWebApp() async {
        let scratch = Scratch()
        let (webApp, appURL) = scratch.makesWebApp(named: "Quartet")
        scratch.players = MusicPlayerCatalog(players: [scratch.first, scratch.second]) // macOS doesn't list it
        scratch.maker.result = .success(MadeWebApp(bundleID: webApp.bundleID, name: "Quartet", url: appURL, alreadyThere: true))
        let (sut, _) = makeSUT(scratch, madeWebAppWait: .milliseconds(30))

        sut.addWebApp.show()
        sut.addWebApp.model.address = "play.quartet.example"
        sut.addWebApp.model.continueTapped()
        await TestWait.until { sut.addWebApp.model.madeBundleID == webApp.bundleID }
        sut.choosePlayer(Players.second) // from the menu, meanwhile
        await TestWait.until { sut.addWebApp.adding == nil }
        #expect(sut.status.chosenPlayerID == Players.second)
        #expect(sut.addWebApp.model.problem == nil)
        #expect(!scratch.addWindow.isOpen) // its learning step would never move
    }

    /// Quartet added with Add a Web App opened from the welcome window, the
    /// permissions as `scratch` reports them: chosen, and the add window closed.
    @MainActor
    private func addWebAppFromWelcome(_ scratch: Scratch) async -> AppDelegate {
        let (webApp, _) = scratch.makesWebApp(named: "Quartet")
        scratch.installed.remove(Players.second)
        let (sut, _) = makeSUT(scratch, chosenPlayer: nil)
        sut.handleApplicationDidLaunch(bundleIdentifier: Players.first) // brings the welcome window
        #expect(sut.isShowingPlayerChooser)

        sut.addWebApp.show()
        sut.addWebApp.model.address = "play.quartet.example"
        sut.addWebApp.model.continueTapped()
        await TestWait.until { sut.addWebApp.model.phase == .readyToAdd(site: "play.quartet.example") }
        sut.addWebApp.model.addTapped()
        await TestWait.until { sut.status.chosenPlayerID == webApp.bundleID && !scratch.addWindow.isOpen }
        return sut
    }

    @MainActor
    @Test("added from the welcome window with nothing missing: the add window and the welcome window close, and learning follows")
    func addWebAppFromWelcomeAllowed() async {
        let scratch = Scratch()
        let sut = await addWebAppFromWelcome(scratch)
        await TestWait.until { !sut.isShowingPlayerChooser }
        #expect(!scratch.addWindow.isOpen)
        #expect(!sut.settingsModel.welcomeAsksPermissions)
        #expect(scratch.learningWindow.isOpen)
        #expect(scratch.chooser.shown == 1) // never brought back
    }

    @MainActor
    @Test("added from the welcome window with Audio Recording missing: the welcome window comes forward to ask, and learning follows its Done")
    func addWebAppFromWelcomeMissing() async {
        let scratch = Scratch()
        scratch.audio = .denied
        let sut = await addWebAppFromWelcome(scratch)
        await TestWait.until { sut.settingsModel.welcomeAsksPermissions }
        #expect(!scratch.addWindow.isOpen) // one window asks: the welcome window
        #expect(sut.isShowingPlayerChooser)
        #expect(scratch.chooser.shown == 2) // in front, above the web app just opened
        #expect(!scratch.learningWindow.isOpen)

        sut.finishWelcome()
        #expect(scratch.learningWindow.isOpen)
    }

    @MainActor
    @Test("a suggested web app clicked while Add a Web App adds another asks first: Stop Adding fills it in instead, Cancel keeps the add",
          arguments: [true, false])
    func suggestedWhileAdding(stops: Bool) async {
        let scratch = Scratch()
        _ = scratch.makesWebApp(named: "Quartet")
        scratch.players = MusicPlayerCatalog(players: [scratch.first], suggested: {
            [WebAppSuggestion(name: "Discs", address: "discs.example")]
        })
        let (sut, _) = makeSUT(scratch)
        let asked = CallLog()
        sut.runAlert = { alert in
            asked.calls.append(alert.messageText)
            return stops ? .alertFirstButtonReturn : .alertSecondButtonReturn
        }
        sut.addWebApp.show()
        sut.addWebApp.model.address = "play.quartet.example"
        sut.addWebApp.model.continueTapped()
        await TestWait.until { sut.addWebApp.model.phase == .readyToAdd(site: "play.quartet.example") } // waits for Add to Dock

        sut.choosePlayer(PlayerOption.suggestionID("discs.example"))
        await TestWait.until { asked.calls == ["Stop Adding play.quartet.example?"] }
        if stops {
            await TestWait.until { sut.addWebApp.adding == nil }
            #expect(sut.addWebApp.model.address == "discs.example" && sut.addWebApp.model.phase == .entering && scratch.addWindow.isOpen)
        } else {
            #expect(sut.addWebApp.adding != nil && sut.addWebApp.model.address == "play.quartet.example")
        }
        sut.addWebApp.close()
    }

    @MainActor
    @Test("a suggested web app clicked while its own site is added, typed another way, asks nothing: the add goes on")
    func suggestedWhileAddingItself() async {
        let scratch = Scratch()
        _ = scratch.makesWebApp(named: "Discs")
        scratch.players = MusicPlayerCatalog(players: [scratch.first], suggested: {
            [WebAppSuggestion(name: "Discs", address: "discs.example")]
        })
        let (sut, _) = makeSUT(scratch)
        let asked = CallLog()
        sut.runAlert = { alert in
            asked.calls.append(alert.messageText)
            return .alertSecondButtonReturn
        }
        sut.addWebApp.show()
        sut.addWebApp.model.address = "https://www.discs.example"
        sut.addWebApp.model.continueTapped()
        await TestWait.until { sut.addWebApp.adding != nil }
        sut.choosePlayer(PlayerOption.suggestionID("discs.example"))
        #expect(sut.addWebApp.adding != nil && sut.addWebApp.model.address == "https://www.discs.example")
        // An alert, on the main run loop's next turn, would have come before this.
        await withCheckedContinuation { done in RunLoop.main.perform(inModes: [.default]) { done.resume() } }
        #expect(asked.calls.isEmpty)
        sut.addWebApp.close()
    }

    @MainActor
    @Test("a suggested web app opens the add window filled in with its address, and the player stays")
    func suggestedWebApp() {
        let scratch = Scratch()
        scratch.players = MusicPlayerCatalog(players: [scratch.first], suggested: {
            [WebAppSuggestion(name: "Discs", address: "discs.example")]
        })
        let (sut, _) = makeSUT(scratch)
        let suggestion = PlayerOption.suggestionID("discs.example")
        #expect(sut.status.playerOptions.contains { $0.bundleID == suggestion && $0.webAddress == "discs.example" })

        sut.choosePlayer(suggestion)
        #expect(scratch.addWindow.isOpen)
        #expect(sut.addWebApp.model.address == "discs.example")
        #expect(sut.addWebApp.model.phase == .entering)
        #expect(sut.status.chosenPlayerID == Players.first)

        sut.addWebApp.model.address = "something else"
        sut.addWebApp.show() // the window's open: what's typed stays
        #expect(sut.addWebApp.model.address == "something else")
        sut.choosePlayer(suggestion) // another click fills it in again
        #expect(sut.addWebApp.model.address == "discs.example")
    }

    @MainActor
    @Test("a web app made moments ago is chosen from where it was found, before macOS knows it")
    func addWebAppFoundWhereMade() async {
        let scratch = Scratch()
        let (webApp, appURL) = scratch.makesWebApp(named: "Quartet", status: .learned)
        scratch.installed.remove(webApp.bundleID) // macOS doesn't know it
        let (sut, _) = makeSUT(scratch)
        sut.addWebApp.show()
        sut.addWebApp.model.address = "play.quartet.example"
        sut.addWebApp.model.continueTapped()
        await TestWait.until { sut.addWebApp.model.phase == .readyToAdd(site: "play.quartet.example") }
        sut.addWebApp.model.addTapped()
        await TestWait.until { sut.status.chosenPlayerID == webApp.bundleID } // not in `scratch.installed`: macOS doesn't know it
        #expect(sut.status.playerOptions.first { $0.bundleID == webApp.bundleID }?.appURL == appURL)
    }

    @MainActor
    @Test("closing the add window while it waits for Add to Dock cancels it: nothing is added")
    func addWebAppClosedBeforeTheClick() async {
        let scratch = Scratch()
        scratch.maker = FakeWebAppMaker(.success(MadeWebApp(bundleID: "x", name: "X", url: URL(fileURLWithPath: "/x.app"),
                                                            alreadyThere: false)))
        let made = Locked(false)
        scratch.maker.onMake = { made.value = true }
        let (sut, _) = makeSUT(scratch)
        sut.addWebApp.show()
        sut.addWebApp.model.address = "play.quartet.example"
        sut.addWebApp.model.continueTapped()
        await TestWait.until { sut.addWebApp.model.phase == .readyToAdd(site: "play.quartet.example") }
        let adding = sut.addWebApp.adding
        sut.addWebApp.model.windowClosed()
        #expect(sut.addWebApp.model.phase == .entering)
        await adding?.value // the cancelled add is over
        #expect(!made.value)
        #expect(scratch.opened.isEmpty)
    }

    @MainActor
    @Test("closing the add window while it adds cancels it; the next add isn't held up")
    func addWebAppCancelled() async {
        let scratch = Scratch()
        scratch.maker = FakeWebAppMaker(.failure(.notAWebAddress))
        scratch.maker.result = .success(MadeWebApp(bundleID: "x", name: "X", url: URL(fileURLWithPath: "/x.app"), alreadyThere: false))
        scratch.maker.waitsForCancel = true
        let (sut, _) = makeSUT(scratch)
        sut.addWebApp.show()
        sut.addWebApp.model.address = "play.quartet.example"
        sut.addWebApp.model.continueTapped()
        await TestWait.until { sut.addWebApp.model.phase == .opening }

        sut.addWebApp.model.windowClosed() // the window's Cancel, or its close button
        #expect(sut.addWebApp.model.phase == .entering)
        await TestWait.until { scratch.maker.wasCancelled }
        #expect(scratch.opened.isEmpty)
        #expect(sut.status.chosenPlayerID == Players.first)

        scratch.maker.waitsForCancel = false
        scratch.maker.result = .failure(.noAnswer(host: "play.quartet.example"))
        sut.addWebApp.show()
        sut.addWebApp.model.address = "play.quartet.example"
        sut.addWebApp.model.continueTapped()
        await TestWait.until { sut.addWebApp.model.problem != nil }
        #expect(sut.addWebApp.model.problem == .noAnswer(host: "play.quartet.example"))
    }

    @MainActor
    @Test("adding the web app already chosen and learned just closes the window")
    func addWebAppAlreadyChosen() async {
        let scratch = Scratch()
        let appURL = URL(fileURLWithPath: "/Users/test/Applications/Quartet.app")
        let webApp = MockLearningPlayer(bundleID: "com.apple.Safari.WebApp.NEW", name: "Quartet", status: .learned,
                                        installedURL: appURL)
        scratch.players = MusicPlayerCatalog(players: [scratch.first], found: { [webApp] })
        scratch.maker = FakeWebAppMaker(.success(MadeWebApp(bundleID: webApp.bundleID, name: "Quartet", url: appURL,
                                                            alreadyThere: true)))
        let (sut, _) = makeSUT(scratch, chosenPlayer: webApp.bundleID)
        #expect(sut.status.chosenPlayerID == webApp.bundleID)
        sut.addWebApp.show()
        sut.addWebApp.model.address = "play.quartet.example"
        sut.addWebApp.model.continueTapped()
        await TestWait.until { !scratch.addWindow.isOpen }
    }

    @MainActor
    @Test("the learned buttons of deleted web apps are forgotten; installed ones' are kept")
    func forgetsDeletedWebApps() {
        let scratch = Scratch()
        let appURL = URL(fileURLWithPath: "/Users/test/Applications/Quartet.app")
        let webApp = MockLearningPlayer(bundleID: "com.apple.Safari.WebApp.KEPT", name: "Quartet", status: .learned,
                                        installedURL: appURL)
        scratch.players = MusicPlayerCatalog(players: [scratch.first], found: { [webApp] })
        let store = InMemoryPreferenceStore()
        store.set([webApp.bundleID: ["play": "Play"], "com.apple.Safari.WebApp.GONE-\(UUID())": ["play": "Play"]],
                  forKey: Preferences.webAppButtonsKey)
        scratch.preferences = Preferences(store: store)
        _ = makeSUT(scratch)
        let kept = store.object(forKey: Preferences.webAppButtonsKey) as? [String: Any]
        #expect(kept.map { Array($0.keys) } == [webApp.bundleID])
    }

    @MainActor
    @Test("a web app that can't be added says why, and keeps the address to try again")
    func addWebAppFails() async {
        let scratch = Scratch()
        scratch.maker = FakeWebAppMaker(.failure(.noAnswer(host: "nowhere.example")))
        let (sut, _) = makeSUT(scratch)
        sut.addWebApp.show()
        sut.addWebApp.model.address = "nowhere.example"
        sut.addWebApp.model.continueTapped()
        await TestWait.until { sut.addWebApp.model.problem != nil }
        #expect(sut.addWebApp.model.problem == .noAnswer(host: "nowhere.example"))
        #expect(sut.addWebApp.model.phase == .entering)
        #expect(sut.addWebApp.model.address == "nowhere.example")
        #expect(sut.addWebApp.model.problemText?.contains("nowhere.example") == true)
        #expect(sut.status.chosenPlayerID == Players.first)
    }

    @MainActor
    @Test("a chosen web app that's deleted is no longer chosen: no Controls row, the status line asks for a player, and the welcome window opens")
    func chosenWebAppDeleted() async {
        let scratch = Scratch()
        let webApp = MockLearningPlayer(bundleID: "com.apple.Safari.WebApp.DELETED-\(UUID())", name: "Streamer",
                                        status: .learning(hasPlayed: false),
                                        installedURL: URL(fileURLWithPath: "/Users/test/Applications/Streamer.app"))
        let found = Locked<[any MusicPlayer]>([])
        found.value = [webApp]
        scratch.players = MusicPlayerCatalog(players: [scratch.first], found: { found.value })
        let (sut, _) = makeSUT(scratch, chosenPlayer: webApp.bundleID)
        #expect(sut.status.chosenPlayerID == webApp.bundleID)
        #expect(sut.status.canLearnControlsAgain)

        found.value = [] // moved to the Trash, or deleted
        scratch.changeFolder()
        await TestWait.until { sut.status.chosenPlayerID == nil }
        #expect(!sut.status.canLearnControlsAgain)
        #expect(sut.settingsModel.chosenPlayer == nil)
        #expect(scratch.preferences.musicPlayer == nil)
        #expect(sut.status.health == .waitingForPlayer)
        #expect(scratch.chooser.isOpen)
    }

    @MainActor
    @Test("a web app chosen earlier and not learned yet is offered to learn at launch, without opening the window")
    func learningAtLaunch() {
        let scratch = Scratch()
        let webApp = scratch.offerWebApp(.learning(hasPlayed: false))
        let (sut, _) = makeSUT(scratch, chosenPlayer: webApp.bundleID)
        #expect(sut.status.canLearnControlsAgain && sut.settingsModel.learning == .learning(hasPlayed: false))
        #expect(!scratch.learningWindow.isOpen)
    }
}
