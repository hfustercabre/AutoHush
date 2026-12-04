import Testing
@testable import AutoHushApp

/// A fact of Settings → Diagnostics, as VoiceOver hears it. That the row is
/// one stop can't be read here (SwiftUI lists no Accessibility children in a
/// test): a live VoiceOver check hears it.
@Suite("DiagnosticsFactRow")
@MainActor
struct DiagnosticsFactRowTests {
    @Test("VoiceOver hears a fact in one stop: its label, then its value (A-5)")
    func spokenFact() {
        let row = DiagnosticsSnapshot.Row(label: "Pause playback after", value: "2 s", mark: .ok)
        #expect(DiagnosticsFactRow.spoken(row) == "Pause playback after, 2 s")
        // A fix's button is its own stop: the fact doesn't say it.
        let fixable = DiagnosticsSnapshot.Row(label: "Player", value: "None chosen", mark: .problem, fix: .choosePlayer)
        #expect(DiagnosticsFactRow.spoken(fixable) == "Player, None chosen")
    }
}
