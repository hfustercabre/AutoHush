import Foundation

// PlaybackArbiter: waiting for a pause or a resume under way.
extension PlaybackArbiter {
    /// Waits until no pause is under way. Tests use it to see a pause's outcome.
    func waitForPause() async {
        while let pauseTask { await pauseTask.value }
    }

    /// Waits until no resume is under way, the music fading back in
    /// included. A held pause's monitoring stops only then: stopping
    /// sooner would cut the fade-in short. Nor before a press of its pause
    /// still under way is over, and what it stopped after that pause's end
    /// plays again (`pressPause`; K1a-2 of 12-23).
    func waitForResume() async {
        while let running = pausePresses.values.first ?? resumeTask { await running.value }
    }

    /// Waits until nothing is left running: the pause under way, and a
    /// pending resume or pause whose debounce is over or that had none,
    /// called off ones included (`calledOff`), and so for the looks at a
    /// restart (`watchRestart`), the presses of a pause (`pressPause`) and a
    /// mute's lifting. One still waiting on its debounce doesn't count.
    /// Tests use it before checking what happened, or that nothing did;
    /// their manual scheduler ends a debounce by cancelling it.
    func waitUntilIdle() async {
        var finished: Set<Task<Void, Never>> = []
        while true {
            let watches = ([restartWatch].compactMap { $0 } + calledOffWatches.values).map { (Optional($0.task), Optional($0.wait)) }
            let pending = [(pendingResumeTask, pendingResumeWait), (pendingPauseTask, pendingPauseWait)]
                + calledOff.values.map { ($0.task, $0.wait) } + watches
            let running = (([pauseTask, lookUnderWay, muteLift] + pending.filter { Self.isOver($0.1) }.map(\.0))
                .compactMap { $0 } + pausePresses.values).filter { !finished.contains($0) }
            guard let next = running.first else { return }
            await next.value
            finished.insert(next)
        }
    }

    /// The task of the pending resume or pause `id` ends: it's no longer
    /// one called off, nor left behind as the pending resume (one with no
    /// pause to end, say), so nothing takes it for one still to come. A
    /// pending pause clears itself as it runs (`pauseIfStillPending`).
    func pendingTaskEnded(_ id: UUID) {
        calledOff[id] = nil
        if pendingResumeID == id {
            pendingResumeTask = nil
            pendingResumeWait = nil
            pendingResumeID = nil
        }
    }

    private static func isOver(_ debounce: Task<Void, Never>?) -> Bool {
        debounce?.isCancelled ?? true
    }
}
