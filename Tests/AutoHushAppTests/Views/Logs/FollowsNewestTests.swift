import Foundation
import Testing
@testable import AutoHushApp

/// When the logs window goes back to its end: the entries grew while it
/// showed or was asked for (app-views-1 on macOS 15, 2026-12-11).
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
        #expect(at(1400, 600).follow(from: at(1000, 600), wanted: false) == (true, true))
        // Empty (the end showing), then loaded at the top.
        #expect(at(1400, 0).follow(from: at(100, 0), wanted: false) == (true, true))
        // An earlier scroll landing short while the rows are measured: still wanted (F2).
        #expect(at(1600, 900).follow(from: at(1400, 0), wanted: true) == (true, true))
        // ... and not when nobody asked and the end didn't show.
        #expect(at(1600, 900).follow(from: at(1400, 0), wanted: false) == (false, false))
        // Home or Page Up as the rows coming into view are measured: the user's (F1).
        #expect(at(1200, 0).follow(from: at(1000, 600), wanted: true) == (false, false))
        // Rows above measured shorter, SwiftUI keeping the rows in view: not
        // the user's, still wanted (R2-1).
        #expect(at(1300, 500).follow(from: at(1400, 600), wanted: true) == (true, true))
        // The user scrolled up: same height, no longer wanted.
        #expect(at(1000, 300).follow(from: at(1000, 600), wanted: true) == (false, false))
        // Grew and still at the end (within a point): reached.
        #expect(at(1400, 999.5).follow(from: at(1000, 600), wanted: true) == (false, false))
        // Same height, end out of view, nobody moved: kept wanted, no scroll.
        #expect(at(1000, 0).follow(from: at(1000, 0), wanted: true) == (false, true))
    }
}
