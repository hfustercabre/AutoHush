import Foundation
import Testing
@testable import AutoHushKit

@Suite("SteadyClock")
struct SteadyClockTests {
    @Test("reads as the wall clock did when first asked, and moves as Uptime does (R20-3)")
    func movesWithUptime() async throws {
        let (before, steady, after) = (Uptime.now(), SteadyClock.now(), Uptime.now())
        // Loose: the origin may be set earlier in the run, and the VM's
        // wall clock may step since (its time sync after a resume).
        #expect(abs(steady.timeIntervalSinceNow) < 60)
        try await Task.sleep(for: .milliseconds(50))
        let (before2, steady2, after2) = (Uptime.now(), SteadyClock.now(), Uptime.now())
        // Between the shortest and the longest that passed on Uptime, read on
        // both sides of each: a busy Mac may take milliseconds between two
        // reads. A Date rounds by less than a microsecond.
        let moved = steady2.timeIntervalSince(steady)
        #expect(moved > before2 - after - 0.00001)
        #expect(moved < after2 - before + 0.00001)
        #expect(steady2 > steady)
    }
}
