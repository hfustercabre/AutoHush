import AppKit
import CoreGraphics
import Foundation
import Testing
@testable import AutoHushKit
import AutoHushTestSupport

@Suite("PlayerInput")
struct PlayerInputTests {
    private let front = Date(timeIntervalSinceReferenceDate: 1000)

    @Test("input while the player is already in front counts; the click or keys that bring it forward don't")
    func onlyInputInFront() {
        let spans: [PlayerInput.FrontSpan] = [(front, nil)]
        #expect(PlayerInput.inFront(at: front.addingTimeInterval(1), spans: spans))
        #expect(!PlayerInput.inFront(at: front.addingTimeInterval(-0.1), spans: spans)) // the click that brought it forward
    }

    @Test("a click that brings another app forward, a moment before macOS says so, is that app's")
    func clickAwayIsTheOtherApps() {
        let away = front.addingTimeInterval(10)
        let spans: [PlayerInput.FrontSpan] = [(front, away)]
        #expect(PlayerInput.inFront(at: away.addingTimeInterval(-PlayerInput.activationLag - 0.1), spans: spans))
        #expect(!PlayerInput.inFront(at: away.addingTimeInterval(-0.1), spans: spans))
        #expect(!PlayerInput.inFront(at: away.addingTimeInterval(1), spans: spans))
    }

    /// How long ago each kind of input came, as macOS would say; never for the rest.
    private func ago(_ times: [CGEventType: Double]) -> (CGEventType) -> Double {
        { times[$0] ?? .infinity }
    }

    @Test("a click in the player stays the user's though a key is pressed in another app after it; input before the moment doesn't count")
    func eachKindRead() {
        let now = front.addingTimeInterval(20)
        let spans: [PlayerInput.FrontSpan] = [(front, now.addingTimeInterval(-1))] // in front until a second ago
        let input = ago([.leftMouseDown: 2, .keyDown: 0.5])
        #expect(PlayerInput.played(since: now.addingTimeInterval(-3), now: now, spans: spans, secondsSince: input))
        #expect(!PlayerInput.played(since: now.addingTimeInterval(-1.5), now: now, spans: spans, secondsSince: input))
        #expect(!PlayerInput.played(since: now.addingTimeInterval(-3), now: now, spans: [], secondsSince: input)) // never in front
        // A media key doesn't count (the user, 2026-10-25): macOS sends it to the app playing.
        #expect(!PlayerInput.played(since: now.addingTimeInterval(-3), now: now, spans: spans,
                                    secondsSince: ago([CGEventType(rawValue: 14)!: 1])))
    }

    @Test("the player coming forward opens a span, another app closes it, and spans ended over 10 minutes ago are forgotten")
    func spansFollowActivations() {
        var spans = PlayerInput.spans([], afterActivating: "org.example.viewer", player: "org.example.viewer", at: front)
        spans = PlayerInput.spans(spans, afterActivating: "org.example.viewer", player: "org.example.viewer", at: front.addingTimeInterval(1))
        #expect(spans.count == 1) // still the open one
        spans = PlayerInput.spans(spans, afterActivating: "com.apple.Safari", player: "org.example.viewer", at: front.addingTimeInterval(5))
        #expect(spans.first?.to == front.addingTimeInterval(5))
        spans = PlayerInput.spans(spans, afterActivating: "com.apple.Safari", player: "org.example.viewer",
                                  at: front.addingTimeInterval(5 + PlayerInput.spanMemory + 1))
        #expect(spans.isEmpty)
    }

    @Test("the player in front as it starts counts from then; another app in front doesn't", arguments: [true, false])
    func frontAtStart(_ playerInFront: Bool) {
        let input = PlayerInput(bundleID: "org.example.viewer", secondsSince: { _ in 0 },
                                frontmost: { playerInFront ? "org.example.viewer" : "com.apple.Safari" },
                                activations: NotificationCenter(), clicks: noClicks)
        #expect(input.since(SteadyClock.now().addingTimeInterval(-1)) == playerInFront)
    }

    @Test("the player coming forward counts from then, as macOS says so; another app coming forward ends it")
    func comingForward() {
        let player = "com.example.jukebox"
        let center = NotificationCenter()
        let input = PlayerInput(bundleID: player, secondsSince: { _ in 0 }, frontmost: { nil }, activations: center, clicks: noClicks)
        let before = SteadyClock.now().addingTimeInterval(-1)
        #expect(!input.since(before))
        center.post(name: NSWorkspace.didActivateApplicationNotification, object: nil,
                    userInfo: [NSWorkspace.applicationUserInfoKey: FakeRunningApplication(bundleID: player)])
        #expect(input.since(before))

        let other = FakeRunningApplication(bundleID: "com.example.otherapp")
        center.post(name: NSWorkspace.didActivateApplicationNotification, object: nil,
                    userInfo: [NSWorkspace.applicationUserInfoKey: other])
        #expect(!input.since(before)) // input now is the other app's
    }

    @Test("its times are kept and compared on the clock it's given, the arbiter's (R20-3), not the wall clock")
    func timesOnItsClock() {
        let clock = ManualClock(start: front)
        let input = PlayerInput(bundleID: "org.example.viewer", secondsSince: { _ in 1 }, frontmost: { "org.example.viewer" },
                                activations: NotificationCenter(), clicks: noClicks, clock: { clock.now })
        clock.advance(by: 10) // a key a second ago: front + 9, in front since front
        #expect(input.since(front.addingTimeInterval(5)))
        #expect(!input.since(front.addingTimeInterval(9.5)))
    }

    @Test("the player coming forward is timed on the clock it's given (R-1 of the 1.4.16 review)")
    func activationOnItsClock() {
        let player = "com.example.jukebox", center = NotificationCenter()
        let clock = ManualClock(start: front)
        let input = PlayerInput(bundleID: player, secondsSince: { _ in 1 }, frontmost: { nil }, activations: center,
                                clicks: noClicks, clock: { clock.now })
        clock.advance(by: 10)
        center.post(name: NSWorkspace.didActivateApplicationNotification, object: nil,
                    userInfo: [NSWorkspace.applicationUserInfoKey: FakeRunningApplication(bundleID: player)])
        clock.advance(by: 5) // a key a second ago: front + 14, in front since front + 10
        #expect(input.since(front.addingTimeInterval(12)))
        #expect(!input.since(front.addingTimeInterval(14.5)))
    }

    @Test("unless given a clock, the player coming forward and the input are timed on SteadyClock's, the arbiter's (F3 of the 1.4.16 review)")
    func steadyClockByDefault() {
        let player = "com.example.jukebox", center = NotificationCenter(), clicks = noClicks
        SteadyClock.$testShift.withValue({ 86_400 }) { // a day ahead of the wall clock
            let input = PlayerInput(bundleID: player, secondsSince: { _ in 0 }, frontmost: { nil }, activations: center,
                                    clicks: clicks)
            center.post(name: NSWorkspace.didActivateApplicationNotification, object: nil,
                        userInfo: [NSWorkspace.applicationUserInfoKey: FakeRunningApplication(bundleID: player)])
            #expect(input.since(SteadyClock.now().addingTimeInterval(-10)))
        }
    }

    /// Clicks in no player's window.
    private var noClicks: PlayerWindowClicks { PlayerWindowClicks(memory: PlayerInput.spanMemory) { _ in false } }

    @Test("a click in the player's menu bar icon or menu counts as the user's, the player not in front; one in another app's, or in its ordinary window, doesn't")
    func clickInPlayersWindow() {
        let clicks = PlayerWindowClicks(memory: PlayerInput.spanMemory) { $0 == 42 }
        let input = PlayerInput(bundleID: "com.example.menubarplayer", secondsSince: { _ in .infinity }, frontmost: { "com.apple.finder" },
                                activations: NotificationCenter(), clicks: clicks)
        let before = SteadyClock.now().addingTimeInterval(-1)
        let windows = [PlayerWindowClicksTests.window(CGRect(x: 1100, y: 0, width: 24, height: 24), owner: 42, layer: 25),
                       PlayerWindowClicksTests.window(CGRect(x: 1200, y: 100, width: 300, height: 300), owner: 42),
                       PlayerWindowClicksTests.window(CGRect(x: 0, y: 0, width: 1600, height: 1000), owner: 99)]
        clicks.take(at: CGPoint(x: 300, y: 300), windows: windows, date: SteadyClock.now()) // another app's window
        #expect(!input.since(before))
        // Its ordinary window: the click brings it forward, and it may play its trailer again.
        clicks.take(at: CGPoint(x: 1300, y: 200), windows: windows, date: SteadyClock.now())
        #expect(!input.since(before))
        clicks.take(at: CGPoint(x: 1110, y: 10), windows: windows, date: SteadyClock.now()) // the player's menu bar icon
        #expect(input.since(before))
        #expect(!input.since(SteadyClock.now().addingTimeInterval(1))) // not after a later moment
    }
}
