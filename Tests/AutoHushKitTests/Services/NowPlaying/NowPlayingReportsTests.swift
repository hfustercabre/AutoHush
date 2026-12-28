import Foundation
import Testing
@testable import AutoHushKit
import AutoHushTestSupport

@Suite("NowPlayingReports", .waitsTimeLimit)
struct NowPlayingReportsTests {
    @Test("its rest and idle time are timed by SteadyClock unless it's given a clock (C-3 of the 1.4.17 review)")
    func steadyClockByDefault() {
        SteadyClock.$testShift.withValue({ 86_400 }) { // a day ahead of the wall clock
            let reports = NowPlayingReports(clients: [:], processRuns: { _ in true })
            #expect(abs(reports.clock().timeIntervalSinceNow - 86_400) < 60)
        }
    }

    @Test("only macOS's own daemon's lines are read, live and past: not those of a program with its name")
    func daemonOnly() {
        #expect(NowPlayingReports.streamCommand.last == NowPlayingReports.predicate)
        let predicate = NSPredicate(format: NowPlayingReports.predicate)
        func isRead(_ path: String, _ message: String) -> Bool {
            predicate.evaluate(with: ["process": "mediaremoted", "processImagePath": path, "composedMessage": message])
        }
        let created = "Creating nowPlayingClient com.example.discs (812) Discs"
        #expect(isRead(NowPlayingReports.daemon, created))
        #expect(isRead(NowPlayingReports.daemon, "[com.example.discs (812) Discs ❯] PlaybackState changed from Paused to Playing"))
        #expect(!isRead(NowPlayingReports.daemon, "Something else"))
        #expect(!isRead("/Users/someone/mediaremoted", created))
        #expect(!isRead("/tmp" + NowPlayingReports.daemon, created))
    }

    @Test("the daemon's lines: each client created, its state changes, removed")
    func lines() {
        var clients: [pid_t: NowPlayingReports.Client] = [:]
        NowPlayingReports.apply("Creating nowPlayingClient com.example.discs (812) Discs", to: &clients)
        NowPlayingReports.apply("[com.example.discs (812) Discs ❯] PlaybackState changed from Paused to Playing", to: &clients)
        #expect(clients[812]?.state == .playing)
        #expect(clients[812]?.appID == "com.example.discs")
        NowPlayingReports.apply("[com.apple.WebKit.GPU/com.apple.Safari.WebApp.ABC (723) Yodel Music ❯] PlaybackState changed from Playing to Paused",
                                to: &clients)
        #expect(clients[723]?.appID == "com.apple.Safari.WebApp.ABC")
        #expect(clients[723]?.state == .paused)
        NowPlayingReports.apply("Removing nowPlayingClient com.example.discs (812) Discs", to: &clients)
        #expect(clients[812]?.removed == true)
        #expect(NowPlayingReports.state(reported: "Interrupted") == .paused)
        #expect(NowPlayingReports.state(reported: "Stopped") == .stopped)
        NowPlayingReports.apply("PlaybackState changed from Paused to Unknown for [com.example.tv (299) TV ❯]", to: &clients)
        #expect(clients[299]?.reported == "Unknown")
        #expect(clients[299]?.state == nil) // says nothing (a TV app's trailers)
    }

    @Test("a client created under a pid that a removed client, or another app's, had is a new one: nothing of the old one's kept (K1b-3 of 11-27)")
    func reusedPid() {
        var clients: [pid_t: NowPlayingReports.Client] = [:]
        NowPlayingReports.apply("[com.apple.WebKit.GPU/com.apple.Safari.WebApp.ABC (723) Yodel Music ❯] PlaybackState changed from Paused to Playing",
                                to: &clients)
        NowPlayingReports.apply("Removing nowPlayingClient com.apple.WebKit.GPU/com.apple.Safari.WebApp.ABC (723) Yodel Music", to: &clients)
        // Hours later another app's process gets the same pid.
        NowPlayingReports.apply("Creating nowPlayingClient com.example.discs (723) ", to: &clients)
        #expect(clients[723]?.appID == "com.example.discs")
        #expect(clients[723]?.reported == nil && clients[723]?.name == "")
        #expect(NowPlayingReports.latest(of: "com.apple.Safari.WebApp.ABC", in: clients, stillRuns: { _ in true }) == nil)
        NowPlayingReports.apply("[com.example.discs (723) Discs ❯] PlaybackState changed from Paused to Playing", to: &clients)
        #expect(NowPlayingReports.latest(of: "com.example.discs", in: clients, stillRuns: { _ in true })?.state == .playing)
        // A crashed client (no "Removing" line) whose pid another app gets.
        NowPlayingReports.apply("[com.example.tv (300) TV ❯] PlaybackState changed from Paused to Playing", to: &clients)
        NowPlayingReports.apply("Creating nowPlayingClient com.example.radio (300) ", to: &clients)
        #expect(clients[300]?.appID == "com.example.radio" && clients[300]?.reported == nil)
        // The same process created again keeps what it said (a web app's media process, under WebKit's ID).
        NowPlayingReports.apply("Creating nowPlayingClient com.apple.WebKit.GPU (812) ", to: &clients)
        NowPlayingReports.apply("[com.apple.WebKit.GPU/com.example.webapp (812) Web App ❯] PlaybackState changed from Paused to Playing",
                                to: &clients)
        NowPlayingReports.apply("Creating nowPlayingClient com.apple.WebKit.GPU (812) ", to: &clients)
        #expect(clients[812]?.appID == "com.example.webapp" && clients[812]?.state == .playing)
    }

    @Test("a client its own process removes and creates again under the same pid keeps its ID and name, not what it said: the daemon dropped that (R3 of the 11-27 fixes' review, N1 of its delta's)")
    func sameProcessCreatedAgain() {
        var clients: [pid_t: NowPlayingReports.Client] = [:]
        NowPlayingReports.apply("[com.apple.WebKit.GPU/com.example.webapp (812) Web App ❯] PlaybackState changed from Paused to Playing",
                                to: &clients)
        NowPlayingReports.apply("Removing nowPlayingClient com.apple.WebKit.GPU/com.example.webapp (812) Web App", to: &clients)
        NowPlayingReports.apply("Creating nowPlayingClient com.apple.WebKit.GPU (812) ", to: &clients)
        #expect(clients[812]?.appID == "com.example.webapp" && clients[812]?.name == "Web App")
        #expect(clients[812]?.reported == nil && clients[812]?.changed == nil && clients[812]?.order == 0)
        #expect(clients[812]?.removed == false)
    }

    @Test("a removed web app's pid that another web app's media process gets (the same WebKit process part) doesn't bring the removed one back as playing (N1 of the 11-27 fixes' delta review)")
    func reusedPidByAnotherWebApp() {
        var clients: [pid_t: NowPlayingReports.Client] = [:]
        NowPlayingReports.apply("[com.apple.WebKit.GPU/com.apple.Safari.WebApp.AAA (723) Yodel Music ❯] PlaybackState changed from Paused to Playing",
                                to: &clients)
        NowPlayingReports.apply("Removing nowPlayingClient com.apple.WebKit.GPU/com.apple.Safari.WebApp.AAA (723) Yodel Music", to: &clients)
        // Hours later another web app's media process gets the same pid.
        NowPlayingReports.apply("Creating nowPlayingClient com.apple.WebKit.GPU (723) ", to: &clients)
        #expect(NowPlayingReports.latest(of: "com.apple.Safari.WebApp.AAA", in: clients, stillRuns: { _ in true }) == nil)
        NowPlayingReports.apply("[com.apple.WebKit.GPU/com.apple.Safari.WebApp.BBB (723) Discs ❯] PlaybackState changed from Paused to Playing",
                                to: &clients)
        #expect(NowPlayingReports.latest(of: "com.apple.Safari.WebApp.AAA", in: clients, stillRuns: { _ in true }) == nil)
        #expect(NowPlayingReports.latest(of: "com.apple.Safari.WebApp.BBB", in: clients, stillRuns: { _ in true })?.state == .playing)
    }

    @Test("another web app's full ID under a pid whose web app ended with no Removing line takes none of its report (D1 of the 11-27 fixes' review)")
    func anotherFullIDTakesNoReport() {
        var clients: [pid_t: NowPlayingReports.Client] = [:]
        NowPlayingReports.apply("[com.apple.WebKit.GPU/com.apple.Safari.WebApp.AAA (723) Yodel Music ❯] PlaybackState changed from Paused to Playing",
                                to: &clients)
        // Its process ended unannounced; another web app's media process
        // gets the pid and names itself in a line with no state.
        NowPlayingReports.apply("Creating nowPlayingClient com.apple.WebKit.GPU/com.apple.Safari.WebApp.BBB (723) Discs", to: &clients)
        #expect(NowPlayingReports.latest(of: "com.apple.Safari.WebApp.BBB", in: clients, stillRuns: { _ in true }) == nil)
        #expect(NowPlayingReports.latest(of: "com.apple.Safari.WebApp.AAA", in: clients, stillRuns: { _ in true }) == nil)
    }

    @Test("a client keeps its name, its report as the log says it, and when it came")
    func reports() {
        var clients: [pid_t: NowPlayingReports.Client] = [:]
        let at = Date(timeIntervalSince1970: 1_000)
        NowPlayingReports.apply("[com.example.quartet (90) Quartet ❯] PlaybackState changed from Playing to Interrupted", at: at, to: &clients)
        #expect(clients[90]?.reported == "Interrupted")
        #expect(clients[90]?.state == .paused)
        #expect(clients[90]?.name == "Quartet")
        #expect(clients[90]?.pid == 90)
        #expect(clients[90]?.changed == at)
    }

    @Test("the app's newest report, from a client that isn't removed and whose process still runs")
    func latest() {
        var clients: [pid_t: NowPlayingReports.Client] = [:]
        NowPlayingReports.apply("[com.example.app (10) App ❯] PlaybackState changed from Paused to Playing",
                                at: Date(timeIntervalSince1970: 1), to: &clients)
        NowPlayingReports.apply("[com.example.app (11) App ❯] PlaybackState changed from Playing to Paused",
                                at: Date(timeIntervalSince1970: 2), to: &clients)
        let running: Set<pid_t> = [10, 11]
        #expect(NowPlayingReports.latest(of: "com.example.app", in: clients, stillRuns: running.contains)?.pid == 11)
        // A crashed app's last report doesn't outlive it.
        #expect(NowPlayingReports.latest(of: "com.example.app", in: clients, stillRuns: { $0 == 10 })?.pid == 10)
        NowPlayingReports.apply("Removing nowPlayingClient com.example.app (10) App", to: &clients)
        #expect(NowPlayingReports.latest(of: "com.example.app", in: clients, stillRuns: { $0 == 10 }) == nil)
        #expect(NowPlayingReports.latest(of: "com.other", in: clients, stillRuns: running.contains) == nil)
        #expect(NowPlayingReports.stillRuns(getpid()) && !NowPlayingReports.stillRuns(0))
    }

    @Test("reports given in place of the log are read at once, and only what still runs counts")
    func given() {
        var clients: [pid_t: NowPlayingReports.Client] = [:]
        NowPlayingReports.apply("[com.example.app (\(getpid())) App ❯] PlaybackState changed from Paused to Playing", to: &clients)
        // Stopped, the next question follows the log: a stream that ends at once stands in for it.
        let reports = NowPlayingReports(clients: clients, streamCommand: ["/usr/bin/true"]) { _ in [:] }
        #expect(reports.isAvailable)
        #expect(reports.latest(of: "com.example.app")?.state == .playing)
        reports.stop()
        #expect(reports.latest(of: "com.example.app")?.state == nil)
    }

    @Test("the log followed: its past under the live lines; a stream that ends says nothing, and the next question follows it again")
    func followed() async throws {
        // The files the stream's script waits for.
        let scratch = TemporaryFolder("NowPlayingReportsTests")
        let folder = scratch.url
        let pid = getpid()
        // A web app's media process: it played as the web app, then is created again under WebKit's ID.
        var clients: [pid_t: NowPlayingReports.Client] = [:]
        NowPlayingReports.apply("[com.apple.WebKit.GPU/com.example.webapp (\(pid)) Web App ❯] PlaybackState changed from Paused to Playing",
                                to: &clients)
        let past = clients
        let lines = ["Creating nowPlayingClient com.apple.WebKit.GPU (\(pid)) ",
                     "[com.apple.WebKit.GPU/com.example.webapp (\(pid)) Web App ❯] PlaybackState changed from Playing to Paused"]
            .map { #"{"eventMessage":"\#($0)"}"# }
        // Its first line (and one that isn't JSON), its second once "more" exists, its end once "end" does;
        // or once the test process is gone, which then makes neither (B7, the full check, 2026-10-27:
        // loops left by a test process that died ran in the VM for days).
        let script = #"""
            printf '%s\n' "$1" 'not JSON'; until [ -e "$3/more" ] || ! kill -0 $PPID 2>/dev/null; do sleep 0.01; done
            printf '%s\n' "$2"; until [ -e "$3/end" ] || ! kill -0 $PPID 2>/dev/null; do sleep 0.01; done
            """#
        let reads = Locked([Date]())
        let followed = Locked<NowPlayingReports?>(nil)
        let reports = NowPlayingReports(idleLimit: nil, streamCommand: ["/bin/sh", "-c", script, "sh"] + lines + [folder.path],
                                        isAdministrator: true) { since in
            // The first time, the past is read once the live line is in.
            let deadline = TestWait.deadline
            while reads.value.isEmpty, followed.value?.clientsRead[pid] == nil {
                guard Date() < deadline else {
                    TestWait.timedOut(at: #_sourceLocation)
                    break
                }
                Thread.sleep(forTimeInterval: 0.01)
            }
            reads.append(since)
            return past
        }
        followed.value = reports
        defer { reports.stop() }
        let webApp = "com.example.webapp"
        let since = Date(timeIntervalSinceNow: -30)
        #expect(reports.follow(since: since))
        #expect(reads.value == [since])
        // The live line says only that it's there: its name, ID and report are the past's.
        #expect(reports.latest(of: webApp)?.state == .playing)
        #expect(reports.latest(of: webApp)?.name == "Web App")
        try Data().write(to: folder.appendingPathComponent("more"))
        await TestWait.until { reports.latest(of: webApp)?.state == .paused }
        let ending = Date()
        try Data().write(to: folder.appendingPathComponent("end"))
        // Nothing said once it ended; that question follows it again, its past read back `lookBack`.
        await TestWait.until { reports.latest(of: webApp)?.state == nil }
        await TestWait.until { reads.value.count == 2 }
        let again = try #require(reads.value.dropFirst().first)
        #expect((ending...Date()).contains(again.addingTimeInterval(NowPlayingReports.firstLookBack)))
        withExtendedLifetime(scratch) {}
    }

    @Test("the log followed: a live client of another process under a pid its past knew keeps its own ID and none of the past's report, as a line would (D2 of the 2026-12-02 check)")
    func followedReusedPid() throws {
        let pid = getpid()
        // In the past, a web app's media process played under the pid; now another app's client is created under it.
        var clients: [pid_t: NowPlayingReports.Client] = [:]
        NowPlayingReports.apply("[com.apple.WebKit.GPU/com.example.webapp (\(pid)) Web App ❯] PlaybackState changed from Paused to Playing",
                                to: &clients)
        try followed(past: clients, line: "Creating nowPlayingClient com.example.discs (\(pid)) ") { reports in
            let client = try #require(reports.clientsRead[pid])
            #expect(client.id == "com.example.discs" && client.reported == nil && client.name == "")
            #expect(reports.latest(of: "com.example.webapp")?.state == nil)
        }
    }

    @Test("the log followed: a live client created again under the pid of a removed one of its process (a web app's media process) keeps none of the removed one's report, as a line would (R2 of the 2026-12-02 fixes' review: N1's clause)")
    func followedRemovedThenCreated() throws {
        let pid = getpid()
        // In the past, a web app's media process played, then was removed; now its process's client is created again.
        var clients: [pid_t: NowPlayingReports.Client] = [:]
        NowPlayingReports.apply("[com.apple.WebKit.GPU/com.example.webapp (\(pid)) Web App ❯] PlaybackState changed from Paused to Playing",
                                to: &clients)
        NowPlayingReports.apply("Removing nowPlayingClient com.apple.WebKit.GPU/com.example.webapp (\(pid)) Web App", to: &clients)
        try followed(past: clients, line: "Creating nowPlayingClient com.apple.WebKit.GPU (\(pid)) ") { reports in
            let client = try #require(reports.clientsRead[pid])
            #expect(client.reported == nil && client.changed == nil && !client.removed)
            #expect(reports.latest(of: "com.example.webapp")?.state == nil)
        }
    }

    /// Follows a log whose one live line is `line` (a JSON message), its
    /// past (`past`) read once that line is in; `check` then.
    private func followed(past: [pid_t: NowPlayingReports.Client], line: String,
                          check: (NowPlayingReports) throws -> Void) throws {
        let scratch = TemporaryFolder("NowPlayingReportsTests")
        let pid = getpid()
        let json = #"{"eventMessage":"\#(line)"}"#
        // Its line, then it waits until "end" exists or the test process is gone (B7 of 2026-10-27).
        let script = #"printf '%s\n' "$1"; until [ -e "$2/end" ] || ! kill -0 $PPID 2>/dev/null; do sleep 0.01; done"#
        let followed = Locked<NowPlayingReports?>(nil)
        let reports = NowPlayingReports(idleLimit: nil, streamCommand: ["/bin/sh", "-c", script, "sh", json, scratch.url.path],
                                        isAdministrator: true) { _ in
            // The past read once the live line is in.
            let deadline = TestWait.deadline
            while followed.value?.clientsRead[pid] == nil {
                guard Date() < deadline else {
                    TestWait.timedOut(at: #_sourceLocation)
                    break
                }
                Thread.sleep(forTimeInterval: 0.01)
            }
            return past
        }
        followed.value = reports
        defer {
            reports.stop()
            try? Data().write(to: scratch.url.appendingPathComponent("end"))
        }
        #expect(reports.follow(since: Date(timeIntervalSinceNow: -30)))
        try check(reports)
    }

    @Test("followed until nobody asks for its idle limit, or until stop; a log that can't be opened isn't asked again")
    func idle() async throws {
        // Where the stream's script writes its pid.
        let scratch = TemporaryFolder("NowPlayingReportsTests")
        let file = scratch.appending(path: "pid").path
        let line = #"{"eventMessage":"[com.example.app (\#(getpid())) App ❯] PlaybackState changed from Paused to Playing"}"#
        // Its pid written, its line, then it waits.
        let reports = NowPlayingReports(idleLimit: 0.2, streamCommand: ["/bin/sh", "-c", #"echo $$ > "$1"; printf '%s\n' "$2"; exec sleep 60"#,
                                                                        "sh", file, line], isAdministrator: true) { _ in [:] }
        func stream() -> pid_t? {
            (try? String(contentsOfFile: file, encoding: .utf8)).flatMap { pid_t($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
        }
        #expect(reports.follow(since: Date()))
        await TestWait.until { reports.latest(of: "com.example.app")?.state == .playing }
        let first = try #require(stream())
        await TestWait.until { !NowPlayingReports.stillRuns(first) }
        #expect(reports.latest(of: "com.example.app")?.state == nil)
        await TestWait.until { reports.latest(of: "com.example.app")?.state == .playing }
        let second = try #require(stream())
        #expect(second != first)
        reports.stop()
        await TestWait.until { !NowPlayingReports.stillRuns(second) }

        let closed = NowPlayingReports(streamCommand: ["/bin/sh", "-c", "exec sleep 60"], isAdministrator: true) { _ in nil }
        #expect(!closed.follow(since: Date()))
        #expect(!closed.isAvailable)
        #expect(closed.latest(of: "com.example.app")?.state == nil)
        withExtendedLifetime(scratch) {}
    }

    @Test("while its past is still being read, it says so, not that the app reported nothing (G-4 of 12-23)")
    func saysItIsReading() async {
        let readable = Locked(false)
        let reports = NowPlayingReports(idleLimit: nil, streamCommand: ["/bin/sh", "-c", "exec sleep 60"], isAdministrator: true) { _ in
            let deadline = TestWait.deadline
            while !readable.value, Date() < deadline { Thread.sleep(forTimeInterval: 0.01) }
            return [:]
        }
        defer { reports.stop() }
        #expect(reports.answer(of: "com.example.app") == .reading)
        #expect(reports.answer(of: "com.example.app") == .reading)
        #expect(reports.latest(of: "com.example.app") == nil)
        readable.value = true
        await TestWait.until { reports.answer(of: "com.example.app") == .nothing }

        // A log this account can't read says nothing, never that it's being read.
        let unread = NowPlayingReports(idleLimit: nil, isAdministrator: false) { _ in [:] }
        #expect(unread.answer(of: "com.example.app") == .nothing)
    }

    @Test("an administrator is told by the account's groups; a list as long as the system gives may leave the admin group out, so Directory Services is asked (K1b-4 of 12-23)")
    func administrator() {
        let asked = Locked(0)
        func isAdministrator(_ groups: [gid_t]?, member: Bool? = nil) -> Bool {
            NowPlayingReports.isAdministrator(groups: groups) {
                asked.increment()
                return member
            }
        }
        let many = Array(gid_t(500)..<gid_t(500 + NGROUPS_MAX))
        #expect(isAdministrator([20, 80]))
        #expect(!isAdministrator([20, 12]))
        #expect(isAdministrator(nil)) // unknown: opening the log tells
        #expect(asked.value == 0)
        #expect(isAdministrator(many, member: true))
        #expect(!isAdministrator(many, member: false))
        #expect(isAdministrator(many, member: nil))
        #expect(asked.value == 3)
        // Both ways agree on this account, whose groups are few here.
        #expect(NowPlayingReports.isInAdminGroup() == NowPlayingReports.isAdministrator)
    }

    @Test("its idle time is its clock's: followed while that clock stands still, then stopped once it passes the idle limit (G-1 of the 1.4.16 release's fixes)")
    func idleOnItsClock() async throws {
        let scratch = TemporaryFolder("NowPlayingReportsTests")
        let file = scratch.appending(path: "pid").path
        // From when nothing has been asked yet: idle for none of it until it moves.
        let clock = ManualClock(start: .distantPast)
        let reports = NowPlayingReports(idleLimit: 0.2, streamCommand: ["/bin/sh", "-c", #"echo $$ > "$1"; exec sleep 60"#, "sh", file],
                                        isAdministrator: true, readPast: { _ in [:] }, clock: { clock.now })
        defer { reports.stop() }
        #expect(reports.follow(since: Date()))
        _ = reports.latest(of: "com.example.app")
        func pid() -> pid_t? {
            (try? String(contentsOfFile: file, encoding: .utf8)).flatMap { pid_t($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
        }
        await TestWait.until { pid() != nil }
        let stream = try #require(pid())
        try await Task.sleep(for: .milliseconds(600)) // the idle timer's looks, every 0.1 s, real time
        #expect(NowPlayingReports.stillRuns(stream))
        clock.advance(by: 1)
        await TestWait.until { !NowPlayingReports.stillRuns(stream) }
        withExtendedLifetime(scratch) {}
    }

    @Test("a stream that keeps ending by itself soon after it starts is followed again a few times, then rests, then is followed again")
    func shortRuns() async {
        let reads = Locked(0), clock = ManualClock()
        // A `log stream` that no longer takes what it's asked: it ends at once, while the past still reads.
        let reports = NowPlayingReports(idleLimit: nil, streamCommand: ["/usr/bin/true"], isAdministrator: true,
                                        shortRunsRest: 60, readPast: { _ in
                                            reads.increment()
                                            return [:]
                                        }, clock: { clock.now })
        defer { reports.stop() }
        await TestWait.until {
            _ = reports.latest(of: "com.example.app")
            return !reports.isAvailable
        }
        #expect(reads.value == NowPlayingReports.shortRunsLimit)
        #expect(!reports.follow(since: Date()))
        #expect(reports.latest(of: "com.example.app") == nil)
        #expect(reads.value == NowPlayingReports.shortRunsLimit)

        // Rested, it's followed again at the next question.
        clock.advance(by: 60)
        #expect(reports.isAvailable)
        await TestWait.until {
            _ = reports.latest(of: "com.example.app")
            return reads.value > NowPlayingReports.shortRunsLimit
        }
    }
}
