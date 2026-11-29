import Foundation

/// The app behind one or more audio processes, e.g. "Google Chrome" for all
/// of Chrome's helper processes.
package struct AudioSource: Hashable, Sendable {
    /// Bundle identifier of the owning app (or of the process when no app is found).
    package let id: String
    package let name: String
    /// Path of the owning bundle, for its icon.
    package let bundlePath: String?
    /// It counts as playing only for its microphone (Pause for the
    /// microphone): it hasn't made a sound since it started.
    package var isMicrophoneOnly = false
    /// It counts as playing only because its sound is open: nothing measured
    /// its level and nothing it tells macOS decided, so it may be paused.
    /// Set only where that's the exception (AntiDot mode's "What apps tell
    /// macOS", and while nothing is measured outside AntiDot mode), never
    /// for an app that counts only for its microphone
    /// (`AudioMonitor.marksOpenOutput`).
    package var isOpenOutputOnly = false

    package init(id: String, name: String, bundlePath: String? = nil) {
        self.id = id
        self.name = name
        self.bundlePath = bundlePath
    }
}

extension Sequence<AudioSource> {
    /// Sorted by name as people read it (case-insensitive), then by ID.
    package func sortedByName() -> [AudioSource] {
        sorted { ($0.name.localizedLowercase, $0.id) < ($1.name.localizedLowercase, $1.id) }
    }
}
