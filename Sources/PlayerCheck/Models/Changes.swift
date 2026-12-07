import AutoHushKit
import Foundation
import os

/// What this tool changed that a stop puts back, from whichever thread the
/// stop arrives on: the switches it turned on (and those it found on, set
/// back on), and the app that was in front when it brought the checked one
/// forward. (The `log stream` it follows Now Playing with ends with
/// `nowPlayingReports.stop()`; a Now Playing shown for a press is kept in
/// `nowPlayingRecord`.) Each change is made whole under its lock, so a stop
/// never reads a list halfway through one.
final class Changes: Sendable {
    private struct State {
        var switches: [String] = []
        /// Switches this tool set on that answered they didn't take, and
        /// aren't on as far as it knows (read off before, or Electron's, never
        /// read; not one unread: X-2): put back all the same, unseen, as
        /// an app may answer an error and yet take one, then read it back
        /// as off (the C-3 fix's diff review, 2026-12-02). Not in
        /// `switchesOn`: nothing else takes them for on.
        var refused: Set<String> = []
        var keptOn: Set<String> = []
        var front: URL?
        var setOnTimes: [String: Date] = [:]
        var pid: pid_t = 0
        /// The stop (or the end) took the switches (`takeSwitchesOn`).
        var closed = false
        /// Switches being set now (`setOn`, `whileSetting`): a stop waits
        /// for them (`waitForSets`).
        var setting = 0
    }
    private let state = OSAllocatedUnfairLock(initialState: State())

    /// The checked app's process (0: not running).
    var appPID: pid_t {
        get { state.withLock { $0.pid } }
        set { state.withLock { $0.pid = newValue } }
    }
    /// The switches this tool turned on: turned back off when it ends.
    var switchesOn: [String] { state.withLock { $0.switches } }
    /// Notes a switch this tool turned on (once).
    func noteOn(_ attribute: String) {
        state.withLock { if !$0.switches.contains(attribute) { $0.switches.append(attribute) } }
    }
    /// Notes that a switch this tool turned on is off again, or back as it was.
    func noteOff(_ attribute: String) {
        state.withLock { state in
            state.switches.removeAll { $0 == attribute }
            state.refused.remove(attribute)
        }
    }
    /// The switches this tool turned on, no longer noted: to put them back;
    /// those that said they didn't take too, after them (`State.refused`).
    /// None is turned on after (`setOn`): nothing would turn it off.
    func takeSwitchesOn() -> [String] {
        state.withLock { state in
            defer { state.switches = []; state.refused = []; state.closed = true }
            return state.switches + state.refused.sorted()
        }
    }
    /// A switch that was (or may have been) on before this tool turned it
    /// on: a stop sets it back on, not off. Not one this tool turned on
    /// already, which was off (playercheck-1 of 2026-11-19's bug hunt).
    /// One this tool set on that said it refused, read on later, is found
    /// on as well: VoiceOver may have turned it on meanwhile, and one found
    /// on is left on (R2-3 of the refused fix's review).
    func foundOn(_ attribute: String) {
        state.withLock { state in
            state.refused.remove(attribute)
            if !state.switches.contains(attribute) { state.keptOn.insert(attribute) }
        }
    }
    /// Notes a switch this tool set on, as it read just before: its own (off
    /// at the end) only if it was off; one on already, and not turned on by
    /// this tool, found on and left on (C-6 of 1.4.4's review: VoiceOver's).
    func noteSetOn(_ attribute: String, wasOn: Bool) {
        state.withLock { Self.noteSetOn(attribute, wasOn: wasOn, in: &$0) }
    }
    private static func noteSetOn(_ attribute: String, wasOn: Bool, in state: inout State) {
        if wasOn { state.refused.remove(attribute) } // as `foundOn`
        guard !state.switches.contains(attribute) else { return }
        if wasOn { state.keptOn.insert(attribute) } else { state.switches.append(attribute) }
    }
    /// Sets a switch on with `set` (whether it took), noted as this tool's
    /// before it's set, so a stop on another thread meanwhile puts it back
    /// (K4b-2 of 11-27); no longer noted when it wasn't taken. One that was
    /// (or may have been) on before (`wasOn`), or noted already, is noted as
    /// `noteSetOn` notes it, once taken. Whether it took. After the stop
    /// took the switches, one that would be this tool's isn't set at all, as
    /// nothing would turn it off before the tool ends (K4b-2 of the
    /// 2026-12-02 check: the main thread went on setting them while a stop
    /// on another thread waited up to 10 s); one found on still is: on is
    /// how the tool leaves it, as it found it. A stop that takes the switches while
    /// `set` runs may put one back before it lands: this tool's (not
    /// `wasOn`) is put back again with `off`, the stop's own way, once set,
    /// and isn't on (R6 of the 2026-12-02 fixes' review); the stop waits for
    /// that (`waitForSets`) before the tool ends (C-3 of 1.4.9's review).
    /// One of this tool's refused is put back all the same (`State.refused`),
    /// unless its state before couldn't be read (`unknownBefore`): it may be
    /// VoiceOver's, on, so it's noted only once taken, and a stop meanwhile
    /// or a refusal leaves it as found (X-2 of 1.4.11's security review, X2-1
    /// of its diff review); one refused earlier, read off then, stays put
    /// back. Taken, it's this tool's.
    func setOn(_ attribute: String, wasOn: Bool = false, unknownBefore: Bool = false,
               by set: () -> Bool, off: () -> Void) -> Bool {
        setOnResult(attribute, wasOn: wasOn, unknownBefore: unknownBefore, by: set, off: off) == .taken
    }
    /// What a set on came to (`setOnResult`).
    enum SetResult: Equatable, Sendable {
        case taken, refused
        /// Not set, or put back once set: the stop took the switches. Not a
        /// refusal, so `turnOn` doesn't say it wasn't taken.
        case stopped
    }
    /// `setOn`, telling a refusal apart from a set the stop prevented or put back.
    func setOnResult(_ attribute: String, wasOn: Bool = false, unknownBefore: Bool = false,
                     by set: () -> Bool, off: () -> Void) -> SetResult {
        let noted: (ours: Bool, refusedBefore: Bool)? = state.withLock { state in
            if wasOn { return (false, false) }
            guard !state.closed else { return nil }
            state.setting += 1
            guard !state.switches.contains(attribute) else { return (false, false) }
            if unknownBefore { return (false, state.refused.contains(attribute)) }
            state.switches.append(attribute)
            return (true, state.refused.remove(attribute) != nil)
        }
        guard let (ours, refusedBefore) = noted else { return .stopped }
        defer { if !wasOn { state.withLock { $0.setting -= 1 } } }
        let taken = set()
        // Refused, it may have taken all the same: put back as one taken;
        // not one whose state before is unknown (X-2), unless refused before.
        let putBack = ours || refusedBefore
        // Noted under the lock the stop closes with: one noted only once
        // taken isn't missed by a stop in between (X2-1).
        let closed: Bool = state.withLock { state in
            if !wasOn, state.closed { return true }
            if taken, !ours {
                Self.noteSetOn(attribute, wasOn: wasOn, in: &state)
                // This tool's now, not refused (L-1 of the X-2 fix's review).
                if !wasOn { state.refused.remove(attribute) }
            }
            if !taken, ours {
                state.switches.removeAll { $0 == attribute }
                state.refused.insert(attribute)
            }
            return false
        }
        if closed, taken || putBack {
            off()
            return .stopped
        }
        return taken ? .taken : .refused
    }
    /// Waits, for `timeout` at most, until no set is under way (`setOn`,
    /// `whileSetting`), so a switch that lands after the stop took the
    /// switches is put back as it was before the tool ends; whether none was
    /// left. Called by the stop after it took them: no new set begins then.
    @discardableResult
    func waitForSets(timeout: TimeInterval, every pause: TimeInterval = 0.01) -> Bool {
        Polling.wait(seconds: timeout, every: pause) { state.withLock { $0.setting == 0 } }
    }
    /// Runs `change` (a switch turned off and on again) as a set under way,
    /// so a stop waits for it to end; not at all once the stop took the
    /// switches, as a switch found on and turned off by it would stay off
    /// (P-1 of 1.4.10's review). Whether it ran.
    @discardableResult
    func whileSetting(_ change: () -> Void) -> Bool {
        let counted = state.withLock { state in
            guard !state.closed else { return false }
            state.setting += 1
            return true
        }
        guard counted else { return false }
        defer { state.withLock { $0.setting -= 1 } }
        change()
        return true
    }
    func wasFoundOn(_ attribute: String) -> Bool { state.withLock { $0.keptOn.contains(attribute) } }
    /// The app to bring back to the front, while another was brought forward.
    var frontToRestore: URL? {
        get { state.withLock { $0.front } }
        set { state.withLock { $0.front = newValue } }
    }
    /// When this tool last turned `attribute` on (`waitForFullerMode`).
    func switchSetOn(_ attribute: String) { state.withLock { $0.setOnTimes[attribute] = Date() } }
    func switchSetOnAt(_ attribute: String) -> Date? { state.withLock { $0.setOnTimes[attribute] } }
}
