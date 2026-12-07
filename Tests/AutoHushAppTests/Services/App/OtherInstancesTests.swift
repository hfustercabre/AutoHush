import AppKit
import Testing
@testable import AutoHushApp
import AutoHushTestSupport

@Suite("OtherInstances", .waitsTimeLimit)
struct OtherInstancesTests {
    /// Stand-in processes: which are running, which quit when asked, and the
    /// signals they got.
    private final class Processes: Sendable {
        private let state: Locked<(running: Set<pid_t>, signals: [String])>
        private let stubborn: Set<pid_t>

        init(running: Set<pid_t>, stubborn: Set<pid_t> = []) {
            state = Locked((running, []))
            self.stubborn = stubborn
        }

        var signals: [String] { state.value.signals }

        var instances: OtherInstances {
            OtherInstances(
                list: { self.state.value.running.sorted() },
                send: { pid, signal in
                    self.state.withLock { state in
                        state.signals.append("\(signal == SIGTERM ? "TERM" : "KILL") \(pid)")
                        if signal == SIGKILL || !self.stubborn.contains(pid) { state.running.remove(pid) }
                    }
                },
                isRunning: { pid in self.state.value.running.contains(pid) }
            )
        }
    }

    @Test("with no other copy running, nothing is sent")
    func alone() async {
        let processes = Processes(running: [])
        #expect(await processes.instances.quitAll() == [])
        #expect(processes.signals.isEmpty)
    }

    @Test("other copies are asked to quit, and nothing more once they have")
    func asksToQuit() async {
        let processes = Processes(running: [101, 102])
        #expect(await processes.instances.quitAll(grace: .seconds(1), poll: .milliseconds(10)) == [101, 102])
        #expect(processes.signals == ["TERM 101", "TERM 102"])
    }

    @Test("a copy that doesn't quit in time is forced to")
    func forcesStuckCopy() async {
        let processes = Processes(running: [101, 102], stubborn: [102])
        await processes.instances.quitAll(grace: .milliseconds(50), poll: .milliseconds(10))
        #expect(processes.signals == ["TERM 101", "TERM 102", "KILL 102"])
    }

    @Test("only copies opened before this one quit; opened together, the lower process ID does")
    func onlyOlderCopiesQuit() {
        let now = Date()
        #expect(OtherInstances.isOlder(launch: now - 60, pid: 500, than: now, ownPID: 400))
        #expect(!OtherInstances.isOlder(launch: now + 1, pid: 300, than: now, ownPID: 400))
        #expect(OtherInstances.isOlder(launch: now, pid: 300, than: now, ownPID: 400))
        #expect(!OtherInstances.isOlder(launch: now, pid: 500, than: now, ownPID: 400))
        #expect(!OtherInstances.isOlder(launch: now - 60, pid: 400, than: now, ownPID: 400)) // itself
        // A copy whose start is unknown quits, as before.
        #expect(OtherInstances.isOlder(launch: nil, pid: 500, than: now, ownPID: 400))
        #expect(OtherInstances.isOlder(launch: now, pid: 500, than: nil, ownPID: 400))
    }

    @Test("the live list has no copy of an app that isn't running")
    func liveListWithoutCopies() {
        // This process isn't listed either way (the test runner isn't an app):
        // leaving it out is `isOlder`'s, checked in onlyOlderCopiesQuit.
        let instances = OtherInstances.live(bundleIdentifier: "com.autohush.AutoHush.not-running")
        #expect(instances.list().isEmpty)
    }

    // Cancelled, not failed, where no Finder runs (the 2026-11-06 full check's
    // T-16). One read of Finder's list decides that and gives the app checked,
    // read again a few times 100 ms apart while it's empty: it came back
    // empty once with Finder running (a gate run, 2026-12-07).
    @Test("a process ID taken by another process since isn't a copy still running, so it's never forced to quit")
    func reusedProcessID() async throws {
        let instances = OtherInstances.live(bundleIdentifier: "com.autohush.AutoHush.not-running")
        #expect(!instances.isRunning(getpid())) // running, but not an app
        #expect(!instances.isRunning(99_999))   // no such process
        // An app's: running, but another app.
        var finders = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder")
        for _ in 1..<5 where finders.isEmpty {
            try await Task.sleep(for: .milliseconds(100))
            finders = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder")
        }
        guard let finder = finders.first else { try Test.cancel("no Finder running here") }
        #expect(!instances.isRunning(finder.processIdentifier))
        #expect(OtherInstances.live(bundleIdentifier: "com.apple.finder").isRunning(finder.processIdentifier))
    }
}
