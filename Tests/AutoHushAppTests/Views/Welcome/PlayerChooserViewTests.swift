import AppKit
import Foundation
import SwiftUI
import Testing
@testable import AutoHushApp
import AutoHushKit

@Suite("PlayerChooserView")
@MainActor
struct PlayerChooserViewTests {
    private let music = PlayerOption(bundleID: "com.example.music", name: "Music", appURL: URL(fileURLWithPath: "/Applications/Music.app"))
    private let streamer = PlayerOption(bundleID: "com.example.streamer", name: "Streamer",
                                        appURL: URL(fileURLWithPath: "/Applications/Streamer.app"))

    @Test("the likely player starts picked, and follows the signals and the list until the user picks a tile, which it never overrides")
    func selection() {
        let options = [music, streamer]
        let playing = PlayerSignals(playing: [streamer.bundleID], open: [music.bundleID, streamer.bundleID])
        #expect(PlayerChooserView.selection(picked: nil, among: options, signals: PlayerSignals()) == nil) // two installed
        #expect(PlayerChooserView.selection(picked: nil, among: options, signals: PlayerSignals(open: [music.bundleID])) == music.bundleID)
        #expect(PlayerChooserView.selection(picked: nil, among: options, signals: playing) == streamer.bundleID) // read a moment later
        #expect(PlayerChooserView.selection(picked: nil, among: [music], signals: PlayerSignals()) == music.bundleID) // the list refreshed

        // A tile the user picked stays picked, whatever the signals say.
        #expect(PlayerChooserView.selection(picked: music.bundleID, among: options, signals: playing) == music.bundleID)
        // Unless it's no longer offered, or can't be chosen: the likely one then.
        let missing = PlayerOption(bundleID: music.bundleID, name: "Music", appURL: nil)
        #expect(PlayerChooserView.selection(picked: music.bundleID, among: [missing, streamer], signals: playing) == streamer.bundleID)
        #expect(PlayerChooserView.selection(picked: music.bundleID, among: [missing, streamer], signals: PlayerSignals()) == streamer.bundleID)
    }

    @Test("a double-click chooses the player on its tile; a suggested web app's does what its clicks do, and a tile that can't be chosen nothing")
    func doubleClick() {
        #expect(PlayerChooserView.doubleClickChoice(music) == music.bundleID)
        var added = PlayerOption(bundleID: "com.apple.Safari.WebApp.1", name: "Yodel",
                                 appURL: URL(fileURLWithPath: "/Applications/Yodel.app"), kind: .safariWebApp)
        added.isUntested = true
        #expect(PlayerChooserView.doubleClickChoice(added) == added.bundleID) // an added web app can be chosen
        let suggested = PlayerOption.suggestion(WebAppSuggestion(name: "Tunes", address: "tunes.example.com"))
        #expect(PlayerChooserView.doubleClickChoice(suggested) == nil) // its clicks opened Add a Web App
        #expect(PlayerChooserView.doubleClickChoice(PlayerOption(bundleID: "com.example.gone", name: "Gone", appURL: nil)) == nil)
        var mutedOnly = streamer
        mutedOnly.isUnavailableInAntiDotMode = true
        #expect(PlayerChooserView.doubleClickChoice(mutedOnly) == nil)
    }

    @Test("on a screen too short for the players page, the page fits all the same: the tiles' card gives way, and they scroll")
    func fitsShortScreen() async {
        let model = SettingsModel.forTests(actions: FakeAppActions())
        model.state.status.playerOptions = (1...12).map {
            PlayerOption(bundleID: "com.example.player\($0)", name: "Player \($0)", appURL: URL(fileURLWithPath: "/Applications/Player \($0).app"))
        }
        func height(tallest: CGFloat?) async -> CGFloat {
            let hosting = NSHostingView(rootView: PlayerChooserView(model: model, tallestPage: tallest).windowKeys(WindowKeys()))
            hosting.frame = NSRect(x: 0, y: 0, width: PlayerChooserView.width, height: 1200)
            return await PlayerTilesTests.settledHeight(hosting)
        }
        let full = await height(tallest: nil)
        let roomy = await height(tallest: full + 100)
        #expect(roomy.isEqual(to: full), "\(roomy) with room to spare, \(full) as tall as it wants")
        let short = full - 120
        let limited = await height(tallest: short)
        #expect(limited <= short + 0.5, "\(limited) on a screen with room for \(short)")
    }

    @Test("Return in the welcome window's search picks the one player it narrowed down to, if it can be picked")
    func returnPicksOnlyMatch() {
        let url = URL(fileURLWithPath: "/Applications/Safari.app")
        let options = [
            PlayerOption(bundleID: "com.example.streamer", name: "Streamer", appURL: url),
            PlayerOption(bundleID: "com.example.music", name: "Music", appURL: url),
            PlayerOption(bundleID: "org.example.viewer", name: "Viewer", appURL: nil), // not installed
        ]
        #expect(PlayerChooserView.onlyMatch(of: options, search: "str")?.bundleID == "com.example.streamer")
        #expect(PlayerChooserView.onlyMatch(of: options, search: "m") == nil) // Streamer and Music
        #expect(PlayerChooserView.onlyMatch(of: options, search: "viewer") == nil) // can't be picked
        #expect(PlayerChooserView.onlyMatch(of: options, search: "xyz") == nil)
        #expect(PlayerChooserView.onlyMatch(of: options, search: "") == nil) // nothing typed: Return is Continue
        #expect(PlayerChooserView.onlyMatch(of: options, search: "  ") == nil)
    }

    @Test("tiles that share a name count as one for Return: the app first, then an added web app, then a suggested one")
    func returnPicksAmongSameName() {
        let url = URL(fileURLWithPath: "/Applications/Safari.app")
        let app = PlayerOption(bundleID: "com.example.streamer", name: "Streamer", appURL: url)
        var suggested = PlayerOption(bundleID: "com.example.webapp.streamer", name: "Streamer", appURL: nil)
        suggested.kind = .safariWebApp
        suggested.webAddress = "open.streamer.example"
        #expect(PlayerChooserView.onlyMatch(of: [app, suggested], search: "str")?.bundleID == app.bundleID)

        // Without the app, the suggestion is the one that can be picked.
        let missing = PlayerOption(bundleID: app.bundleID, name: "Streamer", appURL: nil)
        #expect(PlayerChooserView.onlyMatch(of: [missing, suggested], search: "streamer")?.bundleID == suggested.bundleID)

        // An app and an added web app of the same name: the app.
        let music = PlayerOption(bundleID: "com.example.music", name: "Acme Music", appURL: url)
        var added = PlayerOption(bundleID: "com.example.webapp.music", name: "Acme Music", appURL: url)
        added.kind = .safariWebApp
        #expect(PlayerChooserView.onlyMatch(of: [added, music], search: "acme music")?.bundleID == music.bundleID)

        // Different names still need a closer search.
        var yodel = PlayerOption(bundleID: "com.example.webapp.yt", name: "Yodel Music", appURL: url)
        yodel.kind = .safariWebApp
        #expect(PlayerChooserView.onlyMatch(of: [music, yodel], search: "music") == nil)
    }
}
