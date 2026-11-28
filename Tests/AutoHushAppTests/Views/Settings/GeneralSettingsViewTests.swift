import Testing
@testable import AutoHushApp

/// What Settings → General's media player button says.
@Suite("GeneralSettingsView")
@MainActor
struct GeneralSettingsViewTests {
    @Test("the media player's Change… and Choose… say what they change to VoiceOver, as the menu's card and Diagnostics do (A-7)")
    func playerButtonSaysWhatItChanges() {
        let change = GeneralSettingsView.playerButton(hasPlayer: true)
        #expect(change.title == "Change…" && change.spoken == "Change Player")
        let choose = GeneralSettingsView.playerButton(hasPlayer: false)
        #expect(choose.title == "Choose…" && choose.spoken == "Choose Player")
        #expect(choose.spoken == DiagnosticsSettingsView.spokenTitle(of: .choosePlayer))
    }
}
