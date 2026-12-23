import Foundation
@testable import OrganaiserCore
import Testing

struct BranchNameTests {
    @Test(arguments: [
        ("Fix the login", "org-12-fix-the-login"),
        ("  Don't crash: /settings & “quotes”! ", "org-12-dont-crash-settings-quotes"),
        ("Починить вход", "org-12-pocinit-vhod"),
        ("Café à la carte", "org-12-cafe-a-la-carte"),
        ("🚀", "org-12"),
        ("Support iOS 18", "org-12-support-ios18"),
        ("Follow-up to T-3 and WORK-7", "org-12-follow-up-to-t3-and-work7"),
        ("One word after another until the name is much too long for a list",
         "org-12-one-word-after-another-until-the-name-is-much-too")
    ])
    func itIsMadeOfTheTaskKeyAndTheTitle(title: String, name: String) {
        #expect(task(title).branchName == name)
    }

    @Test func aPullRequestFromItIsLinkedToThatTaskOnly() {
        let name = task("Follow-up to T-3, WORK-7 and iOS 18").branchName

        let mentions = TaskMention.mentions(inPullRequestWithBranch: name, title: "", description: "")

        #expect(mentions.map { $0.key.description.uppercased() } == ["ORG-12"])
    }

    private func task(_ title: String) -> OrganaiserCore.Task {
        Task(id: UUID(), key: TaskKey(prefix: "ORG", number: 12), title: title, statusID: UUID(), createdAt: .now)
    }
}

@MainActor
struct CopyBranchNameTests {
    @Test func theKeyCopiesTheBranchNameOfTheHighlightedTask() async throws {
        let bed = TaskActionsTestbed()
        let copied = Copied()
        bed.actions.copy = { copied.text = $0 }
        let task = try await bed.bed.commands.execute(CreateTask(title: "Fix the login"), as: .user)
        await bed.open(.withoutProject)
        bed.actions.point(at: try bed.row("Fix the login"))

        // ⇧⌘. on a US keyboard, where Shift makes it a >.
        let handled = await bed.press(
            PressedKey(keyCode: 47, character: ".", typed: ">", modifiers: [.shift, .command]))

        #expect(handled)
        #expect(copied.text == "\(task.key.description.lowercased())-fix-the-login")
        #expect(bed.actions.notice == "Copied “\(copied.text)”")
    }

    private final class Copied {
        var text = ""
    }
}
