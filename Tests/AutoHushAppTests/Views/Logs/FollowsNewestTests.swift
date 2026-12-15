import Foundation
import Testing
@testable import AutoHushApp

/// When the logs window goes back to its end: the entries grew while it
/// showed or was asked for (app-views-1 on macOS 15, 2026-12-11; the diff
/// review's F1, F2, R2-1 and 1.4.18's review's C-1, the same day).
@Suite("FollowsNewest")
struct FollowsNewestTests {
    typealias Extent = LogsView.FollowsNewest.Extent

    /// `height` tall, `start`…`start + 400` showing.
    private func at(_ height: CGFloat, _ start: CGFloat) -> Extent {
        Extent(height: height, visibleStart: start, visibleEnd: start + 400)
    }

    @Test("entries that grow past an end that showed, or was asked for, scroll to it again; a move up never (app-views-1)")
    func follow() {
        // The lines loaded, or the rows measured, after the scroll to the end.
        #expect(at(1400, 600).follow(from: at(1000, 600), wanted: false) == (scroll: true, wanted: true))
        // Empty (the end showing), then loaded at the top.
        #expect(at(1400, 0).follow(from: at(100, 0), wanted: false) == (scroll: true, wanted: true))
        // An earlier scroll landing short while the rows are measured: still wanted (F2).
        #expect(at(1600, 900).follow(from: at(1400, 0), wanted: true) == (scroll: true, wanted: true))
        // ... and not when nobody asked and the end didn't show.
        #expect(at(1600, 900).follow(from: at(1400, 0), wanted: false) == (scroll: false, wanted: false))
        // Home or Page Up as the rows coming into view are measured: the user's (F1).
        #expect(at(1200, 0).follow(from: at(1000, 600), wanted: true) == (scroll: false, wanted: false))
        // Home or Page Up as the rows above are measured shorter: a rise
        // greater than the shrink is the user's (C-1 of 1.4.18's review).
        #expect(at(1300, 600).follow(from: at(1400, 1000), wanted: true) == (scroll: false, wanted: false))
        // Rows above measured shorter, SwiftUI keeping the rows in view: not
        // the user's, still wanted (R2-1).
        #expect(at(1300, 500).follow(from: at(1400, 600), wanted: true) == (scroll: true, wanted: true))
        // The user scrolled up: same height, no longer wanted.
        #expect(at(1000, 300).follow(from: at(1000, 600), wanted: true) == (scroll: false, wanted: false))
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
