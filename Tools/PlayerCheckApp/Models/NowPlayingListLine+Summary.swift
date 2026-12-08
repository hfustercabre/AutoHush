import PlayerCheckKit

/// What the list says of an app's line in Now Playing.
extension NowPlayingListLine {
    var summary: String { isActive ? "Now Playing (\(state))" : "In Now Playing: \(state)" }
}
