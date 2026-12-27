import Foundation
import Testing
@testable import AutoHushApp

/// When the logs window goes back to its end: the entries grew while it
/// showed or was asked for (app-views-1 on macOS 15, 2026-12-11; the diff
/// review's F1, F2, R2-1 and 1.4.18's review's C-1, the same day).
@Suite("NewestFollower")
@MainActor
struct NewestFollowerTests {
    typealias Extent = NewestFollower.Extent

    /// `height` tall, `start`…`start + 400` showing.
    private func at(_ height: CGFloat, _ start: CGFloat) -> Extent {
        Extent(height: height, visibleStart: start, visibleEnd: start + 400)
    }

    @Test("entries that grow past an end that showed, or was asked for, scroll to it again; a move up from the end never (app-views-1)")
    func follow() {
        // The lines loaded, or the rows measured, after the scroll to the end.
        #expect(at(1400, 600).follow(from: at(1000, 600), wanted: false) == (scroll: true, wanted: true))
        // Empty (the end showing), then loaded at the top.
        #expect(at(1400, 0).follow(from: at(100, 0), wanted: false) == (scroll: true, wanted: true))
        // An earlier scroll landing short while the rows are measured: still wanted (F2).
        #expect(at(1600, 900).follow(from: at(1400, 0), wanted: true) == (scroll: true, wanted: true))
        // ... and not when nobody asked and the end didn't show.
        #expect(at(1600, 900).follow(from: at(1400, 0), wanted: false) == (scroll: false, wanted: false))
        // At the end, a rise as the rows coming into view are measured: the user's (F1).
        #expect(at(1200, 0).follow(from: at(1000, 600), wanted: false) == (scroll: false, wanted: false))
        // At the end, a rise as the rows above are measured shorter, greater
        // than the shrink: the user's (C-1 of 1.4.18's review).
        #expect(at(1300, 600).follow(from: at(1400, 1000), wanted: false) == (scroll: false, wanted: false))
        // Rows above measured shorter, SwiftUI keeping the rows in view: not
        // the user's, still wanted (R2-1).
        #expect(at(1300, 500).follow(from: at(1400, 600), wanted: true) == (scroll: true, wanted: true))
        // A rise from the end at the same height: the user's, never pulled back.
        #expect(at(1000, 300).follow(from: at(1000, 600), wanted: false) == (scroll: false, wanted: false))
        // Grew and still at the end (within a point): reached.
        #expect(at(1400, 999.5).follow(from: at(1000, 600), wanted: true) == (scroll: false, wanted: false))
        // What counts as the user's move up (C-1 of 1.4.18's review).
        #expect(at(1000, 0).movedUp(from: at(1000, 600)))
        #expect(!at(1300, 500).movedUp(from: at(1400, 600)))
        #expect(!at(1000, 600.5).movedUp(from: at(1000, 601)))
        #expect(!at(1200, 900).movedUp(from: at(1000, 600)))
        // Same height, end out of view, nobody moved: kept wanted, no scroll.
        #expect(at(1000, 0).follow(from: at(1000, 0), wanted: true) == (scroll: false, wanted: true))
    }

    @Test("SwiftUI moving the entries up by itself as they open isn't the user's scroll: the end stays wanted, and the next change of height scrolls to it (CI's macOS 15, 2026-12-25)")
    func swiftUIRise() {
        // As macOS 27 told it on a busy Mac, 20 points up with nobody at it.
        #expect(at(4012, 3390).follow(from: at(4012, 3410), wanted: true) == (scroll: false, wanted: true))
        #expect(at(10643, 8846).follow(from: at(9541, 8846), wanted: true) == (scroll: true, wanted: true))
        // Also with a change of height.
        #expect(at(1200, 0).follow(from: at(1000, 600), wanted: true) == (scroll: true, wanted: true))
    }

    /// A follower whose looks wait for nothing: before each, `step` runs
    /// with its number (from 1). `scrolls` counts the scrolls to the end.
    @MainActor private final class Run {
        var step: (Int) -> Void = { _ in }
        private(set) var looks = 0
        private(set) var scrolls = 0
        private(set) var follower = NewestFollower()

        init() {
            // Weak: a task let go of can still start once the test is over.
            follower = NewestFollower { [weak self] in
                if let self {
                    looks += 1
                    step(looks)
                }
                await Task.yield()
            }
            follower.newestRow(isThere: true) // drawn, unless a test says not
        }

        func ask() { follower.ask { self.scrolls += 1 } }
        func measured(_ new: Extent, follows: Bool = true) { follower.measured(new, follows: follows) { self.scrolls += 1 } }
    }

    @Test("a scroll to the end that never comes is asked for again until the end stays in view, then no more")
    func lostScroll() async {
        let run = Run()
        run.measured(at(1000, 0))
        run.step = { if $0 == 3 { run.measured(at(1000, 600)) } } // the third look finds it there
        run.ask()
        #expect(run.scrolls == 1)
        await run.follower.looks?.value
        #expect(run.scrolls == 3) // the first, and one after each of two looks
        #expect(run.looks == 2 + NewestFollower.steadyLooks)
        #expect(run.follower.looks == nil && !run.follower.wantsEnd)
    }

    @Test("the entries moved above the end just after it showed, by nobody: taken back to it; once it stayed in view, a move up is left alone (VoiceOver's)")
    func movedJustAfter() async {
        let run = Run()
        run.measured(at(1000, 0))
        run.step = { look in
            if look == 1 { run.measured(at(1000, 600)) }
            if look == 3 { run.measured(at(1000, 400)) } // a late scroll lands above
            if look == 4 { run.measured(at(1000, 600)) }
        }
        run.ask()
        await run.follower.looks?.value
        #expect(run.scrolls == 2)
        #expect(run.looks == 3 + NewestFollower.steadyLooks)
        run.measured(at(1000, 300))
        run.measured(at(1100, 300))
        #expect(run.scrolls == 2 && run.follower.looks == nil && !run.follower.wantsEnd)
    }

    @Test("the entries growing as the looks near their end, scrolled to at once: looked at as long again from there")
    func grownLate() async {
        let run = Run()
        run.measured(at(1000, 0))
        run.step = { look in
            if look == 1 { run.measured(at(1000, 600)) }
            if look == 4 { // rows measured late, and the scroll landed before the look
                run.measured(at(1200, 600))
                run.measured(at(1200, 800))
            }
        }
        run.ask()
        await run.follower.looks?.value
        #expect(run.scrolls == 2)
        #expect(run.looks == 3 + NewestFollower.steadyLooks)
        #expect(run.follower.looks == nil && !run.follower.wantsEnd)
    }

    @Test("the window made shorter at the end, then a move up nobody announced (VoiceOver's): left alone as rows are measured taller, the end no longer wanted")
    func shorterThenRise() {
        let run = Run()
        run.measured(Extent(height: 1000, visibleStart: 600, visibleEnd: 1000))
        run.follower.letGo()
        run.measured(Extent(height: 1000, visibleStart: 600, visibleEnd: 900))
        #expect(run.follower.wantsEnd)
        run.measured(Extent(height: 1000, visibleStart: 500, visibleEnd: 800))
        #expect(!run.follower.wantsEnd)
        run.measured(Extent(height: 1010, visibleStart: 500, visibleEnd: 800))
        #expect(run.scrolls == 0 && run.follower.looks == nil)
    }

    @Test("the user's scroll ends the looks: nothing takes the entries back, also as they grow")
    func letGo() async {
        let run = Run()
        run.measured(at(1000, 0))
        run.ask()
        let looks = run.follower.looks
        run.follower.letGo()
        await looks?.value
        #expect(run.scrolls == 1 && run.follower.looks == nil && !run.follower.wantsEnd)
        run.measured(at(1200, 0))
        #expect(run.scrolls == 1 && run.follower.looks == nil)
        run.ask() // a new entry
        #expect(run.scrolls == 2 && run.follower.wantsEnd)
        run.follower.letGo()
    }

    @Test("entries that aren't drawn (a minimized window) aren't scrolled forever: about 5 seconds, then only as they grow")
    func looksEnd() async {
        let run = Run()
        run.measured(at(1000, 0))
        run.ask()
        await run.follower.looks?.value
        #expect(run.scrolls == 1 + NewestFollower.mostLooks)
        #expect(run.follower.looks == nil && run.follower.wantsEnd)
        run.measured(at(1200, 0))
        #expect(run.scrolls == 2 + NewestFollower.mostLooks && run.follower.looks != nil)
        run.follower.letGo()
    }

    @Test("not following, entries that grow past the end scroll nowhere and aren't looked at")
    func notFollowing() {
        let run = Run()
        run.measured(at(1000, 600), follows: false)
        run.measured(at(1200, 600), follows: false)
        #expect(run.scrolls == 0 && run.follower.looks == nil)
    }

    @Test("the End key asks for the end once the entries told how to go there, also not following, and looks until it stays in view; each scroll is counted, for the view to place the entries anew (1.4.23's live check)")
    func endKey() async {
        let run = Run()
        #expect(!run.follower.askForEnd() && run.follower.looks == nil)
        run.measured(at(1000, 0), follows: false)
        run.step = { if $0 == 2 { run.measured(at(1000, 600), follows: false) } }
        #expect(run.follower.askForEnd())
        #expect(run.scrolls == 1 && run.follower.scrolls == 1)
        await run.follower.looks?.value
        #expect(run.scrolls == 2 && run.follower.scrolls == 2)
        #expect(run.follower.looks == nil && !run.follower.wantsEnd)
    }

    /// What a follower whose newest row is gone does once asked for the end,
    /// in order: 0 for a scroll to it, or the pages moved up. The entries
    /// move as told, and the row comes with the scroll after `drawnFrom`
    /// pages up. `isTold`: what shows is told as they move.
    private func emptied(drawnFrom: Int? = nil, isTold: Bool = true, fits: Bool = false, pauses: Int = 0) async -> (moves: [Int], looks: Int, run: Run) {
        let run = Run()
        var moves: [Int] = [], scrolls = 0
        run.measured(at(9000, 8600), follows: false)
        if pauses == 0 { run.follower.newestRow(isThere: false) }
        run.follower.stepUp = { pages in
            guard !fits else { return false }
            moves.append(pages)
            if isTold { run.measured(at(9000, 8600 - CGFloat(pages) * 400), follows: false) }
            return true
        }
        run.step = { look in
            // The end out of view until late, then in view and empty.
            if pauses > 0 {
                if look < pauses { run.measured(at(9000, 0), follows: false); scrolls = run.scrolls; return }
                if look == pauses { run.measured(at(9000, 8600), follows: false); run.follower.newestRow(isThere: false) }
            }
            guard run.scrolls > scrolls else { return }
            scrolls = run.scrolls
            if moves.last == drawnFrom, drawnFrom != nil { run.follower.newestRow(isThere: true) }
            moves.append(0)
            if isTold { run.measured(at(9000, 8600), follows: false) }
        }
        #expect(run.follower.askForEnd())
        await run.follower.looks?.value
        if run.scrolls > scrolls { moves.append(0) }
        #expect(run.follower.looks == nil)
        return (moves, run.looks, run)
    }

    @Test("the end in view but empty, the newest row gone: scrolled to once more, then from a page up, then two, until the row is there (CI, 2026-12-26)")
    func emptyEnd() async {
        let (moves, looks, run) = await emptied(drawnFrom: 2)
        #expect(moves == [0, 0, 1, 0, 2, 0])
        #expect(looks == 5 + NewestFollower.steadyLooks)
        #expect(!run.follower.wantsEnd)
    }

    @Test("an end that stays empty is left alone after a few tries, the entries back at it, also when what shows isn't told; entries that all fit in the view aren't moved", arguments: [true, false])
    func emptyEndGivesUp(isTold: Bool) async {
        let (moves, looks, _) = await emptied(isTold: isTold)
        #expect(moves == [0, 0, 1, 0, 2, 0, 4, 0, 8, 0])
        #expect(looks < NewestFollower.mostLooks)
        #expect(await emptied(isTold: isTold, fits: true).moves == [0, 0])
    }

    @Test("an end first seen empty as the looks run out: the entries never left up", arguments: [45, 47, 48, 49, 50])
    func emptyEndLate(at look: Int) async {
        let (moves, _, run) = await emptied(pauses: look)
        #expect(moves.last == nil || moves.last == 0, "\(moves)")
        #expect(run.looks == NewestFollower.mostLooks)
    }

    @Test("a new entry's row coming as the last one's goes, before or after, counts as there; a look between them scrolls to the end once more, never up", arguments: [true, false])
    func newestRowChanges(comesFirst: Bool) async {
        let run = Run()
        run.follower.stepUp = { _ in Issue.record("moved up"); return true }
        run.measured(at(1000, 600), follows: false)
        run.step = { look in
            if look == 1 { run.follower.newestRow(isThere: comesFirst) }
            if look == 2 { run.follower.newestRow(isThere: !comesFirst) }
        }
        #expect(run.follower.askForEnd())
        await run.follower.looks?.value
        #expect(run.scrolls == (comesFirst ? 1 : 2))
    }

    @Test("a scroll to the end that lands short of it, aimed there before the entries grew, scrolls again while the end is wanted (CI's macOS 15, 2026-12-13)")
    func landedShort() {
        // The scroll aimed at a 1000-point end lands once the entries are
        // 1018 tall, with no change of height after it.
        #expect(at(1018, 600).follow(from: at(1018, 0), wanted: true) == (scroll: true, wanted: true))
        // Far short (96 points), in a long list, as CI's macOS 15 landed.
        #expect(at(7250, 6754).follow(from: at(7250, 6000), wanted: true) == (scroll: true, wanted: true))
        // Not wanted (the user scrolled away): left where it is.
        #expect(at(1018, 600).follow(from: at(1018, 0), wanted: false) == (scroll: false, wanted: false))
        // Under half a point down: not a landing.
        #expect(at(1018, 600.4).follow(from: at(1018, 600), wanted: true) == (scroll: false, wanted: true))
    }

    @Test("a slow scroll up from the end, in steps under a point, is the user's: entries growing then don't take it back (R2-2)")
    func slowScrollUp() {
        // Half a point at a time from the end (a trackpad's slow scroll).
        var wanted = false
        var last = at(1000, 600)
        for start in stride(from: 599.5, through: 597.5, by: -0.5) {
            let step = at(1000, start).follow(from: last, wanted: wanted)
            #expect(!step.scroll, "at \(start)")
            wanted = step.wanted
            last = at(1000, start)
        }
        #expect(!wanted)
        // Then the rows are measured taller: left where the user took it.
        #expect(at(1100, 597.5).follow(from: last, wanted: wanted) == (scroll: false, wanted: false))
        // The end left at the same height: not wanted, as the user's.
        #expect(at(1000, 598.5).follow(from: at(1000, 599), wanted: false) == (scroll: false, wanted: false))
        // Still wanted when asked for (an opening, a new entry, Follow turned on).
        #expect(at(1000, 598.5).follow(from: at(1000, 599), wanted: true) == (scroll: false, wanted: true))
    }

    @Test("the window made shorter at the end keeps the end wanted: entries growing after take it back there (F2 of R2-2's review)")
    func shorterWindowKeepsEnd() {
        let atEnd = Extent(height: 1000, visibleStart: 600, visibleEnd: 1000)
        let shorter = Extent(height: 1000, visibleStart: 600, visibleEnd: 900)
        #expect(shorter.follow(from: atEnd, wanted: false) == (scroll: false, wanted: true))
        let grown = Extent(height: 1100, visibleStart: 600, visibleEnd: 900)
        #expect(grown.follow(from: shorter, wanted: true) == (scroll: true, wanted: true))
    }
}
