import Foundation

/// A clock that only moves when a test says, for code that reads the time:
/// its wall clock (`now`) and a clock only time passing moves (`uptime`,
/// as `Uptime`'s).
package final class ManualClock: Sendable {
    private let current: Locked<(now: Date, uptime: TimeInterval)>

    package init(start: Date = Date(timeIntervalSinceReferenceDate: 0)) {
        current = Locked((start, start.timeIntervalSinceReferenceDate))
    }

    package var now: Date { current.value.now }
    package var uptime: TimeInterval { current.value.uptime }

    /// Time passing: both clocks move.
    package func advance(by seconds: TimeInterval) {
        current.withLock {
            $0.now += seconds
            $0.uptime += seconds
        }
    }

    /// The wall clock alone set forward or back (a time sync, the user
    /// setting the Mac's time): `uptime` doesn't move.
    package func setWallClock(by seconds: TimeInterval) {
        current.withLock { $0.now += seconds }
    }
}
