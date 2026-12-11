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

    @Test("the arbiter and the audio monitor are timed on it unless given a clock (F3 of the 1.4.16 review)")
    func engineDefaults() async {
        await SteadyClock.$testShift.withValue({ 86_400 }) { // a day ahead of the wall clock
            let arbiter = PlaybackArbiter(player: MockMusicPlayer(state: .paused), configuration: .testing)
            let monitor = AudioMonitor(configuration: .testing, arbiter: arbiter,
                                       snapshotProvider: MockAudioProcessSnapshotProvider(), levelMeter: nil)
            #expect(abs(await arbiter.clock().timeIntervalSinceNow - 86_400) < 60)
            #expect(abs(monitor.clock().timeIntervalSinceNow - 86_400) < 60)
        }
    }

    @Test("Polling's waits are timed on it: with each read of it a minute later, a wait of seconds ends after its first look; a day ahead, a short wait still looks often (C-2 of the 1.4.16 review)")
    func pollingOnIt() {
        let shift = Locked<TimeInterval>(0)
        var looks = 0
        SteadyClock.$testShift.withValue({ shift.withLock { $0 += 60; return $0 } }) {
            #expect(!Polling.wait(seconds: 5, every: 0.01) { looks += 1; return false })
        }
        #expect(looks == 1)
        looks = 0
        SteadyClock.$testShift.withValue({ 86_400 }) { // its deadline on the wall clock would end it at once
            #expect(!Polling.wait(seconds: 1, every: 0.01) { looks += 1; return false }) // long enough under load
        }
        #expect(looks > 2)
    }

    @Test("Polling's run of the run loop for a time is timed on it: with each read of it a minute later, a second's run ends at once, though the run loop has a timer to wait for (R2-3 of the 1.4.17 fixes' diff review)")
    func runLoopForOnIt() {
        let timer = Timer(timeInterval: 60, repeats: false) { _ in }
        RunLoop.current.add(timer, forMode: .default)
        defer { timer.invalidate() }
        let shift = Locked<TimeInterval>(0), start = Uptime.now()
        SteadyClock.$testShift.withValue({ shift.withLock { $0 += 60; return $0 } }) { Polling.runLoop(for: 1) }
        #expect(Uptime.now() - start < 0.5) // run(until:) on the wall clock: a second
    }

    @Test("Polling's run-loop pauses are timed on it too: with each read of it a minute later, a pause of a second ends at once, though the run loop has a timer to wait for (P-1 of the 1.4.16 release's fixes)")
    func runLoopPauseOnIt() {
        let timer = Timer(timeInterval: 60, repeats: false) { _ in }
        RunLoop.current.add(timer, forMode: .default)
        defer { timer.invalidate() }
        let shift = Locked<TimeInterval>(0), start = Uptime.now()
        SteadyClock.$testShift.withValue({ shift.withLock { $0 += 60; return $0 } }) {
            _ = Polling.wait(seconds: 5, every: 1, runLoop: true, lookingFirst: false) { false }
        }
        #expect(Uptime.now() - start < 0.5) // run(until:) on the wall clock: a second
    }
}
