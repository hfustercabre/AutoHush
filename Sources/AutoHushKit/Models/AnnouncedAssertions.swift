import Foundation

/// The power assertions an app was seen holding while its sound was on, by
/// name: what AntiDot mode learns about how the app tells macOS it plays.
/// Saved across launches by the app.
package struct AnnouncedAssertions: Equatable, Sendable {
    /// More names than this are not learned: an app naming its assertions
    /// differently each time has nothing to learn from.
    static let namesLimit = 8

    /// Names of assertions that kept the Mac awake.
    var system: Set<String>
    /// Names of assertions that kept only the display awake.
    var display: Set<String>

    package init(system: Set<String> = [], display: Set<String> = []) {
        self.system = system
        self.display = display
    }

    /// The app tells macOS when it plays: it kept the Mac awake while its
    /// sound was on.
    var announcesPlayback: Bool { !system.isEmpty }

    /// The app announces only video with sound, through one assertion that
    /// keeps the display awake while the video is visible and the Mac while
    /// it's hidden (measured: WebKit, so Safari). Its sound without video
    /// announces nothing.
    var announcesVideoOnly: Bool { !system.isDisjoint(with: display) }

    /// Whether `held` says the app plays, AntiDot mode's rule: an assertion
    /// keeping the Mac awake, or, for an app announcing only video, one of
    /// its names keeping just the display awake. The check and an added app
    /// in use read it too (R3, the full check, 2026-10-19: one rule).
    package func announcing(_ held: Set<PowerAssertion>) -> Bool {
        held.contains { $0.kind == .system || (announcesVideoOnly && system.contains($0.name)) }
    }

    /// Adds the names among `assertions`; `true` when one was new.
    @discardableResult
    package mutating func learn(_ assertions: Set<PowerAssertion>) -> Bool {
        var changed = false
        for assertion in assertions {
            switch assertion.kind {
            case .system where system.count < Self.namesLimit:
                changed = system.insert(assertion.name).inserted || changed
            case .display where display.count < Self.namesLimit:
                changed = display.insert(assertion.name).inserted || changed
            default:
                break
            }
        }
        return changed
    }
}
