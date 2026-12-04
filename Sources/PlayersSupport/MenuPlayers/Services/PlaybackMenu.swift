import Foundation

/// An app's playback menu, read and pressed through Accessibility: for apps
/// that can't be scripted, this is the only way to control that app, not
/// whichever app macOS considers "now playing". Calls block: `MenuPlayer`
/// makes them on a queue of its own. A protocol, so tests can stand in for it.
package protocol PlaybackMenu: Sendable {
    /// Whether AutoHush may use Accessibility; `prompt` shows macOS's request.
    func isTrusted(prompt: Bool) -> Bool
    /// The Play/Pause item of the app running as `pid`; `nil` when the menu
    /// can't be found. `isPlayPause` tells whether a title is still Play or
    /// Pause in the app's words: an item remembered from an earlier read
    /// whose title isn't is looked up again.
    func toggle(pid: pid_t, isPlayPause: (String) -> Bool) -> MenuToggle?
    /// Presses it; `false` when that wasn't possible.
    func pressToggle(pid: pid_t) -> Bool
}

extension PlaybackMenu {
    /// The Play/Pause item, whatever its title.
    package func toggle(pid: pid_t) -> MenuToggle? {
        toggle(pid: pid, isPlayPause: { _ in true })
    }
}
