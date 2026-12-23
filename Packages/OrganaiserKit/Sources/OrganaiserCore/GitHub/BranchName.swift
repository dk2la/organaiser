import Foundation

extension Task {
    /// A name for a git branch: the Task key and the title, e.g. `org-12-fix-the-login`. A pull request from that
    /// branch is linked to this Task and to no other.
    public var branchName: String {
        ([key.description.lowercased()] + Self.branchWords(of: title)).joined(separator: "-")
    }

    /// How long the words of the title may be together. Longer names are hard to read in a list of branches.
    private static let mostCharacters = 50

    private static func branchWords(of title: String) -> [String] {
        let latin = title.applyingTransform(.toLatin, reverse: false) ?? title
        let plain = latin.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: nil).lowercased()
            // Apostrophes, and the signs that stand for the Russian ь and ъ, belong to their word.
            .filter { !"'’ʹʺ".contains($0) }
        let words = plain.split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }.map(String.init)
        var result: [String] = []
        var length = 0
        for word in words {
            // "iOS 18" becomes `ios18`: `ios-18` would read as a Task key.
            let joins = word.first?.isNumber == true && result.last?.last?.isLetter == true
            length += word.count + (joins ? 0 : 1)
            guard length <= mostCharacters else { break }
            if joins { result[result.count - 1] += word } else { result.append(word) }
        }
        return result
    }
}
