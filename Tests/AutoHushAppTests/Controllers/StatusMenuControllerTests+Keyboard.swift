import AppKit
import Carbon.HIToolbox
import Testing
@testable import AutoHushApp
import AutoHushKit
import AutoHushTestSupport

extension StatusMenuControllerTests {
    /// The menu open with two players, First and Second.
    private func menuWithTwoPlayers() -> StatusMenuController {
        let sut = makeController()
        var status = readyStatus()
        status.playerOptions = ["First", "Second"].map {
            PlayerOption(bundleID: "com.example.\($0)", name: $0, appURL: URL(fileURLWithPath: "/Applications/\($0).app"))
        }
        sut.status = status
        reopen(sut)
        return sut
    }

    /// The players' list open, its rows registered as the side window's views register them.
    private func twoPlayerRows(_ sut: StatusMenuController) -> (first: UUID, second: UUID) {
        sut.perform(.openSide(.players))
        let first = UUID(), second = UUID()
        sut.model.sideKeyboard.register(first, .init(frame: CGRect(x: 0, y: 0, width: 280, height: 22),
                                                     press: { sut.perform(.choosePlayer("com.example.First")) }))
        sut.model.sideKeyboard.register(second, .init(frame: CGRect(x: 0, y: 30, width: 280, height: 22),
                                                      press: { sut.perform(.choosePlayer("com.example.Second")) }))
        return (first, second)
    }

    @Test("with the players folded, a key the menu has no use for is left to the panel")
    func playerKeys() {
        let sut = menuWithTwoPlayers()
        defer { sut.remove() }
        #expect(!sut.handleKey(MenuPanelTests.key(0)))
    }

    @Test("among the players, ← closes them")
    func leftClosesPlayers() {
        let sut = menuWithTwoPlayers()
        defer { sut.remove() }
        sut.perform(.openSide(.players))
        #expect(sut.handleKey(MenuPanelTests.key(123))) // ←
        #expect(!sut.model.isChoosingPlayer)
    }

    @Test("closing the players with ← brings the keys' highlight back to the menu's row, so VoiceOver's cursor goes there, not to the card's text (VO1)")
    func closingReturnsToTheRow() throws {
        let sut = menuWithTwoPlayers()
        defer { sut.remove() }
        // The card's Change Player row, as its view registers it, lit by the keys.
        let row = UUID()
        sut.model.keyboard.register(row, .init(frame: CGRect(x: 0, y: 0, width: 300, height: 30),
                                               press: { sut.perform(.openSide(.players)) }))
        sut.model.keyboard.move(1)
        let lit = try #require(sut.model.keyboard.highlighted)
        #expect(sut.model.keyboard.isLitByKeys)
        let before = sut.model.keyboard.light(lit).arrivals
        sut.perform(.openSide(.players))
        #expect(sut.handleKey(MenuPanelTests.key(123))) // ←
        #expect(!sut.model.isChoosingPlayer)
        #expect(sut.model.keyboard.highlighted == lit)
        #expect(sut.model.keyboard.light(lit).arrivals == before + 1) // arrived again: VoiceOver and Zoom follow
    }

    @Test("among the players, Return with nothing highlighted and nothing typed chooses nothing")
    func returnWithNoPlayerHighlighted() {
        let sut = menuWithTwoPlayers()
        defer { sut.remove() }
        sut.perform(.openSide(.players))
        sut.handle(.returnKey) // nothing highlighted, nothing typed: nothing chosen
        #expect(sut.model.isChoosingPlayer)
    }

    @Test("among the players, ↑ ↓ move the side window's highlight through their rows, the menu's staying put; other keys aren't the list's")
    func arrowsMoveThroughPlayers() {
        let sut = menuWithTwoPlayers()
        defer { sut.remove() }
        let (first, _) = twoPlayerRows(sut)
        #expect(sut.handleKey(MenuPanelTests.key(125))) // ↓
        #expect(sut.model.sideKeyboard.highlighted == first)
        #expect(sut.model.keyboard.highlighted == nil) // the menu's stays where it was
        #expect(sut.handleKey(MenuPanelTests.key(125)))
        #expect(sut.handleKey(MenuPanelTests.key(126))) // ↑
        #expect(sut.model.sideKeyboard.highlighted == first)
        #expect(!sut.handleKey(MenuPanelTests.key(0))) // A: not the list's
    }

    @Test("among the players, End and Home go to the last and first row, Page Down and Up a page on and back; the menu's highlight stays put")
    func jumpsThroughPlayers() {
        let sut = menuWithTwoPlayers()
        defer { sut.remove() }
        let (first, second) = twoPlayerRows(sut)
        #expect(sut.handleKey(MenuPanelTests.key(119))) // End
        #expect(sut.model.sideKeyboard.highlighted == second)
        #expect(sut.handleKey(MenuPanelTests.key(115))) // Home
        #expect(sut.model.sideKeyboard.highlighted == first)
        #expect(sut.handleKey(MenuPanelTests.key(121))) // Page Down: both show, the last
        #expect(sut.model.sideKeyboard.highlighted == second)
        #expect(sut.handleKey(MenuPanelTests.key(116))) // Page Up
        #expect(sut.model.sideKeyboard.highlighted == first)
        #expect(sut.model.keyboard.highlighted == nil)
        #expect(sut.model.isChoosingPlayer) // nothing chosen by them
    }

    @Test("among the players, the search field's ↓ and ↑ move the side window's highlight too")
    func searchFieldMovesThroughPlayers() {
        let sut = menuWithTwoPlayers()
        defer { sut.remove() }
        let (first, second) = twoPlayerRows(sut)
        #expect(sut.handleKey(MenuPanelTests.key(125))) // ↓
        sut.perform(.moveHighlight(1)) // as the search field's ↓ sends it
        #expect(sut.model.sideKeyboard.highlighted == second)
        sut.perform(.moveHighlight(-1))
        #expect(sut.model.sideKeyboard.highlighted == first)
    }

    @Test("among the players, the search's ✕ (as its view registers it) is Tab's first stop, and Return on it empties the search; ↓ goes past it to the first player, as before (R3)")
    func searchClearByTab() {
        let sut = menuWithTwoPlayers()
        defer { sut.remove() }
        let (first, _) = twoPlayerRows(sut)
        sut.perform(.searchPlayers("Fi"))
        let clear = UUID()
        sut.model.sideKeyboard.register(clear, .init(frame: CGRect(x: 250, y: -30, width: 24, height: 24),
                                                     press: { sut.perform(.searchPlayers("")) }, tabOnly: true))
        #expect(sut.handleKey(MenuPanelTests.key(125))) // ↓: the first player, past the ✕
        #expect(sut.model.sideKeyboard.highlighted == first)
        #expect(sut.handleKey(MenuPanelTests.key(48, flags: .shift))) // Shift-Tab: the ✕
        #expect(sut.model.sideKeyboard.highlighted == clear)
        #expect(sut.handleKey(MenuPanelTests.key(36))) // Return: the search emptied, no player chosen
        #expect(sut.model.playerSearch.isEmpty && sut.model.isChoosingPlayer)
    }

    @Test("among the players, Return presses the one the highlight is on")
    func returnChoosesHighlightedPlayer() async {
        let sut = menuWithTwoPlayers()
        defer { sut.remove() }
        _ = twoPlayerRows(sut)
        #expect(sut.handleKey(MenuPanelTests.key(125))) // ↓: the first
        #expect(sut.handleKey(MenuPanelTests.key(36))) // Return
        await wait(for: 2, in: log)
        #expect(log.calls == ["menuWillOpen", "player com.example.First"])
    }

    /// The menu open, with Ignored Apps listing Viewer, and two rows its views
    /// registered (what they pressed in `presses`): a slider, then the row that opens Ignored Apps' side
    /// window. The keys work as in macOS's menus, whatever the keyboard
    /// navigation setting.
    private func menuWithRows() -> (sut: StatusMenuController, presses: CallLog, slider: UUID, sideRow: UUID) {
        let sut = menuIgnoringAnApp()
        let presses = CallLog()
        let slider = UUID(), sideRow = UUID()
        sut.model.keyboard.register(slider, .init(frame: CGRect(x: 0, y: 0, width: 300, height: 20), adjust: { presses.calls.append("adjust \($0)") }))
        sut.model.keyboard.register(sideRow, .init(frame: CGRect(x: 0, y: 40, width: 300, height: 20),
                                                   press: { sut.perform(.openSide(.ignoredApps)) }, opensSide: true))
        return (sut, presses, slider, sideRow)
    }

    @Test("in the menu, ↓ moves the highlight to its first control, as in macOS's menus")
    func downMovesHighlight() {
        let (sut, _, slider, _) = menuWithRows()
        defer { sut.remove() }
        #expect(sut.handleKey(MenuPanelTests.key(125))) // ↓: the first
        #expect(sut.model.keyboard.highlighted == slider)
    }

    @Test("in the menu, Return on a control with nothing to press does nothing, without a beep")
    func returnWithNothingToPress() {
        let (sut, presses, _, _) = menuWithRows()
        defer { sut.remove() }
        #expect(sut.handleKey(MenuPanelTests.key(125)))
        #expect(sut.handleKey(MenuPanelTests.key(36))) // Return: nothing to press, and no beep
        #expect(presses.calls.isEmpty)
    }

    @Test("in the menu, → and ← adjust a slider")
    func arrowsAdjust() {
        let (sut, presses, _, _) = menuWithRows()
        defer { sut.remove() }
        #expect(sut.handleKey(MenuPanelTests.key(125)))
        #expect(sut.handleKey(MenuPanelTests.key(124))) // →
        #expect(sut.handleKey(MenuPanelTests.key(123))) // ←
        #expect(presses.calls == ["adjust 1", "adjust -1"])
    }

    @Test("right to left (Arabic, Hebrew), ← opens a side window from its row and → closes it, as macOS's own menus do there; a slider still steps the way the arrow points (W-1 of 1.4.2's review)")
    func arrowsOpenAndCloseSideRightToLeft() {
        let (sut, presses, _, _) = menuWithRows()
        defer { sut.remove() }
        sut.model.keyboard.readsRightToLeft = { true }
        #expect(sut.handleKey(MenuPanelTests.key(125))) // ↓: the slider
        #expect(sut.handleKey(MenuPanelTests.key(124))) // →
        #expect(sut.handleKey(MenuPanelTests.key(123))) // ←
        #expect(presses.calls == ["adjust 1", "adjust -1"]) // its own row turns them its way (`arrowStep`)
        #expect(sut.handleKey(MenuPanelTests.key(125))) // ↓: the side window's row
        #expect(sut.handleKey(MenuPanelTests.key(124))) // →: nothing to open that way
        #expect(sut.model.openSide == nil)
        #expect(sut.handleKey(MenuPanelTests.key(123))) // ←: opens it
        #expect(sut.model.openSide == .ignoredApps)
        #expect(sut.handleKey(MenuPanelTests.key(123))) // ←: on into it, not closed
        #expect(sut.model.openSide == .ignoredApps)
        #expect(sut.handleKey(MenuPanelTests.key(124))) // →: closes it
        #expect(sut.model.openSide == nil)
    }

    @Test("in the menu, → opens a side window from its row, on its first row once they've come; ↓ goes on from it, Space presses, and ← closes it")
    func arrowsOpenAndCloseSide() async {
        let (sut, presses, _, sideRow) = menuWithRows()
        defer { sut.remove() }
        let keyboard = sut.model.keyboard
        let appRow = UUID(), addRow = UUID()
        #expect(sut.handleKey(MenuPanelTests.key(125)))
        #expect(sut.handleKey(MenuPanelTests.key(125)))
        #expect(sut.handleKey(MenuPanelTests.key(124))) // → opens its side window
        #expect(sut.model.openSide == .ignoredApps)

        // Its rows, as its views register them: the first lights up once they've come.
        sut.model.sideKeyboard.register(addRow, .init(frame: CGRect(x: 0, y: 40, width: 280, height: 30), press: { presses.calls.append("add") }))
        sut.model.sideKeyboard.register(appRow, .init(frame: CGRect(x: 0, y: 0, width: 280, height: 30), press: { presses.calls.append("app") }))
        await TestWait.until { sut.model.sideKeyboard.highlighted == appRow }
        #expect(keyboard.highlighted == sideRow)
        #expect(sut.handleKey(MenuPanelTests.key(125))) // ↓ goes on from it
        #expect(sut.model.sideKeyboard.highlighted == addRow)
        #expect(sut.handleKey(MenuPanelTests.key(49))) // Space
        #expect(presses.calls.last == "add")
        #expect(sut.handleKey(MenuPanelTests.key(123))) // ← closes it
        #expect(sut.model.openSide == nil)
        #expect(sut.model.sideKeyboard.highlighted == nil)
        #expect(keyboard.highlighted == sideRow)
    }

    @Test("in a side window the pointer opened, → lights its first row")
    func rightLightsPointerOpenedSide() {
        let (sut, _, _, _) = menuWithRows()
        defer { sut.remove() }
        let appRow = UUID()
        sut.perform(.openSide(.ignoredApps))
        sut.model.sideKeyboard.register(appRow, .init(frame: CGRect(x: 0, y: 0, width: 280, height: 30), press: {}))
        #expect(sut.handleKey(MenuPanelTests.key(124)))
        #expect(sut.model.sideKeyboard.highlighted == appRow)
    }

    @Test("in the menu, Tab goes to the next control and Shift-Tab to the one before; a menu opens with nothing highlighted")
    func tabStepsThroughControls() {
        let (sut, _, slider, sideRow) = menuWithRows()
        defer { sut.remove() }
        let keyboard = sut.model.keyboard
        let beside = UUID() // in the side row's row, to its right: ↓ and ↑ never stop on it
        keyboard.register(beside, .init(frame: CGRect(x: 310, y: 40, width: 40, height: 20), press: {}))
        #expect(sut.handleKey(MenuPanelTests.key(48))) // Tab: the first control
        #expect(keyboard.highlighted == slider)
        #expect(sut.handleKey(MenuPanelTests.key(48)))
        #expect(keyboard.highlighted == sideRow)
        #expect(sut.handleKey(MenuPanelTests.key(48))) // along the row
        #expect(keyboard.highlighted == beside)
        #expect(sut.handleKey(MenuPanelTests.key(48))) // wraps
        #expect(keyboard.highlighted == slider)
        #expect(sut.handleKey(MenuPanelTests.key(48, flags: .shift))) // Shift-Tab: back
        #expect(keyboard.highlighted == beside)
        reopen(sut) // a menu opens with nothing highlighted
        #expect(keyboard.highlighted == nil)
    }

    /// A key down with `characters`, as `ignoring` modifiers if they differ.
    static func keyDown(_ characters: String, ignoring: String? = nil, code: UInt16 = 0,
                        flags: NSEvent.ModifierFlags = []) throws -> NSEvent {
        try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                                      characters: characters, charactersIgnoringModifiers: ignoring ?? characters,
                                      isARepeat: false, keyCode: code))
    }

    @Test("what a key types into the players' search: its characters, Delete one back, nothing for arrows, Return or shortcuts")
    func typing() throws {
        #expect(StatusMenuController.typedText(try Self.keyDown("é")) == "é")
        #expect(StatusMenuController.typedText(try Self.keyDown("\u{7f}", code: 51)) == "") // Delete
        #expect(StatusMenuController.typedText(try Self.keyDown("\u{F701}", code: 125)) == nil) // ↓
        #expect(StatusMenuController.typedText(try Self.keyDown("\r", code: 36)) == nil)
        #expect(StatusMenuController.typedText(try Self.keyDown("a", flags: .command)) == nil)
    }

    @Test("a dead key or an input method's key needs the players' search field itself; other keys don't")
    func composing() throws {
        #expect(!StatusMenuController.composes(try Self.keyDown("a"), inputMethod: false))
        #expect(StatusMenuController.composes(try Self.keyDown("", ignoring: "´", code: 39), inputMethod: false)) // a dead key
        #expect(StatusMenuController.composes(try Self.keyDown("k"), inputMethod: true))
        #expect(!StatusMenuController.composes(try Self.keyDown("\u{F701}", code: 125), inputMethod: true))
    }

    @Test("an input method counts as one whether macOS selects it by one of its modes (Japanese's Hiragana) or it has none (app-controllers-1); a keyboard layout doesn't")
    func inputMethodKinds() {
        #expect(StatusMenuController.isInputMethod(kTISTypeKeyboardInputMode))
        #expect(StatusMenuController.isInputMethod(kTISTypeKeyboardInputMethodWithoutModes))
        #expect(!StatusMenuController.isInputMethod(kTISTypeKeyboardLayout))
    }

    @Test("one key mapping for the menu and Settings: plain arrows, Page Up and Down, Home and End, Return or Enter, Space, Tab and Shift-Tab; others, or with ⌘ ⌥ ⌃ ⇧, are the window's")
    func highlightKeys() {
        #expect(HighlightKey(keyCode: 125, modifiers: []) == .down)
        // fn with the arrows on a laptop: the same key codes, with fn.
        #expect(HighlightKey(keyCode: 116, modifiers: .function) == .pageUp)
        #expect(HighlightKey(keyCode: 121, modifiers: .function) == .pageDown)
        #expect(HighlightKey(keyCode: 115, modifiers: .function) == .home)
        #expect(HighlightKey(keyCode: 119, modifiers: []) == .end)
        #expect(HighlightKey(keyCode: 119, modifiers: .shift) == nil)
        #expect(HighlightKey.pageUp.jump == .pageUp && HighlightKey.pageDown.jump == .pageDown)
        #expect(HighlightKey.home.jump == .first && HighlightKey.end.jump == .last && HighlightKey.down.jump == nil)
        #expect(HighlightKey(keyCode: 126, modifiers: [.numericPad, .function]) == .up) // arrows carry these
        #expect(HighlightKey(keyCode: 76, modifiers: []) == .returnKey)
        #expect(HighlightKey(keyCode: 49, modifiers: []) == .space)
        #expect(HighlightKey(keyCode: 48, modifiers: []) == .tab)
        #expect(HighlightKey(keyCode: 48, modifiers: .shift) == .backTab)
        #expect(HighlightKey(keyCode: 125, modifiers: .command) == nil)
        #expect(HighlightKey(keyCode: 124, modifiers: .shift) == nil)
        #expect(HighlightKey(keyCode: 48, modifiers: .control) == nil)
        #expect(HighlightKey(keyCode: 0, modifiers: []) == nil)
    }

    // MARK: - Opening and the keyboard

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

    @Test("a key only the players' search can compose gives it the keyboard: the side window becomes key, its search the focus, and the key reaches it once")
    func searchTakesKeyboard() async throws {
        let sut = makeController()
        defer { sut.remove() }
        var status = readyStatus()
        status.playerOptions = (1...PlayerOption.searchThreshold).map {
            PlayerOption(bundleID: "com.example.player\($0)", name: "Player \($0)", appURL: URL(fileURLWithPath: "/Applications/Player \($0).app"))
        }
        status.chosenPlayerID = status.playerOptions[0].bundleID
        sut.status = status
        // The key is sent again once the search has the focus, which SwiftUI gives it in its next update.
        // Under load (another suite's window taking the key for a moment), SwiftUI can drop that focus with
        // the side window key all along, and asking it again does nothing while its focus state still says
        // true (B-1 of 11-11): after a second without it, the side window is made key and the field the
        // first responder through AppKit, as the app's other searches do.
        sut.pause = { _ in
            let asked = ContinuousClock.now
            await TestWait.until {
                await MainActor.run {
                    guard let side = sut.sidePanel else { return false }
                    if side.firstResponder is NSTextView { return true }
                    if ContinuousClock.now - asked > .seconds(1) {
                        if !side.isKeyWindow { side.makeKey() }
                        side.makeFirstResponder(side.contentView?.firstEditableTextField)
                    }
                    return side.firstResponder is NSTextView
                }
            }
        }
        sut.open() // on screen
        sut.perform(.openSide(.players))
        let side = try #require(sut.sidePanel)
        #expect(side.isVisible && sut.model.players.showsSearch)
        let focus = sut.model.searchFocus
        let key = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                windowNumber: side.windowNumber, context: nil, characters: "a",
                                                charactersIgnoringModifiers: "a", isARepeat: false, keyCode: 0))
        sut.searchTakesKeyboard(replaying: key)
        #expect(side.isKeyWindow)
        #expect(sut.model.searchFocus == focus + 1)
        await TestWait.until(otherwise: { "search \"\(sut.model.playerSearch)\", first responder \(String(describing: sut.sidePanel?.firstResponder))" }) {
            sut.model.playerSearch == "a"
        } // typed once
    }

    @Test("a key that gives the players' search the keyboard reaches its field even when SwiftUI dropped the field's focus, given through AppKit, so a dead key or an input method composes there (B-2 of 11-11), after what's typed there, not in place of it (C-2 of 1.4.2's review)")
    func searchKeyAfterDroppedFocus() async throws {
        let sut = makeController()
        defer { sut.remove() }
        var status = readyStatus()
        status.playerOptions = (1...PlayerOption.searchThreshold).map {
            PlayerOption(bundleID: "com.example.player\($0)", name: "Player \($0)", appURL: URL(fileURLWithPath: "/Applications/Player \($0).app"))
        }
        status.chosenPlayerID = status.playerOptions[0].bundleID
        sut.status = status
        // SwiftUI's focus never arrives: the field is left without it at the first update.
        let dropped = Locked(false)
        sut.pause = { _ in
            await MainActor.run {
                if !dropped.value, let side = sut.sidePanel {
                    dropped.value = true
                    side.makeFirstResponder(nil)
                }
            }
        }
        sut.open() // on screen
        sut.perform(.openSide(.players))
        sut.model.playerSearch = "sp" // typed before the menu took the keyboard back
        let side = try #require(sut.sidePanel)
        let key = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                windowNumber: side.windowNumber, context: nil, characters: "a",
                                                charactersIgnoringModifiers: "a", isARepeat: false, keyCode: 0))
        let reached = Locked(false)
        let fieldKey = side.onFieldKey
        side.onFieldKey = { event in // the field's own keys: it has the focus as the key comes
            if event.characters == "a" { reached.value = true }
            return fieldKey?(event) ?? false
        }
        sut.searchTakesKeyboard(replaying: key)
        await TestWait.until(otherwise: { "search \"\(sut.model.playerSearch)\"" }) { sut.model.playerSearch != "sp" }
        #expect(sut.model.playerSearch == "spa") // typed once, after what was there
        #expect(reached.value) // in the field, not only the panel's own typing
    }

    @Test("a key typed while one waits to be typed into the players' search follows it, though SwiftUI focused the field before the wait ended (K3b-1)")
    func searchKeysKeepTheirOrder() async throws {
        let sut = makeController()
        defer { sut.remove() }
        var status = readyStatus()
        status.playerOptions = (1...PlayerOption.searchThreshold).map {
            PlayerOption(bundleID: "com.example.player\($0)", name: "Player \($0)", appURL: URL(fileURLWithPath: "/Applications/Player \($0).app"))
        }
        status.chosenPlayerID = status.playerOptions[0].bundleID
        sut.status = status
        // Within the first wait: SwiftUI focuses the field, then the next key comes, straight to the side window.
        let typedMeanwhile = Locked(false)
        sut.pause = { _ in
            await MainActor.run {
                guard !typedMeanwhile.value, let side = sut.sidePanel,
                      let next = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                  windowNumber: side.windowNumber, context: nil, characters: "b",
                                                  charactersIgnoringModifiers: "b", isARepeat: false, keyCode: 11) else { return }
                typedMeanwhile.value = true
                side.makeFirstResponder(side.contentView?.firstEditableTextField)
                side.sendEvent(next)
            }
        }
        sut.open() // on screen
        sut.perform(.openSide(.players))
        let side = try #require(sut.sidePanel)
        let first = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                  windowNumber: side.windowNumber, context: nil, characters: "a",
                                                  charactersIgnoringModifiers: "a", isARepeat: false, keyCode: 0))
        sut.searchTakesKeyboard(replaying: first)
        await TestWait.until(otherwise: { "search \"\(sut.model.playerSearch)\"" }) { sut.model.playerSearch.count >= 2 }
        #expect(typedMeanwhile.value)
        #expect(sut.model.playerSearch == "ab") // in the order typed
        #expect(sut.searchKeysHeld == nil)
    }

    @Test("the menu reads AntiDot mode live from the settings, so the players follow its switch in the menu at once")
    func antiDotModeLive() {
        let settingsModel = SettingsModel.forTests(actions: actions, updates: updates, settings: settings)
        let sut = makeController(settingsModel: settingsModel)
        defer { sut.remove() }
        sut.status = readyStatus()
        reopen(sut)
        #expect(!sut.model.isAntiDotMode)
        settings.setDetectionMethod(.playbackSignals)
        #expect(sut.model.isAntiDotMode) // without opening the menu again
        settings.setDetectionMethod(.audioLevels)
        #expect(!sut.model.isAntiDotMode)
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

    @Test("↓ while macOS's keyboard is on the menu bar item (it reaches AutoHush with no window, another app active) opens the menu; not with a window, with AutoHush active, another key or ⌘, nor while it's open (K6)")
    func downOnMenuBarItemOpens() {
        #expect(StatusMenuController.opensFromMenuBar(125, flags: [.function, .numericPad], hasWindow: false, appIsActive: false))
        #expect(!StatusMenuController.opensFromMenuBar(125, flags: [], hasWindow: true, appIsActive: false))
        #expect(!StatusMenuController.opensFromMenuBar(125, flags: [], hasWindow: false, appIsActive: true))
        #expect(!StatusMenuController.opensFromMenuBar(126, flags: [], hasWindow: false, appIsActive: false))
        #expect(!StatusMenuController.opensFromMenuBar(125, flags: .command, hasWindow: false, appIsActive: false))
        let sut = makeController()
        defer { sut.remove() }
        #expect(!sut.isMenuOpen)
        #expect(!sut.menuBarKey(125, flags: [], hasWindow: true, appIsActive: false))
        #expect(!sut.isMenuOpen)
        #expect(sut.menuBarKey(125, flags: [], hasWindow: false, appIsActive: false))
        #expect(sut.isMenuOpen)
        #expect(!sut.menuBarKey(125, flags: [], hasWindow: false, appIsActive: false)) // open already: the menu's own ↓
    }

    @Test("in a side window, Tab and Shift-Tab stay in it, wrapping round its rows, as macOS keeps Tab in one window (K2); the menu's highlight stays put")
    func tabStaysInSideWindow() {
        let (sut, _, _, sideRow) = menuWithRows()
        defer { sut.remove() }
        #expect(sut.handleKey(MenuPanelTests.key(125)) && sut.handleKey(MenuPanelTests.key(125)))
        #expect(sut.model.keyboard.highlighted == sideRow)
        sut.perform(.openSide(.ignoredApps))
        let appRow = UUID(), addRow = UUID()
        sut.model.sideKeyboard.register(appRow, .init(frame: CGRect(x: 0, y: 0, width: 280, height: 30), press: {}))
        sut.model.sideKeyboard.register(addRow, .init(frame: CGRect(x: 0, y: 40, width: 280, height: 30), press: {}))
        var seen: [UUID?] = []
        for _ in 0..<3 {
            #expect(sut.handleKey(MenuPanelTests.key(48)))
            seen.append(sut.model.sideKeyboard.highlighted)
        }
        #expect(seen == [appRow, addRow, appRow])
        #expect(sut.handleKey(MenuPanelTests.key(48, flags: .shift)))
        #expect(sut.model.sideKeyboard.highlighted == addRow)
        #expect(sut.model.keyboard.highlighted == sideRow && sut.model.openSide == .ignoredApps)
    }

    @Test("among the players, Shift-Tab before the first row (or Tab past the last) goes into their search, which takes the keyboard, the highlight let go; Tab out of it lights the first row, Shift-Tab the last, and ↓ stays the field's (K3, K4)")
    func tabIntoPlayersSearch() async throws {
        let sut = makeController()
        defer { sut.remove() }
        var status = readyStatus()
        status.playerOptions = (1...PlayerOption.searchThreshold).map {
            PlayerOption(bundleID: "com.example.player\($0)", name: "Player \($0)", appURL: URL(fileURLWithPath: "/Applications/Player \($0).app"))
        }
        status.chosenPlayerID = status.playerOptions[0].bundleID
        sut.status = status
        sut.open() // on screen: its rows register themselves
        sut.perform(.openSide(.players))
        let side = try #require(sut.sidePanel)
        #expect(side.isVisible && sut.model.players.showsSearch)
        let keyboard = sut.model.sideKeyboard
        await TestWait.until { keyboard.rows.count > 1 && !keyboard.controls.values.contains { $0.frame == .zero } }
        let order = keyboard.rows.flatMap { $0 }
        let first = try #require(order.first), last = try #require(order.last)
        let focus = sut.model.searchFocus
        #expect(sut.handleKey(MenuPanelTests.key(48))) // Tab: the first row
        #expect(keyboard.highlighted == first)
        #expect(sut.handleKey(MenuPanelTests.key(48, flags: .shift))) // before the first: the search
        #expect(sut.model.searchFocus == focus + 1 && keyboard.highlighted == nil)
        #expect(sut.handleKeyInSearch(MenuPanelTests.key(48))) // out of it: the first row
        #expect(keyboard.highlighted == first)
        #expect(sut.handleKeyInSearch(MenuPanelTests.key(48, flags: .shift))) // the last
        #expect(keyboard.highlighted == last)
        #expect(sut.handleKey(MenuPanelTests.key(48))) // past the last: the search again
        #expect(sut.model.searchFocus == focus + 2 && keyboard.highlighted == nil)
        #expect(!sut.handleKeyInSearch(MenuPanelTests.key(125))) // ↓: the field's own
        #expect(sut.model.keyboard.highlighted == nil)
    }

    /// The menu open on screen with the players' side window and its search,
    /// its rows registered, and the waits of the search's AppKit focus held
    /// until `release` (`searchFocusWait`; the other waits as ever). `waits`
    /// counts them.
    private func playersSearchHeld(until release: Locked<Bool>, waits: Locked<Int>) async throws
        -> (sut: StatusMenuController, side: MenuPanel) {
        let sut = makeController()
        var status = readyStatus()
        status.playerOptions = (1...PlayerOption.searchThreshold).map {
            PlayerOption(bundleID: "com.example.player\($0)", name: "Player \($0)", appURL: URL(fileURLWithPath: "/Applications/Player \($0).app"))
        }
        status.chosenPlayerID = status.playerOptions[0].bundleID
        sut.status = status
        let focusWait = StatusMenuController.searchFocusWait
        sut.pause = { seconds in
            guard seconds == focusWait else {
                try? await Task.sleep(for: .seconds(seconds))
                return
            }
            waits.increment()
            await TestWait.until { release.value }
        }
        sut.open() // on screen: its rows register themselves
        sut.perform(.openSide(.players))
        let side = try #require(sut.sidePanel)
        #expect(side.isVisible && sut.model.players.showsSearch)
        let keyboard = sut.model.sideKeyboard
        await TestWait.until { keyboard.rows.count > 1 && !keyboard.controls.values.contains { $0.frame == .zero } }
        return (sut, side)
    }

    /// Half a second without the side window's field getting the focus:
    /// SwiftUI's update for the search's request (`searchFocus`) has come by
    /// then (0.07 to 0.4 s in the VM, 2026-11-27; AppKit focuses the field at
    /// once as the window first becomes key).
    @discardableResult private func noFocusComes(_ side: MenuPanel) async -> Bool {
        let since = ContinuousClock.now
        while !(side.firstResponder is NSTextView), ContinuousClock.now - since < .milliseconds(500) {
            try? await Task.sleep(for: .milliseconds(5))
        }
        return !(side.firstResponder is NSTextView)
    }

    @Test("Shift-Tab into the players' search gives its field the focus through AppKit when SwiftUI dropped it, as a typed key's does: the caret shows, no row lit (diff-app-4)")
    func tabIntoSearchAfterDroppedFocus() async throws {
        let dropped = Locked(false), waits = Locked(0)
        let (sut, side) = try await playersSearchHeld(until: dropped, waits: waits)
        defer { dropped.value = true; sut.remove() }
        let keyboard = sut.model.sideKeyboard
        #expect(sut.handleKey(MenuPanelTests.key(48))) // Tab: the first row
        #expect(sut.handleKey(MenuPanelTests.key(48, flags: .shift))) // before the first: the search
        #expect(keyboard.highlighted == nil)
        // SwiftUI's focus dropped (B-1 of 11-11): taken away until its own request stops giving it back.
        for _ in 0..<5 {
            side.makeFirstResponder(nil)
            if await noFocusComes(side) { break }
        }
        #expect(!(side.firstResponder is NSTextView))
        // Under the whole suite's load another suite's window can take the key a moment later and the field
        // lose its focus with it (seen 2026-11-27, every time): so the field becoming the first responder is
        // what's watched (firstResponder is key-value observing compliant), not where the focus ends up.
        let focused = Locked(false)
        let watch = side.observe(\.firstResponder, options: [.new]) { _, change in
            if let responder = change.newValue ?? nil, responder is NSTextView { focused.value = true }
        }
        defer { watch.invalidate() }
        dropped.value = true
        await TestWait.until(otherwise: { "first responder \(String(describing: side.firstResponder)), \(waits.value) waits" }) {
            focused.value || side.firstResponder is NSTextView
        }
        #expect(keyboard.highlighted == nil)
    }

    @Test("the players' search's AppKit focus stops once the keys moved on: Tab out of the search before its turn leaves the field without the focus and the first row lit, nor does it wait again (diff-app-4)")
    func searchFocusStopsAfterTabOut() async throws {
        let released = Locked(false), waits = Locked(0)
        let (sut, side) = try await playersSearchHeld(until: released, waits: waits)
        defer { released.value = true; sut.remove() }
        let keyboard = sut.model.sideKeyboard
        #expect(sut.handleKey(MenuPanelTests.key(48))) // Tab: the first row
        let first = keyboard.highlighted
        // SwiftUI's own focus of the field, as it comes (`noFocusComes`): watched, not waited a fixed
        // time for, which a busy main actor can outlast (T-3 of 2026-11-27); a window taking the key
        // under the suite's load can take the focus away again (`tabIntoSearchAfterDroppedFocus`).
        let focused = Locked(false)
        let watch = side.observe(\.firstResponder, options: [.new]) { _, change in
            if let responder = change.newValue ?? nil, responder is NSTextView { focused.value = true }
        }
        #expect(sut.handleKey(MenuPanelTests.key(48, flags: .shift))) // the search: its AppKit focus waits
        // AppKit focuses the field at once as the window becomes key; taken away before SwiftUI's update,
        // whose focus then comes as a change of its own.
        side.makeFirstResponder(nil)
        focused.value = false
        await TestWait.until(otherwise: { "first responder \(String(describing: side.firstResponder)), \(waits.value) waits" }) {
            (focused.value || side.firstResponder is NSTextView) && waits.value == 1
        }
        watch.invalidate()
        #expect(sut.handleKeyInSearch(MenuPanelTests.key(48))) // Tab out of it: the first row again
        #expect(keyboard.highlighted == first && first != nil)
        let before = waits.value
        released.value = true
        // Going on, it would give the field the focus back at once, then wait again.
        let since = ContinuousClock.now
        while waits.value == before, !(side.firstResponder is NSTextView), ContinuousClock.now - since < .milliseconds(500) {
            try? await Task.sleep(for: .milliseconds(5))
        }
        #expect(!(side.firstResponder is NSTextView))
        #expect(waits.value == before && keyboard.highlighted == first)
    }

    @Test("keys that move the side window's highlight let go of the keyboard's focus there (a row VoiceOver or a click gave it), so Space presses what's lit, one indicator at a time (app-controllers-3)")
    func sideKeysDropTheSideFocus() async throws {
        let sut = menuIgnoringAnApp()
        defer { sut.remove() }
        sut.close()
        sut.open() // on screen
        sut.perform(.openSide(.ignoredApps))
        let side = try #require(sut.sidePanel)
        await TestWait.until { !sut.model.sideKeyboard.rows.isEmpty } // its rows, as they register
        let focused = FocusTaker(frame: NSRect(x: 0, y: 0, width: 20, height: 20))
        side.contentView?.addSubview(focused)
        defer { focused.removeFromSuperview() }
        for code: UInt16 in [125, 48, 119] { // ↓, Tab, End
            #expect(side.makeFirstResponder(focused))
            #expect(sut.handleKey(MenuPanelTests.key(code)))
            #expect(side.firstResponder !== focused, "key \(code)")
        }
    }

    @Test("Option counts as held only alone (with Shift too), not with VoiceOver's Control-Option nor with Command (F2)")
    func optionAlone() {
        #expect(StatusMenuController.optionAlone(.option))
        #expect(StatusMenuController.optionAlone([.option, .shift]))
        #expect(!StatusMenuController.optionAlone([.option, .control]))
        #expect(!StatusMenuController.optionAlone([.option, .command]))
        #expect(!StatusMenuController.optionAlone([]))
    }

    @Test("while Option is held, the toolbar's Settings button shows as Diagnostics, by its name and its symbol in Settings' sidebar, and opens it (D1)")
    func settingsButtonWithOption() {
        let plain = MenuToolbarView.settingsButton(optionHeld: false), held = MenuToolbarView.settingsButton(optionHeld: true)
        #expect(plain.title == MenuToolbarView.settingsTitle && plain.symbol == "gearshape" && plain.command == .openSettings)
        #expect(held.title == SettingsPage.diagnostics.title && held.symbol == SettingsPage.diagnostics.symbol)
        #expect(held.command == .showDiagnostics)
    }

    @Test("Option-Return or Option-Space on the toolbar's Settings button, lit by the keys, opens Diagnostics, as an Option-click; with Option, no other key is the menu's (D1)")
    func optionReturnOpensDiagnostics() async throws {
        for space in [false, true] {
            let sut = makeController()
            defer { sut.remove() }
            sut.status = readyStatus()
            sut.open() // on screen: its controls register themselves
            let keyboard = sut.model.keyboard
            await TestWait.until { keyboard.rows.count > 1 && !keyboard.controls.values.contains { $0.frame == .zero } }
            #expect(!sut.handleKey(MenuPanelTests.key(125, flags: .option))) // Option-↓
            #expect(!sut.handleKey(MenuPanelTests.key(48, flags: .option))) // Option-Tab
            #expect(keyboard.highlighted == nil)
            let settingsButton = try #require(keyboard.rows.last?.first) // the toolbar's first
            keyboard.highlight(settingsButton)
            sut.model.isOptionHeld = true // as the flags' monitor sets it
            #expect(sut.handleKey(MenuPanelTests.key(space ? 49 : 36, flags: .option, characters: space ? "\u{A0}" : "\r")))
            await TestWait.until { log.calls.contains("diagnostics") }
            #expect(!log.calls.contains("settings"))
            log.calls.removeAll()
        }
    }

    @Test("among the players, Option-Return or Option-Space on an added app's row, lit by the keys, removes it after asking, as an Option-click; the highlight stays on the row as Option goes down and up (X1)")
    func optionReturnRemovesAddedApp() async throws {
        for space in [false, true] {
            let sut = makeController()
            defer { sut.remove() }
            var status = readyStatus()
            status.playerOptions = [
                Self.first,
                PlayerOption(bundleID: "com.example.checked", name: "Checked", appURL: URL(fileURLWithPath: "/Applications/Checked.app"),
                             kind: .checkedApp),
            ]
            status.chosenPlayerID = TestPlayers.first
            sut.status = status
            sut.open() // on screen: its rows register themselves
            sut.perform(.openSide(.players))
            let keyboard = sut.model.sideKeyboard
            // First, Checked, Add an App…, Add a Web App…
            await TestWait.until { keyboard.rows.count == 4 && !keyboard.controls.values.contains { $0.frame == .zero } }
            let checked = keyboard.rows[1][0]
            keyboard.highlight(checked)
            for held in [true, false, true] { // Option down, up and down again: the row redrawn, still lit
                sut.model.isOptionHeld = held
                await Task.yield()
                await TestWait.until { keyboard.rows.count == 4 }
                #expect(keyboard.highlighted == checked)
            }
            #expect(sut.handleKey(MenuPanelTests.key(space ? 49 : 36, flags: .option, characters: space ? "\u{A0}" : "\r")))
            await TestWait.until { log.calls.contains("remove com.example.checked") }
            #expect(!log.calls.contains("player com.example.checked"))
            log.calls.removeAll()
        }
    }
}

/// A control that takes the keyboard's focus, as a row VoiceOver's cursor or a click gave it.
private final class FocusTaker: NSView {
    override var acceptsFirstResponder: Bool { true }
}
