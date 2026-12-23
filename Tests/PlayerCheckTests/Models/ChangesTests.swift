import Foundation
import os
import Testing
@testable import PlayerCheck
import AutoHushKit
import AutoHushTestSupport

/// What the check changed, which a stop on another thread puts back.
@Suite("playercheck: what it changed", .readOnlyRun, .waitsTimeLimit)
struct ChangesTests {
    @Test("when a switch went on is SteadyClock's, as the wait for its page's fuller mode reads it (R2-3 of the 1.4.17 fixes' diff review)")
    func switchTimeOnSteadyClock() throws {
        let changes = Changes()
        SteadyClock.$testShift.withValue({ 86_400 }) { changes.switchSetOn("AXManualAccessibility") } // a day ahead of the wall clock
        let on = try #require(changes.switchSetOnAt("AXManualAccessibility"))
        #expect(abs(on.timeIntervalSinceNow - 86_400) < 60)
    }

    @Test("the app that was in front is brought back only while it runs: quit meanwhile, it isn't opened again (K4b-2 of 12-23)")
    func frontGone() {
        let changes = Changes()
        let url = URL(fileURLWithPath: "/Applications/Jukebox.app")
        changes.frontToRestore = Changes.FrontApp(pid: getpid(), url: url)
        #expect(changes.frontToRestore?.urlWhileRunning() == url)
        #expect(changes.frontToRestore?.urlWhileRunning(stillRuns: { _ in false }) == nil)
        changes.frontToRestore = Changes.FrontApp(pid: .max - 1, url: url) // no process has this number
        #expect(changes.frontToRestore?.urlWhileRunning() == nil)
    }

    @Test("a switch is noted once, and each change is made whole: a stop takes them all and leaves none")
    func switches() {
        let changes = Changes()
        changes.setTaken("AXManualAccessibility")
        changes.setTaken("AXEnhancedUserInterface")
        changes.setTaken("AXManualAccessibility")
        #expect(changes.switchesOn == ["AXManualAccessibility", "AXEnhancedUserInterface"])
        changes.noteOff("AXManualAccessibility")
        #expect(changes.switchesOn == ["AXEnhancedUserInterface"])
        #expect(changes.takeSwitchesOn() == ["AXEnhancedUserInterface"])
        #expect(changes.switchesOn.isEmpty)
    }

    @Test("a switch this tool turned on isn't found on: it goes back off at the end; one found on first is set back on (playercheck-1)")
    func oursNotFoundOn() {
        let changes = Changes()
        changes.setTaken("AXManualAccessibility")
        changes.foundOn("AXManualAccessibility")
        #expect(!changes.wasFoundOn("AXManualAccessibility"))

        changes.foundOn("AXEnhancedUserInterface")
        changes.setTaken("AXEnhancedUserInterface")
        #expect(changes.wasFoundOn("AXEnhancedUserInterface"))
    }

    @Test("a page switch set on is the tool's own only if it was off: one on already (VoiceOver's) is left on at the end (C-6 of 1.4.4's review)")
    func pageSwitchOnAlready() {
        let changes = Changes()
        changes.setTaken("AXEnhancedUserInterface", wasOn: true)
        #expect(changes.switchesOn.isEmpty)
        #expect(changes.wasFoundOn("AXEnhancedUserInterface"))

        changes.setTaken("AXManualAccessibility")
        #expect(changes.switchesOn == ["AXManualAccessibility"])
        // Set on again by a later drag, so it reads on: still this tool's own
        // (playercheck-1), turned off at the end.
        changes.setTaken("AXManualAccessibility", wasOn: true)
        #expect(changes.switchesOn == ["AXManualAccessibility"])
        #expect(!changes.wasFoundOn("AXManualAccessibility"))
    }

    @Test("a switch is noted before it's set, so a stop meanwhile puts it back; one not taken is no longer noted; one noted already stays so (K4b-2 of 11-27)")
    func notedBeforeSet() {
        let changes = Changes()
        var seen: [String] = []
        #expect(changes.setOn("AXManualAccessibility") { seen = changes.switchesOn; return true } off: {})
        #expect(seen == ["AXManualAccessibility"] && changes.switchesOn == ["AXManualAccessibility"])

        #expect(!changes.setOn("AXEnhancedUserInterface") { seen = changes.switchesOn; return false } off: {})
        #expect(seen == ["AXManualAccessibility", "AXEnhancedUserInterface"] && changes.switchesOn == ["AXManualAccessibility"])

        // Noted already: not taken this time, it's still this tool's.
        #expect(!changes.setOn("AXManualAccessibility") { false } off: {})
        #expect(changes.switchesOn == ["AXManualAccessibility"])
    }

    @Test("a switch of this tool's that said it didn't take is put back all the same, after those taken, as it may have taken; not once taken later, or put back; nor one on before; set after the stop took the switches, it's put back at once; read on later, it's found on and left on (the C-3 fix's diff review; R2-3)")
    func refusedPutBack() {
        let changes = Changes()
        #expect(!changes.setOn("AXEnhancedUserInterface") { false } off: {})
        #expect(changes.switchesOn.isEmpty)
        #expect(!changes.setOn("AXManualAccessibility", wasOn: true) { false } off: {}) // on before: not noted
        #expect(changes.setOn("AXManualAccessibility") { true } off: {})
        #expect(changes.takeSwitchesOn() == ["AXManualAccessibility", "AXEnhancedUserInterface"])

        let takenLater = Changes()
        _ = takenLater.setOn("AXEnhancedUserInterface") { false } off: {}
        #expect(takenLater.setOn("AXEnhancedUserInterface") { true } off: {})
        #expect(takenLater.takeSwitchesOn() == ["AXEnhancedUserInterface"]) // once
        let putBack = Changes()
        _ = putBack.setOn("AXEnhancedUserInterface") { false } off: {}
        putBack.noteOff("AXEnhancedUserInterface")
        #expect(putBack.takeSwitchesOn().isEmpty)

        // Read on later: found on, as VoiceOver may have turned it on, so left on.
        for found in [true, false] {
            let late = Changes()
            _ = late.setOn("AXEnhancedUserInterface") { false } off: {}
            if found { late.foundOn("AXEnhancedUserInterface") } else { late.setTaken("AXEnhancedUserInterface", wasOn: true) }
            #expect(late.switchesOn.isEmpty && late.wasFoundOn("AXEnhancedUserInterface"))
            #expect(late.takeSwitchesOn().isEmpty)
        }

        let stopped = Changes()
        var offs = 0
        #expect(!stopped.setOn("AXEnhancedUserInterface") { _ = stopped.takeSwitchesOn(); return false } off: { offs += 1 })
        #expect(offs == 1 && stopped.takeSwitchesOn().isEmpty) // not noted after
    }

    @Test("a refused set of a switch whose state before couldn't be read is left as found, at the end and by a stop meanwhile, as it may be VoiceOver's, on; taken, it's this tool's; one refused earlier, read off then, is still put back (X-2 of 1.4.11's security review)")
    func refusedUnreadLeftAsFound() {
        let unread = Changes()
        #expect(!unread.setOn("AXEnhancedUserInterface", unknownBefore: true) { false } off: {})
        #expect(unread.switchesOn.isEmpty && !unread.wasFoundOn("AXEnhancedUserInterface"))
        #expect(unread.takeSwitchesOn().isEmpty)

        // A stop meanwhile doesn't put it back: the stop's list hasn't it; taken, turned off once set.
        for took in [false, true] {
            let stopped = Changes()
            var offs = 0
            var stopsList: [String] = []
            _ = stopped.setOn("AXEnhancedUserInterface", unknownBefore: true) { stopsList = stopped.takeSwitchesOn(); return took } off: { offs += 1 }
            #expect(stopsList.isEmpty && offs == (took ? 1 : 0))
        }

        let taken = Changes()
        #expect(taken.setOn("AXEnhancedUserInterface", unknownBefore: true) { true } off: {})
        #expect(taken.takeSwitchesOn() == ["AXEnhancedUserInterface"])

        // Refused once read off, then refused again unread: still put back.
        let readOffFirst = Changes()
        _ = readOffFirst.setOn("AXEnhancedUserInterface") { false } off: {}
        #expect(!readOffFirst.setOn("AXEnhancedUserInterface", unknownBefore: true) { false } off: {})
        #expect(readOffFirst.takeSwitchesOn() == ["AXEnhancedUserInterface"])
        // Taken then, unread: this tool's, once (L-1 of the fix's review).
        let takenAfter = Changes()
        _ = takenAfter.setOn("AXEnhancedUserInterface") { false } off: {}
        #expect(takenAfter.setOn("AXEnhancedUserInterface", unknownBefore: true) { true } off: {})
        #expect(takenAfter.switchesOn == ["AXEnhancedUserInterface"])
        #expect(takenAfter.takeSwitchesOn() == ["AXEnhancedUserInterface"])
        let stoppedAfter = Changes()
        var offsAfter = 0
        _ = stoppedAfter.setOn("AXEnhancedUserInterface") { false } off: {}
        #expect(!stoppedAfter.setOn("AXEnhancedUserInterface", unknownBefore: true) { _ = stoppedAfter.takeSwitchesOn(); return false } off: { offsAfter += 1 })
        #expect(offsAfter == 1)
    }

    @Test("a stop that takes the switches while one is being set puts it back; it isn't noted again after (K4b-2 of 11-27); the set landing after the stop's off, it's turned off again, as the stop turns it off, noted already or not; one found on isn't (R6 of the 2026-12-02 fixes' review)")
    func stopWhileSetting() {
        let changes = Changes()
        var taken: [String] = []
        var offs: [String] = []
        #expect(!changes.setOn("AXManualAccessibility") { taken = changes.takeSwitchesOn(); return true } off: { offs.append("AXManualAccessibility") })
        #expect(taken == ["AXManualAccessibility"] && changes.switchesOn.isEmpty)
        #expect(offs == ["AXManualAccessibility"])

        // Noted already (`turnOn` setting one of its own on again).
        let noted = Changes()
        noted.setTaken("AXEnhancedUserInterface")
        offs = []
        #expect(!noted.setOn("AXEnhancedUserInterface") { _ = noted.takeSwitchesOn(); return true } off: { offs.append("AXEnhancedUserInterface") })
        #expect(offs == ["AXEnhancedUserInterface"] && noted.switchesOn.isEmpty)

        // Found on: the stop sets it back on, nothing turned off.
        let found = Changes()
        offs = []
        #expect(found.setOn("AXEnhancedUserInterface", wasOn: true) { _ = found.takeSwitchesOn(); return true } off: { offs.append("AXEnhancedUserInterface") })
        #expect(offs.isEmpty)
    }

    @Test("a switch asked for after the stop took the switches isn't turned on, as nothing would turn it off; one found on is, as the stop sets it back on too (K4b-2 of the 2026-12-02 check)")
    func setAfterStop() {
        let changes = Changes()
        _ = changes.takeSwitchesOn()
        var called = false
        #expect(!changes.setOn("AXManualAccessibility") { called = true; return true } off: {})
        #expect(!called && changes.switchesOn.isEmpty)

        #expect(changes.setOn("AXEnhancedUserInterface", wasOn: true) { true } off: {})
        #expect(changes.switchesOn.isEmpty)
    }

    @Test("a set tells a refusal apart from one the stop prevented or put back, so a stopped check doesn't say a switch the app took wasn't taken; refused as the stop came and left as found, it's a refusal; one found on is set as ever")
    func setResultTellsTheStop() {
        let changes = Changes()
        #expect(changes.setOnResult("AXManualAccessibility", by: { true }, off: {}) == .taken)
        #expect(changes.setOnResult("AXEnhancedUserInterface", by: { false }, off: {}) == .refused)
        #expect(changes.setOnResult("AXEnhancedUserInterface", wasOn: true, by: { false }, off: {}) == .refused)

        // Taken, then put back: the stop took the switches while it was set.
        let taken = Changes()
        var offs = 0
        let putBack = taken.setOnResult("AXManualAccessibility", by: { _ = taken.takeSwitchesOn(); return true }, off: { offs += 1 })
        #expect(putBack == .stopped && offs == 1)
        // Not set at all once the stop took them.
        var called = false
        let notSet = taken.setOnResult("AXEnhancedUserInterface", by: { called = true; return true }, off: {})
        #expect(notSet == .stopped && !called)
        // Found on: set, as the stop sets it back on too.
        #expect(taken.setOnResult("AXEnhancedUserInterface", wasOn: true, by: { true }, off: {}) == .taken)

        // Refused, but put back all the same as it may have taken: the stop's.
        let refused = Changes()
        offs = 0
        let refusedPutBack = refused.setOnResult("AXEnhancedUserInterface", by: { _ = refused.takeSwitchesOn(); return false }, off: { offs += 1 })
        #expect(refusedPutBack == .stopped && offs == 1)
        // Refused with its state before unread: left as found, still a refusal.
        let unread = Changes()
        offs = 0
        let leftAsFound = unread.setOnResult("AXEnhancedUserInterface", unknownBefore: true,
                                             by: { _ = unread.takeSwitchesOn(); return false }, off: { offs += 1 })
        #expect(leftAsFound == .refused && offs == 0)
    }

    @Test("a switch on before (or that may have been) isn't this tool's while it's set: found on once taken, nothing noted when not (K4b-2 of 11-27)")
    func setOnFoundOn() {
        let changes = Changes()
        var seen: [String] = ["?"]
        #expect(changes.setOn("AXEnhancedUserInterface", wasOn: true) { seen = changes.switchesOn; return true } off: {})
        #expect(seen.isEmpty && changes.switchesOn.isEmpty && changes.wasFoundOn("AXEnhancedUserInterface"))

        #expect(!changes.setOn("AXManualAccessibility", wasOn: true) { false } off: {})
        #expect(changes.switchesOn.isEmpty && !changes.wasFoundOn("AXManualAccessibility"))
    }

    @Test("switches noted from many threads at once are all kept, each once")
    func atOnce() async {
        let changes = Changes()
        let names = (0..<200).map { "switch \($0)" }
        await withTaskGroup(of: Void.self) { group in
            for name in names {
                group.addTask {
                    changes.setTaken(name)
                    changes.setTaken(name)
                }
            }
        }
        #expect(Set(changes.switchesOn) == Set(names))
        #expect(changes.switchesOn.count == names.count)
    }

    @Test("a stop waits for a switch being set on another thread, which puts it back once set, before the tool ends; not past its time limit, nor for one found on; the count of sets under way back to none after each kind of set (C-3 of 1.4.9's review; C-1 of 1.4.10's)")
    func stopWaitsForSet() {
        let changes = Changes()
        #expect(changes.waitForSets(timeout: 0))
        let offs = OSAllocatedUnfairLock(initialState: [String]())
        let held = HeldSet(changes, "AXManualAccessibility", off: { offs.withLock { $0.append("AXManualAccessibility") } })
        // The stop takes the switch while its set is under way.
        #expect(changes.takeSwitchesOn() == ["AXManualAccessibility"])
        #expect(!changes.waitForSets(timeout: 0.05))
        held.release()
        #expect(changes.waitForSets(timeout: 5))
        #expect(offs.withLock { $0 } == ["AXManualAccessibility"])
        #expect(held.finished())

        // Found on: on is how the tool leaves it, nothing to wait for.
        let found = Changes()
        let foundSet = HeldSet(found, "AXEnhancedUserInterface", wasOn: true)
        #expect(found.waitForSets(timeout: 0))
        foundSet.release()
        #expect(foundSet.finished())

        // After a found-on set and a set of one noted already, each ended,
        // a set under way is still waited for: none was left counted.
        let counted = Changes()
        #expect(counted.setOn("AXEnhancedUserInterface", wasOn: true) { true } off: {})
        counted.setTaken("AXManualAccessibility")
        #expect(counted.setOn("AXManualAccessibility") { true } off: {})
        #expect(counted.waitForSets(timeout: 0))
        let next = HeldSet(counted, "AXManualAccessibility")
        #expect(!counted.waitForSets(timeout: 0))
        next.release()
        #expect(next.finished())
        #expect(counted.waitForSets(timeout: 5))
    }

    @Test("a switch turned off and on again is a set under way, which a stop waits for; none at all once the stop took the switches, so one found on isn't left off (P-1 of 1.4.10's review)")
    func offAndOnWaitedFor() {
        let changes = Changes()
        changes.foundOn("AXEnhancedUserInterface")
        let entered = DispatchSemaphore(value: 0)
        let release = DispatchSemaphore(value: 0)
        let done = DispatchSemaphore(value: 0)
        let steps = OSAllocatedUnfairLock(initialState: [String]())
        Thread.detachNewThread {
            changes.whileSetting {
                steps.withLock { $0.append("off") }
                entered.signal()
                _ = release.wait(timeout: TestWait.dispatchDeadline)
                _ = changes.setOn("AXEnhancedUserInterface", wasOn: true, by: { steps.withLock { $0.append("on") }; return true }, off: {})
            }
            done.signal()
        }
        #expect(entered.wait(timeout: TestWait.dispatchDeadline) == .success)
        _ = changes.takeSwitchesOn()
        #expect(!changes.waitForSets(timeout: 0.05))
        release.signal()
        #expect(changes.waitForSets(timeout: 5))
        #expect(steps.withLock { $0 } == ["off", "on"])
        #expect(done.wait(timeout: TestWait.dispatchDeadline) == .success)

        var ran = false
        #expect(!changes.whileSetting { ran = true })
        #expect(!ran && changes.waitForSets(timeout: 0))
    }
}

private extension Changes {
    /// A switch set on and taken, as the tool sets one (`setOnResult`).
    func setTaken(_ attribute: String, wasOn: Bool = false) {
        #expect(setOnResult(attribute, wasOn: wasOn, by: { true }, off: {}) == .taken)
    }

    /// Whether a set on (`setOnResult`) was taken (S-4 of 1.4.13's review:
    /// the tool itself asks only for the result).
    func setOn(_ attribute: String, wasOn: Bool = false, unknownBefore: Bool = false,
               by set: () -> Bool, off: () -> Void) -> Bool {
        setOnResult(attribute, wasOn: wasOn, unknownBefore: unknownBefore, by: set, off: off) == .taken
    }
}

/// A `setOn` on another thread, held inside its set until `release`;
/// `finished` waits for its end (a test's time at most).
private struct HeldSet {
    private let go = DispatchSemaphore(value: 0)
    private let done = DispatchSemaphore(value: 0)

    init(_ changes: Changes, _ attribute: String, wasOn: Bool = false, off: @escaping @Sendable () -> Void = {}) {
        let entered = DispatchSemaphore(value: 0)
        let release = go, done = done
        Thread.detachNewThread {
            _ = changes.setOn(attribute, wasOn: wasOn, by: {
                entered.signal()
                _ = release.wait(timeout: TestWait.dispatchDeadline)
                return true
            }, off: off)
            done.signal()
        }
        #expect(entered.wait(timeout: TestWait.dispatchDeadline) == .success)
    }

    func release() { go.signal() }
    func finished() -> Bool { done.wait(timeout: TestWait.dispatchDeadline) == .success }
}
