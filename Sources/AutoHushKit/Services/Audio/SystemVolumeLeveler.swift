import CoreAudio
import Foundation

/// Lowers the Mac's volume as the music resumes (Settings → Behavior;
/// `ResumeLevel` says how far), and never raises it again: the volume it
/// set is the user's from then on, kept nowhere and put back never (the
/// user, 2026-11-13: "the previous volume shouldn't be even saved. Once is
/// changed the app should not make any changes"; before, it went back up
/// at the music's next pause, at a quit and at the next launch, and also
/// when the music's monitoring started over while it played).
package protocol ResumeLeveling: AnyObject, Sendable {
    /// Just before the music resumes: lowers the volume by `decibels`
    /// (below 0), never below one volume-key step (a control there already
    /// is left as it is), nothing playing yet, so it isn't heard, unless it was
    /// lowered already since the music last paused, or tried on an output
    /// whose volume then went up, too far or not at all and was put back (a
    /// try again, or another monitoring resuming for the same quiet). Nothing happens
    /// with no volume control, or for 0 dB.
    func lower(by decibels: Float)
    /// How many times it has lowered the volume, or tried and put it back
    /// (above): read as a pause begins,
    /// for `musicPaused(since:)` as it ends.
    var lowerings: Int { get }
    /// The music paused (or was muted in its place), by any monitoring: its
    /// next resume may lower the volume again, unless the volume was lowered
    /// since the pause began (`lowerings` then), by another monitoring's
    /// resume for the quiet the pause was slow to see.
    func musicPaused(since lowerings: Int)
}

/// `ResumeLeveling` through the output's volume (`SystemVolumeControlling`).
/// Nothing happens on an output with no volume control. One for the whole
/// app, so it lowers once per pause of the music: two monitorings resuming
/// for the same quiet (a player held paused, and the chosen one) lower it
/// once, however long either takes to get there (a 2 s window let a slow
/// player lower it twice).
package final class SystemVolumeLeveler: ResumeLeveling, @unchecked Sendable {
    /// Where older versions kept the volume they lowered, to put it
    /// back at the next launch; removed at launch (`forgetLeft`), unused.
    package static let leftKey = "levelLoweredVolume"

    private let volume: any SystemVolumeControlling
    private let defaults: UserDefaults
    /// Lowered (or tried and put back) since the music last paused
    /// (`musicPaused`): a lowering asked for meanwhile is taken as done.
    private var lowered = false
    private var count = 0
    /// One lowering at a time: two monitorings never read and set it at once.
    private let lock = NSLock()
    /// Waits between reads of a volume set in dB (`settledScalars`).
    private let sleep: @Sendable (TimeInterval) -> Void
    private let logger = AutoHushLogger(category: "VolumeLeveler")

    package init(volume: any SystemVolumeControlling = CoreAudioSystemVolume(), defaults: UserDefaults = .standard,
                 sleep: @escaping @Sendable (TimeInterval) -> Void = { Thread.sleep(forTimeInterval: $0) }) {
        self.volume = volume
        self.defaults = defaults
        self.sleep = sleep
    }

    package func lower(by decibels: Float) {
        lock.withLock {
            guard decibels < 0, !lowered else { return } // nothing to lower, or lowered for this pause already
            guard let device = volume.defaultOutput(), let current = volume.volume(of: device) else {
                logger.info("[level] the output has no volume control: the music resumes as it was")
                return
            }
            // Each control lowered on the output's own scale, and only ever
            // lowered: a target the output translates to more than it has
            // now is left out, whatever it reports (the user, 2026-11-23:
            // "it should never increase the volume, just decrease it").
            // A volume that's no number between 0 and 1 is no volume, and a
            // scale that doesn't bring each one back to itself isn't
            // trusted: nothing is lowered then, so a wrong scale can't take
            // it further down than "Lower by at most" either (1.4.5's
            // review: X-1, C-1, C-4).
            let scalars = current.scalars.filter { $0.value.isFinite && (0...1).contains($0.value) }
            guard !scalars.isEmpty else {
                logger.info("[level] the output’s volume reads as no volume: the music resumes as it was")
                return
            }
            // No translation at all (a routing app's virtual device): through its
            // own dB reading instead, checked after (`lowerByDecibels`).
            if scalars.keys.allSatisfy({ volume.scalar(forDecibels: current.lowest, element: $0, of: device) == nil }) {
                lowerByDecibels(decibels, device: device, current: current, scalars: scalars)
                return
            }
            var targets: [AudioObjectPropertyElement: Float] = [:]
            var atLowestStep = false
            for (element, now) in scalars {
                guard let level = volume.decibels(at: now, element: element, of: device, in: current, tolerance: Self.scaleTolerance),
                      let target = volume.scalar(forDecibels: max(current.lowest, level + decibels), element: element, of: device),
                      target.isFinite else {
                    logger.info(volume.scalar(forDecibels: current.lowest, element: element, of: device) == nil
                        ? "[level] the output doesn’t translate decibels to its volume: the music resumes as it was"
                        : "[level] the output’s volume and its decibels don’t match: the music resumes as it was")
                    return
                }
                // Never below one volume-key step (K1b-2 of 11-27).
                let floored = max(Self.lowestStep, target)
                if floored < now { targets[element] = floored } else if target < now { atLowestStep = true }
            }
            guard !targets.isEmpty else {
                logAtLowest(atLowestStep)
                return
            }
            // Refused by the output, it wasn't lowered (C-5 of 1.4.5's review).
            guard volume.setScalars(targets, of: device) else {
                logger.info("[level] the output didn’t take the lowered volume: the music resumes as it was")
                return
            }
            noteLoweredForThisPause()
            let before = scalars.values.max() ?? 0
            let after = scalars.merging(targets) { $1 }.values.max() ?? 0
            logger.notice("[level] the Mac’s volume lowered \(String(format: "%.1f", decibels), privacy: .public) dB for the music (\(Self.percent(before), privacy: .public) % → \(Self.percent(after), privacy: .public) %), and left so")
        }
    }

    /// For an output with no translation between its volume and decibels:
    /// each control set `decibels` lower through its own dB reading, then
    /// read back on the keys' scale. Any that went up puts every one back
    /// as it was (nothing plays yet, so nothing is heard): a dB reading can
    /// be wrong, and the volume is never raised (the user, 2026-11-23).
    /// Under `lock`.
    private func lowerByDecibels(_ decibels: Float, device: AudioObjectID, current: SystemVolume,
                                 scalars: [AudioObjectPropertyElement: Float]) {
        var targets: [AudioObjectPropertyElement: Float] = [:]
        var atLowestStep = false
        for (element, now) in scalars {
            // A reading outside its own range isn't one (C-3 of 1.4.6's review),
            // nor one at its top while the volume is well below it (0 dB at
            // 30 %, as the Sony's read): its set would raise it (C-3's second
            // clause, F2 of the 2026-12-02 check). One within 0.5 dB of its top
            // counts from 94 % up: 0.5 dB under it is 94.4 % on an amplitude
            // curve (eqMac's).
            let top = max(current.lowest, current.highest)
            guard let level = volume.decibels(of: element, of: device),
                  level >= current.lowest - 0.5, level <= top + 0.5, level < top - 0.5 || now >= 0.94 else {
                logger.info("[level] the output has no decibels to lower its volume by: the music resumes as it was")
                return
            }
            // One at a volume-key step or below is left as it is (K1b-2 of 11-27).
            if level > current.lowest, now > Self.lowestStep {
                targets[element] = max(current.lowest, level + decibels)
            } else if level > current.lowest {
                atLowestStep = true
            }
        }
        guard !targets.isEmpty else {
            logAtLowest(atLowestStep)
            return
        }
        guard volume.setDecibels(targets, of: device) else {
            logger.info("[level] the output didn’t take the lowered volume: the music resumes as it was")
            return
        }
        // Read back: never higher, and down no further than the lower of
        // two bounds: twice that many dB on a scale straight across its
        // range, or that many dB on an amplitude curve (its volume times
        // 10^(dB/20): -6 dB halves it), less the scale's tolerance. The
        // first keeps a reading that's too low from taking it far past
        // "Lower by at most" (F1 of the fallback's review, C-1 of 1.4.6's:
        // two devices about straight, one's -6 dB of 96 took 50 % to
        // 41.7 %, the other's of 64 took 50 % to 40.6 %) wherever it's the
        // lower; above that (from 25 % at -6 dB of 96), only a drop steeper
        // than amplitude is put back, which such a reading can pass (the
        // user's pick for the routing devices, 2026-12-04). Those measured
        // 2026-12-03 aren't straight: eqMac's follows the amplitude curve,
        // Rogue Amoeba's Loopback about 10^(dB/40) (-6 dB took 50 % to
        // 35 %); with the straight bound alone, a lowering by 6 dB from
        // about 29 % (eqMac) or 71 % (Loopback) up went "too far" and was
        // put back.
        let settled = settledScalars(of: device, before: scalars, lowering: Set(targets.keys))
        var after = settled.scalars.filter { scalars[$0.key] != nil }
        let span = max(1, max(current.lowest, current.highest) - current.lowest)
        // The straight bound: never more than half its scale, whatever its
        // range says (a range that's broken or narrow; L1 of 1.4.6's fixes'
        // review).
        let room = min(0.5, 2 * -decibels / span + Self.scaleTolerance)
        // A control that no longer reads may have gone anywhere, up too: as
        // one that went up, not as one left unchanged (C-4a of 1.4.6's
        // review, K1b-4 of 11-27; L3 for the put-back).
        let unread = scalars.keys.contains { after[$0] == nil }
        let raised = unread || scalars.contains { element, before in (after[element] ?? before) > before + 0.001 }
        let amplitude = pow(10, decibels / 20)
        let tooFar = scalars.contains { element, before in
            (after[element] ?? before) < min(before - room, before * amplitude - Self.scaleTolerance)
        }
        let lowered = scalars.contains { element, before in (after[element] ?? before) < before - 0.001 }
        guard !raised, !tooFar, lowered else {
            // Read back too (C-4 of 1.4.6's review).
            // A control that can't be read again isn't known to be back (L3).
            let putBack = restore(scalars, of: device)
            let what = unread ? "couldn’t be read again" : raised ? "went up" : tooFar ? "went down too far" : "didn’t go down"
            logger.info("[level] the output’s volume \(what, privacy: .public) when lowered by its decibels: \(putBack ? "put back" : "couldn’t be put back", privacy: .public), the music resumes as it was")
            // Not tried again for this pause (another resume for the same
            // quiet may come once the music plays): its dB reading isn't
            // to be trusted (C-2 of 1.4.6's review), nor, when it didn't go
            // down, its driver: one that takes a set later than it's read
            // again would lower it again with each try (F2 of the 2026-12-02 check).
            noteLoweredForThisPause()
            return
        }
        // Moved again once lowered, by a volume key while it was read again:
        // the user's from then on, left as they set it, not put back nor
        // raised to the lowest step (C-5 of 1.4.9's review).
        if settled.changedSince {
            noteLoweredForThisPause()
            logger.notice("[level] the Mac’s volume lowered \(String(format: "%.1f", decibels), privacy: .public) dB for the music, by its decibels (\(Self.percent(scalars.values.max() ?? 0), privacy: .public) % → \(Self.percent(after.values.max() ?? 0), privacy: .public) %), then changed by its keys: left so")
            return
        }
        // A control its decibels took below one volume-key step (to the
        // bottom, as good as silent): up to that step, still lower than it
        // was (K1b-2 of 11-27). One left out above stays where it is.
        // Refused, every one is put back, not lowered (R4 of the 11-27
        // fixes' review), and not tried again for this pause, as above
        // (N2 of their delta's review). Read back: an output takes a set
        // when any one channel does, so one still below the step, or no
        // longer read, refused it (D3 of the 2026-12-02 check).
        let belowStep = after.filter { targets[$0.key] != nil && $0.value < Self.lowestStep }.mapValues { _ in Self.lowestStep }
        if !belowStep.isEmpty {
            let took = volume.setScalars(belowStep, of: device)
            let raisedTo = took ? volume.volume(of: device)?.scalars ?? [:] : [:]
            guard took, belowStep.keys.allSatisfy({ raisedTo[$0].map { $0 >= Self.lowestStep - 0.001 } ?? false }) else {
                // Read back, as above (C-4 of 1.4.6's review, L3).
                let putBack = restore(scalars, of: device)
                logger.info("[level] the output didn’t take its volume back up to the lowest volume-key step: \(putBack ? "put back" : "couldn’t be put back", privacy: .public), the music resumes as it was")
                noteLoweredForThisPause()
                return
            }
            after.merge(belowStep) { $1 }
        }
        noteLoweredForThisPause()
        logger.notice("[level] the Mac’s volume lowered \(String(format: "%.1f", decibels), privacy: .public) dB for the music, by its decibels (\(Self.percent(scalars.values.max() ?? 0), privacy: .public) % → \(Self.percent(after.values.max() ?? 0), privacy: .public) %), and left so")
    }

    /// The output's volume read again once it holds: a driver can take a
    /// set in dB a moment after it's read again, so it's read a short wait
    /// apart until two reads agree, at most `settleReads` times (F2 of the
    /// 2026-12-02 check). Two in which a control set (`lowering`) still
    /// reads as it was `before` aren't taken for it while reads are left: a
    /// driver that applies it at the 3rd or 4th read is caught too (R1 of
    /// the 2026-12-02 fixes' review), and so is one that applies its
    /// channels more than a wait apart (N1 of that review). One slower than
    /// every read isn't: its set is taken for one that didn't go down, the
    /// volume put back, and its late set may land over that put-back (a
    /// known limit). A control set that reads lower than it was, then
    /// moves again, was changed since by a volume key, up or down (a set
    /// lands whole, late or not): the reads end there, the set judged on the
    /// read before (`changedSince`; C-5 of 1.4.9's review, the user's
    /// choice, 2026-12-03, for a key pressed down too). Unless every control
    /// set is back exactly as it was: its driver put it back (eqMac's did,
    /// measured 2026-12-03), judged on that read as a set that didn't go
    /// down; a key pressed to exactly there is judged so too, as it can't be
    /// told apart. A driver that lowers in steps more than a read apart is
    /// judged after its first, so it may end lower than "Lower by at most",
    /// even silent (that choice's cost).
    /// Blocks its caller, the arbiter (on this dB path only, at most once
    /// per pause), for 30–90 ms (`settleWait` between reads) while `lock` is
    /// held (R3 of that review). Under `lock`.
    private func settledScalars(of device: AudioObjectID, before: [AudioObjectPropertyElement: Float],
                                lowering: Set<AudioObjectPropertyElement>)
        -> (scalars: [AudioObjectPropertyElement: Float], changedSince: Bool) {
        var last = volume.volume(of: device)?.scalars ?? [:]
        for _ in 1..<Self.settleReads {
            sleep(Self.settleWait)
            let now = volume.volume(of: device)?.scalars ?? [:]
            let changedSince = lowering.contains { element in
                guard let was = before[element], let then = last[element], let read = now[element] else { return false }
                return then < was - 0.001 && abs(read - then) > 0.001
            }
            if changedSince {
                let putBackByDriver = lowering.allSatisfy { element in
                    guard let was = before[element], let read = now[element] else { return false }
                    return abs(read - was) <= 0.001
                }
                if putBackByDriver { return (now, false) }
                return (last, true)
            }
            let agree = now.keys == last.keys && now.allSatisfy { element, value in abs(value - (last[element] ?? value)) <= 0.001 }
            let anyAsBefore = before.contains { element, value in
                lowering.contains(element) && now[element].map { abs($0 - value) <= 0.001 } == true
            }
            if agree, !anyAsBefore { return (now, false) }
            last = now
        }
        return (last, false)
    }

    /// How many times, and how far apart, a volume set in dB is read again (`settledScalars`).
    static let settleReads = 4
    static let settleWait: TimeInterval = 0.03

    /// Every control set back to `scalars`, then read back: whether each
    /// reads so (C-4 of 1.4.6's review). A control that can't be read again
    /// isn't known to be back (L3). Under `lock`.
    private func restore(_ scalars: [AudioObjectPropertyElement: Float], of device: AudioObjectID) -> Bool {
        volume.setScalars(scalars, of: device)
        let now = volume.volume(of: device)?.scalars ?? [:]
        return scalars.allSatisfy { element, before in now[element].map { abs($0 - before) <= 0.001 } ?? false }
    }

    /// Lowered, or tried and put back, for this pause: not tried again
    /// until the music pauses (`musicPaused`). Under `lock`.
    private func noteLoweredForThisPause() {
        lowered = true
        count += 1
    }

    /// Nothing to lower: each control at `lowestStep` or below already
    /// (`atLowestStep`), or at its range's bottom. Under `lock`.
    private func logAtLowest(_ atLowestStep: Bool) {
        logger.info(atLowestStep
            ? "[level] the output’s volume is at its lowest volume-key step: the music resumes as it was"
            : "[level] the output’s volume can’t be lowered from where it is: the music resumes as it was")
    }

    /// The lowest a lowering takes a control to: one volume-key step (of
    /// 16), never the bottom of its range (0 %, as good as silent, and never
    /// raised again: K1b-2 of 11-27).
    static let lowestStep: Float = 1 / 16

    /// How far a volume taken to decibels and back may land from where it
    /// was for the output's scale to be trusted (its steps round it).
    static let scaleTolerance: Float = 0.02

    private static func percent(_ scalar: Float) -> Int {
        Int((min(max(scalar, 0), 1) * 100).rounded())
    }

    package var lowerings: Int {
        lock.withLock { count }
    }

    package func musicPaused(since lowerings: Int) {
        lock.withLock {
            if count == lowerings { lowered = false } // not lowered while it paused
        }
    }

    /// At launch: what an older version kept to put the volume back is
    /// forgotten, the volume left as it is.
    package func forgetLeft() {
        defaults.removeObject(forKey: Self.leftKey)
    }
}
