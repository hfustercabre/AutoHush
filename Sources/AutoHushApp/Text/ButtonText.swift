import Foundation

/// The buttons several windows say the same way: Done, Cancel and Continue
/// (the welcome, Add a Web App and Add an App windows, the alerts), Back,
/// Allow… beside a permission not allowed, Open <app>, Help (the menu bar's
/// menu and Settings → About's link), Restore Defaults (under Settings'
/// cards, and the Edit menu's Undo and Redo of it), Remove, Later and Try
/// Again.
enum ButtonText {
    static var done: String {
        String(localized: "Done", comment: "Button that closes the welcome window once the permissions are allowed, and the sheet listing the player's controls (Details…)")
    }
    static var cancel: String {
        String(localized: "Cancel", comment: "Button that closes the window without going on: the Add a Web App and Add an App windows (stopping what they do), the window listing the apps to check, the window shown before a check, and the alerts that ask to reopen the media player or to remove an app added with Add an App")
    }

    static var `continue`: String {
        String(localized: "Continue", comment: "Button in the welcome window and the Add a Web App and Add an App windows: goes on with what's chosen or typed")
    }

    /// Goes back: the welcome window's button, Settings' toolbar arrow and
    /// the View menu's item.
    static var back: String {
        String(localized: "Back", comment: "Welcome window: button that goes back to the list of media players. Also Settings: the toolbar's arrow and the View menu's item (⌘[) that show the page shown before; macOS's own word")
    }

    static var allow: String {
        String(localized: "Allow…", comment: "Welcome window, Add an App window, the menu's card (under “Needs Automation access” and the like) and Settings → Diagnostics (beside a permission not allowed): button that asks for a permission (macOS's prompt, or System Settings)")
    }

    /// Opens an app: the media player (so macOS can ask for Automation), or
    /// the app being checked once it quit.
    static func open(_ app: String) -> String {
        String(localized: "Open \(app)", comment: "Button that opens an app: the media player, so macOS can ask for Automation (Settings, the welcome window), or, in the Add an App window, the app being checked after it quit; %@ is the app")
    }

    /// AutoHush's help, the README's Tips and troubleshooting on GitHub: the
    /// menu bar's Help menu and Settings → About's link (T7b, 2026-11-02).
    static var help: String {
        String(localized: "Help", comment: "The menu bar's Help menu, and the link in Settings → About that opens AutoHush's help (the README's Tips and troubleshooting) on GitHub; macOS's own word")
    }

    /// Under each Settings card with settings, and its step in the Edit
    /// menu: "Undo Restore Defaults", "Redo Restore Defaults" (U10a).
    static var restoreDefaults: String {
        String(localized: "Restore Defaults", comment: "Settings: the button under each card with settings (Behavior's, Fine-Tuning's, General's Startup and Menu Bar, About's Updates) that sets that card's settings back to their defaults. Also what the Edit menu's Undo and Redo name after it (macOS adds “Undo” or “Redo” before it)")
    }

    /// The alert's default button before an added app is removed, and
    /// Settings → Sound Sources' that removes the apps selected (and its
    /// confirmation's, and the Edit menu's Undo and Redo of it).
    static var remove: String {
        String(localized: "Remove", comment: "A button that removes: under Settings → Sound Sources' list (the selected apps), in its confirmation for removing apps turned off, and in the alert before an app added with Add an App is removed. Also what the Edit menu's Undo and Redo name after apps were removed from Sound Sources (macOS adds “Undo” or “Redo” before it)")
    }

    /// The button that closes something for now, nothing lost (the style
    /// guide's Later): the update alerts, the learning and Add a Web App
    /// windows once the web app is made, and Add an App's window once its
    /// check is done (the check is kept).
    static var later: String {
        String(localized: "Later", comment: "Button that closes it for now: an update alert, a window that learns a web app's controls (the learning window, the Add a Web App window), or the Add an App window once its check is done (the check is kept)")
    }

    /// The button that tries again, in macOS's own word wherever one does
    /// (E10, the full check, 2026-10-19; the card's said "Retry"). Add an App's
    /// Check Again keeps its own: it says what it runs again.
    static var tryAgain: String {
        String(localized: "Try Again",
               comment: "Button that tries again: on the menu's card after a problem (starting again), or under “Couldn’t resume” (resuming again; also on Settings → General's player card and in the alert that says why); in the alert that says why a supported media player couldn't be paused (pausing again) or controlled (starting again); under the step “Let AutoHush pause it” once AutoHush couldn't pause the web app itself; under Add an App's “Play something in %@” once the app didn't play in time")
    }
}
