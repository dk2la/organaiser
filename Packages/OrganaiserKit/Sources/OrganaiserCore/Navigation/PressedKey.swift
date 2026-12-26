/// A key the user pressed, as the system reports it, for `ShortcutMatcher`.
///
/// It holds both what the key types and where it is on the keyboard. With a Latin layout the letter decides, so
/// shortcuts follow a French or Dvorak keyboard. With any other layout, such as Russian, the place decides:
/// the key that types "ы" is S, as in Mac menus.
public struct PressedKey: Hashable, Sendable {
    /// The Mac virtual key code (`NSEvent.keyCode`).
    public var keyCode: UInt16
    /// What the key types without modifiers (`NSEvent.characters(byApplyingModifiers: [])`).
    public var character: Character?
    /// What it types with Shift, if that is held (`NSEvent.charactersIgnoringModifiers`), e.g. `?`.
    public var typed: Character?
    public var modifiers: Set<KeyCombination.Modifier>
    /// Whether the active keyboard layout types Latin letters (`kTISPropertyInputSourceIsASCIICapable`).
    public var isLatinLayout: Bool

    public init(
        keyCode: UInt16,
        character: Character?,
        typed: Character? = nil,
        modifiers: Set<KeyCombination.Modifier> = [],
        isLatinLayout: Bool = true
    ) {
        self.keyCode = keyCode
        self.character = character
        self.typed = typed
        self.modifiers = modifiers
        self.isLatinLayout = isLatinLayout
    }

    /// The combinations the key can stand for, the likeliest first.
    public var combinations: [KeyCombination] {
        if let key = Self.namedKeys[keyCode] { return [KeyCombination(key, modifiers)] }
        var combinations: [KeyCombination] = []
        if !isLatinLayout, let key = Self.usKeys[keyCode] {
            combinations += self.combinations(plain: key.plain, shifted: key.shifted)
        }
        return combinations + self.combinations(plain: character, shifted: typed)
    }

    /// The key with its modifiers, and, for a sign typed with Shift, the sign itself: ⇧/ is also `?`.
    private func combinations(plain: Character?, shifted: Character?) -> [KeyCombination] {
        var combinations = plain.map { [KeyCombination(Self.key($0), modifiers)] } ?? []
        if modifiers.contains(.shift), let shifted, !shifted.isLetter {
            combinations.append(KeyCombination(Self.key(shifted), modifiers.subtracting([.shift])))
        }
        return combinations
    }

    private static func key(_ character: Character) -> KeyCombination.Key {
        .character(Character(character.lowercased()))
    }

    /// The keys that do not depend on the layout. The keypad's Enter counts as Return.
    private static let namedKeys: [UInt16: KeyCombination.Key] = [
        36: .return, 76: .return, 49: .space, 51: .delete, 53: .escape,
        123: .leftArrow, 124: .rightArrow, 125: .downArrow, 126: .upArrow
    ]

    /// What each key types on a US keyboard, without and with Shift.
    private static let usKeys: [UInt16: (plain: Character, shifted: Character)] = {
        let codes: [UInt16] = [
            50, 18, 19, 20, 21, 23, 22, 26, 28, 25, 29, 27, 24,
            12, 13, 14, 15, 17, 16, 32, 34, 31, 35, 33, 30, 42,
            0, 1, 2, 3, 5, 4, 38, 40, 37, 41, 39,
            6, 7, 8, 9, 11, 45, 46, 43, 47, 44
        ]
        let plain = #"`1234567890-=qwertyuiop[]\asdfghjkl;'zxcvbnm,./"#
        let shifted = #"~!@#$%^&*()_+QWERTYUIOP{}|ASDFGHJKL:"ZXCVBNM<>?"#
        return Dictionary(uniqueKeysWithValues: zip(codes, zip(plain, shifted).map { (plain: $0, shifted: $1) }))
    }()
}
