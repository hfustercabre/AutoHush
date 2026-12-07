import Foundation

/// Seconds on a clock that only moves forward, as time passes: unlike the
/// wall clock (`Date`), a time sync or the user setting the Mac's time
/// doesn't move it. For spans timed across such a step (R13-I1, C2-REF-3).
package enum Uptime {
    private static let origin = ContinuousClock.now

    /// Seconds since this process first asked.
    package static func now() -> TimeInterval {
        let elapsed = ContinuousClock.now - origin
        return TimeInterval(elapsed.components.seconds) + TimeInterval(elapsed.components.attoseconds) / 1e18
    }
}
