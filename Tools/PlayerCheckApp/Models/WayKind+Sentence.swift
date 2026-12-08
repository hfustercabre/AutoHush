import CheckedPlayers

extension CheckResult.WayKind {
    /// The way as a sentence names it: "by \(inSentence)".
    var inSentence: String {
        switch self {
        case .script: "AppleScript"
        case .menu: "its playback menu"
        case .page: "its page's button"
        case .panel: "its row in the Now Playing panel"
        }
    }
}
