/// The keys while the panel has the keyboard.
extension DictationPanelModel {
    private enum Step {
        case moveDown, moveUp, edit, dismiss
        case confirm, confirmAll, undo, escape

        /// Whether it is for the rows of a result.
        var isForRows: Bool {
            switch self {
            case .moveDown, .moveUp, .edit, .dismiss: true
            case .confirm, .confirmAll, .undo, .escape: false
            }
        }
    }

    private static let steps: [KeyCombination: Step] = [
        KeyCombination(.downArrow): .moveDown, KeyCombination(.character("j")): .moveDown,
        KeyCombination(.upArrow): .moveUp, KeyCombination(.character("k")): .moveUp,
        KeyCombination(.character("e")): .edit, KeyCombination(.delete): .dismiss,
        KeyCombination(.return): .confirm, KeyCombination(.return, [.command]): .confirmAll,
        KeyCombination(.character("z"), [.command]): .undo, KeyCombination(.escape): .escape
    ]

    /// What a key does. Returns whether it was for the panel.
    /// - Parameter isTyping: whether the cursor is in the title of a row, which takes the key then.
    public func press(_ key: PressedKey, isTyping: Bool = false, isRepeat: Bool = false) -> Bool {
        guard stage != nil, !isTyping, let step = key.combinations.lazy.compactMap({ Self.steps[$0] }).first
        else { return false }
        if step.isForRows {
            guard let found else { return false }
            if found.editedID == nil { perform(step, on: found, isRepeat: isRepeat) }
        } else if !isRepeat {  // A key that is held adds one row, not all.
            perform(step)
        }
        return true
    }

    private func perform(_ step: Step, on found: NoteFindingsModel, isRepeat: Bool) {
        switch step {
        case .moveDown: found.moveHighlight(by: 1)
        case .moveUp: found.moveHighlight(by: -1)
        case .edit: if !isRepeat, let row = found.highlightedID { found.startEditing(row) }
        case .dismiss: if !isRepeat, let row = found.highlightedID { dismiss(row) }
        case .confirm, .confirmAll, .undo, .escape: break
        }
    }

    private func perform(_ step: Step) {
        switch step {
        case .confirmAll where stage == .result: addAll()
        case .confirm, .confirmAll: confirm()
        case .undo: undo()
        case .escape: if let found, found.editedID != nil { found.cancelEdit() } else { close() }
        case .moveDown, .moveUp, .edit, .dismiss: break
        }
    }

    /// Return does what the main button of the panel does, and in the result adds the highlighted row.
    public func confirm() {
        switch stage {
        case .listening: finish()
        case .failed: solve()
        case .result:
            if found?.editedID != nil { saveEdit() } else if found?.countLeft == 0 { close() } else { addHighlighted() }
        case .offline: close()
        case .saving, nil: break
        }
    }

    /// What helps when nothing was recorded.
    private func solve() {
        if isMicrophoneDenied {
            openMicrophoneSettings()
        } else if needsKey {
            close()
            openVoiceSettings()
        } else {
            record()
        }
    }
}
