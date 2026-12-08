import Foundation
import Testing
@testable import CheckedPlayers
import AutoHushTestSupport

@Suite("CheckedAppTraits")
struct CheckedAppTraitsTests {
    @Test("an app's traits come from its bundle: its framework (Electron's with its launch option), a web app's browser, a dictionary")
    func traits() throws {
        let scratch = TemporaryFolder("CheckedAppTraitsTests", create: false)
        let folder = scratch.url
        func app(_ name: String, framework: String) throws -> URL {
            try TestAppBundle.make(in: folder, name: name, frameworks: [framework])
        }
        let electron = try app("Electron", framework: "Electron Framework")
        let cef = try app("Embedded", framework: "Chromium Embedded Framework"), flutter = try app("Flutter", framework: "FlutterMacOS")
        let scripted = try TestAppBundle.make(in: folder, name: "Scripted", resources: ["Scripted.sdef": ""])
        let chromeApp = try TestAppBundle.make(in: folder, name: "SoundCloud", info: [
            "CFBundleIdentifier": "com.google.Chrome.app.test", "CrAppModeShortcutURL": "https://soundcloud.com/",
            "CrBundleIdentifier": "com.google.Chrome",
        ])

        #expect(CheckedAppTraits.browser(ofAppAt: chromeApp) == "com.google.Chrome")
        #expect(CheckedAppTraits.browser(ofAppAt: electron) == nil)
        #expect(CheckedAppTraits.of(appAt: electron) == CheckedAppTraits(scriptable: false, framework: .electron, needsLaunchOption: true))
        #expect(CheckedAppTraits.of(appAt: cef) == CheckedAppTraits(scriptable: false, framework: .chromium, needsLaunchOption: false))
        #expect(CheckedAppTraits.of(appAt: flutter) == CheckedAppTraits(scriptable: false, framework: .flutter, needsLaunchOption: false))
        #expect(CheckedAppTraits.of(appAt: chromeApp)
            == CheckedAppTraits(scriptable: false, framework: .browserWebApp(browserID: "com.google.Chrome"), needsLaunchOption: false))
        #expect(CheckedAppTraits.of(appAt: scripted) == CheckedAppTraits(scriptable: true, framework: nil, needsLaunchOption: false))
        withExtendedLifetime(scratch) {}
    }
}
