/// What the user can mean by a text typed to find something: the text, and, when it was typed with the Russian
/// layout by mistake, what the same keys type on a US keyboard ("ыефегы" is "status").
enum TypedText {
    /// The likeliest first; never empty.
    static func readings(of text: String) -> [String] {
        let latin = String(text.lowercased().map { usKeys[$0] ?? $0 })
        return latin == text.lowercased() ? [text] : [text, latin]
    }

    private static let usKeys: [Character: Character] = Dictionary(
        uniqueKeysWithValues: zip("йцукенгшщзхъфывапролджэячсмитьбюё", "qwertyuiop[]asdfghjkl;'zxcvbnm,.`"))
}
