import ApplicationServices
import AutoHushKit

/// An app's menu bar through Accessibility, each read waiting
/// `AccessibilityPlaybackMenu.timeout` at most.
package struct AXMenuTree: MenuTree {
    package init() {}

    package func menuBar(of pid: pid_t) -> AXUIElement? {
        AccessibilityPlaybackMenu.menuBar(of: pid)
    }

    package func children(of element: AXUIElement) -> [AXUIElement] {
        element.children(timeout: AccessibilityPlaybackMenu.timeout)
    }

    package func shortcutKey(of item: AXUIElement) -> Int? {
        item.value(kAXMenuItemCmdVirtualKeyAttribute) as? Int
    }

    package func shortcutModifiers(of item: AXUIElement) -> Int? {
        item.value(kAXMenuItemCmdModifiersAttribute) as? Int
    }

    package func title(of item: AXUIElement) throws(AXReadFailed) -> String? {
        try item.readString(kAXTitleAttribute)
    }

    package func isEnabled(_ item: AXUIElement) -> Bool? {
        item.value(kAXEnabledAttribute) as? Bool
    }

    package func pid(of element: AXUIElement) -> pid_t? {
        element.ownerPID
    }

    package func press(_ item: AXUIElement) -> Bool {
        AXUIElementPerformAction(item, kAXPressAction as CFString) == .success
    }
}
