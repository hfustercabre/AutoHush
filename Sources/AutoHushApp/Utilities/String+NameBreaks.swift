/// Where a name shown on up to two lines may break.
extension String {
    /// The name with each dash ("-", "–", "—") kept on the line of the word
    /// before it, so no line starts with one (D-8's B2, the user,
    /// 2026-12-04): the spaces between that word and the dash become
    /// no-break spaces, and an em dash right after a word is joined to it
    /// (a word joiner: a line may break before an em dash, not before the
    /// others). A dash with no word before it is left as it is.
    var dashesKeptWithWordBefore: String {
        var result = "", spaces = ""
        for character in self {
            if character == " " {
                spaces.append(character)
                continue
            }
            if Self.dashes.contains(character), !result.isEmpty {
                result += spaces.isEmpty
                    ? (character == "—" ? "\u{2060}" : "")
                    : String(repeating: "\u{00A0}", count: spaces.count)
            } else {
                result += spaces
            }
            spaces = ""
            result.append(character)
        }
        return result + spaces
    }

    private static let dashes: Set<Character> = ["-", "–", "—"]
}
