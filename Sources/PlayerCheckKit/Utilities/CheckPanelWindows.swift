import AutoHushKit
import CoreGraphics
import Foundation

/// The windows of the check's panel among those on screen, which the input
/// block lets clicks through (its Stop): those of the app running the check
/// at the panel's levels only, just above floating windows, or two above
/// pop-up menus while the screen is dimmed (AutoHush's and the Player Check
/// app's, both `CheckPanelController`), and never one covering a whole
/// display (the shade). The app's menu bar icon (at the status level), its
/// menu (pop-up menus') and its own floating windows (Learning's, Add a Web
/// App's, in their corner: K4b-5 of 11-27) stay blocked.
package enum CheckPanelWindows {
    /// The panel's level while the screen isn't dimmed: a level of its own,
    /// just above floating windows, under menus and the Dock.
    package static let floatingPanelLevel = Int(CGWindowLevelForKey(.floatingWindow)) + 1
    /// The shade's level: above the menu bar, the Dock and Control Center's
    /// panels (the Now Playing panel a check opens), so it dims them all.
    package static let shadeLevel = Int(CGWindowLevelForKey(.popUpMenuWindow)) + 1
    /// The panel's level while the screen is dimmed: above the shade.
    package static let dimmedLevel = Int(CGWindowLevelForKey(.popUpMenuWindow)) + 2
    static let levels: Set<Int> = [floatingPanelLevel, dimmedLevel]

    /// The frames of the panel's windows in `windows` (as
    /// `CGWindowListCopyWindowInfo` lists them), `parent`'s, among `screens`.
    package static func frames(in windows: [[String: Any]], ownedBy parent: pid_t, screens: [CGRect]) -> [CGRect] {
        windows.map(ListedWindow.init).compactMap { window -> CGRect? in
            guard window.owner == parent, levels.contains(window.layer), let frame = window.frame,
                  !screens.contains(where: { $0.size == frame.size }) else { return nil }
            return frame
        }
    }
}
