import Foundation
import Testing
@testable import AutoHushKit
import AutoHushTestSupport

extension PlaybackArbiterTests {
    // MARK: - Playing silently

    /// Whether the player is heard, as the arbiter asks it (`hearsPlayer`).
    final class Hearing: @unchecked Sendable {
        // Read and written only under `lock`.
        private let lock = NSLock()
        private var hearing: PlayerHearing
        private var askedSince: [Date?] = []
        private var hook: (@Sendable () async -> Void)?
        private var bySince: (@Sendable (Date?) -> PlayerHearing?)?
        init(_ hearing: PlayerHearing) { self.hearing = hearing }
        /// Answers by `since` where it gives one (a look counting from
        /// another time than the one a test follows), `now` otherwise.
        var answerBySince: (@Sendable (Date?) -> PlayerHearing?)? {
            get { lock.withLock { bySince } }
            set { lock.withLock { bySince = newValue } }
        }
        /// Runs as it's asked, before it answers (something changing while
        /// the player is measured).
        var beforeAnswer: (@Sendable () async -> Void)? {
            get { lock.withLock { hook } }
            set { lock.withLock { hook = newValue } }
        }
        func answer(since: Date? = nil) async -> PlayerHearing {
            await beforeAnswer?()
            return ask(since: since)
        }
        var now: PlayerHearing {
            get { lock.withLock { hearing } }
            set { lock.withLock { hearing = newValue } }
        }
        var timesAsked: Int { lock.withLock { askedSince.count } }
        /// From when each ask counted the player's sound.
        var since: [Date?] { lock.withLock { askedSince } }
        func ask(since: Date? = nil) -> PlayerHearing {
            lock.withLock { askedSince.append(since); return bySince?(since) ?? hearing }
        }
    }

    private func makeHearingArbiter(_ player: MockMusicPlayer, hearing: Hearing, scheduler: ManualDebounceScheduler,
                                    published: LastPublished, tapsAllowed: Locked<Bool> = Locked(true)) -> PlaybackArbiter {
        PlaybackArbiter(player: player, configuration: .testing, debounceScheduler: scheduler,
                        onStatusUpdate: statuses(playback: { published.set($0) }), hearsPlayer: { await hearing.answer(since: $0) },
                        tapsAllowed: { tapsAllowed.value })
    }

    @Test("AntiDot mode turned on while the player plays silently over an app: nothing measures it any more, so it's paused, as any then (G-5 of 12-23)")
    func silentPausedAsAntiDotTurnsOn() async {
        let player = MockMusicPlayer(), hearing = Hearing(.silent), tapsAllowed = Locked(true)
        let scheduler = ManualDebounceScheduler(), published = LastPublished()
        let arbiter = makeHearingArbiter(player, hearing: hearing, scheduler: scheduler, published: published, tapsAllowed: tapsAllowed)
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        #expect(published.state == .playingSilently)
        tapsAllowed.value = false
        hearing.now = .unknown
        await arbiter.setTapsAllowed(false)
        await arbiter.waitForPause()
        #expect(await player.pauseCallCount == 1)
        #expect(published.state == .pausedByMonitor)
    }

    @Test("that pause refused: the look at its silence called off, it isn't pressed again by it (G-5 of 12-23)")
    func silentLookCalledOffAsAntiDotTurnsOn() async {
        let player = MockMusicPlayer(), tapsAllowed = Locked(true), scheduler = ManualDebounceScheduler()
        let arbiter = makeHearingArbiter(player, hearing: Hearing(.silent), scheduler: scheduler, published: LastPublished(),
                                         tapsAllowed: tapsAllowed)
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await player.setFailPause(MusicPlayerError.playerCommandFailed(.pressFailed))
        tapsAllowed.value = false
        await arbiter.setTapsAllowed(false)
        await arbiter.waitUntilIdle()
        let presses = await player.pauseCallCount
        #expect(presses > 0)
        await scheduler.completeNext() // that look's wait
        await arbiter.waitUntilIdle()
        #expect(await player.pauseCallCount == presses)
    }

    @Test("AntiDot mode turned on as the Mac sleeps, the player silent over an app: no longer said to play silently, nor pressed (G-5 of 12-23)")
    func silentOverAsAntiDotTurnsOnAsleep() async {
        let player = MockMusicPlayer(), tapsAllowed = Locked(true), published = LastPublished()
        let arbiter = makeHearingArbiter(player, hearing: Hearing(.silent), scheduler: ManualDebounceScheduler(), published: published,
                                         tapsAllowed: tapsAllowed)
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await arbiter.setAsleep(true)
        #expect(published.state == .playingSilently)
        tapsAllowed.value = false
        await arbiter.setTapsAllowed(false)
        await arbiter.waitUntilIdle()
        #expect(published.state == .musicPlaying)
        #expect(await player.pauseCallCount == 0)
    }

    @Test("AntiDot mode turned on as the player is measured silent, before that's answered: paused all the same, not left playing silently (G-5 of 12-23)")
    func silentAnswerAfterAntiDotTurnedOn() async {
        let player = MockMusicPlayer(), hearing = Hearing(.silent), tapsAllowed = Locked(true)
        let scheduler = ManualDebounceScheduler(), published = LastPublished()
        let arbiter = makeHearingArbiter(player, hearing: hearing, scheduler: scheduler, published: published, tapsAllowed: tapsAllowed)
        hearing.beforeAnswer = {
            tapsAllowed.value = false
            await arbiter.setTapsAllowed(false)
        }
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        #expect(await player.pauseCallCount == 1)
        #expect(published.state == .pausedByMonitor)
    }

    @Test("the last app stopping while the Mac sleeps: the player no longer plays silently, it's back to playing (G-5 of 12-23)")
    func silentOverOnceAppsStopAsleep() async {
        let player = MockMusicPlayer(), scheduler = ManualDebounceScheduler(), published = LastPublished()
        let arbiter = makeHearingArbiter(player, hearing: Hearing(.silent), scheduler: scheduler, published: published)
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await arbiter.setAsleep(true)
        #expect(published.state == .playingSilently)
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        #expect(published.state == .musicPlaying)
    }

    @Test("a player that says it plays but isn't heard isn't paused: it's playing silently, asked again every second, and paused once heard")
    func silentPlayerNotPaused() async {
        let player = MockMusicPlayer()
        let hearing = Hearing(.silent) // a muted trailer
        let scheduler = ManualDebounceScheduler(), published = LastPublished()
        let arbiter = makeHearingArbiter(player, hearing: hearing, scheduler: scheduler, published: published)
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await TestWait.until { published.state == .playingSilently }
        #expect(await player.pauseCallCount == 0)
        #expect(scheduler.scheduledDelays.last == PlaybackArbiter.silentRecheckInterval)

        await scheduler.completeNext() // still silent: listened to again later
        await TestWait.until { hearing.timesAsked == 2 && scheduler.scheduledDelays.count == 2 }
        #expect(await player.pauseCallCount == 0)

        hearing.now = .heard // the real thing starts
        await scheduler.completeNext()
        await TestWait.until { await player.pauseCallCount == 1 }
        await TestWait.until { published.state == .pausedByMonitor }
        #expect(published.state == .pausedByMonitor)
    }

    @Test("a player playing silently stays so when it can no longer be measured (the other app's output closed): it isn't paused")
    func silentStaysSilentUnmeasured() async {
        let player = MockMusicPlayer()
        let hearing = Hearing(.silent)
        let scheduler = ManualDebounceScheduler(), published = LastPublished()
        let arbiter = makeHearingArbiter(player, hearing: hearing, scheduler: scheduler, published: published)
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await TestWait.until { published.state == .playingSilently }
        hearing.now = .unknown
        await scheduler.completeNext()
        await TestWait.until { hearing.timesAsked == 2 && scheduler.scheduledDelays.count == 2 }
        #expect(await player.pauseCallCount == 0)
        #expect(published.state == .playingSilently)
    }

    @Test("a player measured too briefly to tell waits the rest before it's paused, and is paused at once when heard meanwhile")
    func briefMeasureWaits() async {
        let player = MockMusicPlayer()
        let hearing = Hearing(.measuring(remaining: 0.4))
        let scheduler = ManualDebounceScheduler(), published = LastPublished()
        let arbiter = makeHearingArbiter(player, hearing: hearing, scheduler: scheduler, published: published)
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await TestWait.until { scheduler.scheduledDelays.last == 0.4 }
        #expect(await player.pauseCallCount == 0)
        #expect(published.state != .playingSilently)

        hearing.now = .heard
        await scheduler.completeNext()
        await TestWait.until { await player.pauseCallCount == 1 }
    }

    @Test("a player that can't be listened to (AntiDot mode) is paused as before")
    func unheardPlayerPausedWithoutLevels() async {
        let player = MockMusicPlayer()
        let scheduler = ManualDebounceScheduler(), published = LastPublished()
        let arbiter = makeHearingArbiter(player, hearing: Hearing(.unknown), scheduler: scheduler, published: published)
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await TestWait.until { await player.pauseCallCount == 1 }
        #expect(published.state != .playingSilently)
    }

    @Test("a player playing silently that pauses or closes its output is no longer playing silently")
    func silenceForgotten() async {
        for byOutput in [false, true] {
            let player = MockMusicPlayer()
            let scheduler = ManualDebounceScheduler(), published = LastPublished()
            let arbiter = makeHearingArbiter(player, hearing: Hearing(.silent), scheduler: scheduler, published: published)
            await arbiter.sourceChanged("org.example.viewer", playing: true) // measured alongside it: silent
            await TestWait.until { published.state == .playingSilently }
            await arbiter.handlePlayerStateChange(.playing) // said again: still silent
            #expect(published.state == .playingSilently)
            if byOutput {
                await arbiter.handleLocalPlaybackChange(false)
                #expect(published.state == .playingElsewhere)
            } else {
                await arbiter.handlePlayerStateChange(.paused)
                #expect(published.state == .musicIdle)
            }
        }
    }

    @Test("once the other apps stop, nothing measures a player playing silently: it shows as playing, and nothing is paused or played")
    func silenceForgottenWhenAppsStop() async {
        let player = MockMusicPlayer()
        let scheduler = ManualDebounceScheduler(), published = LastPublished()
        let arbiter = makeHearingArbiter(player, hearing: Hearing(.silent), scheduler: scheduler, published: published)
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await TestWait.until { published.state == .playingSilently }
        await arbiter.sourceChanged("org.example.viewer", playing: false)
        await arbiter.waitUntilIdle()
        #expect(published.state == .musicPlaying)
        #expect(await player.pauseCallCount == 0)
        #expect(await player.playCallCount == 0)
    }

    @Test("a player playing silently is paused the moment the monitor hears it, not at the next look")
    func silentPlayerPausedWhenHeard() async {
        let player = MockMusicPlayer()
        let hearing = Hearing(.silent)
        let scheduler = ManualDebounceScheduler(), published = LastPublished()
        let arbiter = makeHearingArbiter(player, hearing: hearing, scheduler: scheduler, published: published)
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await TestWait.until { published.state == .playingSilently }
        hearing.now = .heard
        await arbiter.handlePlayerHeard()
        await TestWait.until { await player.pauseCallCount == 1 }
        await arbiter.waitForPause()
        await player.setState(.playing) // it starts again before the look that was pending
        await scheduler.completeNext() // that look, called off
        await arbiter.waitUntilIdle()
        #expect(await player.pauseCallCount == 1)
    }

    @Test("not heard, a player known to play only by its open output (it reports no state) shows as not playing, not as playing silently")
    func silentWithoutStateNotPlaying() async {
        let player = MockMusicPlayer()
        await player.setStatesItself(false)
        let scheduler = ManualDebounceScheduler(), published = LastPublished()
        let arbiter = makeHearingArbiter(player, hearing: Hearing(.silent), scheduler: scheduler, published: published)
        await arbiter.sourceChanged("org.example.viewer", playing: true)
        await TestWait.until { scheduler.scheduledDelays.last == PlaybackArbiter.silentRecheckInterval }
        await arbiter.waitForPause()
        #expect(published.state == .musicIdle)
        #expect(await player.pauseCallCount == 0)
    }

}
