import Testing
@testable import AutoHushApp

/// What VoiceOver hears of Settings → About's header.
@Suite("AboutSettingsView")
@MainActor
struct AboutSettingsViewTests {
    @Test("the header says the name, the full version with its build and what AutoHush does, in one stop (A-4)")
    func headerSaysTheVersion() {
        let spoken = AboutSettingsView.spokenHeader(fullVersion: "1.4.6 (61)")
        #expect(spoken == "AutoHush, Version 1.4.6 (61), Whatever’s playing steps aside when something else needs your ears.")
        // A copy with no version read (a test bundle) says the rest.
        #expect(AboutSettingsView.spokenHeader(fullVersion: nil)
            == "AutoHush, Whatever’s playing steps aside when something else needs your ears.")
    }
}
