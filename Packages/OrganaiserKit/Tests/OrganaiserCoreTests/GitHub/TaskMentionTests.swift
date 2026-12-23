import OrganaiserCore
import Testing

/// Pull request texts and commit messages, and the Task keys they name.
/// Mentions are written as `KEY kind`, with `*` when a magic word decided the kind.
struct TaskMentionTests {
    struct PullRequestCase: Sendable, CustomTestStringConvertible {
        var branch = "main"
        var title = ""
        var description = ""
        var expected: [String]

        var testDescription: String { "\(branch) | \(title) | \(description)" }
    }

    @Test(arguments: [
        // A Task key in the branch, as written.
        PullRequestCase(branch: "org-12-login", expected: ["org-12 closing"]),
        PullRequestCase(branch: "danila/fix-ORG-12-login", expected: ["ORG-12 closing"]),
        PullRequestCase(branch: "feature/org-12_org-13", expected: ["org-12 closing", "org-13 closing"]),
        PullRequestCase(branch: "T-3", expected: ["T-3 closing"]),
        PullRequestCase(branch: "part-of-org-12", expected: ["org-12 closing"]),
        PullRequestCase(branch: "develop", expected: []),
        // A Task key in the title.
        PullRequestCase(title: "ORG-12: Sign in", expected: ["ORG-12 closing"]),
        PullRequestCase(title: "Sign in (ORG-12, WORK-7)", expected: ["ORG-12 closing", "WORK-7 closing"]),
        // In the description a key needs a magic word.
        PullRequestCase(description: "Follows up on ORG-12.", expected: []),
        // The same key in several places is one mention, in its first spelling.
        PullRequestCase(branch: "org-12", title: "ORG-12 Sign in", expected: ["org-12 closing"])
    ])
    func bareKeysLinkFromTheBranchAndTheTitle(_ pullRequest: PullRequestCase) {
        #expect(mentions(in: pullRequest) == pullRequest.expected)
    }

    @Test(arguments: [
        PullRequestCase(title: "Upgrade to iOS-18.2", expected: []),
        PullRequestCase(title: "ORG-0, ORG-012, ORG-, ORG 12 and ORG-NEW", expected: []),
        PullRequestCase(title: "ORG-12a and ORG-99999999999999999999", expected: []),
        PullRequestCase(title: "x9ORG-12, ВORG-12, ABCDEFGHIJK-12 and A-12", expected: []),
        PullRequestCase(title: "Done with ORG-12.", expected: ["ORG-12 closing"])
    ])
    func textThatOnlyLooksLikeAKeyIsNotOne(_ pullRequest: PullRequestCase) {
        #expect(mentions(in: pullRequest) == pullRequest.expected)
    }

    @Test(arguments: [
        (["close", "closes", "closed", "closing", "fix", "fixes", "fixed", "fixing",
          "resolve", "resolves", "resolved", "resolving", "complete", "completes", "completed", "completing",
          "implement", "implements", "implemented", "implementing"], "closing"),
        (["ref", "refs", "references", "part of", "contributes to", "toward", "towards"], "notClosing"),
        (["relates to", "related to"], "relation"),
        (["skip", "ignore"], "skip")
    ])
    func everyMagicWordHasItsKind(words: [String], kind: String) {
        for word in words {
            for spelling in [word, word.capitalized, word.uppercased()] {
                let text = "\(spelling) ORG-12"
                let expected = ["ORG-12 \(kind)*"]
                #expect(mentions(in: PullRequestCase(title: text, expected: [])) == expected, "\(text)")
                #expect(mentions(in: PullRequestCase(description: text, expected: [])) == expected, "\(text)")
                #expect(TaskMention.mentions(inCommitMessage: text).map(\.summary) == expected, "\(text)")
            }
        }
    }

    @Test(arguments: [
        // Several keys after one word.
        PullRequestCase(
            description: "Fixes ORG-123, WORK-5, and ORG-256",
            expected: ["ORG-123 closing*", "WORK-5 closing*", "ORG-256 closing*"]),
        PullRequestCase(description: "Part of ORG-1 and ORG-2 & ORG-3",
                        expected: ["ORG-1 notClosing*", "ORG-2 notClosing*", "ORG-3 notClosing*"]),
        PullRequestCase(description: "Fixes ORG-1,\nORG-2", expected: ["ORG-1 closing*", "ORG-2 closing*"]),
        PullRequestCase(description: "Fixes ORG-1. See ORG-2.", expected: ["ORG-1 closing*"]),
        // Several words, each with its own keys.
        PullRequestCase(
            description: "Fixes ORG-1, part of ORG-2\nRelated to ORG-3; ignore ORG-4",
            expected: ["ORG-1 closing*", "ORG-2 notClosing*", "ORG-3 relation*", "ORG-4 skip*"]),
        // Punctuation and Markdown around the key.
        PullRequestCase(description: "**Fixes:** `ORG-1`, **ORG-2**", expected: ["ORG-1 closing*", "ORG-2 closing*"]),
        PullRequestCase(description: "Closes [ORG-1](https://example.com/x), [ORG-2]",
                        expected: ["ORG-1 closing*", "ORG-2 closing*"]),
        PullRequestCase(description: "- fix(ORG-1): sign in", expected: ["ORG-1 closing*"]),
        // The word must stand on its own, right before the key.
        PullRequestCase(description: "A prefix ORG-1, fixes for ORG-2, unrelated to ORG-3, fixesORG-4", expected: []),
        PullRequestCase(description: "This is a fix\nORG-1 is something else", expected: []),
        // Text nobody sees, or that is quoted as code.
        PullRequestCase(description: "<!-- Fixes ORG-1\n-->Fixes ORG-2", expected: ["ORG-2 closing*"]),
        PullRequestCase(description: "```\nFixes ORG-1\n```\nFixes ORG-2", expected: ["ORG-2 closing*"])
    ])
    func magicWordsApplyToTheKeysAfterThem(_ pullRequest: PullRequestCase) {
        #expect(mentions(in: pullRequest) == pullRequest.expected)
    }

    @Test(arguments: [
        // A magic word decides over a key that is only named.
        PullRequestCase(branch: "org-12", description: "Part of ORG-12", expected: ["org-12 notClosing*"]),
        PullRequestCase(title: "Sign in ORG-12", description: "Relates to org-12", expected: ["ORG-12 relation*"]),
        // Of several words the one with the most effect decides.
        PullRequestCase(description: "Part of ORG-12. Fixes ORG-12.", expected: ["ORG-12 closing*"]),
        PullRequestCase(description: "Related to ORG-12, ref ORG-12", expected: ["ORG-12 notClosing*"]),
        // A skip word prevents the link wherever else the key is named.
        PullRequestCase(
            branch: "org-12", title: "Fixes ORG-12, ORG-13", description: "Skip ORG-12",
            expected: ["org-12 skip*", "ORG-13 closing*"])
    ])
    func oneKeyNamedInSeveralWaysHasOneKind(_ pullRequest: PullRequestCase) {
        #expect(mentions(in: pullRequest) == pullRequest.expected)
    }

    @Test(arguments: [
        ("ORG-12: sign in", []),
        ("Sign in\n\nFixes ORG-12, ORG-13\nPart of WORK-7",
         ["ORG-12 closing*", "ORG-13 closing*", "WORK-7 notClosing*"]),
        ("Fixes ORG-12\n\nIgnore ORG-12", ["ORG-12 skip*"])
    ])
    func aCommitNamesTasksOnlyWithAMagicWord(message: String, expected: [String]) {
        #expect(TaskMention.mentions(inCommitMessage: message).map(\.summary) == expected)
    }

    /// An earlier key and the current key can be two mentions of one Task.
    @Test func theDecidingMentionOfOneTaskCanBeFoundAcrossItsKeys() {
        let found = TaskMention.mentions(inPullRequestWithBranch: "t-5", title: "Sign in", description: "Ref ORG-12")

        #expect(found.map(\.summary) == ["t-5 closing", "ORG-12 notClosing*"])
        #expect(TaskMention.deciding(among: found)?.summary == "ORG-12 notClosing*")
        #expect(TaskMention.deciding(among: []) == nil)
    }

    private func mentions(in pullRequest: PullRequestCase) -> [String] {
        TaskMention.mentions(
            inPullRequestWithBranch: pullRequest.branch, title: pullRequest.title,
            description: pullRequest.description
        ).map(\.summary)
    }
}

private extension TaskMention {
    var summary: String { "\(key) \(kind)\(hasMagicWord ? "*" : "")" }
}
