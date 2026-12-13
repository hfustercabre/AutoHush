import Foundation
import Testing
@testable import AutoHushKit
import AutoHushTestSupport

@Suite("SteadyClock")
struct SteadyClockTests {
    @Test("reads as the wall clock did when first asked, and moves as Uptime does (R20-3)")
    func movesWithUptime() async throws {
        let (steady, up) = (SteadyClock.now(), Uptime.now())
        // Loose: the origin may be set earlier in the run, and the VM's
        // wall clock may step since (its time sync after a resume).
        #expect(abs(steady.timeIntervalSinceNow) < 60)
        try await Task.sleep(for: .milliseconds(50))
        let (steady2, up2) = (SteadyClock.now(), Uptime.now())
        #expect(abs(steady2.timeIntervalSince(steady) - (up2 - up)) < 0.001)
        #expect(steady2 > steady)
    }
}
