import AppKit
import Testing
@testable import AutoHushApp
import AutoHushKit
import AutoHushTestSupport

extension StatusMenuControllerTests {
    /// A menu whose clock the test moves, its menu bar item at the top right.
    private func menuWithItem() -> (sut: StatusMenuController, clock: ManualClock, item: CGRect) {
        let sut = makeController()
        let clock = ManualClock(start: Date())
        sut.now = { clock.now }
        let item = CGRect(x: 1200, y: 870, width: 30, height: 24)
        sut.itemFrame = { item }
        return (sut, clock, item)
    }

    @Test("the click that closed the menu from outside, over its menu bar item, doesn't open it again as it reaches the item")
    func clickOnItemAfterClosing() {
        let (sut, clock, item) = menuWithItem()
        defer { sut.remove() }
        sut.open(showsPanel: false)
        sut.pointerLocation = { CGPoint(x: item.midX, y: item.midY) }
        sut.closeForClickElsewhere() // the click goes down over the item: it closes the menu first
        #expect(!sut.isMenuOpen)
        clock.advance(by: 0.2)
        sut.statusItemClicked() // the same click, reaching the item
        #expect(!sut.isMenuOpen)
    }

    @Test("a click on the menu bar item 0.4 s after one over it closed the menu from outside opens it")
    func laterClickOnItemOpens() {
        let (sut, clock, item) = menuWithItem()
        defer { sut.remove() }
        sut.open(showsPanel: false)
        sut.pointerLocation = { CGPoint(x: item.midX, y: item.midY) }
        sut.closeForClickElsewhere()
        clock.advance(by: 0.5)
        sut.statusItemClicked() // another click
        #expect(sut.isMenuOpen)
    }

    @Test("a click on the menu bar item just after a click elsewhere closed the menu opens it")
    func clickOnItemAfterClickElsewhere() {
        let (sut, clock, item) = menuWithItem()
        defer { sut.remove() }
        sut.open(showsPanel: false)
        sut.pointerLocation = { CGPoint(x: item.minX - 200, y: item.midY) }
        sut.closeForClickElsewhere() // elsewhere
        clock.advance(by: 0.1)
        sut.statusItemClicked()
        #expect(sut.isMenuOpen)
    }

    @Test("a window shows less than its content only when the screen caps it: then the menu says more is below")
    func cappedByScreen() {
        #expect(StatusMenuController.isCapped(height: 600, content: 700))
        #expect(!StatusMenuController.isCapped(height: 700, content: 700.3))
        #expect(!StatusMenuController.isCapped(height: 700, content: 650))
    }

    @Test("a click on the menu bar item closes the open menu")
    func iconClosesMenu() {
        let sut = makeController()
        defer { sut.remove() }
        sut.open(showsPanel: false)
        sut.statusItemClicked()
        #expect(!sut.isMenuOpen)
    }
}
