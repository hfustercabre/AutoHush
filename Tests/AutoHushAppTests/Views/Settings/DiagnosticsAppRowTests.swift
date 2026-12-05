import Testing
@testable import AutoHushApp

/// An app of Settings → Diagnostics, as VoiceOver hears it. That the row is
/// one stop can't be read here (SwiftUI lists no Accessibility children in a
/// test): a live VoiceOver check hears it.
@Suite("DiagnosticsAppRow")
@MainActor
struct DiagnosticsAppRowTests {
    @Test("its VoiceOver label: the app's name, its judgement, then what it rests on, if anything")
    func spokenApp() {
        let heard = DiagnosticsSnapshot.App(id: "com.example.browser", name: "Browser", bundlePath: nil,
                                            judgement: "Playing, ignored", evidence: "-20 dBFS")
        #expect(DiagnosticsAppRow.spoken(heard) == "Browser, Playing, ignored, -20 dBFS")
        let unmeasured = DiagnosticsSnapshot.App(id: "com.example.player", name: "Player", bundlePath: nil,
                                                 judgement: "Your media player", evidence: nil)
        #expect(DiagnosticsAppRow.spoken(unmeasured) == "Player, Your media player")
    }
}
