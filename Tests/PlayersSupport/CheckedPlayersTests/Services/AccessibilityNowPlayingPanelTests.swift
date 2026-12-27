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

    /// An element of a panel's window, as Accessibility gives it.
    private struct Part {
        var attributes: [String: String] = [:]
        var children: [Part] = []
    }

    @Test("an app alone in the opened Live Activity has its row, however deep; the same parts in Control Center's windows are none, whose rows are told by their button")
    func rowsOfBothPanels() {
        let alone = Part(children: [Part(children: [Part(attributes: ["AXRole": "AXUnknown", "AXDescription": "Song, Artist"]),
                                                    Part(attributes: ["AXRole": "AXButton", "AXDescription": "Pause"])])])
        let listed = Part(children: [Part(children: [Part(attributes: ["AXRole": "AXStaticText", "AXValue": "Other, Someone – Album"]),
                                                     Part(attributes: ["AXRole": "AXButton", "AXIdentifier": "play.fill"])])])
        func rows(_ windows: [Part], liveActivity: [Part]) -> [PanelRow] {
            AccessibilityNowPlayingPanel.rows(in: windows, liveActivity: liveActivity, words: (play: ["play"], pause: ["pause"]),
                                              children: { $0.children }, read: { $0.attributes[$1] }).map { $0.row }
        }
        let (song, other) = (PanelRow(text: "Song, Artist – ", playing: true), PanelRow(text: "Other, Someone – Album", playing: false))
        #expect(rows([], liveActivity: [alone]) == [song])
        #expect(rows([alone], liveActivity: []).isEmpty)
        #expect(rows([listed], liveActivity: [alone]) == [other, song])
    }

    /// The Live Activity and the copies of its icon, `opening` the one whose press opens and closes it, `late` when its
    /// window isn't there yet as each copy is waited for.
    private final class LiveActivity {
        let opening: Int?, late: Bool
        var isUp = false, presses: [Int] = []
        init(opening: Int?, late: Bool = false) { (self.opening, self.late) = (opening, late) }
        func press(_ copy: Int) {
            presses.append(copy)
            if copy == opening { isUp.toggle() }
        }
        func open(others: [Int] = [2], taking: Bool = true, showing rows: [String] = ["row"]) -> (opener: Int, rows: [String])? {
            AccessibilityNowPlayingPanel.openByCopies(1, others: { others }, waitingUpTo: 0.1, forRows: 0.1, isOpen: { self.isUp && !self.late },
                                                      rows: { self.isUp ? rows : [] }) {
                self.press($0)
                return taking
            }
        }
        func close(_ opener: Int) {
            AccessibilityNowPlayingPanel.closeByCopies(opener, others: { [1, 2].filter { $0 != opener } }, waitingUpTo: 0.1, isOpen: { self.isUp }) {
                self.press($0)
            }
        }
    }

    @Test("the Live Activity is opened by the copy of its icon that works, the first alone when it does, and closed by it")
    func liveActivityCopies() {
        for (opening, opened, closed) in [(1, [1], [1, 1]), (2, [1, 2], [1, 2, 2])] {
            let activity = LiveActivity(opening: opening)
            #expect(activity.open()?.opener == opening && activity.presses == opened)
            activity.close(opening)
            #expect(!activity.isUp && activity.presses == closed)
        }
        // None works, one alone or none took its press: not opened, and Control Center is next.
        #expect(LiveActivity(opening: nil).open()?.rows == [] && LiveActivity(opening: nil).open(others: [])?.rows == [])
        #expect(LiveActivity(opening: nil).open(taking: false) == nil)
        // Opened by the second, with no rows: that's still the one to close it with.
        let empty = LiveActivity(opening: 2).open(showing: [])
        #expect(empty?.opener == 2 && empty?.rows == [])
    }

    @Test("a Live Activity that opens late is read all the same, and closed whichever copy opened it; closed already, nothing is pressed, which would open it")
    func liveActivityLate() {
        let late = LiveActivity(opening: 2, late: true)
        #expect(late.open()?.rows == ["row"])
        late.close(1)
        #expect(!late.isUp && late.presses == [1, 2, 1, 2])
        late.close(1)
        #expect(late.presses.count == 4)
        // The first's window comes as the others are looked for: none of them is pressed.
        var isUp = false, presses: [Int] = []
        let found = AccessibilityNowPlayingPanel.openByCopies(1, others: { isUp = true; return [2] }, waitingUpTo: 0.1, forRows: 0.1,
                                                              isOpen: { isUp }, rows: { ["row"] }) { presses.append($0); return true }
        #expect(found?.opener == 1 && presses == [1])
    }

    @Test("the copy left alone in the menu bar after a pause, which opens nothing, isn't waited for: Control Center is next at once",
          arguments: [(others: [Int](), waits: false), (others: [2], waits: true)])
    func liveActivityLeftBehind(others: [Int], waits: Bool) {
        var presses: [Int] = [], reads = 0
        let found = AccessibilityNowPlayingPanel.openByCopies(1, others: { others }, waitingUpTo: 0.1, forRows: 0.1, isOpen: { false },
                                                              rows: { reads += 1; return [String]() }) { presses.append($0); return true }
        #expect(found?.opener == 1 && found?.rows == [] && presses == [1] + others)
        #expect((reads > 1) == waits)
        // The other goes as it's pressed: the first is left alone all the same.
        var listed = [2]
        reads = 0
        _ = AccessibilityNowPlayingPanel.openByCopies(1, others: { listed }, waitingUpTo: 0.1, forRows: 0.1, isOpen: { false },
                                                      rows: { reads += 1; return [String]() }) { if $0 == 2 { listed = [] }; return true }
        #expect(reads == 1)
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
