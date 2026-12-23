import Foundation
import Testing
@testable import CheckedPlayers
@testable import AutoHushKit
import AutoHushTestSupport
import PlayersTestSupport

extension CheckedPlayerTests {
    @Test("it states itself only by a sure sign that answers: by its sound alone (its output on, or its level heard) never, so it's never taken to play silently")
    func statesItself() async {
        let sign = MockMusicPlayer(state: .playing)
        #expect(await player(ways: [sign], signs: [sign]).statesItself()) // its menu's item, its page's word or its script's state
        let mute = MockMusicPlayer(state: .unknown)
        #expect(await player(ways: [mute], signs: [mute]).statesItself() == false) // a sign that says nothing now

        // No sure sign: its output, on or off, tells nothing of itself.
        for soundOn in [true, false] {
            let way = MockMusicPlayer(state: .playing)
            let unsigned = CheckedPlayer(setup: setup([.menu(menuName: "Play")]), parts: .init(ways: [way], signs: []), reports: nil,
                                         processIdentifier: { 4242 }, soundOn: { _ in soundOn }, pressSleep: { _ in }, audioRecordingAllowed: { true })
            #expect(await unsigned.statesItself() == false, "its output \(soundOn ? "on" : "off")")
        }

        // Told by its level (its Now Playing row doesn't follow it): never, heard or not, and it isn't listened to for it.
        var stale = setup([.panel(rememberedRow: nil)])
        stale.panelRowIsStale = true
        let heard = FakeLevelProbe(audible: true)
        let byLevel = CheckedPlayer(setup: stale, parts: CheckedPlayer.parts(for: stale, store: MemorySetupStore()), reports: nil,
                                    processIdentifier: { 4242 }, levelProbe: heard, soundOn: { _ in true }, audioRecordingAllowed: { true })
        #expect(await byLevel.statesItself() == false)
        #expect(heard.listens == 0)
    }

    @Test("a script that only toggles, with no state, goes by the player's other signs")
    func toggleState() async throws {
        let late = LateState()
        let toggles = MockMusicPlayer(state: .unknown), sign = MockMusicPlayer(state: .playing)
        let jukebox = CheckedPlayer(setup: setup([.menu(menuName: "Play")]),
                                    parts: .init(ways: [toggles], signs: [sign], toggleState: late),
                                    reports: nil, processIdentifier: { 4242 }, pressSleep: { _ in }, audioRecordingAllowed: { true })
        #expect(await late.state() == .playing)
        await sign.overrideState(.paused)
        #expect(await late.state() == .paused)
        _ = jukebox
    }

    @Test("a report of Unknown while it's heard (Apple TV's trailers) says nothing: it isn't listened to, its sound output tells, and its reports still count")
    func unknownReport() async {
        // The reports below count their process as running without asking the
        // system (`processRuns`): both report tests once failed together under
        // Thread Sanitizer, finding no report (B4, 2026-10-25).
        var clients: [pid_t: NowPlayingReports.Client] = [:]
        NowPlayingReports.apply("[com.example.jukebox (\(getpid())) Jukebox ❯] PlaybackState changed from Paused to Unknown", to: &clients)
        let heard = FakeLevelProbe(audible: true)
        let jukebox = CheckedPlayer(setup: setup([.menu(menuName: "Play")]), parts: .init(ways: [], signs: []),
                                    reports: NowPlayingReports(clients: clients, processRuns: { _ in true }), processIdentifier: { 4242 },
                                    levelProbe: heard, soundOn: { _ in true }, audioRecordingAllowed: { true })
        #expect(await jukebox.playerState() == .playing) // its output on
        #expect(heard.listens == 0) // nothing to check against its level

        NowPlayingReports.apply("[com.example.jukebox (\(getpid())) Jukebox ❯] PlaybackState changed from Unknown to Paused", to: &clients)
        let silent = FakeLevelProbe(audible: false)
        let paused = CheckedPlayer(setup: setup([.menu(menuName: "Play")]), parts: .init(ways: [], signs: []),
                                   reports: NowPlayingReports(clients: clients, processRuns: { _ in true }), processIdentifier: { 4242 },
                                   levelProbe: silent, soundOn: { _ in true }, audioRecordingAllowed: { true })
        #expect(await paused.playerState() == .paused) // its output open, silent: as it reports
    }

    @Test("while macOS's log is first read, its open output isn't taken for playing: its report tells once it's there (G-4 of 12-23)")
    func logStillRead() async {
        let readable = Locked(false)
        var clients: [pid_t: NowPlayingReports.Client] = [:]
        NowPlayingReports.apply("[com.example.jukebox (\(getpid())) Jukebox ❯] PlaybackState changed from Playing to Paused", to: &clients)
        let past = clients
        let reports = NowPlayingReports(idleLimit: nil, streamCommand: ["/bin/sh", "-c", "exec sleep 60"], isAdministrator: true) { _ in
            let deadline = TestWait.deadline
            while !readable.value, Date() < deadline { Thread.sleep(forTimeInterval: 0.01) }
            return past
        }
        defer { reports.stop() }
        let soundOn = Locked(true)
        let jukebox = CheckedPlayer(setup: setup([.menu(menuName: "Play")]), parts: .init(ways: [], signs: []), reports: reports,
                                    processIdentifier: { 4242 }, levelProbe: FakeLevelProbe(audible: false),
                                    soundOn: { _ in soundOn.value }, audioRecordingAllowed: { true })
        #expect(await jukebox.playerState() == .unknown)
        #expect(await jukebox.polledState() == .unknown)
        soundOn.value = false
        #expect(await jukebox.playerState() == .paused) // no output: paused, whatever it reported
        soundOn.value = true
        readable.value = true
        await TestWait.until { reports.answer(of: "com.example.jukebox") != .reading }
        #expect(await jukebox.playerState() == .paused) // its output still open: as it reports
    }

    @Test("a report of a pause while it's heard is stale: its reports count no more; in AntiDot mode, or without Audio Recording, it isn't listened to")
    func staleReport() async {
        var clients: [pid_t: NowPlayingReports.Client] = [:]
        NowPlayingReports.apply("[com.example.jukebox (\(getpid())) Jukebox ❯] PlaybackState changed from Playing to Paused", to: &clients)
        let heard = FakeLevelProbe(audible: true)
        let jukebox = CheckedPlayer(setup: setup([.menu(menuName: "Play")]), parts: .init(ways: [], signs: []),
                                    reports: NowPlayingReports(clients: clients, processRuns: { _ in true }), processIdentifier: { 4242 },
                                    levelProbe: heard, soundOn: { _ in true }, audioRecordingAllowed: { true })
        #expect(await jukebox.polledState() == .paused) // read once a second: as reported, not listened to
        #expect(heard.listens == 0)
        #expect(await jukebox.playerState() == .playing) // heard: the report of a pause is stale
        #expect(heard.listens == 1)
        #expect(await jukebox.playerState() == .playing)
        #expect(heard.listens == 1) // not asked again

        let silent = FakeLevelProbe(audible: false)
        let quiet = CheckedPlayer(setup: setup([.menu(menuName: "Play")]), parts: .init(ways: [], signs: []),
                                  reports: NowPlayingReports(clients: clients, processRuns: { _ in true }), processIdentifier: { 4242 },
                                  levelProbe: silent, soundOn: { _ in true }, audioRecordingAllowed: { true })
        #expect(await quiet.playerState() == .paused) // its output open, but silent: paused, as it reports
        #expect(await quiet.playerState() == .paused)
        #expect(silent.listens == 1) // once per report

        let unheard = FakeLevelProbe(audible: true)
        let antiDot = CheckedPlayer(setup: setup([.menu(menuName: "Play")]), parts: .init(ways: [], signs: []),
                                    reports: NowPlayingReports(clients: clients, processRuns: { _ in true }), processIdentifier: { 4242 },
                                    levelProbe: unheard, soundOn: { _ in true }, audioRecordingAllowed: { true })
        antiDot.allowTaps(false) // no taps: as it reports
        #expect(await antiDot.playerState() == .paused)
        #expect(unheard.listens == 0)

        let unrecorded = FakeLevelProbe(audible: true)
        let noRecording = CheckedPlayer(setup: setup([.menu(menuName: "Play")]), parts: .init(ways: [], signs: []),
                                        reports: NowPlayingReports(clients: clients, processRuns: { _ in true }), processIdentifier: { 4242 },
                                        levelProbe: unrecorded, soundOn: { _ in true }, audioRecordingAllowed: { false })
        #expect(await noRecording.playerState() == .paused) // without Audio Recording, a tap hears nothing: as it reports
        #expect(unrecorded.listens == 0)
    }

    @Test("one told by its level is listened to only when it's about to be paused or played; read once a second, its assertion tells")
    func levelOnlyForDecisions() async {
        var stale = setup([.panel(rememberedRow: nil)])
        stale.panelRowIsStale = true
        let heard = FakeLevelProbe(audible: false)
        let held = Locked(false)
        let qobuz = CheckedPlayer(setup: stale, parts: CheckedPlayer.parts(for: stale, store: MemorySetupStore()), reports: nil,
                                  processIdentifier: { 4242 }, levelProbe: heard, soundOn: { _ in true }, assertionsHeld: { _ in held.value ? MockPowerAssertions.playing : [] }, audioRecordingAllowed: { true })
        #expect(qobuz.needsAudioLevels && !qobuz.pausesByMuting) // heard, through Audio Recording, but pressed, not muted
        #expect(await qobuz.polledState() == .unknown) // its output open, and no assertion seen yet: nothing told
        held.value = true
        #expect(await qobuz.polledState() == .playing)
        held.value = false
        #expect(await qobuz.polledState() == .paused)
        #expect(heard.listens == 0)
        #expect(await qobuz.playerState() == .paused) // about to be paused or played: listened to
        #expect(heard.listens == 1)
    }

    /// One with a stale panel row, told between decisions by the assertions `held`.
    private func asserting(_ held: Locked<Set<PowerAssertion>>) -> CheckedPlayer {
        var stale = setup([.panel(rememberedRow: nil)])
        stale.panelRowIsStale = true
        return CheckedPlayer(setup: stale, parts: CheckedPlayer.parts(for: stale, store: MemorySetupStore()), reports: nil,
                             processIdentifier: { 4242 }, levelProbe: FakeLevelProbe(audible: false), soundOn: { _ in true },
                             assertionsHeld: { _ in held.value }, audioRecordingAllowed: { true })
    }

    @Test("its assertions tell by AntiDot mode's rule: one keeping only the display awake tells nothing")
    func displayAssertionTellsNothing() async {
        let held = Locked<Set<PowerAssertion>>([PowerAssertion(.display, "Showing a picture")])
        #expect(await asserting(held).polledState() == .unknown) // the display only: nothing told
    }

    @Test("one keeping only the display awake tells it plays when it kept the Mac awake under the same name while its sound was on (a video)")
    func videoAssertionTells() async {
        let held = Locked<Set<PowerAssertion>>([PowerAssertion(.system, "Video")]) // its video hidden keeps the Mac awake
        let player = asserting(held)
        #expect(await player.polledState() == .playing)
        held.value = [PowerAssertion(.display, "Video")] // shown, the same one keeps only the display awake
        #expect(await player.polledState() == .playing)
        held.value = [PowerAssertion(.display, "Showing a picture")]
        #expect(await player.polledState() == .paused)
    }
}
