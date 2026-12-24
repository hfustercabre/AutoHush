import Foundation
import Testing
@testable import CheckedPlayers
import WebAppPlayers

@Suite("CheckResult")
struct CheckResultTests {
    private let recipe = PlayPauseRecipe(playLabel: "Play", pauseLabel: "Pause",
                                         places: [ButtonPlace(path: ["AXGroup", "AXToolbar"], distanceFromBottom: 40)])
    private let setup = PlayerSetup(bundleID: "com.example.jukebox", name: "Jukebox", appURL: URL(fileURLWithPath: "/Applications/Jukebox.app"),
                                    ways: [.page(PageAccess(interface: .electron, switchAttribute: PageAccess.electronSwitch))],
                                    needsLaunchOption: true)

    @Test("what a check found reads back as playercheck wrote it")
    func codable() throws {
        let result = CheckResult(ways: [CheckResult.WayResult(kind: .page, mark: .some, failedStates: [.minimized, .hidden],
                                                              states: [.init(state: .visible, outcome: .worked),
                                                                       .init(state: .minimized, outcome: .failed, reason: "it didn't pause in 4 s"),
                                                                       .init(state: .hidden, outcome: .untested, reason: "it didn't play")]),
                                        CheckResult.WayResult(kind: .script, mark: .notThere)],
                                 setup: setup, pageButton: recipe, endedEarly: true)
        #expect(try JSONDecoder().decode(CheckResult.self, from: JSONEncoder().encode(result)) == result)
        #expect(result.ways.first { $0.kind == .page }?.worked == true)
        #expect(result.ways.first { $0.kind == .script }?.worked == false)
    }

    @Test("a check saved before windows closed, or its early end, was kept reads back as it was; windows closed is saved by its own name")
    func savedBeforeWindowsClosed() throws {
        let saved = Data(#"{"ways":[{"kind":"page","mark":"some","failedStates":["otherDesktopCovered","hidden"]},"#.utf8)
            + Data(#"{"kind":"panel","mark":"works","failedStates":[]}]}"#.utf8)
        let read = try JSONDecoder().decode(CheckResult.self, from: saved)
        #expect(read.ways == [CheckResult.WayResult(kind: .page, mark: .some, failedStates: [.otherDesktopCovered, .hidden]),
                              CheckResult.WayResult(kind: .panel, mark: .works)])
        #expect(read.setup == nil && read.pageButton == nil && !read.windowsClosed && !read.endedEarly)
        #expect(read.ways.allSatisfy { $0.states.isEmpty }) // saved before each window state's result was kept
        let found = CheckResult(ways: [CheckResult.WayResult(kind: .page, mark: .noWindow)], setup: nil, windowsClosed: true)
        #expect(try JSONDecoder().decode(CheckResult.self, from: JSONEncoder().encode(found)) == found)
        let closed = CheckResult.WayResult(kind: .panel, mark: .some, failedStates: [.windowsClosed])
        #expect(String(decoding: try JSONEncoder().encode(closed), as: UTF8.self).contains(#""windowsClosed""#))
        #expect(try JSONDecoder().decode(CheckResult.WayResult.self, from: JSONEncoder().encode(closed)) == closed)
    }

    @Test("a check moves a window through its 7 states, in their order; windows closed isn't one, and each has a title of its own")
    func windowTrip() {
        #expect(CheckResult.WindowState.trip == [.visible, .covered, .otherDesktop, .otherDesktopCovered, .fullScreen, .minimized, .hidden])
        #expect(CheckResult.WindowState.windowsClosed.title == "windows closed")
        #expect(Set(CheckResult.WindowState.allCases.map(\.title)).count == CheckResult.WindowState.allCases.count)
    }
}
