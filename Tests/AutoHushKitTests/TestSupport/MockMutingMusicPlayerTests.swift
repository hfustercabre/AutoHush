import Foundation
import Testing
import AutoHushKit
import AutoHushTestSupport

@Suite("MockMutingMusicPlayer", .waitsTimeLimit)
struct MockMutingMusicPlayerTests {
    @Test("it is its inner mock in every player's member, so a test setting one there (it checks its presses, it can't fade…) tests that, not the protocol's default (T-2 of 2026-11-27)")
    func followsItsMock() async throws {
        let mock = MockMusicPlayer(volumeCurve: VolumeCurve(exponent: 2), canFade: false, kind: .safariWebApp,
                                   releasesOnQuit: true, checksItsPresses: true, pausesByMuting: true, needsReopening: true)
        await mock.setStatesItself(false)
        let player = MockMutingMusicPlayer(mock)
        #expect(player.checksItsPresses && !player.canFade && player.kind == .safariWebApp)
        #expect(player.releasesOnQuit && player.pausesByMuting && player.volumeCurve == VolumeCurve(exponent: 2))
        #expect(player.controlPermission == mock.controlPermission)
        #expect(player.installedURL == mock.installedURL && player.isUntested == mock.isUntested)
        #expect(player.ownWordsRead == mock.ownWordsRead && player.needsAudioLevels == mock.needsAudioLevels)
        #expect(await !player.statesItself())

        try await player.pauseQuietly()
        try await player.pauseUncovered()
        #expect(await mock.quietPauses == 1)
        #expect(await mock.uncoveredPauses == 1)
        #expect(await mock.pauseCallCount == 2)
        #expect(await player.needsReopen())
        #expect(await player.reopen())
        #expect(await mock.reopenCount == 1)
        #expect(await !player.needsReopen())
        await player.release()
        #expect(await mock.releases == 1)
    }
}
