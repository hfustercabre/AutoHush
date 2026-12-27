import Foundation

/// Which of the panel's rows is an app's, as `PanelWay` and Player Check's
/// presses both tell it (a check passes a row only by AutoHush's rule): the
/// one showing its song, found whole in what the app shows (its windows'
/// titles, what it plays by AppleScript, its page's player bar) or, with no
/// song, its name; else the row it changed with before; else, pausing, the
/// only row playing while the app holds Now Playing. Never a row for a word
/// in common (a paused Deezer's "Another One Bites The Dust" was taken for
/// SoundCloud's for its "the").
package enum PanelRows {
    /// A text in lowercase, its letters and digits only, one space between
    /// words: "Song (Edit) - Artist" and "song edit artist" compare.
    static func normalized(_ text: String) -> String {
        text.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// A row's text without the times it may show, elapsed and remaining
    /// ("04:39 −05:21"), which change as the track plays: a remembered row
    /// is found again by the rest (2026-10-27: MacMusicPlayer's resumes
    /// failed, its row remembered with the time it was pressed at).
    package static func withoutTimes(_ text: String) -> String {
        text.replacing(/[\s\u{200E}\u{200F}]*[−-]?\d{1,2}(?::\d{2}){1,2}/, with: "")
    }

    /// A text with ", " where macOS joins it in its own language, as the Live
    /// Activity's song and artist are (SwiftUI's `comma`: Arabic, Hebrew,
    /// Chinese, Japanese); Control Center's table has no words for its own.
    static func withPlainCommas(_ text: String) -> String {
        ["\u{200F}، ", "\u{200F}, ", "、"].reduce(text) { $0.replacing($1, with: ", ") }
    }

    /// Whether two rows' texts are the same row's: the same but for their
    /// times (`withoutTimes`), or, `orAlbum`, for the album that one leaves
    /// out, as macOS 27.3's Live Activity does, and the comma its language
    /// joins them by (`withPlainCommas`). Two different albums, or two
    /// names with a dash of their own, are never the same row's.
    package static func isSame(_ one: String, _ other: String, orAlbum: Bool = AccessibilityNowPlayingPanel.isLiveActivity) -> Bool {
        // The direction mark ahead of a time too: 1.4.19 kept it in the row it remembered.
        let edges = CharacterSet.whitespaces.union(CharacterSet(charactersIn: "\u{200E}\u{200F}"))
        let (one, other) = (withoutTimes(one).trimmingCharacters(in: edges), withoutTimes(other).trimmingCharacters(in: edges))
        guard orAlbum else { return one == other }
        let (plain, otherPlain) = (withPlainCommas(one), withPlainCommas(other))
        return plain == otherPlain || leavesOutAlbum(plain, of: otherPlain) || leavesOutAlbum(otherPlain, of: plain)
    }

    /// Whether `text` is `full` with no album: "Song, Artist –" for "Song,
    /// Artist – Album" or, alone in Control Center, "Song, Artist"; or, with
    /// no artist, "Song" (or "Hello, Goodbye –", its comma its own) for
    /// "Song,  – Album".
    private static func leavesOutAlbum(_ text: String, of full: String) -> Bool {
        let bare = text.hasSuffix(" –") ? String(text.dropLast(2)) : text
        return bare != text && (full == bare || full.hasPrefix(text + " ")) || "\(full) ".hasPrefix("\(bare),  – ")
    }

    /// The row of `rows` with the `remembered` text: the very same, else the
    /// one that differs by its album (`orAlbum`, from macOS 27.3); `nil`
    /// when that's not one row.
    package static func rememberedRow(_ remembered: String, in rows: [PanelRow],
                                      orAlbum: Bool = AccessibilityNowPlayingPanel.isLiveActivity) -> PanelRow? {
        for orAlbum in orAlbum ? [false, true] : [false] {
            let same = rows.filter { isSame($0.text, remembered, orAlbum: orAlbum) }
            if !same.isEmpty { return same.count == 1 ? same[0] : nil }
        }
        return nil
    }

    /// A row's text without the elapsed and remaining times at its end, which
    /// Control Center shows when one app is alone in it ("Tone.m4a 00:03
    /// −04:57", a direction mark before the minus): never one in the song's
    /// own name ("4:33"), unlike `withoutTimes`.
    private static func withoutPlaybackTimes(_ text: String) -> String {
        text.replacing(/[\s\u{200E}\u{200F}]+\d{1,2}(?::\d{2}){1,2}[\s\u{200E}\u{200F}]+[−-]\d{1,2}(?::\d{2}){1,2}\s*$/, with: "")
    }

    /// What a row's song can be: its text up to each ", " ahead of
    /// " – <album>", since song and artist may both hold commas ("…(JAKE
    /// DILE REWORK), Jake Dile - Mixes, Bootlegs, Mashups – "); the whole
    /// text without one ("QuickTime Player"), and also with no album, its
    /// commas maybe all the song's ("Up, Down – ", no artist). A session
    /// with no song shows its app's name ("TIDAL,  – ").
    static func songs(ofRow row: String) -> [String] {
        let text = withoutPlaybackTimes(row)
        let end = text.range(of: " –", options: .backwards)?.lowerBound ?? text.endIndex
        var songs: [String] = [], from = text.startIndex
        while let comma = text.range(of: ", ", range: from..<end) {
            songs.append(String(text[..<comma.lowerBound]))
            from = comma.upperBound
        }
        let noAlbum = text[end...].allSatisfy { " –".contains($0) }
        if noAlbum, !songs.isEmpty, from < end { songs.append(String(text[..<end])) }
        return songs.isEmpty ? [text] : songs
    }

    /// The rows showing the app's song (found whole in `texts`) or, with no
    /// song, its name `appName`; `otherApps`' names aren't the app's song.
    package static func appRows(_ rows: [PanelRow], appName: String, otherApps: Set<String>, texts: [String]) -> [PanelRow] {
        let own = normalized(appName)
        let others = otherApps.filter { normalized($0) != own }
        return rows.filter { showsName($0, appName: appName) || showsSong($0, in: texts, otherApps: others) }
    }

    /// Whether `row` shows the app by its name (a session with no song).
    package static func showsName(_ row: PanelRow, appName: String) -> Bool {
        songs(ofRow: row.text).map(normalized).contains(normalized(appName))
    }

    /// Whether one of `texts` holds `row`'s song whole (three letters or
    /// more, and not one of `otherApps`' names): which of the app's texts
    /// told its row, for a log that names neither.
    package static func showsSong(_ row: PanelRow, in texts: [String], otherApps: Set<String>) -> Bool {
        let others = Set(otherApps.map(normalized))
        let haystack = texts.map { " \(normalized($0)) " }
        return songs(ofRow: row.text).map(normalized).contains { shown in
            shown.count >= 3 && !others.contains(shown) && haystack.contains { $0.contains(" \(shown) ") }
        }
    }

    /// The row to press for the app, showing Pause when `pausing`, else
    /// Play: its song's or name's; else the one it changed with before,
    /// `remembered` (`rememberedRow`); else, pausing, the
    /// only one playing when the app holds
    /// Now Playing. `asToggle`: whatever it shows, for a row that doesn't
    /// follow the app (`PlayerSetup.panelRowIsStale`), its song's, name's or
    /// remembered only. `nil` when that's not one row.
    package static func row(in rows: [PanelRow], pausing: Bool, appName: String, otherApps: Set<String>, texts: [String],
                            remembered: String?, holdsNowPlaying: Bool, asToggle: Bool = false) -> PanelRow? {
        let candidates = asToggle ? rows : rows.filter { $0.playing == pausing }
        let mine = appRows(candidates, appName: appName, otherApps: otherApps, texts: texts)
        if mine.count == 1 { return mine[0] }
        guard mine.isEmpty else { return nil }
        if let remembered, let same = rememberedRow(remembered, in: candidates) { return same }
        return !asToggle && pausing && holdsNowPlaying && candidates.count == 1 ? candidates[0] : nil
    }

    /// The app's own row when it doesn't follow the app: its sound says the
    /// app isn't as wanted yet (heard while `pausing`, silent while playing
    /// it), so the row is pressed as a toggle, as AutoHush presses such a row
    /// (`PlayerSetup.panelRowIsStale`). `nil` otherwise, or unmeasured.
    package static func staleRow(in rows: [PanelRow], pausing: Bool, heard: Bool?, appName: String, otherApps: Set<String>,
                                 texts: [String], remembered: String?) -> PanelRow? {
        guard heard == pausing else { return nil }
        return row(in: rows, pausing: pausing, appName: appName, otherApps: otherApps, texts: texts,
                   remembered: remembered, holdsNowPlaying: false, asToggle: true)
    }
}
