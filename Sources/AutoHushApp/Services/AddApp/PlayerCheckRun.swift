import Foundation
import AutoHushKit

/// A check running in the helper: its lines as they come, Stop, its end.
@MainActor
final class PlayerCheckRun {
    private var running: ToolRun.Running?
    private let resultFile: URL
    private var stopped = false
    /// Those waiting for its end (the check's own, and the next check's).
    private var waiting: [CheckedContinuation<PlayerCheckEnd, Never>] = []
    private var end: PlayerCheckEnd?

    init(executable: URL, arguments: [String], result: URL, signer: CodeSigner?,
         onLine: @escaping @MainActor @Sendable (String) -> Void) throws {
        resultFile = result
        // Its lines, then its end, each on the main queue in turn, so the
        // end never comes before the last line.
        running = try ToolRun(executable, arguments, readsErrors: true, signedBy: signer).start(
            onLine: { line in DispatchQueue.main.async { MainActor.assumeIsolated { onLine(line) } } },
            onEnd: { [weak self] ended in DispatchQueue.main.async { MainActor.assumeIsolated { self?.finish(ended) } } }
        )
    }

    /// Stops it: it plays the app again if a test paused it, and puts its
    /// window and switches back, first. One still running `killAfterStop`
    /// later is killed, shown as stopped all the same (K4b-3 (a) of the
    /// 2026-12-02 check, the user's pick).
    func stop() {
        guard let running, running.isRunning else { return }
        stopped = true
        running.stop(killingAfter: Self.killAfterStop)
    }

    /// The helper ends itself at most `StopState.deadline` (60 s) after a
    /// stop it held back, 5 s more while it puts a window back
    /// (`StopState.putBackAllowance`), then puts things back (about 20 s at
    /// most): it's killed only once that's past.
    static let killAfterStop: TimeInterval = 90

    /// How it ended, once it has.
    func waitForEnd() async -> PlayerCheckEnd {
        if let end { return end }
        return await withCheckedContinuation { waiting.append($0) }
    }

    private func finish(_ ended: ToolRun.Result) {
        let end = PlayerCheckEnd.of(status: ended.status, bySignal: ended.bySignal, stopped: stopped,
                                    result: try? Data(contentsOf: resultFile))
        try? FileManager.default.removeItem(at: resultFile)
        self.end = end
        waiting.forEach { $0.resume(returning: end) }
        waiting = []
    }
}
