import Testing
@testable import CheckedPlayers

@Suite("AccessibilityNowPlayingPanel")
struct AccessibilityNowPlayingPanelTests {
    @Test("its menu bar item is looked for in the menu bar's own windows, then hit-tested along it; with Now Playing hidden, never hit-tested: macOS removes a hidden item")
    func itemHiddenSkipsTheSweep() {
        var swept = 0
        func sweep() -> Int? {
            swept += 1
            return 2
        }
        #expect(AccessibilityNowPlayingPanel.item(hidden: false, listed: { nil }, hitTested: sweep) == 2)
        #expect(swept == 1)
        #expect(AccessibilityNowPlayingPanel.item(hidden: false, listed: { 1 }, hitTested: sweep) == 1)
        #expect(AccessibilityNowPlayingPanel.item(hidden: true, listed: { nil }, hitTested: sweep) == nil)
        #expect(AccessibilityNowPlayingPanel.item(hidden: true, listed: { 1 }, hitTested: sweep) == 1)
        #expect(swept == 1)
    }

    /// Control Center as its icon's presses move it.
    private enum Center { case nowPlaying, controls, closed }

    @Test("Control Center closes from its Now Playing with two presses of its icon, from its controls with one; closed, it's never pressed, which would open it")
    func controlCenterCloses() {
        for (start, expected) in [(Center.nowPlaying, 2), (.controls, 1), (.closed, 0)] {
            var center = start, presses = 0
            AccessibilityNowPlayingPanel.closeByPresses(waitingUpTo: 0.1, isOpen: { center != .closed }, showsControls: { center == .controls }) {
                presses += 1
                center = switch center {
                case .nowPlaying: .controls
                case .controls: .closed
                case .closed: .controls
                }
            }
            #expect(center == .closed && presses == expected, "\(start)")
        }
    }

    @Test("macOS's words for the panel's Play and Pause are read in every language, the Live Activity's own from macOS 27.3")
    func words() {
        let words = AccessibilityNowPlayingPanel.panelWords
        #expect(words.play.contains("play") && words.pause.contains("pause"))
        #expect(words.play.isDisjoint(with: words.pause))
        guard AccessibilityNowPlayingPanel.isLiveActivity else { return }
        #expect(words.pause.isSuperset(of: ["pausar", "anhalten", "mettre en pause"]) && words.play.contains("wiedergeben"))
    }
}
