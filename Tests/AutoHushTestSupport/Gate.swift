import Foundation

/// Holds whoever waits on it until it's opened; open, it lets everyone
/// through until it's closed again. A test holds the code under test at a
/// step with it, however busy the machine.
package actor Gate {
    private var isOpen: Bool
    private var held: [UUID: CheckedContinuation<Void, Never>] = [:]

    /// Closed: it holds whoever waits.
    package init() {
        isOpen = false
    }

    package init(open: Bool) {
        isOpen = open
    }

    /// How many wait at it now.
    package var waiting: Int { held.count }

    /// Waits until it's open. A cancelled wait goes on at once, as a sleep
    /// does (`ManualSleep`): a test whose time limit ran out is cancelled,
    /// then waited for, so a gate the code under test never opened would
    /// hang the run instead of failing that test (T-1 of 2026-11-27).
    package func wait() async {
        guard !isOpen, !Task.isCancelled else { return }
        let id = UUID()
        await withTaskCancellationHandler {
            await withCheckedContinuation { held[id] = $0 }
        } onCancel: {
            Task { await self.letGo(id) }
        }
    }

    /// Waits until it's open, cancelled or not: a stand-in for work that
    /// doesn't stop when it's cancelled (it ends late) holds there.
    package func waitThroughCancel() async {
        guard !isOpen else { return }
        await withCheckedContinuation { held[UUID()] = $0 }
    }

    /// Lets those waiting go, and every later one at once.
    package func open() {
        isOpen = true
        held.values.forEach { $0.resume() }
        held = [:]
    }

    /// Holds the next ones again.
    package func close() {
        isOpen = false
    }

    /// A cancelled wait goes on; one already let go has nothing to do.
    private func letGo(_ id: UUID) {
        held.removeValue(forKey: id)?.resume()
    }
}
