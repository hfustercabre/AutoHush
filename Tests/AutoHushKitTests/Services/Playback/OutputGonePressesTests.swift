import Foundation
import Testing
@testable import AutoHushKit
import AutoHushTestSupport

/// A player's real pause pressed as the output went away, by one
/// monitoring at a time (R5 of the 1.4.12 fixes' review).
@Suite("OutputGonePresses", .waitsTimeLimit)
struct OutputGonePressesTests {
    @Test("a player's press waits for its press under way, another player's doesn't, and none ends as the task that asked for it is cancelled: the chosen player and one held paused, both muted as the output goes away, are pressed at once (R5 of the 1.4.12 fixes' review)")
    func onePressAtATimePerPlayer() async {
        let presses = OutputGonePresses(), held = Gate()
        let order = Locked<[String]>([]), cancelled = Locked<Bool?>(nil)
        let first = Task {
            await presses.press("org.example.player") {
                await held.waitThroughCancel() // a press that goes on though its task is cancelled (AppleScript)
                cancelled.value = Task.isCancelled
                order.append("first")
                return (Date(), 0, nil)
            }
        }
        await TestWait.until { await held.waiting == 1 }
        first.cancel() // its monitoring stopped
        let other = Task {
            await presses.press("org.example.other") {
                order.append("other")
                return (Date(), 0, nil)
            }
        }
        await TestWait.until { order.value.contains("other") } // another player's: at once (one chain for all fails here, not hangs)
        let again = Task {
            await presses.press("org.example.player") {
                order.append("again")
                return (Date(), 0, nil)
            }
        }
        await TestWait.until { await presses.asked == 3 }
        #expect(!order.value.contains("again")) // its turn waits for the press under way
        await held.open()
        _ = await again.value
        _ = await first.value
        _ = await other.value
        #expect(order.value == ["other", "first", "again"])
        #expect(cancelled.value == false)
    }

    @Test("a press that ends while a later one runs leaves that later one the latest: a third waits for it, not only for the first (OutputGonePresses in the routine mutation run, 2026-12-09)")
    func endedPressKeepsTheLaterOneLatest() async {
        let presses = OutputGonePresses(), firstHeld = Gate(), secondHeld = Gate()
        let order = Locked<[String]>([])
        let first = Task {
            await presses.press("org.example.player") {
                await firstHeld.waitThroughCancel()
                order.append("first")
                return (Date(), 0, nil)
            }
        }
        await TestWait.until { await firstHeld.waiting == 1 }
        let second = Task {
            await presses.press("org.example.player") {
                await secondHeld.waitThroughCancel()
                order.append("second")
                return (Date(), 0, nil)
            }
        }
        await TestWait.until { await presses.asked == 2 }
        await firstHeld.open()
        _ = await first.value // ended, the second now pressing
        await TestWait.until { await secondHeld.waiting == 1 }
        let third = Task {
            await presses.press("org.example.player") {
                order.append("third")
                return (Date(), 0, nil)
            }
        }
        await TestWait.until { await presses.asked == 3 }
        try? await Task.sleep(for: .milliseconds(100))
        #expect(order.value == ["first"]) // the third waits for the second
        await secondHeld.open()
        _ = await second.value
        _ = await third.value
        #expect(order.value == ["first", "second", "third"])
    }
}
