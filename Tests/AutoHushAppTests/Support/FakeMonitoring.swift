import Foundation
import AutoHushKit
@testable import AutoHushApp

/// Stands in for a player's monitoring, as the player session runs it and
/// `HeldPauses` keeps it. What it's told is recorded; `send` passes on an
/// update as the engine would.
@MainActor
final class FakeMonitoring: SessionMonitoring {
    /// The player it monitors, and what it started with (when the session made it).
    let bundleID: String?
    let setup: PlayerSession.MonitoringSetup?
    private let onUpdate: (@MainActor (MonitoringStatusUpdate) -> Void)?
    /// Whether `start` finds the pause it's asked to take over.
    private let findsPause: Bool

    private(set) var starts: [(takingOverPause: Bool, pauseHold: PauseHold, asleep: Bool)] = []
    private(set) var stops = 0
    /// Stops that handed the pause over to the monitoring that took it back.
    private(set) var handOverStops = 0
    private(set) var restoredStops = 0
    /// Stops as the Mac went to sleep.
    private(set) var sleepStops = 0
    private(set) var autoPause: Bool?
    private(set) var ignored: Set<String>?
    private(set) var asleep: [Bool] = []
    private(set) var resumesHeld: [Bool] = []
    private(set) var configurations: [AppConfiguration] = []
    private(set) var detectionMethods: [DetectionMethod] = []
    /// A resume under way (its player fading back in), from `beginResume()`
    /// to `endResume()`: `waitForResume` waits for it.
    private var resumeWaiters: [CheckedContinuation<Void, Never>]?
    /// How many waits for a resume are over.
    private(set) var resumeWaitsOver = 0
    /// The apps with sound it reports, as Diagnostics lists them.
    var audioReport: [ActiveAudioReport.Entry] = []

    init(bundleID: String? = nil, setup: PlayerSession.MonitoringSetup? = nil, findsPause: Bool = false,
         onUpdate: (@MainActor (MonitoringStatusUpdate) -> Void)? = nil) {
        self.bundleID = bundleID
        self.setup = setup
        self.findsPause = findsPause
        self.onUpdate = onUpdate
    }

    var isStopped: Bool { stops + restoredStops + handOverStops + sleepStops > 0 }

    /// Runs inside `start`, before it answers, so a test can do something
    /// while it starts (the user choosing another player).
    var whileStarting: (@MainActor (FakeMonitoring) async -> Void)?

    func start(takingOverPause: Bool, pauseHold: PauseHold, asleep: Bool) async -> Bool {
        starts.append((takingOverPause, pauseHold, asleep))
        if let whileStarting { await whileStarting(self) }
        return takingOverPause && findsPause
    }

    func send(_ update: MonitoringStatusUpdate) { onUpdate?(update) }

    func beginResume() { resumeWaiters = [] }

    func endResume() {
        resumeWaiters?.forEach { $0.resume() }
        resumeWaiters = nil
    }

    /// Something waits for the resume under way to end.
    var isWaitingForResume: Bool { resumeWaiters?.isEmpty == false }

    func waitForResume() async {
        if resumeWaiters != nil { await withCheckedContinuation { resumeWaiters?.append($0) } }
        resumeWaitsOver += 1
    }

    func stop() { stops += 1 }
    func stop(handingOver: Bool) { if handingOver { handOverStops += 1 } else { stops += 1 } }
    /// Runs inside `stopForSleep`, before it has stopped (its player's
    /// pause pressed).
    var whileStoppingForSleep: (@MainActor () async -> Void)?
    func stopForSleep() async {
        if let whileStoppingForSleep { await whileStoppingForSleep() }
        sleepStops += 1
    }
    func stopAndRestoreVolume() async { restoredStops += 1 }
    func setAutoPauseEnabled(_ enabled: Bool) { autoPause = enabled }
    func setIgnoredSources(_ ids: Set<String>) { ignored = ids }
    func setAsleep(_ asleep: Bool) { self.asleep.append(asleep) }
    func holdResumes(_ held: Bool) { resumesHeld.append(held) }
    private(set) var keptMutesShown: [Bool] = []
    func setKeptMuteShown(_ shown: Bool) { keptMutesShown.append(shown) }
    private(set) var resumeRetries = 0
    func retryResume() { resumeRetries += 1 }
    private(set) var pauseRetries = 0
    func retryPause() { pauseRetries += 1 }
    private(set) var unmutesInstead = 0
    func unmuteInstead() { unmutesInstead += 1 }
    private(set) var outputGoneHandOvers = 0
    /// Whether its resumes were held as each press came, as `holdResumes` last set them.
    private(set) var resumesHeldAtOutputGone: [Bool?] = []
    /// The presses `outputGoneWhileHandedOver` made whose end isn't told
    /// yet, counted as `MonitoringPipeline` does, each until `endOutputGonePress()`.
    private var outputGonePressesUnderWay = 0
    /// A press `outputGoneWhileHandedOver` made, its end not told yet
    /// (`MonitoringPipeline.outputGonePressUnderWay`).
    var outputGonePressUnderWay: Bool { outputGonePressesUnderWay > 0 }
    func outputGoneWhileHandedOver() {
        outputGoneHandOvers += 1
        resumesHeldAtOutputGone.append(resumesHeld.last)
        outputGonePressesUnderWay += 1
    }
    /// The engine told the earliest such press's end.
    func endOutputGonePress() { outputGonePressesUnderWay = max(outputGonePressesUnderWay - 1, 0) }
    func setConfiguration(_ configuration: AppConfiguration) { configurations.append(configuration) }
    func setDetectionMethod(_ method: DetectionMethod) { detectionMethods.append(method) }
    func activeAudioReport() -> [ActiveAudioReport.Entry] { audioReport }
}
