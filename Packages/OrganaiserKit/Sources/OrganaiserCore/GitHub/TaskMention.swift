import Foundation

/// A Task key named in a pull request or a commit message, and what that means for the Task.
/// The key is as written there: whether a Task has it, now or earlier, is for the caller to find out.
public struct TaskMention: Hashable, Sendable {
    /// What naming the Task does to it.
    public enum Kind: Hashable, Sendable {
        /// Links; merging completes the Task.
        case closing
        /// Links; the Task moves, but not on merge.
        case notClosing
        /// Links without any Status change.
        case relation
        /// Prevents the link.
        case skip
    }

    public var key: TaskKey
    public var kind: Kind
    /// Whether a magic word set the kind. A key that is only named (in a branch or a title) is closing.
    public var hasMagicWord: Bool

    public init(key: TaskKey, kind: Kind, hasMagicWord: Bool) {
        self.key = key
        self.kind = kind
        self.hasMagicWord = hasMagicWord
    }

    /// The Tasks a pull request names, one mention per key: with a bare key in the branch or the title,
    /// or with a magic word in the title or the description.
    public static func mentions(
        inPullRequestWithBranch branch: String, title: String, description: String
    ) -> [TaskMention] {
        onePerKey(
            MentionScanner.bareKeys(in: branch)
                + MentionScanner.bareKeys(in: title)
                + MentionScanner.keysAfterMagicWords(in: title)
                + MentionScanner.keysAfterMagicWords(in: MentionScanner.visibleText(ofMarkdown: description)))
    }

    /// The Tasks a commit names, one mention per key. Only keys after a magic word count.
    public static func mentions(inCommitMessage message: String) -> [TaskMention] {
        onePerKey(MentionScanner.keysAfterMagicWords(in: message))
    }

    /// The mention that decides among several of the same Task: a skip word wins, then a magic word
    /// over a key that is only named, then the kind with the most effect. The caller needs this when
    /// an earlier and the current Task key of one Task are both named.
    public static func deciding(among mentions: [TaskMention]) -> TaskMention? {
        mentions.max { $0.precedence < $1.precedence }
    }

    private var precedence: Int {
        guard hasMagicWord else { return 0 }
        return switch kind {
        case .relation: 1
        case .notClosing: 2
        case .closing: 3
        case .skip: 4
        }
    }

    /// One mention for each key (compared without case), in the order and spelling of the first one.
    private static func onePerKey(_ mentions: [TaskMention]) -> [TaskMention] {
        var order: [TaskKey] = []
        var byKey: [TaskKey: [TaskMention]] = [:]
        for mention in mentions {
            let key = TaskKey(prefix: mention.key.prefix.uppercased(), number: mention.key.number)
            if byKey[key] == nil { order.append(key) }
            byKey[key, default: []].append(mention)
        }
        return order.compactMap { key in
            guard let mentions = byKey[key], let first = mentions.first else { return nil }
            var deciding = deciding(among: mentions)
            deciding?.key = first.key
            return deciding
        }
    }
}
