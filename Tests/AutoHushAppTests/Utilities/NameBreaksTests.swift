import Testing
@testable import AutoHushApp

@Suite("A name's line breaks")
struct NameBreaksTests {
    @Test("a dash after spaces stays on the word's line: the spaces become no-break spaces", arguments: [
        ("Streamer - Listen to free music", "Streamer\u{00A0}- Listen to free music"),
        ("Jukebox – Hi-Res Audio Edition", "Jukebox\u{00A0}– Hi-Res Audio Edition"),
        ("Radio — eclectic", "Radio\u{00A0}— eclectic"),
        ("Two  - spaces", "Two\u{00A0}\u{00A0}- spaces"),
        // Every other Unicode dash too (C-1 of 1.4.12's review).
        ("Radio ― Live", "Radio\u{00A0}― Live"),
        ("Temps − 5", "Temps\u{00A0}− 5"),
        ("Radio ‐ Live", "Radio\u{00A0}‐ Live"),
        ("Radio ⸺ Live", "Radio\u{00A0}⸺ Live"),
        ("東京 － ラジオ", "東京\u{00A0}－ ラジオ"),
    ])
    func dashAfterSpaces(name: String, shown: String) {
        #expect(name.dashesKeptWithWordBefore == shown)
    }

    @Test("any other dash right after a word is joined to it; a hyphen or en dash there already is")
    func dashRightAfterWord() {
        #expect("Radio—eclectic".dashesKeptWithWordBefore == "Radio\u{2060}—eclectic")
        #expect("Radio―Live".dashesKeptWithWordBefore == "Radio\u{2060}―Live")
        #expect("東京－ラジオ".dashesKeptWithWordBefore == "東京\u{2060}－ラジオ")
        #expect("Hi-Res".dashesKeptWithWordBefore == "Hi-Res")
        #expect("1990–2000".dashesKeptWithWordBefore == "1990–2000")
    }

    @Test("only a plain space before a dash is replaced: after a thin or ideographic one, the dash is joined to it as to a word")
    func otherSpacesLeft() {
        #expect("Radio\u{2009}- Live".dashesKeptWithWordBefore == "Radio\u{2009}- Live")
        #expect("東京\u{3000}- ラジオ".dashesKeptWithWordBefore == "東京\u{3000}- ラジオ")
        #expect("Radio\u{2009}— Live".dashesKeptWithWordBefore == "Radio\u{2009}\u{2060}— Live")
        #expect("Temps\u{2009}− 5".dashesKeptWithWordBefore == "Temps\u{2009}\u{2060}− 5")
        #expect("東京\u{3000}－ ラジオ".dashesKeptWithWordBefore == "東京\u{3000}\u{2060}－ ラジオ")
    }

    @Test("a name without dashes, or one starting with a dash, is left as it is", arguments: [
        "Jukebox", "Yodel Music", "- Radio", " leading and trailing ", "", "東京 ラジオ",
    ])
    func leftAsItIs(name: String) {
        #expect(name.dashesKeptWithWordBefore == name)
    }
}
