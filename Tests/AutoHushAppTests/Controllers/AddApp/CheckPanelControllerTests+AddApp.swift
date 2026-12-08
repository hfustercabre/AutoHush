import AppKit
import Testing
@testable import AutoHushApp
import AutoHushTestSupport
@testable import CheckPanel
import PlayerCheckKit

/// Each test reads its panel and shades from its own controller, not
/// from the process's windows: other suites in the same test process
/// (AddAppFeature's) show check panels and shades of their own meanwhile
/// (B2, the full check, 2026-10-27: a test took another's panel as its
/// own).
@MainActor
@Suite("The check's panel", .serialized, .application, .waitsTimeLimit)
struct CheckPanelControllerAddAppTests {
    /// A check running on the stand-ins, its panel shown.
    private func panelShown() async throws -> (world: World, model: AddAppModel, sut: CheckPanelController, panel: NSPanel) {
        let world = World()
        let model = await AddAppModel.ready(on: world)
        model.startCheck()
        await TestWait.until { world.report != nil }
        let sut = CheckPanelController()
        sut.show(world.apps[0], model: model)
        let panel = try #require(sut.panel)
        return (world, model, sut, panel)
    }

    /// Ends the check and waits until the model has taken its end: its
    /// task holds the model, and the model the world, until then (B6, the
    /// full check, 2026-10-20: a world freed only after the test process
    /// ended left its folder behind).
    private func endCheck(_ world: World, _ model: AddAppModel) async {
        world.run.finish(.stopped)
        await TestWait.until { model.stage != .checking }
    }

    @Test("the check's panel is on every desktop, in the screen's corner, and never takes the keyboard")
    func checkPanel() async throws {
        let (world, model, sut, panel) = try await panelShown()
        #expect(panel.isVisible && panel.styleMask.contains(.nonactivatingPanel) && !panel.canBecomeKey)
        #expect(panel.collectionBehavior.contains(.canJoinAllSpaces) && panel.level == CheckPanelController.floatingLevel)
        let corner = NSScreen.screens.first?.visibleFrame ?? .zero // the main display's, above the Dock
        #expect(abs(panel.frame.maxX - (corner.maxX - 16)) <= 1 && abs(panel.frame.minY - (corner.minY + 16)) <= 1)
        sut.hide()
        await endCheck(world, model)
    }

    @Test("only while the check blocks input does a shade under its panel dim each screen")
    func checkPanelShades() async throws {
        let (world, model, sut, panel) = try await panelShown()
        #expect(sut.shades.isEmpty)
        world.report?(CheckReportLine.blocked)
        await TestWait.until { panel.level == CheckPanelController.panelLevel && sut.shades.count == NSScreen.screens.count }
        let shades = sut.shades
        #expect(shades.allSatisfy { shade in shade.isVisible && NSScreen.screens.contains { $0.frame == shade.frame } })
        #expect(shades.allSatisfy { $0.ignoresMouseEvents && $0.collectionBehavior.contains(.canJoinAllSpaces) && $0.level.rawValue < panel.level.rawValue })
        world.report?(CheckReportLine.free)
        // Undimmed at once, then they fade out and go.
        await TestWait.until { panel.level == CheckPanelController.floatingLevel && sut.shades.isEmpty }
        await TestWait.until { !shades.contains(where: \.isVisible) }
        sut.hide()
        await endCheck(world, model)
    }

    @Test("the check's panel hidden, it and its shades all go")
    func checkPanelHidden() async throws {
        let (world, model, sut, panel) = try await panelShown()
        world.report?(CheckReportLine.blocked)
        await TestWait.until { !sut.shades.isEmpty }
        let shades = sut.shades
        sut.hide()
        #expect(!panel.isVisible && !shades.contains(where: \.isVisible) && sut.panel == nil && sut.shades.isEmpty)
        await endCheck(world, model)
    }
}
