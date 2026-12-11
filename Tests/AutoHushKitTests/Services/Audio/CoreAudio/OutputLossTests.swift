import CoreAudio
import Foundation
import Testing
@testable import AutoHushKit

/// Pause on disconnect's reading of Core Audio's changes: the output in use
/// leaving the devices, before or after macOS announces the next one.
@Suite("OutputLoss")
struct OutputLossTests {
    private let headphones: AudioObjectID = 7, speakers: AudioObjectID = 3
    private let start = Date(timeIntervalSinceReferenceDate: 0)

    @Test("the watcher times its signs by SteadyClock unless it's given a clock (C-3 of the 1.4.17 review)")
    func watcherOnSteadyClock() {
        SteadyClock.$testShift.withValue({ 86_400 }) { // a day ahead of the wall clock
            #expect(abs(CoreAudioOutputDisconnectWatcher().clock().timeIntervalSinceNow - 86_400) < 60)
        }
    }

    @Test("the output in use leaving the devices is a disconnect")
    func leaves() {
        var loss = OutputLoss()
        #expect(loss.update(output: headphones, current: headphones, devices: [speakers], now: start) != nil)
    }

    @Test("the next output announced first, then the old one leaving: a disconnect all the same, once")
    func leavesAfterTheSwitch() {
        var loss = OutputLoss()
        #expect(loss.update(output: headphones, current: speakers, devices: [headphones, speakers], now: start) == nil)
        #expect(loss.update(output: speakers, current: speakers, devices: [speakers], now: start + 0.5) != nil)
        #expect(loss.update(output: speakers, current: speakers, devices: [speakers], now: start + 1) == nil)
    }

    @Test("another output chosen by the user, the old one still there: no disconnect, nor when it leaves much later")
    func chosen() {
        var loss = OutputLoss()
        #expect(loss.update(output: headphones, current: speakers, devices: [headphones, speakers], now: start) == nil)
        #expect(loss.update(output: speakers, current: speakers, devices: [headphones, speakers], now: start + 1) == nil)
        #expect(loss.update(output: speakers, current: speakers, devices: [speakers],
                            now: start + CoreAudioOutputDisconnectWatcher.sameDisconnect + 1) == nil)
    }

    @Test("another device coming or going while the output in use stays: no disconnect")
    func otherDevices() {
        var loss = OutputLoss()
        #expect(loss.update(output: speakers, current: speakers, devices: [speakers, headphones], now: start) == nil)
        #expect(loss.update(output: speakers, current: speakers, devices: [speakers], now: start + 1) == nil)
    }
    @Test("the clock set back after the next output was announced (a time sync): the old output leaving long before is a new change, not that one's, so not a disconnect (F3 of the race fixes' review)")
    func clockSetBack() {
        var loss = OutputLoss()
        #expect(loss.update(output: headphones, current: speakers, devices: [headphones, speakers], now: start) == nil)
        #expect(loss.update(output: speakers, current: speakers, devices: [speakers], now: start - 60) == nil)
    }

    @Test("a sign within 2 s of the last one, either way, is the same disconnect; further, it's another (F3 of the race fixes' review)",
          arguments: [(0.5, true), (1.9, true), (-1.9, true), (2.0, false), (-2.0, false), (-60, false)])
    func sameDisconnectWindow(elapsed: TimeInterval, same: Bool) {
        #expect(CoreAudioOutputDisconnectWatcher.isSameDisconnect(elapsed) == same)
    }

    @Test("a disconnect is told once: its other sign within 2 s isn't told again, a sign later is another (G-1 of the 1.4.16 release's fixes)")
    func toldOnce() {
        var told = DisconnectsTold()
        let news = [0, 1.5, 3, 4].map { told.isNew(at: start + $0) }
        #expect(news == [true, false, true, false])
    }
}
