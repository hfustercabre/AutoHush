import CoreGraphics
import Observation

/// Keeps the logs window's entries at the newest one while they follow it
/// (`LogsView.FollowsNewest`): when to scroll to the end, and again while
/// it doesn't show, until the user scrolls. A scroll to it can land short,
/// or not at all, as the rows are still measured, and nothing may change
/// after to tell (CI's macOS 15 stayed above it, 2026-12-11 to 12-25): so
/// once asked for, the end is looked for a few times a second until it
/// has stayed in view for a moment.
@MainActor
@Observable
final class NewestFollower {
    /// How tall the entries are and which part of them shows: whether a
    /// change of height left the end behind, and whether the view rose.
    struct Extent: Equatable {
        let height: CGFloat
        let visibleStart: CGFloat
        let visibleEnd: CGFloat

        var showsEnd: Bool { visibleEnd >= height - 1 }

        /// The view rose more than the entries shrank: not SwiftUI keeping
        /// the rows in view.
        func movedUp(from old: Extent) -> Bool {
            old.visibleStart - visibleStart > max(0, old.height - height) + 1
        }

        /// From `old` to `self`: whether to scroll to the end again, and
        /// whether the end is still wanted. It's wanted once asked for, or
        /// once it showed and the entries grew past it, until it shows:
        /// until then, each change of height that leaves it out of view
        /// scrolls again, also one that comes as an earlier scroll lands
        /// (F1, F2 and R2-1 of app-views-1's diff review, 2026-12-11).
        /// While it's wanted, a rise isn't taken for the user's: SwiftUI
        /// moves the view up by itself as it opens (20 points on 27, each
        /// busy run, 2026-12-25), and the user's scroll says so
        /// (`letGo()`). Once the looks are over, a rise is the user's
        /// (VoiceOver's too, which nothing announces), never pulled back.
        /// Leaving the end at the same height is the user's, however slowly
        /// (a trackpad's steps under a point: R2-2), unless the view itself
        /// changed size (the window made shorter: the end still wanted, as
        /// before R2-2; F2 of R2-2's review). A scroll that lands short of
        /// the end still wanted, aimed at it before the entries grew,
        /// scrolls again (2026-12-13).
        func follow(from old: Extent, wanted: Bool) -> (scroll: Bool, wanted: Bool) {
            if showsEnd || (!wanted && movedUp(from: old)) { return (false, false) }
            let resized = abs((visibleEnd - visibleStart) - (old.visibleEnd - old.visibleStart)) > 0.5
            let wanted = wanted || (old.showsEnd && (height != old.height || resized))
            let landedShort = visibleStart - old.visibleStart > 0.5
            return (wanted && (height != old.height || landedShort), wanted)
        }
    }

    /// How many looks in a row the end shows in before it's left alone:
    /// half a second.
    static let steadyLooks = 5
    /// How many looks at most, about 5 seconds: a window that isn't drawn
    /// (minimized) isn't scrolled forever; the entries growing past what
    /// shows scroll again, unless the view rose meanwhile.
    static let mostLooks = 50

    /// How many times at most the entries are moved up to have their last
    /// ones drawn (`stepUp`), each time the end is asked for: by a page,
    /// then by twice as many each time (one draws nothing now and then).
    static let mostSteps = 4

    /// The scrolls to the end so far. The view evaluates its entries again
    /// with each (`LogsView.lines`): SwiftUI, scrolled past rows it never
    /// measured, drew the last ones too low or none at all until then, the
    /// end in view all the same (1.4.23's live check, 2026-12-26), and now
    /// and then after it too (`stepUp`).
    private(set) var scrolls = 0
    /// The end was asked for, or the entries grew past it, and it doesn't
    /// show yet.
    @ObservationIgnored private(set) var wantsEnd = true
    /// The looks under way, until the end stays in view.
    @ObservationIgnored private(set) var looks: Task<Void, Never>?
    /// How many looks in a row the end showed in.
    @ObservationIgnored private var steady = 0
    /// What showed last.
    @ObservationIgnored private var extent: Extent?
    /// SwiftUI's scroll to the end, as last told.
    @ObservationIgnored private var toEnd: (@MainActor () -> Void)?
    /// The user's scroll, as it last moved, was at the end, wherever the
    /// entries growing leave the view after; not once a key moves them.
    @ObservationIgnored var isLeftAtEnd = false
    /// Moves the entries up so many pages; `false` when they all fit in the
    /// view, or the window isn't on screen. SwiftUI can leave the end empty
    /// for good, the newest row gone, with the end in view: only leaving it
    /// and coming back draws it, not evaluating or scrolling again (CI,
    /// 2026-12-26).
    @ObservationIgnored var stepUp: @MainActor (_ pages: Int) -> Bool = { _ in false }
    /// The newest entry's row, while SwiftUI has it (`LogsView.NewestMark`):
    /// two for a moment as another becomes the newest.
    @ObservationIgnored private(set) var newestRows = 0
    /// The wait before each look; tests set it.
    @ObservationIgnored private let pause: @MainActor () async -> Void

    init(pause: @escaping @MainActor () async -> Void = { try? await Task.sleep(for: .milliseconds(100)) }) {
        self.pause = pause
    }

    /// The end is asked for (the window opened, a new entry, following
    /// turned on): `scroll` goes there, again until it stays in view.
    func ask(_ scroll: @escaping @MainActor () -> Void) {
        toEnd = scroll
        wantsEnd = true
        scrollToEnd()
        look()
    }

    /// The user asks for the end (the End key, a scroll that ends there),
    /// also while not following; `false` before the entries told how to go
    /// there.
    func askForEnd() -> Bool {
        guard let toEnd else { return false }
        ask(toEnd)
        return true
    }

    /// What shows now, from `old` (the last one told, when nil): `scroll`
    /// goes back to the end when it should, while following.
    func measured(_ new: Extent, from old: Extent? = nil, follows: Bool, scroll: @escaping @MainActor () -> Void) {
        toEnd = scroll
        let last = old ?? extent
        extent = new
        guard let last, last != new else { return }
        // With no looks under way, a rise is the user's, also with the end
        // still wanted (the window made shorter at the end, looks run out).
        if looks == nil, new.movedUp(from: last) { wantsEnd = false }
        let step = new.follow(from: last, wanted: wantsEnd || looks != nil)
        wantsEnd = step.wanted
        guard follows, step.scroll else { return }
        steady = 0 // half a second from this scroll too, while looks are left
        scrollToEnd()
        if looks == nil { look() }
    }

    /// The newest entry's row came into view, or left it.
    func newestRow(isThere: Bool) {
        newestRows += isThere ? 1 : -1
    }

    /// The user scrolled the entries, following was turned off or the
    /// window closed: they stay where they are.
    func letGo() {
        wantsEnd = false
        isLeftAtEnd = false
        looks?.cancel()
        looks = nil
    }

    private func scrollToEnd() {
        scrolls += 1
        toEnd?()
    }

    /// Looks whether the end shows, and scrolls again when it doesn't, or
    /// when it's empty: from further up if that alone doesn't draw it.
    private func look() {
        looks?.cancel()
        steady = 0
        looks = Task { [weak self, pause] in
            // How many looks in a row the end was empty in, how many times the
            // entries were moved up for it, and whether they still are.
            var empty = 0, steps = 0, isUp = false
            for look in 1...Self.mostLooks {
                await pause()
                guard !Task.isCancelled, let self else { return }
                let showsEnd = self.extent?.showsEnd == true
                empty = showsEnd && self.newestRows == 0 ? empty + 1 : 0
                if isUp {
                    // Back to the end, whatever shows was told; empty again
                    // at the next look, further up at once.
                    isUp = false
                    empty = 1
                    self.scrollToEnd()
                } else if empty == 1 {
                    self.steady = 0
                    self.scrollToEnd()
                } else if empty > 1, steps < Self.mostSteps, look < Self.mostLooks, self.stepUp(1 << steps) {
                    isUp = true
                    steps += 1
                    self.steady = 0
                    self.wantsEnd = true
                } else if showsEnd {
                    self.steady += 1
                    self.wantsEnd = false
                    if self.steady == Self.steadyLooks { break }
                } else {
                    self.steady = 0
                    self.wantsEnd = true
                    self.scrollToEnd()
                }
            }
            self?.looks = nil
        }
    }
}
