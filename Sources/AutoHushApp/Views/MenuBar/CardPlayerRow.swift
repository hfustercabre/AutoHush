import SwiftUI

/// The card's last row (H4, the user's pick, 2026-10-25, in place of the
/// Media Player part under the card): "Change Player", or "Choose Player"
/// while none is chosen, between a list symbol and a chevron. As Ignored
/// Apps' row, a click or the pointer resting on it opens the players in a
/// side window beside the menu, level with it, and it's lit while that's
/// open; resting on the rest of the card closes it, as another part does.
/// Its own button: a click on it doesn't turn Auto-Pause on or off.
struct CardPlayerRow: View {
    let model: StatusMenuModel

    var body: some View {
        let open = { model.perform(.openSide(.players)) }
        Button(action: open) {
            // The chevron toward the side window, in the accent color as
            // Ignored Apps' (the user, 2026-10-21).
            ChevronRowLabel(symbol: "music.note.list",
                            title: model.status.chosenPlayer == nil ? Self.chooseTitle : Self.changeTitle)
                .font(.appCallout)
        }
        .buttonStyle(.plain)
        .modifier(HighlightableControl(cornerRadius: 6, outset: 4, isLit: model.isChoosingPlayer, press: open, opensSide: true,
                                       focusRequests: model.sideRowFocusRequests[.players, default: 0]))
        .onHover { inside in
            model.perform(.hoverSideRow(.players, inside))
            // Off the row, the pointer is on the rest of the card (or past it).
            model.perform(.pointerEntered(inside ? .playerRow : .card))
        }
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { model.sideRowTops[.players] = $0 }
        .accessibilityValue(model.isChoosingPlayer ? AccessibilityText.expanded : AccessibilityText.collapsed)
    }

    static var changeTitle: String {
        String(localized: "Change Player", table: "Menu", comment: "The menu: the last row of the card at the top, under the media player's name; opens every player beside the menu, to choose another. Also VoiceOver’s name for Settings → General’s Change… button beside the media player")
    }

    static var chooseTitle: String {
        String(localized: "Choose Player", table: "Menu", comment: "The menu: the last row of the card at the top while no media player is chosen; opens every player beside the menu. Also VoiceOver’s name for Settings → Diagnostics’ and General’s Choose… buttons")
    }
}
