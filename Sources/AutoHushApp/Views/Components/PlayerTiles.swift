import AutoHushKit
import SwiftUI

/// The media players as tiles, three a row, in one card: the apps under
/// "Supported Apps", the apps added through a check under "Other Apps" (E3),
/// then the Safari web apps under their heading; each of the last two groups
/// with a tile that adds one. A tile is a chip: the player's icon, then its name
/// with what a row would say under it, shorter. The chosen (or picked)
/// player's tile is on macOS's selection color, its text white (S1,
/// 2026-11-02), even while AntiDot mode keeps it from being chosen (an app
/// only its sound tells about).
/// Settings → Media Player and the welcome window show them; the menu keeps
/// its rows. Without `maxVisibleRows` (Settings → Media Player), each group
/// is a card of its own, its title and note above it, as System Settings'
/// sections (the user, 2026-10-17: H3 with H2's notes).
///
/// With `maxVisibleRows`, the card shows that many rows of tiles at most,
/// counting both groups (fewer when its window has less room), and they
/// scroll inside it past them (the card stays put: scrolled itself, its
/// rounded corners would be clipped); while
/// `holdsHeight`, it keeps the height it has (a search narrowing the tiles
/// doesn't shrink the window). The arrow keys' highlight scrolls into view
/// there, above the fade at the bottom (A4c).
struct PlayerTiles: View {
    let options: [PlayerOption]
    /// The chosen or picked player, on the selection color.
    let selection: String?
    /// A click on an installed player, or on a suggested web app (which then
    /// opens "Add a Web App" filled in).
    let onSelect: (PlayerOption) -> Void
    /// A double-click on a tile (the welcome window: it picks the player and
    /// continues); `nil`: a double-click is two clicks.
    var onChoose: ((PlayerOption) -> Void)?
    let onAddWebApp: () -> Void
    /// "Add an App…": checks an app and adds it.
    var onAddApp: () -> Void = {}
    /// An app added with Add an App: its × (under the pointer, or with the
    /// keyboard on its tile) or its right-click menu removes it, once the
    /// user confirms (R2, the user's pick, 2026-10-15).
    var onRemove: ((PlayerOption) -> Void)?
    var maxVisibleRows: Int?
    var holdsHeight = false
    /// What was typed, for the note when nothing matches.
    var search = ""

    static let columns = 3
    /// Every tile is this tall, with or without a word under its name, so
    /// the rows are even and the visible rows can be counted.
    static let tileHeight: CGFloat = 44
    static let rowSpacing: CGFloat = 8
    static let iconSize: CGFloat = 24

    @State private var appsTop: CGFloat = 0
    @State private var otherAppsTop: CGFloat = 0
    @State private var webAppsTop: CGFloat = 0
    @State private var contentHeight: CGFloat = 0
    /// The tiles' height as last shown while not held: the one a search
    /// keeps (`holdsHeight`). Worked out again then, it would mix the
    /// narrowed counts with the last layout's measures.
    @State private var shownHeight: CGFloat?
    /// How far down the welcome window's tiles show (`MoreBelow`).
    @State private var reach: ScrollReach?

    private var apps: [PlayerOption] { options.filter { $0.kind == .app } }
    private var checkedApps: [PlayerOption] { options.filter { $0.kind == .checkedApp } }
    private var webApps: [PlayerOption] { options.filter { $0.kind == .safariWebApp } }

    /// What an add tile adds.
    private enum Adds { case app, webApp }

    var body: some View {
        if let maxVisibleRows { card(rows: maxVisibleRows) } else { sections }
    }

    /// Each group in a card of its own (in Settings, a section of its form),
    /// its title, badge and note above it.
    @ViewBuilder private var sections: some View {
        if apps.isEmpty && checkedApps.isEmpty && webApps.isEmpty && !search.isEmpty {
            Text(verbatim: PlayerOption.noMatchNote(search)).foregroundStyle(.appSecondary)
        }
        if !apps.isEmpty {
            Card(Text(verbatim: PlayerOption.supportedAppsHeading)) { grid(apps, adds: nil) }
        }
        Card(Text(verbatim: PlayerOption.otherAppsHeading), badge: OtherAppsHeading.badge(isEmpty: checkedApps.isEmpty),
             note: Text(verbatim: OtherAppsHeading.note(isEmpty: checkedApps.isEmpty))) {
            grid(checkedApps, adds: .app)
        }
        Card(Text(verbatim: PlayerOption.webAppsHeading), badge: PlayerOption.experimentalBadge,
             note: Text(verbatim: PlayerOption.webAppsNote)) {
            grid(webApps, adds: .webApp)
        }
    }

    /// All the groups in one card, scrolling past `rows` rows of tiles (the welcome window).
    private func card(rows: Int) -> some View {
        Card {
            // Past its rows, the last ones fade over a chevron while more
            // is below, as in the menu (U4, the user, 2026-10-20).
            let moreBelow = reach?.moreBelow == true
            let visible = visibleHeight(rows: rows)
            let height = holdsHeight ? shownHeight ?? visible : visible
            ScrollViewReader { scroller in
                ScrollView {
                    groups.coordinateSpace(.named(Self.space))
                        .onGeometryChange(for: CGFloat.self, of: \.size.height) { contentHeight = $0 }
                        .fadesOutBelow(reach, moreBelow: moreBelow)
                        // A tile the keys go to shows whole, above the fade and its chevron.
                        .environment(\.highlightRevealRoom, MoreBelow.fadeHeight)
                }
                .showsMoreBelow($reach, moreBelow: moreBelow)
                .revealsKeyHighlight(with: scroller)
            }
            // Less tall when the page has less room (a short screen:
            // `PlayerChooserView`'s limit), down to a row.
            .frame(minHeight: min(Self.tileHeight, height), idealHeight: height, maxHeight: height)
            .onGeometryChange(for: CGFloat.self, of: \.size.height) { if !holdsHeight { shownHeight = $0 } }
        }
    }

    private nonisolated static let space = "PlayerTiles"

    /// The groups' tiles under their headings, spaced as a card's rows.
    private var groups: some View {
        VStack(alignment: .leading, spacing: 10) {
            if apps.isEmpty && checkedApps.isEmpty && webApps.isEmpty && !search.isEmpty {
                Text(verbatim: PlayerOption.noMatchNote(search)).foregroundStyle(.appSecondary)
            }
            if !apps.isEmpty {
                SectionLabel(Text(verbatim: PlayerOption.supportedAppsHeading))
                    .accessibilityAddTraits(.isHeader)
                grid(apps, adds: nil)
                    .onGeometryChange(for: CGFloat.self, of: { $0.frame(in: .named(Self.space)).minY }) { appsTop = $0 }
                CardDivider()
            }
            OtherAppsHeading(isEmpty: checkedApps.isEmpty)
            grid(checkedApps, adds: .app)
                .onGeometryChange(for: CGFloat.self, of: { $0.frame(in: .named(Self.space)).minY }) { otherAppsTop = $0 }
            CardDivider()
            WebAppsHeading()
            grid(webApps, adds: .webApp)
                .onGeometryChange(for: CGFloat.self, of: { $0.frame(in: .named(Self.space)).minY }) { webAppsTop = $0 }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// A group's tiles, then why the dimmed one the keys are on is dimmed
    /// (A13a): under the group, as one under a tile would break its row.
    /// Every tile made, not only those near the view as a lazy grid makes
    /// them: the keys reach only the ones made (End, Page Down; K3-3 of
    /// 11-11), and there are a few dozen at most.
    private func grid(_ options: [PlayerOption], adds: Adds?) -> some View {
        HighlightReasonCaption {
            TileColumns(columns: Self.columns, spacing: 8, rowSpacing: Self.rowSpacing) {
                ForEach(options) { tile($0) }
                if let adds { addTile(adds) }
            }
        }
    }

    /// The tiles as tall as their first `rows` rows, counting each group's
    /// in turn (with their headings between), a little of the next row's
    /// room under them; all of them when there are no more.
    private func visibleHeight(rows: Int) -> CGFloat {
        let groups = (apps.isEmpty ? [] : [(rows: Self.rowCount(apps.count), top: appsTop)])
            + [(rows: Self.rowCount(checkedApps.count + 1), top: otherAppsTop), // the add tiles
               (rows: Self.rowCount(webApps.count + 1), top: webAppsTop)]
        return Self.visibleHeight(rows: rows, groups: groups, contentHeight: contentHeight)
    }

    /// The same for `groups`, each its rows and where its tiles start, in
    /// tiles `contentHeight` tall in all (0 until measured).
    static func visibleHeight(rows: Int, groups: [(rows: Int, top: CGFloat)], contentHeight: CGFloat) -> CGFloat {
        guard groups.map(\.rows).reduce(0, +) > rows, contentHeight > 0 else { return contentHeight }
        var left = rows
        var bottom = contentHeight
        for group in groups {
            if left <= group.rows {
                bottom = group.top + height(ofRows: left)
                break
            }
            left -= group.rows
        }
        return min(contentHeight, bottom + rowSpacing + 12)
    }

    static func rowCount(_ tiles: Int) -> Int { (tiles + columns - 1) / columns }

    static func height(ofRows rows: Int) -> CGFloat {
        rows > 0 ? CGFloat(rows) * tileHeight + CGFloat(rows - 1) * rowSpacing : 0
    }

    /// A player: its icon, then its name with what a row would say under it
    /// (Click to add, Untested, Not installed, Muted only); on the selection
    /// color once chosen. Dimmed while it can't be chosen; in AntiDot
    /// mode, an app only its sound tells about says why in its help tag and
    /// VoiceOver hint, and under its group while the keys are on it. An app added with Add an App shows a × under the
    /// pointer or the keyboard, and can be removed from its right-click menu.
    @ViewBuilder private func tile(_ option: PlayerOption) -> some View {
        let button = tileButton(option)
        let explained = Group {
            if option.isInstalled && option.isUnavailableInAntiDotMode {
                // Outside the disabled button, so the help tag still shows.
                button
                    .help(option.antiDotModeReason)
                    .accessibilityHint(Text(verbatim: option.antiDotModeReason))
                    .highlightReason(option.antiDotModeReason)
            } else if !option.isClickable {
                // Not installed: a cut name's help tag from outside the
                // disabled button, where it shows.
                button.cutTextHelp()
            } else {
                button
            }
        }
        if option.kind == .checkedApp, let onRemove {
            RemovableTile(name: option.name) { onRemove(option) } content: { explained }
        } else {
            explained
        }
    }

    private func tileButton(_ option: PlayerOption) -> some View {
        let isSelected = option.bundleID == selection && option.isInstalled
        return Button { onSelect(option) } label: {
            HStack(spacing: 8) {
                Image(nsImage: option.icon(size: Self.iconSize))
                    .resizable()
                    .frame(width: Self.iconSize, height: Self.iconSize)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    // A long name takes two lines where the tile is narrow (T1, the user, 2026-10-18),
                    // broken only between words (or after a hyphen inside one, "Hi-Res"), a dash
                    // kept with the word before it (D-8's B2, the user, 2026-12-04).
                    let name = option.name.dashesKeptWithWordBefore
                    Text(verbatim: name).font(.appCallout).lineLimit(2).minimumScaleFactor(0.85)
                        .truncationHelp(name, font: .appCallout, minimumScale: 0.85)
                        .accessibilityLabel(Text(verbatim: option.spokenName(among: options)))
                        // Never hyphenated: SwiftUI hyphenates in some languages (German), not in
                        // English. Here, so the help tag's measure wraps as the name does. A name
                        // in another script (Thai…) keeps that script's line height and breaks (K3-1).
                        .typesettingLanguage(Self.unhyphenated, isEnabled: name.hasOnlyLatinGreekOrCyrillicLetters)
                    note(option, isSelected: isSelected)
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(isSelected ? AnyShapeStyle(.onSelection) : AnyShapeStyle(.primary))
            .padding(.horizontal, Self.inset)
            .frame(maxWidth: .infinity)
            .frame(height: Self.tileHeight)
            .chosenOutline(isSelected)
        }
        .buttonStyle(ChipButtonStyle(cornerRadius: 10)) // lights up under the pointer; dims while disabled
        // Beside the click, which picks it first (U4b, the user, 2026-11-02).
        .simultaneousGesture(TapGesture(count: 2).onEnded { onChoose?(option) }, including: onChoose == nil ? .subviews : .all)
        .disabled(!option.isClickable)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// Under its name; white, as the name, on a chosen tile.
    @ViewBuilder private func note(_ option: PlayerOption, isSelected: Bool) -> some View {
        let style = isSelected ? AnyShapeStyle(.onSelection) : AnyShapeStyle(.appSecondary)
        if option.webAddress != nil {
            Text(verbatim: PlayerOption.clickToAddLabel)
                .font(.appCaption).foregroundStyle(style).lineLimit(1)
        } else if option.isUntested {
            HeadingBadge(text: PlayerOption.untestedBadge, onSelection: isSelected)
        } else if !option.isInstalled {
            Text(verbatim: PlayerOption.notInstalledLabel).font(.appCaption).foregroundStyle(style).lineLimit(1)
        } else if option.isUnavailableInAntiDotMode {
            Text(verbatim: PlayerOption.antiDotModeTileLabel).font(.appCaption).foregroundStyle(style).lineLimit(1)
        } else if option.pausesByMuting {
            Text(verbatim: PlayerOption.mutedOnlyLabel).font(.appCaption).foregroundStyle(style).lineLimit(1)
        }
    }

    /// A name's typesetting language: one SwiftUI doesn't hyphenate.
    private static let unhyphenated = Locale.Language(identifier: "en")

    /// The room inside a tile, before its icon.
    private static let inset: CGFloat = 6

    /// The last tile of the other apps (checks an app and adds it) and of
    /// the Safari web apps (adds one).
    private func addTile(_ adds: Adds) -> some View {
        Button(action: adds == .app ? onAddApp : onAddWebApp) {
            HStack(spacing: 8) {
                Image(systemName: "plus")
                    .font(.body.weight(.medium))
                    .frame(width: Self.iconSize, height: Self.iconSize)
                    .accessibilityHidden(true)
                Text("Add…", comment: "The last tile of the Safari web apps and of the other apps (Settings → Media Player, the welcome window): adds a website as a web app, or checks an app and adds it")
                    .font(.appCallout)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .foregroundStyle(.appSecondary)
            .padding(.horizontal, Self.inset)
            .frame(maxWidth: .infinity)
            .frame(height: Self.tileHeight)
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(ChipButtonStyle(cornerRadius: 10))
        .accessibilityLabel(Text(verbatim: adds == .app ? PlayerOption.addAppTitle : PlayerOption.addWebAppTitle))
    }
}

/// Tiles in `columns` columns as wide as each other, row by row, each row
/// as tall as its tallest, as a grid of flexible columns lays them out.
private struct TileColumns: Layout {
    let columns: Int
    let spacing: CGFloat
    let rowSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? CGFloat(columns) * (subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0)
            + CGFloat(columns - 1) * spacing
        let heights = rowHeights(subviews, columnWidth: columnWidth(width))
        return CGSize(width: width, height: heights.reduce(0, +) + CGFloat(max(heights.count - 1, 0)) * rowSpacing)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let width = columnWidth(bounds.width)
        let heights = rowHeights(subviews, columnWidth: width)
        var top = bounds.minY
        for (row, height) in heights.enumerated() {
            for column in 0..<columns {
                let index = row * columns + column
                guard subviews.indices.contains(index) else { break }
                let center = CGPoint(x: bounds.minX + CGFloat(column) * (width + spacing) + width / 2, y: top + height / 2)
                subviews[index].place(at: center, anchor: .center, proposal: ProposedViewSize(width: width, height: height))
            }
            top += height + rowSpacing
        }
    }

    private func columnWidth(_ width: CGFloat) -> CGFloat {
        max(0, (width - CGFloat(columns - 1) * spacing) / CGFloat(columns))
    }

    private func rowHeights(_ subviews: Subviews, columnWidth: CGFloat) -> [CGFloat] {
        stride(from: 0, to: subviews.count, by: columns).map { start in
            subviews[start..<min(start + columns, subviews.count)]
                .map { $0.sizeThatFits(ProposedViewSize(width: columnWidth, height: nil)).height }.max() ?? 0
        }
    }
}

/// An added app's tile with a × in its corner while the pointer is over it,
/// or the keyboard is on it or its × (the arrow keys' highlight or Tab's,
/// or the focus with keyboard navigation on), which removes it once confirmed, as Delete
/// does there; its right-click menu and VoiceOver have it too.
private struct RemovableTile<Content: View>: View {
    let name: String
    let remove: () -> Void
    @ViewBuilder let content: Content
    @State private var isHovered = false
    /// The arrow keys' highlight is on it.
    @State private var isHighlighted = false
    @FocusState private var focus: Focus?

    private enum Focus { case tile, remove }

    var body: some View {
        content
            .environment(\.highlightRemoval, HighlightRemoval(remove: remove, lit: { isHighlighted = $0 }))
            .focused($focus, equals: .tile)
            .onKeyPress(keys: [.delete, .deleteForward]) { _ in
                remove()
                return .handled
            }
            .overlay(alignment: .topTrailing) {
                if isHovered || isHighlighted || focus != nil {
                    Button(action: remove) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title3)
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.onSelection, .appSecondary)
                    }
                    .buttonStyle(.plain)
                    .focused($focus, equals: .remove)
                    .help(PlayerOption.removeTitle(name))
                    .accessibilityLabel(Text(verbatim: PlayerOption.removeTitle(name)))
                    .offset(x: 5, y: -5)
                }
            }
            .onHover { isHovered = $0 }
            .contextMenu { Button(PlayerOption.removeTitle(name), action: remove) }
            .accessibilityAction(named: Text(verbatim: PlayerOption.removeTitle(name)), remove)
    }
}
