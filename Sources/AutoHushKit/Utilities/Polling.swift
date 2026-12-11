import Foundation

/// Waiting on the calling thread until something holds, looking at it every
/// so often: for what macOS doesn't announce (a window coming forward, a
/// panel's rows showing). Between looks the thread sleeps, or runs its run
/// loop with `runLoop` (for the notifications and timers due meanwhile).
/// Timed by `SteadyClock`: a change of the Mac's time doesn't end or stretch
/// a wait (C-2 of the 1.4.16 review).
package enum Polling {
    /// Looks at `done` every `interval` until it holds (true) or `seconds`
    /// have passed (false, its last look made then). With `lookingFirst`
    /// off it waits an interval before its first look (what it waits for
    /// can't hold yet). With `lookingLate` off, the time is checked after
    /// each pause instead of before it: no look is made once it's up.
    @discardableResult
    package static func wait(seconds: Double, every interval: Double, runLoop: Bool = false, lookingFirst: Bool = true,
                             lookingLate: Bool = true, until done: () -> Bool) -> Bool {
        wait(seconds: seconds, every: interval, runLoop: runLoop, lookingFirst: lookingFirst, lookingLate: lookingLate,
             reading: done, until: { $0 })
    }

    /// `wait(seconds:every:runLoop:lookingFirst:lookingLate:until:)` keeping
    /// what it looks at: reads `read` until `done` holds of it, and returns
    /// the last read.
    package static func wait<Value>(seconds: Double, every interval: Double, runLoop: Bool = false, lookingFirst: Bool = true,
                                    lookingLate: Bool = true, reading read: () -> Value, until done: (Value) -> Bool) -> Value {
        let deadline = SteadyClock.now().addingTimeInterval(seconds)
        if !lookingFirst { pause(interval, runLoop: runLoop) }
        return poll(until: deadline, every: interval, runLoop: runLoop, lookingLate: lookingLate, from: read(), reading: read, until: done)
    }

    /// The same wait from a first look already made (`first`, read before
    /// something was said or done): it ends at once if `done` holds of it,
    /// else waits an interval before reading again.
    package static func wait<Value>(seconds: Double, every interval: Double, runLoop: Bool = false, from first: Value,
                                    reading read: () -> Value, until done: (Value) -> Bool) -> Value {
        poll(until: SteadyClock.now().addingTimeInterval(seconds), every: interval, runLoop: runLoop, lookingLate: true, from: first,
             reading: read, until: done)
    }

    private static func poll<Value>(until deadline: Date, every interval: Double, runLoop: Bool, lookingLate: Bool, from first: Value,
                                    reading read: () -> Value, until done: (Value) -> Bool) -> Value {
        var value = first
        while !done(value), !lookingLate || SteadyClock.now() < deadline {
            pause(interval, runLoop: runLoop)
            if !lookingLate, SteadyClock.now() >= deadline { break }
            value = read()
        }
        return value
    }

    /// Runs the current run loop for `seconds` on `SteadyClock`, in place of
    /// `run(until:)`, whose date a clock set back puts off (`pause`; R2-3 of
    /// the 1.4.17 fixes' diff review).
    package static func runLoop(for seconds: Double) { pause(seconds, runLoop: true) }

    /// With `runLoop`, it runs until `interval` has passed on `SteadyClock`:
    /// `run(until:)` runs until the wall clock reaches its date, which a
    /// clock set back puts off (P-1 of the 1.4.16 release's fixes). Each
    /// run's own limit is a time span from when it starts. A run loop with
    /// nothing to run returns at once, as `run(until:)` did.
    private static func pause(_ interval: Double, runLoop: Bool) {
        if runLoop {
            let end = SteadyClock.now().addingTimeInterval(interval)
            while true {
                let left = end.timeIntervalSince(SteadyClock.now())
                guard left > 0, RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(left)) else { return }
            }
        } else {
            Thread.sleep(forTimeInterval: interval)
        }
    }
}
