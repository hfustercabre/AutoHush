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

    /// Whether every letter in it is a Latin, Greek or Cyrillic one (no
    /// letters at all, too): such a name is typeset as English, which
    /// SwiftUI never hyphenates (D-8's B2: German or Russian would). A name
    /// with another script's letters (Thai, Devanagari, Japanese…) keeps
    /// that script's line height and line breaks (K3-1 of the 2026-12-08
    /// check). Only letters count: circled letters (Ⓜ) and Roman numerals
    /// (Ⅻ) are symbols and numbers; letterlike symbols (ℓ), fullwidth Latin
    /// (Ａ) and mathematical letters (𝐀) are Latin's (the 2026-12-08 check's
    /// fixes, diff review F5), as are µ, superscript and subscript letters
    /// (ⁿ, ₐ) and Latin Extended-F and -G; Cyrillic Extended-D's are
    /// Cyrillic's (C-3 of the 1.4.14 review).
    var hasOnlyLatinGreekOrCyrillicLetters: Bool {
        unicodeScalars.allSatisfy { scalar in
            !Self.letterCategories.contains(scalar.properties.generalCategory)
                || Self.latinGreekAndCyrillic.contains { $0.contains(scalar.value) }
        }
    }

    /// Unicode's letter categories: what makes a name another script's.
    private static let letterCategories: Set<Unicode.GeneralCategory> = [
        .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
    ]

    /// The Unicode blocks of Latin, Greek and Cyrillic letters, with their
    /// accents and the letters and marks that modify them.
    private static let latinGreekAndCyrillic: [ClosedRange<UInt32>] = [
        0x0041...0x005A, 0x0061...0x007A, // Basic Latin
        0x00AA...0x00AA, 0x00B5...0x00B5, 0x00BA...0x00BA, 0x00C0...0x024F, // Latin-1 Supplement ("µ" too), Latin Extended-A and -B
        0x0250...0x052F, // IPA, modifier letters, combining marks, Greek, Cyrillic and its Supplement
        0x1C80...0x1C8F, // Cyrillic Extended-C
        0x1D00...0x1FFF, // Phonetic Extensions, combining marks, Latin Extended Additional, Greek Extended
        0x2C60...0x2C7F, 0x2DE0...0x2DFF, // Latin Extended-C, Cyrillic Extended-A
        0xA640...0xA69F, 0xA720...0xA7FF, 0xAB30...0xAB6F, // Cyrillic Extended-B, Latin Extended-D and -E
        0xFB00...0xFB06, // Latin ligatures ("ﬁ")
        0x2100...0x214F, // Letterlike Symbols ("ℓ")
        0xFF21...0xFF3A, 0xFF41...0xFF5A, // Fullwidth Latin
        0x1D400...0x1D7FF, // Mathematical Alphanumeric Symbols
        0x2071...0x2071, 0x207F...0x207F, 0x2090...0x209C, // superscript and subscript letters ("ⁿ", "ₐ")
        0x10780...0x107BF, 0x1DF00...0x1DFFF, // Latin Extended-F and -G
        0x1E030...0x1E08F, // Cyrillic Extended-D (C-3 of the 1.4.14 review)
    ]
}
