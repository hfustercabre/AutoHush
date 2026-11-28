import AppKit
import SwiftUI

/// The "Add an App" window (W2). Closing it (Cancel, or its close button)
/// stops a check under way; a finished check stays kept (`KeptCheck`).
@MainActor
final class AddAppWindowController: HostedWindowController, NSWindowDelegate {
    private let model: AddAppModel

    init(model: AddAppModel) {
        self.model = model
        // The arrow keys' highlight, as in Settings.
        let keys = WindowKeys()
        let close = LaterAction(), floats = LaterHandler<Bool>(), changeApp = LaterAction()
        let hosting = Self.sizedToFit(AddAppView(model: model, close: close.call, changeApp: changeApp.call,
                                                 floats: floats.call).windowKeys(keys))
        super.init(content: hosting,
                   title: String(localized: "Add an App", table: "AddApp", comment: "Title of the window that checks how AutoHush can pause and play an app, then adds it, in its title bar"),
                   keys: keys)
        window?.delegate = self
        // While it waits for the app to play, it stays above the app the user
        // goes into, so its steps go on in view; once it plays, it stays in
        // front for the next step (the workflow audit, 2026-10-22).
        close.action = { [weak self] in self?.close() }
        changeApp.action = { [weak self] in self?.changeApp() }
        floats.action = { [weak self] on in
            self?.window?.level = on ? .floating : .normal
            if !on { self?.bringForward() }
        }
    }

    /// Whether AutoHush is the active app, read at each Change… (tests set it).
    var appIsActive: @MainActor () -> Bool = { NSApp.isActive }

    /// Change…: once the check has run, it asks first, in a sheet on this
    /// window, as Choose an App's panel opens on its own, not on whichever
    /// window is key (K3a-3, the full check, 2026-11-27: Settings, key,
    /// would have had it); with AutoHush not active, in front of the others.
    func changeApp() {
        guard model.changeAppForgetsCheck else { return model.changeApp() }
        let alert = PlayerAlerts.changeApp(model.chosen?.name ?? "")
        if appIsActive(), let window, window.isVisible {
            alert.beginSheetModal(for: window) { [model] in if $0 == .alertFirstButtonReturn { model.changeApp() } }
        } else if InfoAlert.runInFront(alert) == .alertFirstButtonReturn {
            model.changeApp()
        }
    }

    func windowWillClose(_ notification: Notification) {
        model.windowClosed()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}
