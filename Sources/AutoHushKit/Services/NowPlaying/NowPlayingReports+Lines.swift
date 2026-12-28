import Foundation
import OSLog

// NowPlayingReports: the daemon's lines, read from the log and applied.
extension NowPlayingReports {
    /// MediaRemote's daemon, by its file, which only macOS can change: any
    /// program can be named mediaremoted, and write lines like its.
    static let daemon = "/System/Library/PrivateFrameworks/MediaRemote.framework/Support/mediaremoted"
    private static let streamPredicate =
        #"processImagePath == "\#(daemon)" AND (composedMessage CONTAINS "nowPlayingClient" OR composedMessage CONTAINS "PlaybackState changed")"#
    static let streamCommand = ["/usr/bin/log", "stream", "--style", "ndjson", "--predicate", streamPredicate]

    /// What the daemon wrote since `start`, from a store opened now; `nil`
    /// when the log can't be opened.
    static func readPast(since start: Date) -> [pid_t: Client]? {
        guard let store = try? OSLogStore.local() else { return nil }
        var past: [pid_t: Client] = [:]
        read(store, from: start, into: &past)
        return past
    }

    /// Reads what MediaRemote's daemon wrote in `store` from `start` into
    /// `clients`, by process: each client it creates and removes, and each
    /// one's "PlaybackState changed from … to …". False when the log can't
    /// be read from there. WebKit's media process is created under its own
    /// ID, then plays as "com.apple.WebKit.GPU/<the web app's ID>".
    @discardableResult
    package static func read(_ store: OSLogStore, from start: Date, into clients: inout [pid_t: Client]) -> Bool {
        let predicate = NSPredicate(format: "processImagePath == %@ AND (composedMessage CONTAINS %@ OR composedMessage CONTAINS %@)",
                                    daemon, "nowPlayingClient", "PlaybackState changed")
        guard let entries = try? store.getEntries(at: store.position(date: start), matching: predicate) else { return false }
        for case let entry as OSLogEntryLog in entries { apply(entry.composedMessage, at: entry.date, to: &clients) }
        return true
    }

    // The client: "<bundle ID>[/<bundle ID>] (<pid>) <name>", ending at ❯, 】, 〗 or "for".
    private static let clientPattern = try! NSRegularExpression(pattern: #"([A-Za-z0-9.\-]+(?:/[A-Za-z0-9.\-]+)?) \((\d+)\) (.*?)\s*(?:❯|】|〗| for |$)"#)
    private static let statePattern = try! NSRegularExpression(pattern: #"PlaybackState changed from (\w+) to (\w+)"#)

    /// One of the daemon's lines, written at `date`, applied to the client it names.
    static func apply(_ message: String, at date: Date = Date(), to clients: inout [pid_t: Client]) {
        func group(_ match: NSTextCheckingResult, _ index: Int) -> String {
            Range(match.range(at: index), in: message).map { String(message[$0]) } ?? ""
        }
        let whole = NSRange(message.startIndex..., in: message)
        guard let match = clientPattern.firstMatch(in: message, range: whole), let pid = pid_t(group(match, 2)) else { return }
        let id = group(match, 1)
        var client = clients[pid] ?? Client(id: id, pid: pid)
        // Created under a pid another app's client had (removed, or ended
        // with no "Removing" line): a new process, nothing of the old one's
        // kept (K1b-3 of 11-27). The same process part keeps its longer ID
        // and name (a web app's media process; R3 of the 11-27 fixes'
        // review), but what a removed one said is gone with it: the daemon
        // dropped it, and every web app's media process has that part
        // (N1 of their delta's review).
        if message.contains("Creating nowPlayingClient") {
            if Self.process(of: client.id) != Self.process(of: id) {
                client = Client(id: id, pid: pid)
            } else if client.removed {
                client.reported = nil
                client.changed = nil
                client.order = 0
            }
        }
        // A full ID (a web app's, under WebKit's) is whose line it is: another
        // web app's media process under that pid now, nothing the one before
        // said kept (D1 of the 11-27 fixes' review: one that ended with no
        // "Removing" line).
        if id.contains("/"), client.id.contains("/"), id != client.id {
            client = Client(id: id, pid: pid)
        } else if id.count > client.id.count || id.contains("/") {
            client.id = id
        }
        let name = group(match, 3)
        if !name.isEmpty { client.name = name }
        if message.contains("Removing nowPlayingClient") {
            client.removed = true
        } else if message.contains("Creating nowPlayingClient") {
            client.removed = false
        } else if let state = statePattern.firstMatch(in: message, range: whole) {
            client.reported = group(state, 2)
            client.changed = date
            client.order = (clients.values.map(\.order).max() ?? 0) + 1
        }
        clients[pid] = client
    }

    /// A client read live over the one the past had under its pid, by
    /// `apply`'s rule (D2 of the 2026-12-02 check): another process's, or
    /// another web app's media process, keeps nothing of the past's; the
    /// same one is newer only for what it says (a live line with no state,
    /// a client created again, keeps the past's report and name), its
    /// longer ID kept. One the past saw removed, live again, keeps nothing
    /// of its report: the daemon dropped it (N1's clause; R2 of the
    /// 2026-12-02 fixes' review).
    static func merged(_ live: Client, over old: Client) -> Client {
        if process(of: live.id) != process(of: old.id) || (live.id.contains("/") && old.id.contains("/") && live.id != old.id) {
            return live
        }
        var client = live
        if client.reported == nil, !old.removed || live.removed { client.reported = old.reported; client.changed = old.changed }
        if client.name.isEmpty { client.name = old.name }
        if old.id.count > client.id.count { client.id = old.id }
        return client
    }

    /// The process part of a client's ID: the part before "/" (WebKit's
    /// media process, under the web app's ID), else the whole of it.
    private static func process(of id: String) -> Substring {
        id.split(separator: "/", maxSplits: 1).first ?? Substring(id)
    }

    /// Playing, Paused and Stopped as they are; Unknown says nothing (`nil`:
    /// a player's trailers, heard, may report it); any other (Interrupted…) as paused.
    package static func state(reported: String) -> PlayerState? {
        switch reported {
        case "Playing": .playing
        case "Stopped": .stopped
        case "Unknown": nil
        default: .paused
        }
    }
}
