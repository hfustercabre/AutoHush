/// Where a name shown on up to two lines may break.
extension String {
    /// The name with each dash (any Unicode dash: "-", "–", "—", "―", "−",
    /// "－" …) kept on the line of the word before it, so no line starts
    /// with one (D-8's B2, the user, 2026-12-04; every dash, C-1 of 1.4.12's
    /// review, the user, 2026-12-05): the spaces between that word and the
    /// dash become no-break spaces, and a dash right after a word is joined
    /// to it by a word joiner, except a hyphen or an en dash, before which a
    /// line never breaks (an em dash or a fullwidth one, it may). A dash
    /// with no word before it is left as it is. Only a plain space is
    /// replaced: a dash after any other (a thin or an ideographic one) is
    /// joined to it as to a word, so no line breaks before it either.
    var dashesKeptWithWordBefore: String {
        var result = "", spaces = ""
        for character in self {
            if character == " " {
                spaces.append(character)
                continue
            }
            if Self.isDash(character), !result.isEmpty {
                result += spaces.isEmpty
                    ? (Self.unbrokenBefore.contains(character) ? "" : "\u{2060}")
                    : String(repeating: "\u{00A0}", count: spaces.count)
            } else {
                result += spaces
            }
            spaces = ""
            result.append(character)
        }
        return result + spaces
    }

    private static func isDash(_ character: Character) -> Bool {
        character.unicodeScalars.first?.properties.isDash == true
    }

    /// Dashes a line never breaks before when they follow a word.
    private static let unbrokenBefore: Set<Character> = ["-", "–"]
}
