import CoreAudio
import Foundation
import Testing
@testable import AutoHushKit
import AutoHushTestSupport

/// Each test has preferences of its own, in memory.
@Suite("SystemVolumeLeveler", .waitsTimeLimit)
final class SystemVolumeLevelerTests {
    private let defaults: UserDefaults = MemoryDefaults()

    private func leveler(_ volume: any SystemVolumeControlling) -> SystemVolumeLeveler {
        SystemVolumeLeveler(volume: volume, defaults: defaults, sleep: { _ in }) // read again with no wait
    }

    @Test("lowers each channel by as much, never below the lowest volume-key step, keeps nothing and never raises it: each pause's resume lowers again from where the volume is")
    func lowersAndLeaves() {
        let volume = MockSystemVolume([1: -12, 2: -14], lowest: -20)
        let leveler = leveler(volume)
        leveler.lower(by: -4)
        #expect(volume.decibels == [1: -16, 2: -18]) // the balance kept
        #expect(defaults.data(forKey: SystemVolumeLeveler.leftKey) == nil) // nothing kept to put back
        leveler.musicPaused(since: leveler.lowerings)
        leveler.lower(by: -4) // the next pause's resume: from where it is now
        #expect(volume.scalars == [1: 0.0625, 2: 0.0625]) // one key step, not the bottom (-20, 0 %)
        #expect(volume.sets.count == 2) // only lowered, never raised
    }

    @Test("a lowering never takes the volume to the bottom of its range (0 %, as good as silent): at most to the lowest volume-key step, and left as it is when that isn't lower; so too through its decibels (K1b-2 of 11-27)")
    func neverToTheBottom() throws {
        // The built-in speakers at one key step and a half, a video 10 dB quieter.
        let speakers = MockSystemVolume(nil, lowest: -63.5)
        speakers.scalars = [0: 0.09]
        speakers.translatesToScalar = { decibels in let x = (decibels + 63.5) / 63.5; return x * x }
        let leveler = leveler(speakers)
        leveler.lower(by: -10)
        #expect(try abs(#require(speakers.scalars?[0]) - 1 / 16) < 0.001)
        leveler.musicPaused(since: leveler.lowerings)
        leveler.lower(by: -10) // at the lowest step already
        #expect(speakers.sets.count == 1 && leveler.lowerings == 1)
        // A routing app's device, no translation, near the bottom of its dB range.
        let routing = MockSystemVolume([0: -88], lowest: -96) // 8 %
        routing.translates = false
        let byDecibels = self.leveler(routing)
        byDecibels.lower(by: -10)
        #expect(try abs(#require(routing.scalars?[0]) - 1 / 16) < 0.001)
        let below = MockSystemVolume([0: -92], lowest: -96) // 4 %, below one step
        below.translates = false
        self.leveler(below).lower(by: -10)
        #expect(below.sets.isEmpty)
        // Two channels, one below a step already: only the other is lowered.
        let balanced = MockSystemVolume([0: -92, 1: -88], lowest: -96)
        balanced.translates = false
        self.leveler(balanced).lower(by: -10)
        #expect(try abs(#require(balanced.scalars?[0]) - 1 / 24) < 0.001) // 4 %, left as it was
        #expect(try abs(#require(balanced.scalars?[1]) - 1 / 16) < 0.001)
    }

    @Test("lowered through its decibels to the bottom, a control the output won't raise back to the lowest volume-key step is put back as it was, not tried again that pause (K1b-2 of 11-27, R4 of its fixes' review, N2 of their delta's)")
    func decibelsBelowStepRaiseRefused() {
        let volume = MockSystemVolume([0: -86.4], lowest: -96) // 10 %
        volume.translates = false
        volume.decibelsSetTo = { _ in 0 } // -6 dB took it to the bottom
        volume.refusesScalarSet = { $0.values.contains { abs($0 - SystemVolumeLeveler.lowestStep) < 0.001 } }
        let leveler = leveler(volume)
        leveler.lower(by: -6)
        #expect(volume.decibels == [0: -86.4]) // put back
        let sets = volume.sets.count
        leveler.lower(by: -6) // a resume tried again for the same quiet: not tried again this pause (N2 of the 11-27 fixes' delta review)
        #expect(volume.sets.count == sets)
    }

    @Test("lowered through its decibels, a control whose volume no longer reads after the set isn't counted as lowered: every one is put back, and not tried again that pause (C-4a of 1.4.6's review, K1b-4 of 11-27)")
    func decibelsUnreadAfterSetPutBack() {
        let volume = MockSystemVolume([1: -40, 2: -40], lowest: -96)
        volume.translates = false
        volume.decibelsSetTo = { _ in 0.52 } // about 6 dB lower (58 % → 52 %); channel 2 then unknown
        volume.unreadAfterDecibelSet = [2]
        let leveler = leveler(volume)
        leveler.lower(by: -6)
        #expect(volume.sets.count == 2 && volume.sets.last == [1: -40, 2: -40]) // put back
        leveler.lower(by: -6) // a resume tried again for the same quiet
        #expect(volume.sets.count == 2)
    }

    @Test("once per pause: a try again, or another monitoring resuming for the same quiet however much later (a slow player), lowers nothing more until the music pauses again")
    func oncePerPause() {
        let volume = MockSystemVolume([0: -10])
        let leveler = leveler(volume)
        leveler.lower(by: -6) // the chosen player's resume
        leveler.lower(by: -6) // the held player's, seconds later, for the same quiet
        leveler.lower(by: -6) // a try again
        #expect(volume.decibels == [0: -16] && volume.sets.count == 1)
        leveler.musicPaused(since: leveler.lowerings) // another app plays: a pause, by either monitoring
        leveler.lower(by: -6) // a later quiet's
        #expect(volume.decibels == [0: -22])
    }

    @Test("a pause that began before another monitoring lowered it, and ends after, was for that same quiet: the next resume lowers nothing more")
    func slowPauseKeepsItLowered() {
        let volume = MockSystemVolume([0: -10])
        let leveler = leveler(volume)
        let began = leveler.lowerings // the chosen player's pause begins, its press slow
        leveler.lower(by: -6) // the apps stopped meanwhile: the held player resumes
        leveler.musicPaused(since: began) // the slow pause ends
        leveler.lower(by: -6) // and resumes at once, for the same quiet
        #expect(volume.decibels == [0: -16] && volume.sets.count == 1)
    }

    @Test("an output with no volume control is left alone, and so is a lowering by nothing; neither counts as lowered")
    func noControl() {
        let volume = MockSystemVolume(nil)
        leveler(volume).lower(by: -8)
        #expect(volume.sets.isEmpty)
        let controlled = MockSystemVolume([0: -10])
        let level = leveler(controlled)
        level.lower(by: 0)
        #expect(controlled.sets.isEmpty)
        level.lower(by: -3) // still this pause's to lower
        #expect(controlled.decibels == [0: -13])
    }

    @Test("an output whose own scale would put the volume up (it reports its level wrongly) is never raised: left as it is, not counted as lowered (the user, 2026-11-23)")
    func neverRaises() {
        let volume = MockSystemVolume([0: -25.6], lowest: -40) // 36 %
        volume.translatesToScalar = { _ in 0.78 } // as 0 dB lowered 8.7 dB came out
        let leveler = leveler(volume)
        leveler.lower(by: -8.7)
        #expect(volume.sets.isEmpty)
        #expect(volume.decibels == [0: -25.6])
        #expect(leveler.lowerings == 0)
    }

    @Test("lowered on the output's own scale: 36 % (-25.6 dB of -40) lowered 8.7 dB is about 14 %, never more than it was")
    func lowersOnItsOwnScale() {
        let volume = MockSystemVolume([1: -25.6, 2: -25.6], lowest: -40)
        leveler(volume).lower(by: -8.7)
        #expect(volume.decibels == [1: -34.3, 2: -34.3])
        #expect(volume.sets.count == 1)
    }

    @Test("lowered on the output's dB-to-volume translation, found again there: a MacBook Pro's speakers (a curve; their volume-to-dB line disagrees) at 60 % lowered 3.3 dB land at about 52 %, not 30 % (C-1 of 1.4.5's review)")
    func lowersOnItsVolumeCurve() throws {
        let volume = MockSystemVolume(nil, lowest: -63.5)
        volume.scalars = [0: 0.6]
        volume.translatesToScalar = { decibels in let x = (decibels + 63.5) / 63.5; return x * x } // as measured, 2026-11-23
        leveler(volume).lower(by: -3.3)
        let after = try #require(volume.scalars?[0])
        #expect(abs(after - 0.522) < 0.005)
    }

    @Test("a scale on which the volume isn't found again (it doesn't hold) lowers nothing, so a wrong scale can't take it further down either")
    func untrustedScaleLowersNothing() {
        let volume = MockSystemVolume([0: -20], lowest: -40) // 50 %
        volume.translatesToScalar = { _ in 0.2 } // every level is 20 %
        let leveler = leveler(volume)
        leveler.lower(by: -6)
        #expect(volume.sets.isEmpty && leveler.lowerings == 0)
    }

    @Test("a volume that's no number between 0 and 1 (a broken driver's) is left out, with no crash; the other channel is lowered (X-1 of 1.4.5's review)")
    func brokenValueLeftOut() throws {
        let volume = MockSystemVolume(nil, lowest: -40)
        volume.scalars = [1: .nan, 2: 0.5]
        leveler(volume).lower(by: -4)
        #expect(volume.sets.count == 1 && volume.sets[0].keys.sorted() == [2])
        #expect(try abs(#require(volume.scalars?[2]) - 0.4) < 0.001)
    }

    @Test("a volume that reads as no number between 0 and 1 on every channel (a broken driver's) lowers nothing and isn't counted, so the next resume lowers it once it reads again; translated or not (T-7 of the 2026-12-02 check)")
    func everyValueBrokenLowersNothing() {
        for translates in [true, false] {
            let volume = MockSystemVolume(nil, lowest: -40)
            volume.translates = translates
            volume.scalars = [1: .nan, 2: .infinity, 3: 1.5, 4: -0.1]
            let leveler = leveler(volume)
            leveler.lower(by: -4)
            #expect(volume.sets.isEmpty && leveler.lowerings == 0)
            volume.scalars = [1: 0.5]
            leveler.lower(by: -4)
            #expect(volume.sets.count == 1 && leveler.lowerings == 1)
        }
    }

    @Test("a volume at the bottom of a curve that doesn't reach 0 (its lowest level is 1 %) isn't raised to it: nothing set, not counted (R2 of 1.4.5's fixes' review)")
    func bottomNeverRaised() {
        let volume = MockSystemVolume(nil, lowest: -40)
        volume.scalars = [0: 0]
        volume.translatesToScalar = { max(0.01, 1 + $0 / 40) }
        let leveler = leveler(volume)
        leveler.lower(by: -6)
        #expect(volume.sets.isEmpty && leveler.lowerings == 0)
    }

    @Test("an output with gain above 0 dB, at 100 %, is found at its top and lowered from there (R3 of 1.4.5's fixes' review)")
    func gainAboveZero() throws {
        let volume = MockSystemVolume(nil, lowest: -48, highest: 12)
        volume.scalars = [0: 1]
        volume.translatesToScalar = { ($0 + 48) / 60 }
        leveler(volume).lower(by: -6)
        #expect(try abs(#require(volume.scalars?[0]) - 0.9) < 0.001)
    }

    @Test("an output with no translation but a dB reading (a routing app's virtual device) is lowered through its decibels, checked on its volume after")
    func lowersByDecibelsWithoutTranslation() {
        let volume = MockSystemVolume([0: -40], lowest: -96) // 58 %
        volume.translates = false
        let leveler = leveler(volume)
        leveler.lower(by: -6)
        #expect(volume.decibels == [0: -46] && leveler.lowerings == 1)
    }

    @Test("lowered through a dB reading that turns out wrong (its volume went up), the volume is put back, and not tried again for that pause: never raised (C-2 of 1.4.6's review)")
    func decibelsThatRaiseArePutBack() {
        let volume = MockSystemVolume([0: -25.6], lowest: -40) // 36 %
        volume.translates = false
        volume.decibelsSetTo = { _ in 0.78 } // as the Sony's 0 dB reading did
        let leveler = leveler(volume)
        leveler.lower(by: -8.7)
        #expect(volume.decibels == [0: -25.6])
        let sets = volume.sets.count
        leveler.lower(by: -8.7) // a resume tried again, or another monitoring's for the same quiet
        #expect(volume.sets.count == sets && volume.decibels == [0: -25.6])
    }

    @Test("a dB reading outside the output's own range isn't one, above or below it: nothing set (C-3 of 1.4.6's review)",
          arguments: [Float(12), -120])
    func decibelsOutsideRange(reading: Float) {
        let volume = MockSystemVolume([0: -40], lowest: -96)
        volume.translates = false
        volume.decibelsReadAs = { _ in reading }
        let leveler = leveler(volume)
        leveler.lower(by: -6)
        #expect(volume.sets.isEmpty && leveler.lowerings == 0)
    }

    @Test("a try put back for going up isn't made again that pause, and is at the next (L4 of 1.4.6's fixes' review)")
    func putBackTryAgainAtNextPause() {
        let volume = MockSystemVolume([0: -25.6], lowest: -40)
        volume.translates = false
        volume.decibelsSetTo = { _ in 0.78 }
        let leveler = leveler(volume)
        leveler.lower(by: -8.7)
        #expect(leveler.lowerings == 1)
        let sets = volume.sets.count
        leveler.musicPaused(since: leveler.lowerings) // the next pause
        volume.decibelsSetTo = nil // read right now
        leveler.lower(by: -8.7)
        #expect(volume.sets.count > sets && volume.decibels == [0: -34.3])
    }

    @Test("an output with gain above 0 dB and no translation is lowered through its dB reading, its range's top counted in the bound")
    func decibelsWithGain() {
        let volume = MockSystemVolume([0: -40], lowest: -96, highest: 12)
        volume.translates = false
        leveler(volume).lower(by: -6)
        #expect(volume.decibels == [0: -46])
    }

    @Test("lowered through its decibels, a volume that didn't go down, or went further down than its range allows (a reading too low), is put back and not tried again that pause (F2 of the 2026-12-02 check for one unchanged); one refused may be")
    func decibelsReadBackChecks() {
        // Unchanged; 5 % for -6 dB (past both bounds: twice 6 dB straight
        // across 96, and 6 dB on an amplitude curve); refused.
        for (setTo, refused, tries) in [(Float(1) - 40 / 96, false, 1), (Float(0.05), false, 1), (Float(0.4), true, 0)] {
            let volume = MockSystemVolume([0: -40], lowest: -96) // 58 %
            volume.translates = false
            volume.decibelsSetTo = { _ in setTo }
            volume.takesDecibelSets = !refused
            let leveler = leveler(volume)
            leveler.lower(by: -6)
            #expect(volume.decibels == [0: -40] && leveler.lowerings == tries)
        }
    }

    /// A routing app's virtual device on an amplitude curve, as eqMac's
    /// measured (2026-12-03): its volume is 10^(dB/20), -6 dB halves it, and
    /// no translation; at `scalar`, its dB reading from it. `divisor` 40 and
    /// `lowest` -64: the gentler curve of Rogue Amoeba's Loopback.
    private func amplitudeCurveDevice(at scalar: Float, divisor: Float = 20, lowest: Float = -96) -> MockSystemVolume {
        let volume = MockSystemVolume([0: 0], lowest: lowest)
        volume.translates = false
        volume.scalars = [0: scalar]
        volume.decibelsReadAs = { divisor * log10($0) }
        volume.decibelsSetTo = { pow(10, $0 / divisor) }
        return volume
    }

    @Test("a routing app's device on an amplitude curve (eqMac's: -6 dB halves it) is lowered through its decibels from 50 %, 94.7 % (within 0.5 dB of its top) and 100 %, not put back as gone too far: a drop to its amplitude curve is accepted (measured 2026-12-03)",
          arguments: [Float(0.5), 0.947, 1])
    func decibelsOnAmplitudeCurve(from start: Float) throws {
        let volume = amplitudeCurveDevice(at: start)
        let leveler = leveler(volume)
        leveler.lower(by: -6)
        let after = try #require(volume.scalars?[0])
        #expect(abs(after - start * pow(10, -6 / 20)) < 0.001) // about half
        #expect(leveler.lowerings == 1)
    }

    @Test("a routing app's device on a gentler curve (Rogue Amoeba's Loopback: about 10^(dB/40) over 64 dB) is lowered through its decibels from 100 %: past the straight bound, within the amplitude one (measured 2026-12-03: put back until then)")
    func decibelsOnGentlerCurve() throws {
        let volume = amplitudeCurveDevice(at: 1, divisor: 40, lowest: -64)
        let leveler = leveler(volume)
        leveler.lower(by: -6)
        let after = try #require(volume.scalars?[0])
        #expect(abs(after - pow(10, -6 / 40)) < 0.001) // 70.8 %: under the straight bound's 79 %
        #expect(leveler.lowerings == 1)
    }

    @Test("a dB reading within 0.5 dB of its top counts from 94 % up only: at 93 % it isn't one, nothing set")
    func decibelsNearTopBelowNinetyFour() {
        let volume = amplitudeCurveDevice(at: 0.93)
        volume.decibelsReadAs = { _ in -0.3 }
        leveler(volume).lower(by: -6)
        #expect(volume.sets.isEmpty)
    }

    @Test("a dB reading within 0.5 dB of its top counts from 94 % on: at 94 % it's one, lowered through its decibels by 6 dB from that reading")
    func decibelsNearTopAtNinetyFour() throws {
        let volume = amplitudeCurveDevice(at: 0.94)
        volume.decibelsReadAs = { $0 >= 0.94 ? -0.3 : 20 * log10($0) } // read high near its top only
        let leveler = leveler(volume)
        leveler.lower(by: -6)
        let after = try #require(volume.scalars?[0])
        #expect(abs(after - pow(10, -6.3 / 20)) < 0.001)
        #expect(leveler.lowerings == 1)
    }

    @Test("a drop below the amplitude curve (and its tolerance) is still too far: put back, not tried again that pause")
    func decibelsBelowAmplitudeCurvePutBack() {
        let volume = amplitudeCurveDevice(at: 0.5) // -6 dB on its curve: 25.1 %, 23.1 % with the tolerance
        volume.decibelsSetTo = { _ in 0.22 }
        let leveler = leveler(volume)
        leveler.lower(by: -6)
        #expect(volume.scalars == [0: 0.5])
        #expect(leveler.lowerings == 1)
        let sets = volume.sets.count
        leveler.lower(by: -6) // another resume for the same quiet
        #expect(volume.sets.count == sets)
    }

    @Test("a drop just under the amplitude curve, within its tolerance, is kept")
    func decibelsWithinAmplitudeToleranceKept() {
        let volume = amplitudeCurveDevice(at: 0.5) // the bound: 23.1 %
        volume.decibelsSetTo = { _ in 0.24 }
        let leveler = leveler(volume)
        leveler.lower(by: -6)
        #expect(volume.scalars == [0: 0.24])
        #expect(leveler.lowerings == 1)
    }

    @Test("a dB set the driver applies late lowers the volume once per pause at most: read again until it holds, two reads still as before not taken for it while reads are left, and a try it didn't take isn't made again (F2 of the 2026-12-02 check, R1 of its fixes' review)",
          arguments: [1, 2, 3])
    func decibelsSetLandingLate(reads: Int) {
        let volume = MockSystemVolume([0: -40], lowest: -96) // 58 %
        volume.translates = false
        volume.decibelSetLandsAfterReads = reads
        let leveler = leveler(volume)
        leveler.lower(by: -6)
        leveler.lower(by: -6) // another monitoring's resume for the same quiet
        #expect((volume.decibels?[0] ?? -96) >= -46.01 && leveler.lowerings == 1)
        #expect(volume.decibels == [0: -46]) // landed while read again (within `settleReads`): lowered
    }

    @Test("a dB reading too high but in its range, its set applied late, never leaves the volume raised (F2 of the 2026-12-02 check; landing on the 3rd read: R1 of its fixes' review)",
          arguments: [1, 2, 3])
    func decibelsTooHighLandingLate(reads: Int) {
        let volume = MockSystemVolume([0: -40], lowest: -96) // 58 %
        volume.translates = false
        volume.decibelsReadAs = { _ in -10 } // -16 dB is 83 %
        volume.decibelSetLandsAfterReads = reads
        let leveler = leveler(volume)
        leveler.lower(by: -6)
        leveler.lower(by: -6)
        #expect(volume.decibels == [0: -40])
    }

    @Test("a dB reading at its range's top while the volume is well below it (0 dB at 30 %, as the Sony's read) isn't one: nothing set; at the top it is (C-3 of 1.4.6's review, its second clause)")
    func decibelsAtTopWhileLow() {
        let volume = MockSystemVolume([0: -67.2], lowest: -96) // 30 %
        volume.translates = false
        volume.decibelsReadAs = { _ in 0 }
        leveler(volume).lower(by: -6)
        #expect(volume.sets.isEmpty)
        let full = MockSystemVolume([0: 0], lowest: -96) // 100 %, 0 dB (as BlackHole reads)
        full.translates = false
        leveler(full).lower(by: -6)
        #expect(full.decibels == [0: -6])
    }

    @Test("lowered through its decibels to the bottom, a step back up to the lowest volume-key step one channel refuses puts every channel back, not tried again that pause (D3 of the 2026-12-02 check)")
    func decibelsBelowStepRaisePartlyRefused() {
        let volume = MockSystemVolume([1: -86.4, 2: -86.4], lowest: -96) // 10 %
        volume.translates = false
        volume.decibelsSetTo = { _ in 0 } // -6 dB took both to the bottom
        volume.refusesScalar = { element, value in element == 2 && abs(value - SystemVolumeLeveler.lowestStep) < 0.001 }
        let leveler = leveler(volume)
        leveler.lower(by: -6)
        #expect(volume.decibels == [1: -86.4, 2: -86.4]) // put back
        let sets = volume.sets.count
        leveler.lower(by: -6)
        #expect(volume.sets.count == sets)
    }

    @Test("a dB set whose channels land more than a read apart is read again until every channel set has moved: lowered to the bottom, each is raised back to the lowest volume-key step (N1 of the 2026-12-02 fixes' review)")
    func decibelsChannelsLandingApart() throws {
        let volume = MockSystemVolume([1: -86.4, 2: -86.4], lowest: -96) // 10 %
        volume.translates = false
        volume.decibelsSetTo = { _ in 0 } // -6 dB takes both to the bottom
        volume.decibelSetChannelsLandAfterReads = [2: 2] // the second lands 2 reads later
        leveler(volume).lower(by: -6)
        let scalars = try #require(volume.scalars)
        #expect(scalars.values.allSatisfy { abs($0 - SystemVolumeLeveler.lowestStep) < 0.001 })
    }

    /// A leveler whose first wait between reads presses a volume key: one
    /// step (1/16) up or down.
    private func leveler(_ volume: MockSystemVolume, keyDuringReadBack step: Float) -> SystemVolumeLeveler {
        let pressed = Locked(false)
        return SystemVolumeLeveler(volume: volume, defaults: defaults, sleep: { _ in
            guard !pressed.value else { return }
            pressed.value = true
            volume.scalars = volume.scalars?.mapValues { min(1, max(0, $0 + step)) }
        })
    }

    @Test("lowered through its decibels, a volume key pressed while the volume is read again is the user's, up or down: left where they set it, not put back to before the lowering, and the lowering counted (C-5 of 1.4.9's review; down too, the user's choice)")
    func decibelsKeyDuringReadBack() throws {
        // Up: 58 % lowered 4 dB to 54 %, the key takes it to 60 %. Down: lowered
        // 2 dB to 56 %, the key takes it to 50 %, past what 2 dB may lower.
        let keys: [(by: Float, step: Float)] = [(-4, 1 / 16), (-2, -1 / 16)]
        for (by, step) in keys {
            let volume = MockSystemVolume([0: -40], lowest: -96)
            volume.translates = false
            let leveler = leveler(volume, keyDuringReadBack: step)
            leveler.lower(by: by)
            #expect(try abs(#require(volume.scalars?[0]) - (1 - (40 - by) / 96 + step)) < 0.001)
            #expect(volume.sets.count == 1 && leveler.lowerings == 1) // the dB set only: nothing put back
            leveler.lower(by: by) // another resume for the same quiet
            #expect(volume.sets.count == 1)
        }
    }

    @Test("lowered through its decibels, a set that went up or too far is put back even when a volume key moves it while it's read again: the set judged on its own read (C-5 of 1.4.9's review keeps C-2 and F1 of 1.4.6's)")
    func decibelsKeyAfterWrongSetStillPutBack() {
        // Went up (36 % → 78 %, as the Sony's 0 dB reading did); went too far (58 % → 5 % for -6 dB).
        let sets: [(decibels: Float, lowest: Float, setTo: Float, by: Float)] = [(-25.6, -40, 0.78, -8.7), (-40, -96, 0.05, -6)]
        for (decibels, lowest, setTo, by) in sets {
            for step: Float in [1 / 16, -1 / 16] {
                let volume = MockSystemVolume([0: decibels], lowest: lowest)
                volume.translates = false
                volume.decibelsSetTo = { _ in setTo }
                let leveler = leveler(volume, keyDuringReadBack: step)
                leveler.lower(by: by)
                #expect(volume.decibels == [0: decibels]) // put back
                #expect(leveler.lowerings == 1)
            }
        }
    }

    @Test("lowered through its decibels, a set its driver puts back by itself while it's read again (every channel back exactly as it was, as eqMac's did, measured 2026-12-03) is one that didn't go down, not a key's change: put back, counted, not tried again that pause")
    func decibelsSetPutBackByDriver() {
        let volume = MockSystemVolume([1: -40, 2: -40], lowest: -96) // 58 %
        volume.translates = false
        let start = volume.scalars
        let putBack = Locked(false)
        // The first wait between reads finds it back where it was.
        let leveler = SystemVolumeLeveler(volume: volume, defaults: defaults, sleep: { _ in
            guard !putBack.value else { return }
            putBack.value = true
            volume.scalars = start
        })
        leveler.lower(by: -4)
        #expect(volume.decibels == [1: -40, 2: -40] && leveler.lowerings == 1)
        // The dB set, then the put-back (to where it is): a key's change gets none.
        #expect(volume.sets.count == 2 && volume.sets.last == [1: -40, 2: -40])
        leveler.lower(by: -4) // another resume for the same quiet
        #expect(volume.sets.count == 2)
    }

    @Test("an output with neither a translation nor a dB reading is left alone")
    func noTranslationNoDecibels() {
        let volume = MockSystemVolume([0: -10], lowest: -64)
        volume.translates = false
        volume.readsDecibels = false
        let leveler = leveler(volume)
        leveler.lower(by: -6)
        #expect(volume.sets.isEmpty && leveler.lowerings == 0)
    }

    @Test("a lowering the output refuses isn't counted: the next resume of the pause may lower it (C-5 of 1.4.5's review)")
    func refusedNotCounted() {
        let volume = MockSystemVolume([0: -10])
        volume.takesSets = false
        let leveler = leveler(volume)
        leveler.lower(by: -6)
        #expect(leveler.lowerings == 0)
        volume.takesSets = true
        leveler.lower(by: -6)
        #expect(volume.decibels == [0: -16] && leveler.lowerings == 1)
    }

    @Test("at launch, what an older version kept to put the volume back is forgotten, and the volume left as it is")
    func forgetsOlderRecord() {
        let volume = MockSystemVolume([0: -16])
        defaults.set(Data("{}".utf8), forKey: SystemVolumeLeveler.leftKey)
        leveler(volume).forgetLeft()
        #expect(defaults.data(forKey: SystemVolumeLeveler.leftKey) == nil)
        #expect(volume.sets.isEmpty)
    }
}
