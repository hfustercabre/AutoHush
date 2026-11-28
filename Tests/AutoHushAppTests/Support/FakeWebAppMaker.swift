import Foundation
import os
import AutoHushKit
import AutoHushTestSupport
@testable import AutoHushApp

/// Makes a web app in memory: reports the steps, then `onMake` puts it in place.
/// What the test sets and reads is behind a lock: a make runs on the
/// global executor meanwhile.
final class FakeWebAppMaker: WebAppMaking, @unchecked Sendable {
    private let lock = NSLock()
    private var _result: Result<MadeWebApp, WebAppMakingError>
    private var _onMake: @Sendable () -> Void = {}
    private var _waitsForCancel = false
    private var _wasCancelled = false
    private var _dialog: CGRect?

    var result: Result<MadeWebApp, WebAppMakingError> {
        get { lock.withLock { _result } }
        set { lock.withLock { _result = newValue } }
    }
    var onMake: @Sendable () -> Void {
        get { lock.withLock { _onMake } }
        set { lock.withLock { _onMake = newValue } }
    }
    /// Once the address is checked, waits until it's cancelled.
    var waitsForCancel: Bool {
        get { lock.withLock { _waitsForCancel } }
        set { lock.withLock { _waitsForCancel = newValue } }
    }
    var wasCancelled: Bool { lock.withLock { _wasCancelled } }
    /// Where the browser's dialog shows while it adds, if it says.
    var dialog: CGRect? {
        get { lock.withLock { _dialog } }
        set { lock.withLock { _dialog = newValue } }
    }

    /// A make cancelled while it waited for Add to Dock waits here before it
    /// ends (a slow browser step), when set.
    var endAfterCancel: Gate? {
        get { lock.withLock { _endAfterCancel } }
        set { lock.withLock { _endAfterCancel = newValue } }
    }
    private var _endAfterCancel: Gate?
    /// While the browser's dialog shows (`dialog`), the make waits here, when set.
    var whileDialogShows: Gate? {
        get { lock.withLock { _whileDialogShows } }
        set { lock.withLock { _whileDialogShows = newValue } }
    }
    private var _whileDialogShows: Gate?

    init(_ result: Result<MadeWebApp, WebAppMakingError>) {
        _result = result
    }

    func makeWebApp(from address: String, onStep: @escaping @Sendable (WebAppMakingStep) -> Void,
                    confirmAdd: @escaping @Sendable () async -> Bool) async throws -> MadeWebApp {
        let made = try result.get()
        onStep(.checked)
        if waitsForCancel {
            while !Task.isCancelled { try? await Task.sleep(for: .milliseconds(5)) }
            lock.withLock { _wasCancelled = true }
            throw CancellationError()
        }
        onStep(.opened)
        if !made.alreadyThere {
            onStep(.readyToAdd(site: address))
            guard await confirmAdd() else {
                await endAfterCancel?.waitThroughCancel()
                lock.withLock { _wasCancelled = true }
                throw CancellationError()
            }
            onStep(.adding)
            if let dialog {
                onStep(.dialog(frame: dialog))
                await whileDialogShows?.wait()
            }
            onStep(.dialog(frame: nil))
            onMake()
        }
        onStep(.made(made))
        return made
    }
}
