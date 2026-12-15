import AppKit
import SwiftUI
import UniformTypeIdentifiers
import AutoHushKit

/// The logs window's content: a search, how far back and which levels,
/// AutoHush's lines in a card, oldest first, then following new lines, and
/// Copy Logs and Save… at the foot. The lines are in English, as logged.
/// The keys' highlight (`LogsWindowController.keys`) goes through its
/// controls and its entries, one stop, as in Settings (R6, the user,
/// 2026-11-10: reach every control).
struct LogsView: View {
    @Bindable var model: LogsModel
    /// ↑ (-1) or ↓ (1) on the entries while the keys' highlight is on them:
    /// they scroll; `false` at that end (`LogsWindowController`).
    var scrollEntries: @MainActor (Int) -> Bool = { _ in false }
    /// The end of the entries, scrolled to on macOS 14 (`FollowsNewest`).
    static let bottom = "bottom"
    /// Open the pop-ups from the keys.
    @State private var rangePopUp = PopUpOpener()
    @State private var levelsPopUp = PopUpOpener()
    @FocusState private var followFocused: Bool
    /// VoiceOver's cursor on the follow switch brings the highlight (K5-1).
    @AccessibilityFocusState private var followHasVoiceOverCursor: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                SearchField(text: $model.search, results: SearchResults(count: model.shown.count, noMatch: emptyNote))
                Picker(selection: $model.range) {
                    ForEach(LogsModel.Range.allCases, id: \.self) { Text($0.title).tag($0) }
                } label: {
                    Text(verbatim: Self.rangeLabel)
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .buttonStyle(.borderless)
                .fixedSize()
                .opened(by: rangePopUp)
                // ← and → choose, Return or Space shows the choices, as Settings' pop-ups.
                .modifier(Highlightable(cornerRadius: 6, outset: 3, press: { rangePopUp.open() }, adjust: { step in
                    if let range = LogsModel.Range.allCases.stepping(from: model.range, by: step) { model.range = range }
                }, arrivalSpeech: PopUpOpener.arrivalSpeech(Self.rangeLabel) { model.range.title }))
                Picker(selection: $model.levels) {
                    ForEach(LogsModel.Levels.allCases, id: \.self) { Text($0.title).tag($0) }
                } label: {
                    Text(verbatim: Self.levelsLabel)
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .buttonStyle(.borderless)
                .fixedSize()
                .opened(by: levelsPopUp)
                .modifier(Highlightable(cornerRadius: 6, outset: 3, press: { levelsPopUp.open() }, adjust: { step in
                    if let levels = LogsModel.Levels.allCases.stepping(from: model.levels, by: step) { model.levels = levels }
                }, arrivalSpeech: PopUpOpener.arrivalSpeech(Self.levelsLabel) { model.levels.title }))
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 8)
            if !model.shown.isEmpty { columnTitles }
            lines
            BottomBar {
                // The switch and its title, one stop for the keys, as Settings' switch rows.
                HStack {
                    Toggle(isOn: $model.followsNewEntries) { Text(verbatim: Self.followTitle) }
                        .toggleStyle(PillToggleStyle())
                        .focused($followFocused)
                        .focusEffectDisabled() // the row's tint shows it
                        .accessibilityFocused($followHasVoiceOverCursor)
                    Text(verbatim: Self.followTitle)
                        .font(.appCallout)
                        .foregroundStyle(.appSecondary)
                        .accessibilityHidden(true) // the switch says it
                }
                .highlightableRow(isFocused: followFocused, press: { model.followsNewEntries.toggle() },
                                  voiceOverTarget: $followHasVoiceOverCursor)
                Spacer()
                Button(action: save) {
                    Text("Save…", tableName: "Logs", comment: "The logs window: button that saves the entries shown to a text file")
                }
                .buttonStyle(.chip)
                .disabled(model.shown.isEmpty)
                // "Copied" for a moment after a click, as Diagnostics' Copy Report.
                CopyButton(title: Text(verbatim: Self.copyTitle)) { model.text }
                    .disabled(model.shown.isEmpty)
            }
        }
        .font(.appBody)
        .frame(minWidth: LogsWindowController.minimumSize.width, minHeight: LogsWindowController.minimumSize.height)
    }

    /// What each column shows, above the card, in line with its rows; it
    /// stays while the entries scroll.
    private var columnTitles: some View {
        HStack(alignment: .firstTextBaseline, spacing: LogColumns.spacing) {
            Text(LogColumns.levelTitle).frame(width: LogColumns.shared.level)
            Text(LogColumns.timeTitle).frame(width: LogColumns.shared.time, alignment: .leading)
            Text(LogColumns.areaTitle).frame(width: LogColumns.shared.area, alignment: .leading)
            Text(LogColumns.messageTitle)
            Spacer(minLength: 0)
        }
        .font(.appCaption.weight(.semibold))
        .foregroundStyle(.appSecondary)
        .lineLimit(1)
        .padding(.horizontal, 20 + LogColumns.cardInset)
        .padding(.bottom, 4)
        .accessibilityElement(children: .combine)
    }

    /// The entries, newest at the bottom, following new ones while asked to.
    private var lines: some View {
        let shown = model.shown
        return ScrollView {
            VStack(spacing: 0) {
                Card {
                    if shown.isEmpty && model.isLoading {
                        ProgressView().controlSize(.small).frame(maxWidth: .infinity)
                    } else if shown.isEmpty {
                        Text(verbatim: emptyNote).foregroundStyle(.appSecondary)
                    } else {
                        LazyVStack(alignment: .leading, spacing: 10) {
                            // By time: as the oldest go and new ones come, the
                            // others keep their rows.
                            ForEach(shown.keyed(by: \.date)) { keyed in
                                if keyed.offset > 0 { CardDivider() }
                                LogRow(entry: keyed.element)
                            }
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
                // Below the card and its margin, so the newest entry shows whole.
                Color.clear.frame(height: 0).id(Self.bottom)
            }
            // Where the entries are, which macOS 14's follow reads (`FollowsNewest`).
            .background {
                if #available(macOS 15, *) { EmptyView() } else { MoreBelowReader.contentFrame }
            }
        }
        .modifier(FollowsNewest(newest: FollowsNewest.Newest(shown, opening: model.openings), follows: model.followsNewEntries))
        // One stop for the keys: ↑ and ↓ scroll them, then go on at their ends.
        .overlay { EntriesRing() }
        .modifier(Highlightable(lightsItself: true, scroll: scrollEntries))
    }

    /// The entries' outline while the keys are on them: over them, as a
    /// tint behind would be hidden by the card (a filled control's ring, P1).
    private struct EntriesRing: View {
        @Environment(\.showsKeyHighlight) private var isLit
        @Environment(\.keyHighlightByKeys) private var byKeys

        var body: some View {
            HighlightTint(isFocused: isLit, byKeys: byKeys, cornerRadius: 10, ring: true)
                .padding(.horizontal, 10)
                .padding(.vertical, 2)
        }
    }

    /// Opened at the newest entry, and following new ones while asked to:
    /// on macOS 15 by its scroll position (a few entries stay at the top),
    /// on macOS 14 by scrolling to the end's marker (`LogsView.bottom`).
    struct FollowsNewest: ViewModifier {
        /// What a new entry changes: how many show and the last one, as one
        /// coming while the oldest goes (24 hours on) leaves the count as it
        /// was (app-views-1, the bug hunt, 2026-11-10); and each opening of
        /// the window, so one opened again with nothing new logged shows the
        /// newest too (L-1 of 1.4.18's review, 2026-12-11).
        struct Newest: Equatable {
            let count: Int
            let last: LogEntry?
            let opening: Int

            init(_ shown: [LogEntry], opening: Int) {
                count = shown.count
                last = shown.last
                self.opening = opening
            }
        }

        /// How tall the entries are and which part of them shows: whether a
        /// change of height left the end behind, and whether the user moved.
        struct Extent: Equatable {
            let height: CGFloat
            let visibleStart: CGFloat
            let visibleEnd: CGFloat

            var showsEnd: Bool { visibleEnd >= height - 1 }

            /// The view rose more than the entries shrank: the user's move
            /// (a scroll, Home, Page Up), not SwiftUI keeping the rows in view.
            func movedUp(from old: Extent) -> Bool {
                old.visibleStart - visibleStart > max(0, old.height - height) + 1
            }

            /// From `old` to `self`: whether to scroll to the end again, and
            /// whether the end is still wanted. It's wanted once asked for,
            /// or once it showed and the entries grew past it, until it shows
            /// or the view moves up (the user's scroll, Home or Page Up:
            /// never pulled back); a rise no more than the entries shrank is
            /// SwiftUI keeping the rows in view, not a move. Then each change
            /// of height that leaves the end out of view scrolls again, also
            /// one that comes as an earlier scroll lands (F1, F2 and R2-1 of
            /// app-views-1's diff review, C-1 of 1.4.18's review, 2026-12-11). Leaving
            /// the end at the same height is the user's, however slowly (a
            /// trackpad's steps under a point: R2-2), unless the view itself
            /// changed size (the window made shorter: the end still wanted,
            /// as before R2-2; F2 of R2-2's review). A scroll that lands short
            /// of the end still wanted, aimed at it before the entries grew,
            /// scrolls again: no change of height may come after to do it (CI's
            /// macOS 15 stayed there, 2026-12-13).
            func follow(from old: Extent, wanted: Bool) -> (scroll: Bool, wanted: Bool) {
                if movedUp(from: old) || showsEnd { return (false, false) }
                let resized = abs((visibleEnd - visibleStart) - (old.visibleEnd - old.visibleStart)) > 0.5
                let wanted = wanted || (old.showsEnd && (height != old.height || resized))
                let landedShort = visibleStart - old.visibleStart > 0.5
                return (wanted && (height != old.height || landedShort), wanted)
            }
        }

        let newest: Newest
        let follows: Bool

        func body(content: Content) -> some View {
            if #available(macOS 15, *) {
                content.modifier(FollowsNewestByPosition(newest: newest, follows: follows))
            } else {
                ScrollViewReader { proxy in
                    content.modifier(FollowsNewestByFrames(newest: newest, follows: follows, proxy: proxy))
                }
            }
        }
    }

    /// macOS 14's: scrolls to the end's marker, and back to it as macOS
    /// 15's does when the entries grow after (the rows near the end
    /// measured taller, wrapping lines: it opened well above the newest,
    /// 2026-12-11), from where the entries are in their scroll view, as the
    /// menu's cue reads it (`MoreBelowReader`): no scroll geometry there.
    private struct FollowsNewestByFrames: ViewModifier {
        let newest: FollowsNewest.Newest
        let follows: Bool
        let proxy: ScrollViewProxy
        /// How tall the scroll view is.
        @State private var viewport: CGFloat = 0
        /// Where the entries are in it (`MoreBelowReader.ContentFrame`).
        @State private var contentFrame: CGRect?
        /// What showed last (`Extent.follow`).
        @State private var extent: FollowsNewest.Extent?
        /// The end asked for and not reached yet (`Extent.follow`).
        @State private var endWanted = true

        func body(content: Content) -> some View {
            content
                .defaultScrollAnchor(.bottom)
                .coordinateSpace(.named(MoreBelowReader.space))
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { viewport = $0; measured() }
                .onPreferenceChange(MoreBelowReader.ContentFrame.self) { frame in
                    MainActor.assumeIsolated { contentFrame = frame; measured() }
                }
                .onChange(of: newest) { if follows { toEnd() } }
                .onChange(of: follows) { _, follows in if follows { toEnd() } }
        }

        /// What shows now, from the last: back to the end when it should be.
        private func measured() {
            guard let frame = contentFrame, viewport > 0 else { return }
            let new = FollowsNewest.Extent(height: frame.height, visibleStart: -frame.minY, visibleEnd: viewport - frame.minY)
            guard let old = extent, old != new else { extent = new; return }
            extent = new
            let step = new.follow(from: old, wanted: endWanted)
            endWanted = step.wanted
            if follows && step.scroll { proxy.scrollTo(LogsView.bottom, anchor: .bottom) }
        }

        private func toEnd() {
            endWanted = true
            proxy.scrollTo(LogsView.bottom, anchor: .bottom)
        }
    }

    @available(macOS 15, *)
    private struct FollowsNewestByPosition: ViewModifier {
        let newest: FollowsNewest.Newest
        let follows: Bool
        /// Where the entries are scrolled to: the newest, at first.
        @State private var position = ScrollPosition(edge: .bottom)
        /// The end asked for and not reached yet (`Extent.follow`).
        @State private var endWanted = true

        func body(content: Content) -> some View {
            content
                .scrollPosition($position)
                .defaultScrollAnchor(.bottom, for: .initialOffset)
                .defaultScrollAnchor(.top, for: .alignment)
                .onChange(of: newest) { if follows { toEnd() } }
                .onChange(of: follows) { _, follows in if follows { toEnd() } }
                // Back to the end while following when the entries grow after
                // the scroll to it: on macOS 15 the lines load once the
                // window shows and the rows are measured as they come into
                // view (app-views-1 failed in CI's macOS 15 until this,
                // 2026-12-11, and until a scroll landing short scrolled
                // again, 2026-12-13).
                .onScrollGeometryChange(for: FollowsNewest.Extent.self) { FollowsNewest.Extent($0) } action: { old, new in
                    let step = new.follow(from: old, wanted: endWanted)
                    endWanted = step.wanted
                    if follows && step.scroll { position.scrollTo(edge: .bottom) }
                }
        }

        private func toEnd() {
            endWanted = true
            position.scrollTo(edge: .bottom)
        }
    }

    private var emptyNote: String {
        let query = model.search.trimmingCharacters(in: .whitespaces)
        if !query.isEmpty {
            return String(localized: "No entries match “\(query)”.",
                          table: "Logs", comment: "The logs window, when the search finds nothing; %@ is what was typed")
        }
        if model.levels == .problems {
            return String(localized: "No problems were logged.", table: "Logs", comment: "The logs window, showing problems only, when there are none")
        }
        return String(localized: "Nothing was logged yet.", table: "Logs", comment: "The logs window, while AutoHush has logged nothing in the time shown")
    }

    private static var rangeLabel: String {
        String(localized: "Time range", table: "Logs", comment: "The logs window: VoiceOver's name of the pop-up that chooses how far back the logs go (This Launch, Last 24 Hours)")
    }

    private static var levelsLabel: String {
        String(localized: "Levels", table: "Logs", comment: "The logs window: VoiceOver's name of the pop-up that chooses which entries show (All Levels, Problems Only)")
    }

    private static var followTitle: String {
        String(localized: "Follow new entries", table: "Logs", comment: "The logs window: switch at its foot; on, the list scrolls to each new entry as AutoHush logs it")
    }

    private static var copyTitle: String {
        String(localized: "Copy Logs", table: "Logs", comment: "The logs window: button that puts the entries shown on the clipboard")
    }

    private func save() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = LogsWindowController.title + ".txt"
        panel.allowedContentTypes = [.plainText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try model.text.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            InfoAlert.show(String(localized: "Couldn’t Save the Logs", table: "Logs", comment: "Alert title, when the logs window's Save… failed"),
                           error.localizedDescription)
        }
    }
}

extension LogsModel.Range {
    var title: String {
        switch self {
        case .thisLaunch:
            String(localized: "This Launch", table: "Logs", comment: "The logs window's time pop-up: the entries since AutoHush last opened (at most its last 24 hours)")
        case .last24Hours:
            String(localized: "Last 24 Hours", table: "Logs", comment: "The logs window's time pop-up: the entries of the last 24 hours, earlier launches included")
        }
    }
}

extension LogsModel.Levels {
    var title: String {
        switch self {
        case .all:
            String(localized: "All Levels", table: "Logs", comment: "The logs window's level pop-up: every entry")
        case .problems:
            String(localized: "Problems Only", table: "Logs", comment: "The logs window's level pop-up: only the entries that logged an error")
        }
    }
}

@available(macOS 15, *)
private extension LogsView.FollowsNewest.Extent {
    /// What the entries' scroll view tells: their height and the part shown.
    init(_ geometry: ScrollGeometry) {
        self.init(height: geometry.contentSize.height,
                  visibleStart: geometry.visibleRect.minY, visibleEnd: geometry.visibleRect.maxY)
    }
}
