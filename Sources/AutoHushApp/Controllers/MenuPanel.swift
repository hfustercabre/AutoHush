import AppKit
import SwiftUI

/// The window AutoHush's menu shows in, under its menu bar item (the user,
/// 2026-10-17: smooth folding, as Maccy's and BetterDisplay's menus have):
/// a panel that takes the keyboard without making AutoHush the active app,
/// on the system's own menu material (Liquid Glass from macOS 26), which
/// follows Reduce Transparency and Increase Contrast. Its height follows its
/// content, animated, its top edge fixed (`setContentHeight`).
///
/// It's a titled window whose title bar is hidden, as Maccy's is: macOS
/// then rounds its shadow and border with its corners. A borderless one got
/// a square shadow, a dark line around its corners (2026-10-17).
final class MenuPanel: NSPanel {
    /// How long its height takes to follow its content.
    static let resizeDuration: TimeInterval = 0.25
    static var cornerRadius: CGFloat {
        if #available(macOS 26, *) { 16 } else { 10 }
    }

    /// Escape: the menu closes.
    var onCancel: (() -> Void)?
    /// A key nothing in it took (the arrows and Return, for the players);
    /// `true` when handled. One it leaves ends here, without a beep.
    var onKey: ((NSEvent) -> Bool)?
    /// A key while a field in it is typed in (the players' search), before
    /// the field: `true` when handled (Tab and Shift-Tab, which leave it).
    /// Not while an input method composes there, where every key is its own.
    var onFieldKey: ((NSEvent) -> Bool)?
    /// A key before anything in it takes it: `true` when held, to be sent
    /// again later (the players' search, while a key waits to be typed into
    /// it: `StatusMenuController.searchTakesKeyboard`).
    var holdsKey: ((NSEvent) -> Bool)?

    init(content: NSView) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: menuContentWidth, height: 100),
                   styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel], backing: .buffered, defer: true)
        titlebarAppearsTransparent = true
        titleVisibility = .hidden
        isMovable = false
        for button: NSWindow.ButtonType in [.closeButton, .miniaturizeButton, .zoomButton] {
            standardWindowButton(button)?.isHidden = true
        }
        isFloatingPanel = true
        level = .popUpMenu
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = false
        // Reused as its rows change: a loop kept from its first opening
        // left Tab stopping halfway, at AntiDot mode's switch (2026-10-18).
        autorecalculatesKeyViewLoop = true
        animationBehavior = .none
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .transient, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isReleasedWhenClosed = false
        // Not shown (its title bar is hidden), but VoiceOver names the window by it.
        title = "AutoHush"
        isExcludedFromWindowsMenu = true
        contentView = Self.background(around: content)
    }

    /// Whether it may take the keyboard: the menu's side window doesn't
    /// (the menu keeps it, so its switches stay drawn active), but for
    /// VoiceOver, which reads it.
    var takesKey = true

    override var canBecomeKey: Bool { takesKey }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) { onCancel?() }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, holdsKey?(event) == true { return }
        if event.type == .keyDown, let editor = firstResponder as? NSTextView, !editor.hasMarkedText(),
           onFieldKey?(event) == true { return }
        super.sendEvent(event)
    }

    override func keyDown(with event: NSEvent) {
        if onKey?(event) == true { return }
        // A key with nothing to act on (a letter, Delete) does nothing,
        // without AppKit's beep, as in macOS's menus and Settings (K3-4,
        // the full check, 2026-11-06). Escape (`cancelOperation`) and the
        // keys with ⌘ or ⌃ stay AppKit's.
        guard event.keyCode == 53 || !event.modifierFlags.isDisjoint(with: [.command, .control]) else { return }
        super.keyDown(with: event)
    }

    /// Takes the panel to `height`, its top edge where it is; animated
    /// (`resizeDuration`, easing out) unless `animated` is off.
    func setContentHeight(_ height: CGFloat, animated: Bool) {
        let height = height.rounded()
        guard abs(frame.height - height) >= 0.5 else { return }
        let target = NSRect(x: frame.minX, y: frame.maxY - height, width: frame.width, height: height)
        guard animated else {
            setFrame(target, display: true)
            invalidateShadow()
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.resizeDuration
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.25, 0.8, 0.25, 1)
            animator().setFrame(target, display: true)
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated { self?.invalidateShadow() }
        }
    }

    /// The system's menu material behind `content`, rounded.
    private static func background(around content: NSView) -> NSView {
        if #available(macOS 26, *) {
            let glass = NSGlassEffectView()
            glass.cornerRadius = cornerRadius
            glass.contentView = content
            return glass
        }
        let effect = NSVisualEffectView()
        effect.material = .menu
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = cornerRadius
        effect.layer?.cornerCurve = .continuous
        effect.layer?.masksToBounds = true
        content.frame = effect.bounds
        content.autoresizingMask = [.width, .height]
        effect.addSubview(content)
        return effect
    }
}
