import Testing
@testable import CheckedPlayers

@Suite("PanelRows")
struct PanelRowsTests {
    private let rows = [
        PanelRow(text: "I Worry Too Much, Egotist – I Worry Too Much", playing: true),
        PanelRow(text: "Another One Bites The Dust, Queen – The Game", playing: false),
        PanelRow(text: "QuickTime Player", playing: true),
    ]

    @Test("a row's song: its text up to each comma before the album; the whole text too with no album, its commas maybe all its own")
    func songs() {
        #expect(PanelRows.songs(ofRow: "Song (Edit), Artist, Other – Album") == ["Song (Edit)", "Song (Edit), Artist"])
        #expect(PanelRows.songs(ofRow: "QuickTime Player") == ["QuickTime Player"])
        #expect(PanelRows.songs(ofRow: "Up, Down – ") == ["Up", "Up, Down"]) // the Live Activity's
        #expect(PanelRows.songs(ofRow: "Up, Down 00:03 \u{200E}−04:57") == ["Up", "Up, Down"]) // Control Center's, alone
        #expect(PanelRows.songs(ofRow: "TIDAL,  – ") == ["TIDAL"])
        #expect(PanelRows.normalized("Song (Edit) - Artist") == "song edit artist")
    }

    @Test("the app's row shows its song, found whole in what it shows, or its name; never a word in common")
    func appRows() {
        let spotify = PanelRows.appRows(rows, appName: "Spotify", otherApps: ["QuickTime Player"],
                                        texts: ["I Worry Too Much — Egotist"])
        #expect(spotify.map(\.text) == ["I Worry Too Much, Egotist – I Worry Too Much"])
        let quickTime = PanelRows.appRows(rows, appName: "QuickTime Player", otherApps: [], texts: [])
        #expect(quickTime.map(\.text) == ["QuickTime Player"])
        // "the" alone isn't SoundCloud's song.
        #expect(PanelRows.appRows(rows, appName: "SoundCloud", otherApps: [], texts: ["the"]).isEmpty)
        // Another app's name isn't this app's song.
        #expect(PanelRows.appRows(rows, appName: "VLC", otherApps: ["QuickTime Player"], texts: ["QuickTime Player"]).isEmpty)
    }

    /// Qobuz's own row, showing paused, and another app's playing.
    private let qobuzRows = [PanelRow(text: "Qobuz,  – ", playing: false), PanelRow(text: "Song, Artist – Album", playing: true)]

    @Test("as a toggle, the app's own row is pressed whatever it shows")
    func asToggle() {
        let own = PanelRows.row(in: qobuzRows, pausing: true, appName: "Qobuz", otherApps: [], texts: [], remembered: nil, holdsNowPlaying: true,
                                asToggle: true)
        #expect(own == qobuzRows[0])
        // Not as a toggle, its row showing paused isn't one to press to pause it.
        #expect(PanelRows.row(in: qobuzRows, pausing: true, appName: "Qobuz", otherApps: [], texts: [], remembered: nil,
                              holdsNowPlaying: false) == nil)
    }

    @Test("as a toggle, the only row playing isn't pressed")
    func asToggleNeverTheOnlyOnePlaying() {
        #expect(PanelRows.row(in: [qobuzRows[1]], pausing: true, appName: "Qobuz", otherApps: [], texts: [], remembered: nil, holdsNowPlaying: true,
                              asToggle: true) == nil)
    }

    @Test("a row that doesn't follow its app is one while its sound says otherwise")
    func staleRow() {
        // Its row shows paused while it's heard (pausing), or playing while it's silent (playing it): stale.
        func stale(pausing: Bool, heard: Bool?) -> PanelRow? {
            PanelRows.staleRow(in: qobuzRows, pausing: pausing, heard: heard, appName: "Qobuz", otherApps: [], texts: [], remembered: nil)
        }
        #expect(stale(pausing: true, heard: true) == qobuzRows[0] && stale(pausing: false, heard: false) == qobuzRows[0])
        #expect(stale(pausing: true, heard: false) == nil && stale(pausing: false, heard: true) == nil && stale(pausing: true, heard: nil) == nil)
    }

    @Test("the row to press: its song's, else the one it changed with before, else the only one playing while it holds Now Playing")
    func row() {
        #expect(PanelRows.row(in: rows, pausing: false, appName: "Spotify", otherApps: [], texts: ["Another One Bites The Dust"],
                              remembered: nil, holdsNowPlaying: false)?.text == "Another One Bites The Dust, Queen – The Game")
        #expect(PanelRows.row(in: rows, pausing: false, appName: "Deezer", otherApps: [], texts: [],
                              remembered: "Another One Bites The Dust, Queen – The Game", holdsNowPlaying: false) != nil)
        let onePlaying = [PanelRow(text: "Some Song, Someone – Album", playing: true)]
        #expect(PanelRows.row(in: onePlaying, pausing: true, appName: "Deezer", otherApps: [], texts: [],
                              remembered: nil, holdsNowPlaying: true) == onePlaying[0])
        #expect(PanelRows.row(in: onePlaying, pausing: true, appName: "Deezer", otherApps: [], texts: [],
                              remembered: nil, holdsNowPlaying: false) == nil)
        // Two rows playing and nothing to tell them apart: none.
        #expect(PanelRows.row(in: onePlaying + [PanelRow(text: "Other, X – Y", playing: true)], pausing: true, appName: "Deezer",
                              otherApps: [], texts: [], remembered: nil, holdsNowPlaying: true) == nil)
        // Two rows showing its song (another app may play it too): none, not the one it changed with.
        let twice = [PanelRow(text: "Some Song, Someone – Album", playing: false), PanelRow(text: "Some Song, Someone – Live", playing: false)]
        #expect(PanelRows.row(in: twice, pausing: false, appName: "Deezer", otherApps: [], texts: ["Some Song — Someone"],
                              remembered: twice[0].text, holdsNowPlaying: false) == nil)
    }

    @Test("macOS 14's panel: a row is a text and the Play or Pause after it, telling whether it plays, in Control Center's words; nothing else is")
    func flatRows() {
        // Each element as its attributes.
        let children: [[String: String]] = [
            ["AXRole": "AXButton", "AXDescription": "Play"], // no text before it
            ["AXRole": "AXStaticText", "AXValue": "Some Song, Someone – Album"],
            ["AXRole": "AXButton", "AXDescription": "Pause"],
            ["AXRole": "AXButton", "AXDescription": "Next"],
            ["AXRole": "AXStaticText", "AXValue": "Other, Someone Else – Live"],
            ["AXRole": "AXImage"],
            ["AXRole": "AXButton", "AXDescription": "Reproducir"], // Control Center in Spanish
            ["AXRole": "AXButton", "AXDescription": "Siguiente"],
        ]
        let rows = AccessibilityNowPlayingPanel.flatRows(in: children, words: (play: ["play", "reproducir"], pause: ["pause", "pausa"])) { $0[$1] }
        #expect(rows.map { $0.row } == [PanelRow(text: "Some Song, Someone – Album", playing: true),
                                        PanelRow(text: "Other, Someone Else – Live", playing: false)])
        #expect(rows.map { $0.button["AXDescription"] } == ["Pause", "Reproducir"])
    }

    @Test("macOS 27.3's Live Activity: a song and its artist are two texts, said as Control Center says a row with no album")
    func liveActivityRows() {
        let children: [[String: String]] = [
            ["AXRole": "AXStaticText", "AXValue": "Song – Remix"],
            ["AXRole": "AXStaticText", "AXValue": "Test Artist"],
            ["AXRole": "AXButton", "AXDescription": "Pause"],
            ["AXRole": "AXButton", "AXDescription": "Skip forward 10 seconds"],
            ["AXRole": "AXStaticText", "AXValue": "Alone"], // no artist, and opened alone: with a slider and Previous
            ["AXRole": "AXSlider", "AXValue": "0.5"],
            ["AXRole": "AXButton", "AXDescription": "Previous"],
            ["AXRole": "AXButton", "AXDescription": "Play"],
        ]
        let rows = AccessibilityNowPlayingPanel.flatRows(in: children, words: (play: ["play"], pause: ["pause"])) { $0[$1] }
        #expect(rows.map { $0.row } == [PanelRow(text: "Song – Remix, Test Artist – ", playing: true), PanelRow(text: "Alone", playing: false)])
        // Told by its song, which holds a dash of its own.
        #expect(PanelRows.appRows(rows.map(\.row), appName: "Jukebox", otherApps: [], texts: ["Song - Remix"]) == [rows[0].row])
    }

    @Test("macOS 27.3's Live Activity with one app in it: its song and artist, or its song alone, are one element's description, read there only, however macOS's language joins them")
    func liveActivityRowAlone() {
        // As measured on 27.3.1, 2026-12-27.
        func rows(_ said: String?, button: String = "Pause", inLiveActivity: Bool = true) -> [PanelRow] {
            var song = ["AXRole": "AXUnknown"]
            song["AXDescription"] = said
            let children: [[String: String]] = [
                song,
                ["AXRole": "AXSlider", "AXIdentifier": "track.progress", "AXDescription": "Track Position", "AXValue": "0.0034"],
                ["AXRole": "AXButton", "AXDescription": "Previous"],
                ["AXRole": "AXButton", "AXDescription": button],
                ["AXRole": "AXButton", "AXDescription": "Next"],
            ]
            return AccessibilityNowPlayingPanel.flatRows(in: children, words: (play: ["play"], pause: ["pause"]),
                                                         inLiveActivity: inLiveActivity) { $0[$1] }.map { $0.row }
        }
        let playing = rows("Morning Song, First Artist")
        #expect(playing == [PanelRow(text: "Morning Song, First Artist – ", playing: true)])
        #expect(rows("Morning Song, First Artist", button: "Play") == [PanelRow(text: "Morning Song, First Artist – ", playing: false)])
        // Told by its song, one with a comma too, and the same row as Control Center's, with its album.
        #expect(PanelRows.appRows(playing, appName: "Jukebox", otherApps: [], texts: ["Morning Song"]) == playing)
        let comma = rows("Hello, Goodbye, First Artist")
        #expect(PanelRows.appRows(comma, appName: "Jukebox", otherApps: [], texts: ["Hello, Goodbye"]) == comma)
        #expect(playing.allSatisfy { PanelRows.isSame($0.text, "Morning Song, First Artist – One Album", orAlbum: true) })
        #expect(rows("Morning Song") == [PanelRow(text: "Morning Song", playing: true)]) // no artist
        // No artist and a comma of its own, a Japanese one too: told by its whole song.
        for song in ["Up, Down", "夜、明け"] {
            #expect(rows(song).count == 1 && PanelRows.appRows(rows(song), appName: "Jukebox", otherApps: [], texts: [song]) == rows(song))
        }
        // Arabic (measured), Hebrew, and Chinese and Japanese.
        for joiner in ["\u{200F}، ", "\u{200F}, ", "、"] { #expect(rows("Morning Song\(joiner)First Artist") == playing) }
        // Nothing said, or another macOS's panel: no row, so Control Center is asked as before.
        #expect(rows(nil).isEmpty && rows("").isEmpty)
        #expect(rows("Morning Song, First Artist", inLiveActivity: false).isEmpty)
    }

    @Test("a row alone in Control Center, its times after its song, is told by its song or its app's name, and is the same as the Live Activity's")
    func rowWithTimes() {
        let row = PanelRow(text: "Tone.m4a 00:03 \u{200E}−04:57", playing: true)
        #expect(PanelRows.songs(ofRow: row.text) == ["Tone.m4a"])
        #expect(PanelRows.appRows([row], appName: "Jukebox", otherApps: [], texts: ["Tone.m4a"]) == [row])
        #expect(PanelRows.showsName(PanelRow(text: "Jukebox 1:00:03 -0:04:57", playing: true), appName: "Jukebox"))
        #expect(PanelRows.songs(ofRow: "4:33") == ["4:33"]) // a song's own name, not a time
        #expect(PanelRows.isSame(row.text, "Tone.m4a", orAlbum: false))
        // As 1.4.19 remembered it, the direction mark left at its end.
        #expect(PanelRows.isSame("Tone, Artist – Album \u{200E}", "Tone, Artist – Album 00:03 \u{200E}−04:57", orAlbum: false))
    }

    @Test("a row whose button is neither Play nor Pause, or can't be read, never gives its song to the next app's row")
    func rowWithAnotherButton() {
        for button in [["AXRole": "AXButton", "AXDescription": "Stop"], ["AXRole": "AXButton"]] {
            let children: [[String: String]] = [["AXRole": "AXStaticText", "AXValue": "Radio X"], button,
                                                ["AXRole": "AXStaticText", "AXValue": "Song"], ["AXRole": "AXStaticText", "AXValue": "Artist"],
                                                ["AXRole": "AXButton", "AXDescription": "Pause"]]
            let rows = AccessibilityNowPlayingPanel.flatRows(in: children, words: (play: ["play"], pause: ["pause"])) { $0[$1] }
            #expect(rows.map { $0.row } == [PanelRow(text: "Song, Artist – ", playing: true)])
            // The Live Activity's one description too.
            let one = [children[0], button, ["AXRole": "AXUnknown", "AXDescription": "Song, Artist"], children[4]]
            let live = AccessibilityNowPlayingPanel.flatRows(in: one, words: (play: ["play"], pause: ["pause"]), inLiveActivity: true) { $0[$1] }
            #expect(live.map { $0.row } == [PanelRow(text: "Song, Artist – ", playing: true)])
        }
    }

    @Test("a row remembered from the Live Activity, which shows no album, is found in Control Center, and the other way round; the very same text first")
    func rememberedRowWithoutAlbum() {
        for (one, other) in [("Long Tone, Test Artist – ", "Long Tone, Test Artist – Test Album"), ("Tone.m4a", "Tone.m4a,  – "),
                             ("Song – Remix", "Song – Remix,  – "), ("Song", "Song,  – Album"),
                             ("Song, Artist – ", "Song, Artist – Live – Part 2"),
                             // Alone in Control Center, with no album; a song with a comma and no artist; a Japanese name's own comma.
                             ("Song, Artist – ", "Song, Artist 04:39 \u{200E}−05:21"), ("Hello, Goodbye – ", "Hello, Goodbye,  – "),
                             ("夜, 明け, 歌手 – ", "夜、明け, 歌手 – アルバム")] {
            #expect(PanelRows.isSame(one, other, orAlbum: true) && PanelRows.isSame(other, one, orAlbum: true), "\(one)")
            #expect(!PanelRows.isSame(one, other, orAlbum: false), "\(one)")
            #expect(PanelRows.rememberedRow(one, in: [PanelRow(text: "Else", playing: true), PanelRow(text: other, playing: false)],
                                            orAlbum: true)?.text == other)
        }
        #expect(!PanelRows.isSame("Long Tone, Test Artist – ", "Long Tone, Someone – Test Album", orAlbum: true))
        #expect(!PanelRows.isSame("Long Tone, Test Artist – ", "Long, Test Artist – ", orAlbum: true))
        // Another album, or a name with a dash of its own: another row.
        #expect(!PanelRows.isSame("Song, Artist – Album", "Song, Artist – Live", orAlbum: true))
        #expect(!PanelRows.isSame("Queen – Innuendo.m4a", "Queen – Radio Ga Ga.m4a", orAlbum: true))
        #expect(!PanelRows.isSame("Queen", "Queen – Radio Ga Ga.m4a", orAlbum: true))
        let albums = ["Tone, Artist – One", "Tone, Artist – Two"].map { PanelRow(text: $0, playing: false) }
        #expect(PanelRows.rememberedRow("Tone, Artist – Two", in: albums, orAlbum: true) == albums[1])
        #expect(PanelRows.rememberedRow("Tone, Artist – ", in: albums, orAlbum: true) == nil) // either may be it
        // Before macOS 27.3 no row leaves its album out: another one is another row.
        #expect(PanelRows.rememberedRow("Tone, Artist – ", in: [albums[0]], orAlbum: false) == nil)
    }

    @Test("a remembered row is found again though the times it shows have moved on; the times alone are left out")
    func rememberedRowWithoutTimes() {
        #expect(PanelRows.withoutTimes("Long Tone, Test Artist 04:39 −05:21") == "Long Tone, Test Artist")
        #expect(PanelRows.withoutTimes("Mix, DJ – Live 1:02:03 -0:57") == "Mix, DJ – Live")
        #expect(PanelRows.withoutTimes("Song 2, Blur – Blur") == "Song 2, Blur – Blur")
        let rows = [PanelRow(text: "Long Tone, Test Artist 06:10 −03:50", playing: false)]
        #expect(PanelRows.row(in: rows, pausing: false, appName: "MacMusicPlayer", otherApps: [], texts: [],
                              remembered: "Long Tone, Test Artist 04:39 −05:21", holdsNowPlaying: false) == rows[0])
    }
}
