import Foundation
import Testing
@testable import AutoHushKit

@Suite("ResumeLevel")
struct ResumeLevelTests {
    private let start = Date(timeIntervalSince1970: 1_000)

    /// The music heard at `rms` for 3 s, fading out to a tenth, then paused by AutoHush.
    private func paused(_ rms: Float = 0.1) -> ResumeLevel {
        var level = ResumeLevel()
        for tick in 0..<12 { level.noteMusic(rms: rms, at: start.addingTimeInterval(Double(tick) * 0.25)) }
        level.noteMusic(rms: rms / 3, at: start.addingTimeInterval(3.1))
        level.noteMusic(rms: rms / 10, at: start.addingTimeInterval(3.3))
        level.setMusicPaused(true, at: start.addingTimeInterval(3.4), fadeOutTail: 1.25)
        return level
    }

    @Test("the music's loudness is its loudest second before the pause, the fade-out aside")
    func reference() throws {
        let level = paused()
        #expect(abs(try #require(level.reference) - 0.1) < 0.0001)
    }

    @Test("heard only half a second before its 1-s fade-out (an app's start confirmed, the music tapped only then), the music's loudness leaves the fade-out out (K1b-1 of 11-27)")
    func referenceWithShortLeadIn() throws {
        var level = ResumeLevel()
        // Full at 0 and 0.25 s; the fade from 0.4 s, 50 dB a second, then the pause.
        for (at, dB) in [(0, 0), (0.25, 0), (0.5, -5), (0.75, -17.5), (1.0, -30), (1.25, -42.5)] as [(Double, Float)] {
            level.noteMusic(rms: 0.1 * pow(10, dB / 20), at: start.addingTimeInterval(at))
        }
        level.setMusicPaused(true, at: start.addingTimeInterval(1.6), fadeOutTail: 1 + 0.25)
        #expect(abs(20 * log10(try #require(level.reference) / 0.1)) < 0.1)
    }

    @Test("all heard during the fade-out's tail (no fade, the music tapped only at the end), the music's loudness is its loudest look")
    func referenceAllInTail() throws {
        var level = ResumeLevel()
        level.noteMusic(rms: 0.1, at: start)
        level.noteMusic(rms: 0.05, at: start.addingTimeInterval(0.25))
        level.setMusicPaused(true, at: start.addingTimeInterval(0.5), fadeOutTail: 1.25)
        #expect(abs(try #require(level.reference) - 0.1) < 0.0001)
    }

    @Test("with no app heard during the pause, the volume stays as it is")
    func noAppsHeard() {
        #expect(paused().offsetDB(maxCut: 10, minCut: 2) == nil)
    }

    @Test("the apps' loudness is their average during the pause, and the volume goes down to it")
    func offset() throws {
        var level = paused()
        level.noteApps(rms: 0.05)
        level.noteApps(rms: 0.05)
        #expect(abs(try #require(level.offsetDB(maxCut: 10, minCut: 2)) + 6.02) < 0.01)
    }

    @Test("the volume goes down 10 dB at most")
    func atMost() {
        var quieter = paused()
        quieter.noteApps(rms: 0.01) // 20 dB quieter
        #expect(quieter.offsetDB(maxCut: 10, minCut: 2) == -10)
    }

    @Test("the volume goes down only when the apps were 2 dB quieter or more, and never up")
    func onlyWhenQuieter() {
        var close = paused()
        close.noteApps(rms: 0.09) // 1 dB quieter
        #expect(close.offsetDB(maxCut: 10, minCut: 2) == nil)
        var louder = paused()
        louder.noteApps(rms: 0.3)
        #expect(louder.offsetDB(maxCut: 10, minCut: 2) == nil) // never up
    }

    @Test("apps heard while the music isn't paused don't count, and a resume forgets everything")
    func forgets() {
        var level = ResumeLevel()
        level.noteApps(rms: 0.01)
        level.noteMusic(rms: 0.1, at: start)
        level.setMusicPaused(true, at: start.addingTimeInterval(0.5))
        #expect(level.appsLevel == nil)
        level.noteApps(rms: 0.01)
        level.setMusicPaused(false, at: start.addingTimeInterval(9))
        #expect(level.reference == nil && level.appsLevel == nil)
        #expect(level.offsetDB(maxCut: 10, minCut: 2) == nil)
    }
}
