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

    /// The scrolls to the end so far. The view evaluates its entries again
    /// with each (`LogsView.lines`): SwiftUI, scrolled past rows it never
    /// measured, drew the last ones too low or none at all until then, the
    /// end in view all the same (1.4.23's live check, 2026-12-26).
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
    /// also while not following;
    /// `false` before the entries told how to go there.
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

    /// The user scrolled the entries, following was turned off or the
    /// window closed: they stay where they are.
    func letGo() {
        wantsEnd = false
        looks?.cancel()
        looks = nil
    }

    private func scrollToEnd() {
        scrolls += 1
        toEnd?()
    }

    /// Looks whether the end shows, and scrolls again when it doesn't.
    private func look() {
        looks?.cancel()
        steady = 0
        looks = Task { [weak self, pause] in
            for _ in 0..<Self.mostLooks {
                await pause()
                guard !Task.isCancelled, let self else { return }
                if self.extent?.showsEnd == true {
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
