import CoreAudio
import Foundation
import AutoHushKit

// Stand-ins for the Mac's outputs: their mutes (Add an App's check) and
// their volume (Level the volume). Shared by the engine's tests and the
// app's (AppDelegate), so no test mutes or turns down the machine it runs on.

/// An output whose volume is per channel (or main), or none, in memory:
/// sound plays through 42 ("Speakers"). Kept on the volume keys' scale (0
/// to 1), translated to and from dB linearly over `lowest`…0 (as the
/// Sony WF-1000XM6 headphones' own translation read, 2026-11-23: 0.36 is
/// -25.6 dB, 0.5 -20, 0.25 -30, of -40); given and read in
/// dB, to 0.01 dB. `translatesToScalar` replaces the dB-to-scale
/// translation, for an output that translates wrongly.
package final class MockSystemVolume: SystemVolumeControlling, @unchecked Sendable {
    private let lock = NSLock()
    private var _scalars: [AudioObjectPropertyElement: Float]?
    private var _sets: [[AudioObjectPropertyElement: Float]] = []
    package let lowest: Float
    /// The top of its dB range: above 0 for an output with gain.
    package let highest: Float
    package var translatesToScalar: (@Sendable (Float) -> Float)? {
        get { lock.withLock { _translatesToScalar } }
        set { lock.withLock { _translatesToScalar = newValue } }
    }
    private var _translatesToScalar: (@Sendable (Float) -> Float)?

    package init(_ decibels: [AudioObjectPropertyElement: Float]?, lowest: Float = -60, highest: Float = 0) {
        self.lowest = lowest
        self.highest = highest
        _scalars = decibels.map { $0.mapValues { 1 - $0 / lowest } }
    }

    /// The volume on the keys' scale, as set or read (a broken value too).
    package var scalars: [AudioObjectPropertyElement: Float]? {
        get { lock.withLock { _scalars } }
        set { lock.withLock { _scalars = newValue } }
    }

    /// The volume in dB, to 0.01 dB.
    package var decibels: [AudioObjectPropertyElement: Float]? {
        get { lock.withLock { _scalars.map { $0.mapValues(dB) } } }
        set { lock.withLock { _scalars = newValue.map { $0.mapValues { 1 - $0 / lowest } } } }
    }

    /// Each volume set, in turn, in dB.
    package var sets: [[AudioObjectPropertyElement: Float]] { lock.withLock { _sets.map { $0.mapValues(dB) } } }

    private func dB(_ scalar: Float) -> Float { (lowest * (1 - scalar) * 100).rounded() / 100 }

    package func defaultOutput() -> AudioObjectID? { 42 }
    package func uid(of device: AudioObjectID) -> String? { device == 42 ? "Speakers" : nil }
    package func device(withUID uid: String) -> AudioObjectID? { uid == "Speakers" ? 42 : nil }

    package func volume(of device: AudioObjectID) -> SystemVolume? {
        guard device == 42 else { return nil }
        return lock.withLock { () -> [AudioObjectPropertyElement: Float]? in
            guard let scalars = _scalars else { return nil }
            defer { landLateSet() }
            return _decibelSets > 0 ? scalars.filter { !_unreadAfterDecibelSet.contains($0.key) } : scalars
        }.map { SystemVolume(scalars: $0, lowest: lowest, highest: highest) }
    }

    /// How many reads of its volume a set in dB lands after (0: at once):
    /// a driver that applies one late, over any set made meanwhile (F2 of
    /// the 2026-12-02 check).
    package var decibelSetLandsAfterReads: Int {
        get { lock.withLock { _landsAfterReads } }
        set { lock.withLock { _landsAfterReads = newValue } }
    }
    private var _landsAfterReads = 0
    private var _lateSet: (scalars: [AudioObjectPropertyElement: Float], readsLeft: Int)?
    /// Channels of a set in dB that land that many reads late, the others
    /// at once: a driver applying its channels apart (N1 of the 2026-12-02
    /// fixes' review).
    package var decibelSetChannelsLandAfterReads: [AudioObjectPropertyElement: Int] {
        get { lock.withLock { _channelsLandAfterReads } }
        set { lock.withLock { _channelsLandAfterReads = newValue } }
    }
    private var _channelsLandAfterReads: [AudioObjectPropertyElement: Int] = [:]
    private var _lateChannels: [AudioObjectPropertyElement: (scalar: Float, readsLeft: Int)] = [:]

    /// A read made: a late set lands once its reads are made. Under `lock`.
    private func landLateSet() {
        for (element, late) in _lateChannels {
            guard late.readsLeft <= 1 else {
                _lateChannels[element]?.readsLeft -= 1
                continue
            }
            _lateChannels[element] = nil
            _scalars?[element] = late.scalar
            _sets.append([element: late.scalar])
        }
        guard var late = _lateSet else { return }
        late.readsLeft -= 1
        guard late.readsLeft <= 0 else {
            _lateSet = late
            return
        }
        _lateSet = nil
        _scalars = (_scalars ?? [:]).merging(late.scalars) { $1 }
        _sets.append(late.scalars)
    }

    /// Controls whose volume no longer reads once a volume was set in dB
    /// (a driver that drops a channel's reading; C-4a of 1.4.6's review).
    package var unreadAfterDecibelSet: Set<AudioObjectPropertyElement> {
        get { lock.withLock { _unreadAfterDecibelSet } }
        set { lock.withLock { _unreadAfterDecibelSet = newValue } }
    }
    private var _unreadAfterDecibelSet: Set<AudioObjectPropertyElement> = []
    private var _decibelSets = 0

    package func scalar(forDecibels decibels: Float, element: AudioObjectPropertyElement, of device: AudioObjectID) -> Float? {
        guard device == 42, translates else { return nil }
        return translatesToScalar?(decibels) ?? 1 - decibels / lowest
    }

    /// Whether it takes a volume set (`false`: refused, as a device can).
    package var takesSets: Bool {
        get { lock.withLock { _takesSets } }
        set { lock.withLock { _takesSets = newValue } }
    }
    private var _takesSets = true
    /// No translation between its volume and dB (a routing app's virtual
    /// device); its dB reading then, by its linear mapping, unless
    /// `decibelsSetTo` says what a dB set does to its volume.
    package var translates: Bool {
        get { lock.withLock { _translates } }
        set { lock.withLock { _translates = newValue } }
    }
    private var _translates = true
    package var readsDecibels: Bool {
        get { lock.withLock { _readsDecibels } }
        set { lock.withLock { _readsDecibels = newValue } }
    }
    private var _readsDecibels = true
    /// Whether it takes a volume set in dB (`false`: refused).
    package var takesDecibelSets: Bool {
        get { lock.withLock { _takesDecibelSets } }
        set { lock.withLock { _takesDecibelSets = newValue } }
    }
    private var _takesDecibelSets = true
    package var decibelsSetTo: (@Sendable (Float) -> Float)? {
        get { lock.withLock { _decibelsSetTo } }
        set { lock.withLock { _decibelsSetTo = newValue } }
    }
    private var _decibelsSetTo: (@Sendable (Float) -> Float)?

    /// Refuses the volume sets on the keys' scale it says yes to (not one
    /// made in dB): an output that takes a dB set but refuses this one.
    package var refusesScalarSet: (@Sendable ([AudioObjectPropertyElement: Float]) -> Bool)? {
        get { lock.withLock { _refusesScalarSet } }
        set { lock.withLock { _refusesScalarSet = newValue } }
    }
    private var _refusesScalarSet: (@Sendable ([AudioObjectPropertyElement: Float]) -> Bool)?

    /// Refuses a volume set on the keys' scale for one control, the others
    /// taking it (a channel that refuses a value; D3 of the 2026-12-02 check).
    package var refusesScalar: (@Sendable (AudioObjectPropertyElement, Float) -> Bool)? {
        get { lock.withLock { _refusesScalar } }
        set { lock.withLock { _refusesScalar = newValue } }
    }
    private var _refusesScalar: (@Sendable (AudioObjectPropertyElement, Float) -> Bool)?

    @discardableResult
    package func setScalars(_ scalars: [AudioObjectPropertyElement: Float], of device: AudioObjectID) -> Bool {
        guard refusesScalarSet?(scalars) != true else { return false }
        let refuses = refusesScalar
        let taken = scalars.filter { refuses?($0.key, $0.value) != true }
        guard !taken.isEmpty || scalars.isEmpty else { return false }
        return store(taken)
    }

    private func store(_ scalars: [AudioObjectPropertyElement: Float]) -> Bool {
        lock.withLock {
            guard _takesSets else { return false }
            // Only those given, as Core Audio sets them (S-3 of 1.4.5's review).
            _scalars = (_scalars ?? [:]).merging(scalars) { $1 }
            _sets.append(scalars)
            return true
        }
    }

    /// Replaces its dB reading (one outside its range, say).
    package var decibelsReadAs: (@Sendable (Float) -> Float)? {
        get { lock.withLock { _decibelsReadAs } }
        set { lock.withLock { _decibelsReadAs = newValue } }
    }
    private var _decibelsReadAs: (@Sendable (Float) -> Float)?

    package func decibels(of element: AudioObjectPropertyElement, of device: AudioObjectID) -> Float? {
        guard device == 42, readsDecibels else { return nil }
        let reading = decibelsReadAs
        return lock.withLock { _scalars?[element] }.map { reading?($0) ?? lowest * (1 - $0) }
    }

    @discardableResult
    package func setDecibels(_ decibels: [AudioObjectPropertyElement: Float], of device: AudioObjectID) -> Bool {
        guard takesDecibelSets else { return false }
        let scalars = lock.withLock { () -> [AudioObjectPropertyElement: Float] in
            let map = _decibelsSetTo
            _decibelSets += 1
            return decibels.mapValues { map?($0) ?? 1 - $0 / lowest }
        }
        let late = lock.withLock { () -> Bool in
            guard _landsAfterReads > 0, _scalars != nil, _takesSets else { return false }
            _lateSet = (scalars, _landsAfterReads)
            return true
        }
        let laterChannels = lock.withLock { () -> [AudioObjectPropertyElement: Float] in
            guard !late, _scalars != nil, _takesSets else { return [:] }
            let later = scalars.filter { _channelsLandAfterReads[$0.key] != nil }
            for (element, scalar) in later { _lateChannels[element] = (scalar, _channelsLandAfterReads[element] ?? 0) }
            return later
        }
        return late || store(scalars.filter { laterChannels[$0.key] == nil })
    }
}
