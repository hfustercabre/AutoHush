import Foundation

// PlaybackArbiter: where its pause of the player stands.
extension PlaybackArbiter {
    /// Where AutoHush's pause of the player stands: the pause being taken
    /// (`startPause`), the pause held, and whether the player was left to
    /// the user after one. Changed only through its methods, so each step
    /// resets what it must, as `MuteState` does for the mute.
    struct PauseState: Sendable {
        // The pause being taken.

        /// The leveler's `lowerings` as the pause under way began: a lowering
        /// since, by another monitoring, was for the quiet this pause ends in.
        private(set) var began = 0
        /// The Mac went to sleep while a pause was under way (`pauseTask`):
        /// what it comes to is forgotten, even once the Mac is awake again
        /// (`holdPause`).
        private(set) var slept = false
        /// The output went away while a pause was fading out: once it's
        /// held, it's forgotten (`handleOutputDisconnected`).
        private(set) var outputGone = false

        // The pause held.

        /// AutoHush holds the player's pause (or its mute in place of one).
        /// Held, it's never the user's (`leftToUser`), however it was taken:
        /// a mute after a wake left their earlier start standing, so the
        /// player starting again by itself played on over the apps.
        private(set) var held = false
        /// Which pause is held: changed as one begins (`hold` with none
        /// held), so a step that waited tells the same pause from a newer one
        /// (`keepPaused`; C2-REF-2).
        private(set) var generation = 0
        /// The pause held is a mute of the player's own
        /// (`muteIfPlayingAnyway`), lifted by `shutdown`.
        private(set) var heldByMute = false
        /// When AutoHush's pause, or its mute in place of one, took
        /// (`handleRestart`), a pause pressed as it was taken back included
        /// (`takeOverPause`); `nil` for a pause it didn't press: taken over
        /// as it was found, a starting app's, or a mute of the player's own
        /// (`forgetEarlier`), which `handleRestart` leaves to it before
        /// asking.
        private(set) var pausedAt: Date?
        /// What the player's sound said when last asked during AutoHush's
        /// pause (`watchRestart`): `nil` until then, or with nothing measured.
        private(set) var hearing: PlayerHearing?
        /// A call came during our pause (or the fade-out before it): with
        /// `AppConfiguration.staysPausedAfterCalls`, the music isn't
        /// resumed. Told on each change (`pauseHold`), so a pause taken back
        /// or handed over at a quit carries it (`takeOverPause`; C-1 of
        /// 1.4.7's review).
        private(set) var call = false

        // After it.

        /// The user played the player while other apps play (or AutoHush let
        /// them have it): left alone until another app starts, none plays,
        /// or AutoHush holds its pause again (`held`).
        private(set) var leftToUser = false

        /// A pause begins (`pauseMusicIfNeeded`), the leveler having lowered
        /// the volume `lowerings` times so far.
        mutating func begin(lowerings: Int) {
            began = lowerings
        }

        /// The Mac went to sleep while the pause was under way.
        mutating func noteSlept() {
            slept = true
        }

        /// The output went away while the pause was fading out.
        mutating func noteOutputGone() {
            outputGone = true
        }

        /// The output gone is no longer the pause's: handled, or the fade-out
        /// came back up.
        mutating func forgetOutputGone() {
            outputGone = false
        }

        /// The pause under way is over (`startPause`'s task): what it noted
        /// goes, and a call during a fade-out that came to no pause (called
        /// off, failed, the player still learning) is forgotten.
        mutating func endAttempt() {
            slept = false
            if !held { call = false }
            outputGone = false
        }

        /// AutoHush's pause took, pressed at `date`: timed from then, with
        /// nothing heard yet, never the user's.
        mutating func notePressed(at date: Date) {
            pausedAt = date
            hearing = nil
            leftToUser = false
        }

        /// A pause held that AutoHush didn't press (taken over, or the
        /// player's own mute) is judged as with no pause before: by no time
        /// it took, nor by what an earlier pause's sound said
        /// (`handleRestart`, the resume). A pause of AutoHush's held already
        /// keeps its own.
        mutating func forgetEarlier() {
            guard !held else { return }
            pausedAt = nil
            hearing = nil
        }

        /// AutoHush holds the pause now: never the user's. `byMute`: whether
        /// it's a mute of the player's own (unchanged when `nil`); `call`: a
        /// call came in it; `date`: when it took, if AutoHush took it then.
        mutating func hold(byMute: Bool? = nil, call: Bool = false, at date: Date? = nil) {
            if !held { generation += 1 }
            held = true
            leftToUser = false
            if let byMute { heldByMute = byMute }
            if call { self.call = true }
            if let date { pausedAt = date }
        }

        /// The pause held turned out to be a mute of the player's own
        /// (`muteIfPlayingAnyway`).
        mutating func noteHeldByMute() {
            heldByMute = true
        }

        /// The player's own mute holding the pause was lifted, or handed on.
        mutating func forgetHeldMute() {
            heldByMute = false
        }

        /// What the player's sound said during the pause.
        mutating func noteHearing(_ hearing: PlayerHearing) {
            self.hearing = hearing
        }

        /// Muted in place of the pause, found silent at `date`: paused from
        /// then on, silent (`MuteState.keepInPause`).
        mutating func keepInPause(at date: Date) {
            pausedAt = date
            hearing = .silent
        }

        /// A call among the apps playing during the pause.
        mutating func noteCall() {
            call = true
        }

        /// The call no longer counts: the pause is kept for another reason
        /// (the output went away).
        mutating func forgetCall() {
            call = false
        }

        /// AutoHush's pause is over, as it's published: so is what it held
        /// (a call in it, the player's own mute).
        mutating func notePauseOver() {
            call = false
            heldByMute = false
        }

        /// AutoHush holds the pause no more; `leftToUser`: the player is the
        /// user's from then on.
        mutating func end(leftToUser: Bool = false) {
            held = false
            if leftToUser { self.leftToUser = true }
        }

        /// The player is the user's while other apps play, with no pause
        /// held (they started it themselves).
        mutating func leaveToUser() {
            leftToUser = true
        }

        /// A new app, or none playing: the player is no longer left to the
        /// user, and is paused for the next app as any.
        mutating func takeBackFromUser() {
            leftToUser = false
        }
    }
}
