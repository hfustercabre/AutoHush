import Foundation

/// A `Date` that moves only as time passes (`Uptime`): it reads as the wall
/// clock did when this process first asked, and a time sync or the user
/// setting the Mac's time doesn't move it. The playback pipeline's clock
/// (`MonitoringPipeline`: the arbiter, the monitor, the player's input), so
/// the times it notes and compares never step back: R20-3 of the F2 fix's
/// round 20, where a clock set back dropped a pause's mark. Press checks'
/// waits too (`PressCheck`; C-1 of the 1.4.16 review), and the short waits
/// outside it (`Polling`, `NowPlayingReports`' rest and idle time, the
/// output disconnects' window; C-2 of the 1.4.16 review).
package enum SteadyClock {
    private static let origin = Date().timeIntervalSinceReferenceDate - Uptime.now()

    /// Now, on this clock.
    @Sendable package static func now() -> Date {
        let now = Date(timeIntervalSinceReferenceDate: origin + Uptime.now())
        #if DEBUG
        if let testShift { return now.addingTimeInterval(testShift()) }
        #endif
        return now
    }

    #if DEBUG
    /// Tests only: how far ahead this clock reads, asked at each read. In a
    /// short run it reads as the wall clock does, so a test moves it to
    /// tell what's timed by it from what's timed by `Date()` (F1 and F3 of
    /// the 1.4.16 review).
    @TaskLocal package static var testShift: (@Sendable () -> TimeInterval)?
    #endif
}
