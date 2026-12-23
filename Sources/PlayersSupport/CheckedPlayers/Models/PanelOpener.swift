import ApplicationServices

/// What opens the Now Playing panel, found by
/// `AccessibilityNowPlayingPanel.opener()`: a press of it opens the panel.
package enum PanelOpener {
    /// Now Playing in the menu bar: its item, and from macOS 27.3 its Live
    /// Activity. A second press closes the panel.
    case menuBar(AXUIElement)
    /// Control Center's icon (macOS 27.3 on), whose Now Playing opens the
    /// panel: for when nothing plays, which takes the Live Activity away.
    case controlCenter(AXUIElement)
}
