/// A page or a part of one with texts that are edited in place. A text is saved when its field is left; this is for
/// the ones whose field still has the focus when the user goes away.
@MainActor
public protocol SavesTypedTexts: AnyObject {
    var commands: CommandLayer { get }
    /// The commands that would save what the user has typed, for an app that quits and cannot wait for the model.
    var unsavedCommands: [any Command] { get }
    /// What this device keeps of a text is no longer needed: `command`, one of the `unsavedCommands`, has made
    /// something of it. Runs away from the main thread, which waits for the app to quit.
    var forgetsKeptText: @Sendable (_ command: any Command) -> Void { get }
    /// Saves the changed texts, for when the user leaves the app for a moment. Something new that is half typed stays
    /// in its field and creates nothing, and a text that is empty or refused stays as it is typed, without an error:
    /// the user may be in the middle of it.
    func saveChangedTexts() async
    /// Saves everything the user has typed, also something new, for when the page closes.
    func saveTexts() async
}

extension SavesTypedTexts {
    public var forgetsKeptText: @Sendable (any Command) -> Void { { _ in } }

    /// Saves what the user has typed, for an app that quits; nil when there is nothing to save. It does not need the
    /// main thread, which waits for it.
    public var savingBeforeQuitting: (@Sendable () async -> Void)? {
        let (unsaved, commands, forget) = (unsavedCommands, commands, forgetsKeptText)
        guard !unsaved.isEmpty else { return nil }
        return {
            for command in unsaved where (try? await commands.execute(command, as: .user)) != nil { forget(command) }
        }
    }
}
