import Darwin.membership
import Foundation
import OSLog

/// What apps report to Now Playing, as MediaRemote's daemon writes it in
/// macOS's log (Player Check's sign, 2026-10-12): a sure state for an app
/// that can't be scripted, wherever its window is. Only an administrator can
/// read that log, and its wording is macOS's, not an API (checked on macOS
/// 27): so it's only ever an extra sign (the user, 2026-10-15), `nil` when
/// it can't be read. Player Check reads it the same way.
///
/// An open log store doesn't see later lines, and each opening takes about
/// half a second (measured, 2026-10-15): so the log is followed with one
/// `log stream`, started first, and the past read once from a store opened
/// then, so nothing falls between. It's followed from the first question
/// on, on a queue of its own, and stops once nobody asks for `idleLimit`.
/// A stream that keeps ending by itself soon after it starts isn't started
/// again for a while (`shortRunsLimit`, `shortRunsRest`): each start reads
/// the past again.
///
/// `@unchecked Sendable`: its mutable state is read and written only under
/// `lock` once it's made, from callers' threads, `queue` and the stream's.
package final class NowPlayingReports: @unchecked Sendable {
    /// One app mediaremoted keeps for Now Playing: "<its bundle ID> (<its
    /// pid>) <its name>", or a web app's media process
    /// "com.apple.WebKit.GPU/<its ID>".
    package struct Client: Equatable, Sendable {
        package var id: String
        package var pid: pid_t
        /// As the log names it ("Creating nowPlayingClient" lines don't).
        package var name = ""
        /// Its last PlaybackState as the log says it (Playing, Paused,
        /// Stopped, Interrupted…); `nil` while it never reported one.
        package var reported: String?
        package var removed = false
        /// When it reported that state.
        package var changed: Date?
        /// When it last changed, in the order lines were read.
        var order = 0

        init(id: String, pid: pid_t = 0) {
            self.id = id
            self.pid = pid
        }

        /// The app's own bundle ID (a web app's, not WebKit's).
        package var appID: String { id.split(separator: "/").last.map(String.init) ?? id }
        /// What its report says.
        package var state: PlayerState? { reported.flatMap(NowPlayingReports.state(reported:)) }
    }

    /// How far back the past is read when following starts.
    static let firstLookBack: TimeInterval = 60 * 60
    /// How long it's followed with nobody asking.
    static let idleLimit: TimeInterval = 60
    /// A stream that ends by itself sooner than this after its start ran
    /// short: `log stream` may no longer take what it's asked (its wording
    /// is macOS's), while the log still opens.
    static let shortRun: TimeInterval = 60
    /// After this many short runs in a row the log rests (`shortRunsRest`):
    /// each start reads `lookBack` of the past, about half a second, and an
    /// added app's state is asked every second (the 2026-10-27 full check's R3).
    static let shortRunsLimit = 3
    /// How long the log isn't followed after `shortRunsLimit` short runs: a
    /// burst of ends (logd starting again) doesn't leave an added app judged
    /// by its report without it until AutoHush restarts (1.2.1's review, C2,
    /// the user, 2026-10-27; for good before).
    static let shortRunsRest: TimeInterval = 5 * 60

    private let lock = NSLock()
    private let processRuns: @Sendable (pid_t) -> Bool
    private var clients: [pid_t: Client] = [:]
    /// The `log stream` followed, and whether the past was read since it started.
    private var stream: ToolRun.Running?
    /// The followed stream's number (`streamsStarted` as it started), told
    /// with its lines and its end: an earlier one's are dropped. `nil`
    /// while none is followed.
    private var streamID: Int?
    private var streamsStarted = 0
    /// When the followed stream started, and how many in a row ran short (`shortRun`).
    private var streamStart = Date.distantPast
    private var shortRuns = 0
    /// Until when the log rests after its short runs (`shortRunsRest`).
    private var restsUntil = Date.distantPast
    private let shortRunsRest: TimeInterval
    /// What the short runs, the rest and the idle time are timed by
    /// (`SteadyClock`: a change of the Mac's time doesn't stretch or end
    /// them, C-2 of the 1.4.16 review; tests stand in). The reports' own
    /// times stay the wall clock's, as the log's.
    let clock: @Sendable () -> Date
    private var ready = false
    private var starting = false
    /// The log couldn't be opened: it isn't asked again.
    private var failed = false
    private var lastAsked = Date.distantPast
    private var idleTimer: any DispatchSourceTimer?
    private let lookBack: TimeInterval
    private let idle: TimeInterval?
    /// `log stream`'s command, then the past since a date as a store opened
    /// after it reads it (`nil`: the log can't be opened): tests stand in.
    private let streamCommand: [String]
    private let readPast: @Sendable (Date) -> [pid_t: Client]?
    /// Whether this account may read the log (`isAdministrator`).
    private let administrator: Bool
    private let queue = DispatchQueue(label: "AutoHush.NowPlayingReports", qos: .utility)

    /// Read already, whatever the account: what tests stand in for the log with.
    private var given = false

    /// `idleLimit` `nil`: followed until `stop` (Player Check's, for one run).
    /// `isAdministrator`: whether this account may read the log (tests that
    /// stand in for it, on any account, say yes).
    /// `processRuns`: whether a client's process still runs (`stillRuns`;
    /// tests whose reports name no real process say yes). It and `clock`
    /// last, so a trailing closure is still `readPast`.
    package init(lookBack: TimeInterval = NowPlayingReports.firstLookBack, idleLimit: TimeInterval? = NowPlayingReports.idleLimit,
                 streamCommand: [String] = NowPlayingReports.streamCommand,
                 isAdministrator: Bool = NowPlayingReports.isAdministrator,
                 shortRunsRest: TimeInterval = NowPlayingReports.shortRunsRest,
                 readPast: @escaping @Sendable (Date) -> [pid_t: Client]? = NowPlayingReports.readPast(since:),
                 processRuns: @escaping @Sendable (pid_t) -> Bool = NowPlayingReports.stillRuns,
                 clock: @escaping @Sendable () -> Date = SteadyClock.now) {
        self.lookBack = lookBack
        self.shortRunsRest = shortRunsRest
        self.clock = clock
        self.processRuns = processRuns
        idle = idleLimit
        self.streamCommand = streamCommand
        administrator = isAdministrator
        self.readPast = readPast
    }

    /// Reports as `clients` say, not read from the log (tests) until `stop`:
    /// the next question then follows it, through `streamCommand` and `readPast`.
    convenience init(clients: [pid_t: Client], streamCommand: [String] = NowPlayingReports.streamCommand,
                     readPast: @escaping @Sendable (Date) -> [pid_t: Client]? = NowPlayingReports.readPast(since:),
                     processRuns: @escaping @Sendable (pid_t) -> Bool = NowPlayingReports.stillRuns) {
        self.init(idleLimit: nil, streamCommand: streamCommand, readPast: readPast, processRuns: processRuns)
        self.clients = clients
        ready = true
        given = true
    }

    /// Whether the log can be read: an administrator's account (the admin
    /// group) can, until opening it showed otherwise, but not while it rests
    /// after short runs. Told without opening it.
    package var isAvailable: Bool { lock.withLock { given || (administrator && !failed && clock() >= restsUntil) } }

    /// Whether this account is an administrator's: macOS's log opens only to
    /// the admin group (80).
    package static let isAdministrator: Bool = {
        var groups = [gid_t](repeating: 0, count: 256)
        let count = getgroups(Int32(groups.count), &groups)
        return isAdministrator(groups: count < 0 ? nil : Array(groups.prefix(Int(count))), isMember: isInAdminGroup)
    }()

    private static let adminGroup: gid_t = 80

    /// Whether an account in `groups` (`getgroups`; `nil`: unread) is an
    /// administrator's. That list ends at `NGROUPS_MAX` groups, so one that
    /// long may leave the admin group out (a managed Mac's accounts are in
    /// many): Directory Services is asked then (`isMember`). Unknown, it's
    /// taken as one, and opening the log tells.
    static func isAdministrator(groups: [gid_t]?, isMember: () -> Bool?) -> Bool {
        guard let groups, !groups.contains(adminGroup) else { return true }
        return groups.count >= Int(NGROUPS_MAX) ? isMember() ?? true : false
    }

    /// Whether Directory Services has this account in the admin group;
    /// `nil` when it doesn't say.
    static func isInAdminGroup() -> Bool? {
        var user = [UInt8](repeating: 0, count: 16), group = user
        var isMember: Int32 = 0
        guard mbr_uid_to_uuid(getuid(), &user) == 0, mbr_gid_to_uuid(adminGroup, &group) == 0,
              mbr_check_membership(&user, &group, &isMember) == 0 else { return nil }
        return isMember != 0
    }

    /// What the log says of an app (`answer(of:)`).
    package enum Answer: Equatable, Sendable {
        case reported(Client)
        /// The app reported nothing, or the log can't be read.
        case nothing
        /// The log's past is still being read (about half a second): what
        /// the app reported isn't known yet.
        case reading
    }

    /// The app's newest client with a report (a web app's media process may
    /// come and go), whose process still runs: a crashed app's last report
    /// doesn't outlive it. The log is followed from the first question on.
    package func answer(of bundleID: String) -> Answer {
        guard isAvailable else { return .nothing }
        let answer = lock.withLock { () -> Answer? in
            lastAsked = clock()
            guard ready else { return nil }
            return Self.latest(of: bundleID, in: clients, stillRuns: processRuns).map { .reported($0) } ?? .nothing
        }
        if let answer { return answer }
        followSoon()
        return .reading
    }

    /// The app's newest report (`answer(of:)`); `nil` when it reported none,
    /// while the log is first read, or when the log can't be read.
    package func latest(of bundleID: String) -> Client? {
        guard case .reported(let client) = answer(of: bundleID) else { return nil }
        return client
    }

    /// The newest of `clients` that is `bundleID`'s, reported a state, isn't
    /// removed and still runs.
    static func latest(of bundleID: String, in clients: [pid_t: Client],
                       stillRuns: (pid_t) -> Bool = NowPlayingReports.stillRuns) -> Client? {
        clients.values.filter { !$0.removed && $0.appID == bundleID && $0.reported != nil && stillRuns($0.pid) }
            .max { ($0.changed ?? .distantPast, $0.order) < ($1.changed ?? .distantPast, $1.order) }
    }

    /// Whether a process still runs (or runs as another user).
    package static func stillRuns(_ pid: pid_t) -> Bool { pid > 0 && (kill(pid, 0) == 0 || errno == EPERM) }

    /// Follows the log now, its past read back to `since`, before it
    /// returns (Player Check's run waits for it); whether it can be read.
    @discardableResult
    package func follow(since: Date) -> Bool {
        guard isAvailable else { return false }
        let start = lock.withLock { () -> Bool in
            guard !starting, !ready else { return false }
            starting = true
            return true
        }
        if start { startFollowing(since: since) }
        return lock.withLock { ready }
    }

    /// What the stream has read so far, ready or not: tests wait with it
    /// for a live line before the past is read.
    var clientsRead: [pid_t: Client] { lock.withLock { clients } }

    /// Ends the `log stream`, if it runs, and forgets what it read.
    package func stop() {
        let (running, timer) = lock.withLock { () -> (ToolRun.Running?, any DispatchSourceTimer?) in
            defer {
                stream = nil
                streamID = nil
                ready = false
                clients = [:]
                idleTimer = nil
            }
            return (stream, idleTimer)
        }
        timer?.cancel()
        running?.stop()
    }

    private func followSoon() {
        let since = Date().addingTimeInterval(-lookBack)
        let start = lock.withLock { () -> Bool in
            guard !starting, !ready, !failed else { return false }
            starting = true
            return true
        }
        guard start else { return }
        queue.async { self.startFollowing(since: since) }
    }

    private func startFollowing(since: Date) {
        // Numbered before it starts: its first lines may come before `start` returns.
        let id = lock.withLock { () -> Int in
            streamsStarted += 1
            clients = [:]
            streamID = streamsStarted
            streamStart = clock()
            return streamsStarted
        }
        let run = ToolRun(URL(fileURLWithPath: streamCommand[0]), Array(streamCommand.dropFirst()))
        let running = try? run.start(onLine: { [weak self] line in self?.take(line, from: id) },
                                     onEnd: { [weak self] _ in self?.ended(id) })
        if let running { lock.withLock { if streamID == id { stream = running } } }
        guard let running, let past = readPast(since) else {
            running?.stop()
            lock.withLock {
                failed = true
                starting = false
                if streamID == id {
                    stream = nil
                    streamID = nil
                }
            }
            return
        }
        let kept = lock.withLock { () -> Bool in
            starting = false
            guard streamID == id else { return false }
            // What came live meanwhile is newer (`merged`).
            clients.merge(past) { live, old in Self.merged(live, over: old) }
            ready = true
            return true
        }
        // Stopped meanwhile: this stream isn't followed.
        guard kept else {
            running.stop()
            return
        }
        watchIdle()
    }

    /// Stops following once nobody asked for `idle`.
    private func watchIdle() {
        guard let idle else { return }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + idle / 2, repeating: idle / 2)
        timer.setEventHandler { [weak self] in
            guard let self, lock.withLock({ clock().timeIntervalSince(lastAsked) > idle }) else { return }
            stop()
        }
        let old = lock.withLock { () -> any DispatchSourceTimer? in
            defer { idleTimer = timer }
            return idleTimer
        }
        old?.cancel()
        timer.resume()
    }

    /// The stream ended by itself: what's known may be old, so nothing is
    /// said until it's followed again (at the next question). One that ran
    /// short `shortRunsLimit` times in a row rests first (`shortRunsRest`).
    private func ended(_ id: Int) {
        lock.withLock {
            guard streamID == id else { return }
            stream = nil
            streamID = nil
            ready = false
            clients = [:]
            shortRuns = clock().timeIntervalSince(streamStart) < Self.shortRun ? shortRuns + 1 : 0
            if shortRuns >= Self.shortRunsLimit {
                shortRuns = 0
                restsUntil = clock().addingTimeInterval(shortRunsRest)
            }
        }
    }

    /// A line from `log stream`, one JSON object.
    private func take(_ line: String, from id: Int) {
        guard let object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
              let message = object["eventMessage"] as? String else { return }
        lock.withLock {
            guard streamID == id else { return }
            Self.apply(message, at: Date(), to: &clients)
        }
    }
}
