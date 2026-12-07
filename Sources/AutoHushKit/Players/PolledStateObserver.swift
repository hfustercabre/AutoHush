import Foundation

/// Reports the state of a player that announces nothing, by reading it about
/// once a second while observing. Only changes are reported, and only states
/// that say something. The player quitting shows up as `.notRunning` at the
/// next read.
@MainActor
package final class PolledStateObserver: PlayerStateObserving {
    /// How often the state is read.
    nonisolated static let interval: Duration = .seconds(1)
    /// What a read itself may take on top of the interval: reading a menu
    /// through Accessibility waits up to 0.5 s for the app (once more on the
    /// one read that finds a remembered item gone and walks the menu bar; an
    /// app that doesn't answer isn't walked on that read: `MenuToggleFinder`).
    nonisolated static let readAllowance: TimeInterval = 0.5
    /// How late a change can be reported, in seconds: the interval and a
    /// read's time, as the players read this way declare it
    /// (`MusicPlayer.stateReportDelay`).
    package nonisolated static var reportDelay: TimeInterval {
        let (seconds, attoseconds) = interval.components
        return TimeInterval(seconds) + TimeInterval(attoseconds) / 1e18 + readAllowance
    }

    private let read: @Sendable () async -> PlayerState
    private let interval: Duration
    /// The wait between reads: `Task.sleep`, or a test's, which it steps.
    private let sleep: @Sendable (Duration) async -> Void
    private let onChange: @MainActor (PlayerState) -> Void
    /// The reading loop while observing; a test awaits its end.
    private(set) var polling: Task<Void, Never>?
    private var lastState: PlayerState?

    package init(
        interval: Duration = PolledStateObserver.interval,
        read: @escaping @Sendable () async -> PlayerState,
        sleep: @escaping @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0) },
        onChange: @escaping @MainActor (PlayerState) -> Void
    ) {
        self.read = read
        self.interval = interval
        self.sleep = sleep
        self.onChange = onChange
    }

    package func start() {
        guard polling == nil else { return }
        let read = read
        let interval = interval
        let sleep = sleep
        polling = Task { [weak self] in
            while !Task.isCancelled {
                let state = await read()
                // Gone without stop(): nothing more to read for.
                guard !Task.isCancelled, self != nil else { return }
                self?.deliver(state)
                await sleep(interval)
            }
        }
    }

    package func stop() {
        polling?.cancel()
        polling = nil
        lastState = nil
    }

    private func deliver(_ state: PlayerState) {
        guard polling != nil, state != .unknown, state != lastState else { return }
        lastState = state
        onChange(state)
    }
}
