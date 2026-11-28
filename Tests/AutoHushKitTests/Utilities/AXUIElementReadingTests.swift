import AppKit
import ApplicationServices
import Foundation
import Testing
@testable import AutoHushKit

@Suite("AXUIElement+Reading")
struct AXUIElementReadingTests {
    @Test("an app's element is its process's, and reads of one that isn't there come back empty at once")
    func application() {
        var pid: pid_t = 0
        let own = AXUIElement.application(getpid(), timeout: 0.5)
        #expect(AXUIElementGetPid(own, &pid) == .success && pid == getpid())
        #expect(own.waiting(0.25) === own)
        // No process 2³¹-2: nothing to wait for.
        let gone = AXUIElement.application(.max - 1, timeout: 0.5)
        let start = Date()
        #expect(gone.children(timeout: 0.5).isEmpty)
        #expect(gone.elements(kAXWindowsAttribute, timeout: 0.5).isEmpty)
        #expect(gone.element(kAXMenuBarAttribute, timeout: 0.5) == nil)
        #expect(gone.frame == nil)
        #expect(Date().timeIntervalSince(start) < 3)
    }

    @Test("a read an app didn't answer throws, told apart from an element with nothing there: Safari's tab bar unread isn't one without other tabs (T-5 of 2026-11-27)")
    func readUnanswered() {
        // No process 2³¹-2: the read fails (cannot complete, an invalid element, or Accessibility off).
        let gone = AXUIElement.application(.max - 1, timeout: 0.5)
        #expect(throws: AXReadFailed.self) { try gone.readChildren(timeout: 0.5) }
        #expect(throws: AXReadFailed.self) { try gone.readString(kAXRoleAttribute) }
        #expect(throws: AXReadFailed.self) { try gone.readString(kAXSubroleAttribute) }
    }

    @Test("an app that answers is read: its children, its role, and nothing for what it doesn't have, without throwing",
          .enabled(if: AXIsProcessTrusted() && Self.finder != nil, "needs Accessibility and Finder running"))
    func readAnswered() throws {
        let finder = AXUIElement.application(try #require(Self.finder), timeout: 2)
        #expect(try finder.readString(kAXRoleAttribute) == kAXApplicationRole)
        #expect(try finder.readString("AXNoSuchAttribute") == nil) // unsupported: none, not unanswered
        let children = try finder.readChildren(timeout: 2)
        #expect(!children.isEmpty) // its menu bar at least
        #expect(try children.allSatisfy { try $0.readString(kAXRoleAttribute) != nil })
    }

    private static var finder: pid_t? {
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first?.processIdentifier
    }
}
