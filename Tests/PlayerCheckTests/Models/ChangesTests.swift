import Foundation
import Testing
@testable import PlayerCheck
import AutoHushTestSupport

/// What the check changed, which a stop on another thread puts back.
@Suite("playercheck: what it changed", .readOnlyRun, .waitsTimeLimit)
struct ChangesTests {
    @Test("a switch is noted once, and each change is made whole: a stop takes them all and leaves none")
    func switches() {
        let changes = Changes()
        changes.noteOn("AXManualAccessibility")
        changes.noteOn("AXEnhancedUserInterface")
        changes.noteOn("AXManualAccessibility")
        #expect(changes.switchesOn == ["AXManualAccessibility", "AXEnhancedUserInterface"])
        changes.noteOff("AXManualAccessibility")
        #expect(changes.switchesOn == ["AXEnhancedUserInterface"])
        #expect(changes.takeSwitchesOn() == ["AXEnhancedUserInterface"])
        #expect(changes.switchesOn.isEmpty)
    }

    @Test("a switch this tool turned on isn't found on: it goes back off at the end; one found on first is set back on (playercheck-1)")
    func oursNotFoundOn() {
        let changes = Changes()
        changes.noteOn("AXManualAccessibility")
        changes.foundOn("AXManualAccessibility")
        #expect(!changes.wasFoundOn("AXManualAccessibility"))

        changes.foundOn("AXEnhancedUserInterface")
        changes.noteOn("AXEnhancedUserInterface")
        #expect(changes.wasFoundOn("AXEnhancedUserInterface"))
    }

    @Test("a page switch set on is the tool's own only if it was off: one on already (VoiceOver's) is left on at the end (C-6 of 1.4.4's review)")
    func pageSwitchOnAlready() {
        let changes = Changes()
        changes.noteSetOn("AXEnhancedUserInterface", wasOn: true)
        #expect(changes.switchesOn.isEmpty)
        #expect(changes.wasFoundOn("AXEnhancedUserInterface"))

        changes.noteSetOn("AXManualAccessibility", wasOn: false)
        #expect(changes.switchesOn == ["AXManualAccessibility"])
        // Set on again by a later drag, so it reads on: still this tool's own
        // (playercheck-1), turned off at the end.
        changes.noteSetOn("AXManualAccessibility", wasOn: true)
        #expect(changes.switchesOn == ["AXManualAccessibility"])
        #expect(!changes.wasFoundOn("AXManualAccessibility"))
    }

    @Test("a switch is noted before it's set, so a stop meanwhile puts it back; one not taken is no longer noted; one noted already stays so (K4b-2 of 11-27)")
    func notedBeforeSet() {
        let changes = Changes()
        var seen: [String] = []
        #expect(changes.setOn("AXManualAccessibility") { seen = changes.switchesOn; return true })
        #expect(seen == ["AXManualAccessibility"] && changes.switchesOn == ["AXManualAccessibility"])

        #expect(!changes.setOn("AXEnhancedUserInterface") { seen = changes.switchesOn; return false })
        #expect(seen == ["AXManualAccessibility", "AXEnhancedUserInterface"] && changes.switchesOn == ["AXManualAccessibility"])

        // Noted already: not taken this time, it's still this tool's.
        #expect(!changes.setOn("AXManualAccessibility") { false })
        #expect(changes.switchesOn == ["AXManualAccessibility"])
    }

    @Test("a stop that takes the switches while one is being set puts it back; it isn't noted again after (K4b-2 of 11-27)")
    func stopWhileSetting() {
        let changes = Changes()
        var taken: [String] = []
        #expect(changes.setOn("AXManualAccessibility") { taken = changes.takeSwitchesOn(); return true })
        #expect(taken == ["AXManualAccessibility"] && changes.switchesOn.isEmpty)
    }

    @Test("a switch on before (or that may have been) isn't this tool's while it's set: found on once taken, nothing noted when not (K4b-2 of 11-27)")
    func setOnFoundOn() {
        let changes = Changes()
        var seen: [String] = ["?"]
        #expect(changes.setOn("AXEnhancedUserInterface", wasOn: true) { seen = changes.switchesOn; return true })
        #expect(seen.isEmpty && changes.switchesOn.isEmpty && changes.wasFoundOn("AXEnhancedUserInterface"))

        #expect(!changes.setOn("AXManualAccessibility", wasOn: true) { false })
        #expect(changes.switchesOn.isEmpty && !changes.wasFoundOn("AXManualAccessibility"))
    }

    @Test("switches noted from many threads at once are all kept, each once")
    func atOnce() async {
        let changes = Changes()
        let names = (0..<200).map { "switch \($0)" }
        await withTaskGroup(of: Void.self) { group in
            for name in names {
                group.addTask {
                    changes.noteOn(name)
                    changes.noteOn(name)
                }
            }
        }
        #expect(Set(changes.switchesOn) == Set(names))
        #expect(changes.switchesOn.count == names.count)
    }
}
