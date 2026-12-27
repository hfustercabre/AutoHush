import Foundation
import CheckedPlayers
import WebAppPlayers

/// What a check found, made into what it writes for AutoHush (--result):
/// each way's mark, and the setup of those that worked and AutoHush can run
/// by itself (`ResultWays`), in `CheckedPlayer`'s order.
package struct CheckFindings: Sendable {
    /// What the check found of one way.
    package struct Way: Sendable {
        /// Whether the app has it: AppleScript with commands to try, a
        /// playback menu, a page's Play/Pause, a row in Now Playing.
        var isThere: Bool
        /// Its mark when it couldn't be looked for (saying why), unless it
        /// was tried after all.
        var notChecked: CheckResult.Mark?
        /// How it did in each window state tested; none when there were none.
        var trials: [(state: CheckResult.WindowState, result: TrialResult)]
        /// Why it failed in a window state it was tested in, as the report says it.
        var failedWhy: [CheckResult.WindowState: String]
        /// The window states of the trip it wasn't tested in, and why.
        var untested: [(state: CheckResult.WindowState, why: String)]
        /// How it did in the first window state (visible), or in its only run.
        var first: TrialResult?
        /// How AutoHush runs it, when it works.
        var setup: PlayerSetup.Way?

        package init(isThere: Bool, notChecked: CheckResult.Mark? = nil, trials: [(state: CheckResult.WindowState, result: TrialResult)] = [],
                     failedWhy: [CheckResult.WindowState: String] = [:], untested: [(state: CheckResult.WindowState, why: String)] = [],
                     first: TrialResult? = nil, setup: PlayerSetup.Way? = nil) {
            self.isThere = isThere
            self.notChecked = notChecked
            self.trials = trials
            self.failedWhy = failedWhy
            self.untested = untested
            self.first = first
            self.setup = setup
        }

        /// How it did in each window state, in `WindowState`'s order: its
        /// trials, then the states it wasn't tested in.
        var states: [CheckResult.StateResult] {
            let tested = trials.map { trial -> CheckResult.StateResult in
                switch trial.result {
                case .worked: CheckResult.StateResult(state: trial.state, outcome: .worked)
                case .pausedOnly: CheckResult.StateResult(state: trial.state, outcome: .pausedOnly, reason: failedWhy[trial.state])
                case .didNotPause: CheckResult.StateResult(state: trial.state, outcome: .failed, reason: failedWhy[trial.state])
                }
            }
            let all = tested + untested.map { CheckResult.StateResult(state: $0.state, outcome: .untested, reason: $0.why) }
            let order = CheckResult.WindowState.allCases
            return all.sorted { order.firstIndex(of: $0.state) ?? 0 < order.firstIndex(of: $1.state) ?? 0 }
        }

        /// Its mark over the window states it was tested in (its only run
        /// when there were none), and the states it failed in when it
        /// worked in some.
        var mark: (mark: CheckResult.Mark, failed: [CheckResult.WindowState]) {
            if !trials.isEmpty {
                let failed = trials.filter { $0.result != .worked }.map(\.state)
                return (failed.isEmpty ? .works : failed.count == trials.count ? .none : .some, failed)
            }
            guard let first else { return (.notTried, []) }
            return (first == .worked ? .works : .none, [])
        }
    }

    var bundleID: String
    var appName: String
    var appURL: URL
    var ways: [CheckResult.WayKind: Way]
    /// Now Playing's item never seen in the menu bar, and found missing
    /// there: hidden by the user, which they can change.
    package var nowPlayingHidden = false
    /// What the app reports to Now Playing can be read (it can be the Now
    /// Playing app, and this is an administrator).
    package var reportsReadable = false
    /// The notification that announced its pauses and plays.
    package var stateNotification: String?
    package var needsLaunchOption = false
    /// Its row in Now Playing didn't follow it (`PanelRows.staleRow`).
    package var panelRowIsStale = false
    /// Where its song showed besides its windows' titles, which told its
    /// row in Now Playing too.
    package var panelClues: PanelClues?
    /// Its page's Play/Pause, as learned, when it has one.
    package var pageButton: PlayPauseRecipe?
    /// The app stopped playing, so the check ended early (`CheckResult.endedEarly`).
    package var endedEarly = false

    package init(bundleID: String, appName: String, appURL: URL, ways: [CheckResult.WayKind: Way]) {
        self.bundleID = bundleID
        self.appName = appName
        self.appURL = appURL
        self.ways = ways
    }

    /// The result; `toggleLeftOut` when AppleScript worked but only toggles,
    /// with no state and nothing else to tell AutoHush when to send it: it's
    /// marked `.toggleOnly` and not kept.
    package func result() -> (result: CheckResult, toggleLeftOut: Bool) {
        var marks: [CheckResult.WayResult] = []
        var working: [ResultWays.Working] = []
        for kind in CheckResult.WayKind.allCases {
            let way = ways[kind] ?? Way(isThere: false)
            guard way.isThere, way.notChecked == nil || way.first != nil else {
                marks.append(CheckResult.WayResult(kind: kind, mark: way.notChecked ?? .notThere))
                continue
            }
            let (mark, failed) = way.mark
            let result = CheckResult.WayResult(kind: kind, mark: mark, failedStates: mark == .some ? failed : [], states: way.states)
            marks.append(result)
            if result.worked, let setup = way.setup { working.append(ResultWays.Working(way: setup, kind: kind, everywhere: mark == .works)) }
        }
        if nowPlayingHidden, let index = marks.firstIndex(where: { $0.kind == .panel }), marks[index].mark == .none {
            marks[index].mark = .menuBarHidden // its window states kept, as a toggle's below (Check Again asks for a window by them)
        }
        var toggleLeftOut = false
        if let index = working.firstIndex(where: { $0.kind == .script }), case .script(let script) = working[index].way,
           !ResultWays.canRun(script, besides: working.map(\.way), reportsReadable: reportsReadable) {
            working.remove(at: index)
            if let marked = marks.firstIndex(where: { $0.kind == .script }) {
                marks[marked].mark = .toggleOnly
                marks[marked].failedStates = []
            }
            toggleLeftOut = true
        }
        let ordered = ResultWays.ordered(working)
        let panel = ordered.contains(where: \.isPanel)
        let setup = ordered.isEmpty ? nil
            : PlayerSetup(bundleID: bundleID, name: appName, appURL: appURL, ways: ordered, stateNotification: stateNotification,
                          needsLaunchOption: needsLaunchOption, panelRowIsStale: panelRowIsStale && panel ? true : nil,
                          panelClues: panel ? panelClues : nil)
        // Tried with its windows closed, in that state alone (2026-10-27).
        let windowsClosed = ways.values.contains { $0.trials.contains { $0.0 == .windowsClosed } }
        return (CheckResult(ways: marks, setup: setup, pageButton: pageButton, windowsClosed: windowsClosed, endedEarly: endedEarly), toggleLeftOut)
    }
}
