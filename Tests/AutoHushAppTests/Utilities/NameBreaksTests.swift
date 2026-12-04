import Testing
@testable import AutoHushApp

@Suite("A name's line breaks")
struct NameBreaksTests {
    @Test("a dash after spaces stays on the word's line: the spaces become no-break spaces", arguments: [
        ("Streamer - Listen to free music", "Streamer\u{00A0}- Listen to free music"),
        ("Jukebox – Hi-Res Audio Edition", "Jukebox\u{00A0}– Hi-Res Audio Edition"),
        ("Radio — eclectic", "Radio\u{00A0}— eclectic"),
        ("Two  - spaces", "Two\u{00A0}\u{00A0}- spaces"),
    ])
    func dashAfterSpaces(name: String, shown: String) {
        #expect(name.dashesKeptWithWordBefore == shown)
    }

    @Test("an em dash right after a word is joined to it; a hyphen or en dash there already is")
    func dashRightAfterWord() {
        #expect("Radio—eclectic".dashesKeptWithWordBefore == "Radio\u{2060}—eclectic")
        #expect("Hi-Res".dashesKeptWithWordBefore == "Hi-Res")
        #expect("1990–2000".dashesKeptWithWordBefore == "1990–2000")
    }

    @Test("a name without dashes, or one starting with a dash, is left as it is", arguments: [
        "Jukebox", "Yodel Music", "- Radio", " leading and trailing ", "", "東京 ラジオ",
    ])
    func leftAsItIs(name: String) {
        #expect(name.dashesKeptWithWordBefore == name)
    }
}
