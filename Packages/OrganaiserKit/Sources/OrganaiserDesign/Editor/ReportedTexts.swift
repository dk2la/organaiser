/// Tells a text that someone else changed from an old one that the text view reported itself. When a model is about to
/// change, SwiftUI first finishes the updates that are waiting, and gives the text view the text from before the last
/// key. Shown, it would take that key back.
struct ReportedTexts {
    private var latest = ""
    /// What was given or reported before that, until the latest one was given back.
    private var earlier: Set<String> = []

    mutating func report(_ text: String) {
        earlier.insert(latest)
        latest = text
    }

    /// Whether a text that the view is given has to be shown.
    mutating func isFromElsewhere(_ text: String) -> Bool {
        guard text == latest || !earlier.contains(text) else { return false }
        defer { latest = text }
        earlier = []
        return text != latest
    }
}
