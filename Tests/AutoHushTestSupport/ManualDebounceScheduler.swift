import Foundation
import AutoHushKit

package final class ManualDebounceScheduler: PlaybackArbiterDebounceScheduling, @unchecked Sendable {
    package init() {}
    private var pendingTasks: [Task<Void, Never>] = []
    private var recordedDelays: [TimeInterval] = []
    private var passedLooks = 0
    private let lock = NSLock()
    /// Never stepped: a debounce's task sleeps until it's cancelled.
    private let held = ManualSleep()

    /// A task that ends once it's cancelled (by the arbiter, or
    /// `completeNext`). Until then it waits without running, so one the
    /// arbiter drops uncancelled costs nothing for the rest of the run.
    package func scheduleDebounce(after delay: TimeInterval) -> Task<Void, Never> {
        lock.withLock {
            recordedDelays.append(delay)
            let task = Task<Void, Never> { [held] in await held.sleep(.seconds(delay)) }
            pendingTasks.append(task)
            return task
        }
    }

    /// Cancels the oldest pending debounce task, letting the resume path proceed.
    package func completeNext() async {
        let task: Task<Void, Never>? = lock.withLock {
            pendingTasks.isEmpty ? nil : pendingTasks.removeFirst()
        }
        guard let task else { return }
        task.cancel()
        _ = await task.value
    }

    /// Cancels the newest pending debounce task: a wait just made, older
    /// ones (a restart watch's next look) left pending.
    package func completeLast() async {
        let task: Task<Void, Never>? = lock.withLock { pendingTasks.popLast() }
        guard let task else { return }
        task.cancel()
        _ = await task.value
    }

    /// Ends the oldest pending debounce without waiting for its task: for a
    /// test that mustn't let go of the actor it runs on meanwhile.
    package func releaseNext() {
        lock.withLock { pendingTasks.isEmpty ? nil : pendingTasks.removeFirst() }?.cancel()
    }

    /// How many restart watches' looks got past their wait (`lookPassedWait`).
    package var looksPastWait: Int {
        lock.withLock { passedLooks }
    }

    package func lookPassedWait() {
        lock.withLock { passedLooks += 1 }
    }

    package var scheduledDelays: [TimeInterval] {
        lock.withLock { recordedDelays }
    }
}
