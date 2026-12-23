/// A page or a part of one with texts that are edited in place. A text is saved when its field is left; this is for
/// the ones whose field still has the focus when the user goes away.
@MainActor
public protocol SavesTypedTexts: AnyObject {
    var commands: CommandLayer { get }
    /// The commands that would save what the user has typed, for an app that quits and cannot wait for the model.
    var unsavedCommands: [any Command] { get }
    /// Saves the changed texts, for when the user leaves the app for a moment. Something new that is half typed stays
    /// in its field and creates nothing.
    func saveChangedTexts() async
    /// Saves everything the user has typed, also something new, for when the page closes.
    func saveTexts() async
}
