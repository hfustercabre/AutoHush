import Testing
import AutoHushTestSupport

@Suite("Gate", .waitsTimeLimit)
struct GateTests {
    @Test("a wait at a closed gate goes on once it's opened, and a cancelled one at once, as a sleep does, so a test whose time is up ends instead of hanging the run (T-1 of 2026-11-27)")
    func cancelledWaitGoesOn() async {
        let gate = Gate()
        let through = Locked(0)
        let opened = Task { await gate.wait(); through.increment() }
        let cancelled = Task { await gate.wait(); through.increment() }
        await TestWait.until { await gate.waiting == 2 }
        cancelled.cancel()
        await TestWait.until { through.value == 1 }
        #expect(await gate.waiting == 1) // the other still held
        await gate.open()
        await opened.value
        await cancelled.value
        #expect(through.value == 2)

        // Cancelled before it waits: it doesn't wait.
        let late = Gate(), lateThrough = Locked(false)
        let early = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            await late.wait()
            lateThrough.value = true
        }
        await TestWait.until { lateThrough.value }
        #expect(await late.waiting == 0)
        await late.open() // a wait that held it lets it end
        await early.value
    }

    @Test("a wait through a cancel holds until the gate opens, as work that doesn't stop when cancelled")
    func waitThroughCancelHolds() async {
        let gate = Gate(), through = Locked(false)
        let held = Task { await gate.waitThroughCancel(); through.value = true }
        await TestWait.until { await gate.waiting == 1 }
        held.cancel()
        for _ in 0..<20 { await Task.yield() }
        #expect(!through.value)
        #expect(await gate.waiting == 1)
        await gate.open()
        await held.value
        #expect(through.value)
    }
}
