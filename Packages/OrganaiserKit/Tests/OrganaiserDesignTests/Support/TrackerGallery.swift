import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// Made-up Tasks for the gallery, around the fixed "today" of the fixtures.
enum GalleryTasks {
    static let review = Status(id: UUID(), name: "In Review", position: 3, category: .started)
    static let statuses = Status.defaults + [review]

    static let inProgress = [
        item(128, "Sync engine drops the last edit when the Mac goes to sleep", 2, .high, due: -1, planned: 0),
        item(131, "Подготовить презентацию для встречи с инвесторами", 2, .medium, due: 0),
        item(
            97, "Rewrite the import so that a Tracker file of any earlier version can be read, merged with what is "
                + "already in iCloud and undone in one step if the result looks wrong", 2, due: 3, planned: 1)
    ]
    static let inReview = [
        item(142, "Проверить, что переименованные статусы сохраняются на втором устройстве после обновления, "
            + "повторного входа в iCloud и восстановления из резервной копии", 5, .low, due: 7),
        item(8, "Tidy up the release notes", 5)
    ]
    static let toDo = [
        item(150, "Renew the passport", 1, .urgent, due: 0, planned: 0),
        item(151, "Купить билеты", 1, planned: 4),
        item(152, "Ask Maria about the lease", 1, .low, due: 30)
    ]
    static let backlog = [item(4, "Learn to bake sourdough", 0), item(1204, "Разобрать фотографии", 0, .low)]
    static let closed = [
        item(120, "Pay the electricity bill", 3, .high, due: -3), item(119, "Отменить подписку", 4, due: 0)
    ]

    /// - Parameter status: an index in `statuses`.
    static func item(
        _ number: Int, _ title: String, _ status: Int, _ priority: PriorityGlyph? = nil,
        due: Int? = nil, planned: Int? = nil
    ) -> TaskItemContent {
        let task = Fixtures.task(
            key: TaskKey(prefix: "ORG", number: number), title: title,
            deadline: due.map(Fixtures.day), plannedDate: planned.map(Fixtures.day))
        var content = TaskItemContent(
            task: task, status: statuses[status], in: statuses, on: Fixtures.calendarDay)
        content.priority = priority
        return content
    }

    static func header(_ status: Int, count: Int) -> TrackerGroupHeaderContent {
        TrackerGroupHeaderContent(status: StatusMark(statuses[status], in: statuses), count: count)
    }
}

/// Every building block of the Tracker in every state, for looking at them side by side.
struct IconGallery: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.large) {
            ForEach(marks, id: \.self) { mark in
                HStack(spacing: Spacing.medium) {
                    StatusIcon(mark)
                    Text(mark.name).font(TextRole.body.font)
                }
            }
            ForEach(PriorityGlyph.allCases, id: \.self) { glyph in
                HStack(spacing: Spacing.medium) {
                    PriorityIcon(glyph)
                    Text(glyph.name).font(TextRole.body.font)
                }
            }
            ForEach(dates, id: \.self) { TaskValueLabel($0) }
        }
        .padding(Spacing.xLarge)
    }

    private var marks: [StatusMark] {
        let started = (1...3).map { Status(id: UUID(), name: "Started \($0)", position: $0, category: .started) }
        return StatusCategory.allCases.map { StatusMark($0) } + started.map { StatusMark($0, in: started) }
    }

    private var dates: [TaskValue] {
        [-3, -1, 0, 1, 7, 8, 40].compactMap {
            TaskValue.deadline(Fixtures.day($0), isClosed: false, on: Fixtures.calendarDay)
        } + [TaskValue.planned(Fixtures.today, isClosed: false, on: Fixtures.calendarDay)].compactMap(\.self)
    }
}

struct ListGallery: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TrackerGroupHeader(GalleryTasks.header(2, count: 3)) {}
            TaskRow(GalleryTasks.inProgress[0], state: .highlighted)
            TaskRow(GalleryTasks.inProgress[1], state: .hovered)
            TaskRow(GalleryTasks.inProgress[2])
            TrackerGroupHeader(GalleryTasks.header(5, count: 2)) {}
            TaskRow(GalleryTasks.inReview[0], state: .selected)
            TaskRow(GalleryTasks.inReview[1], state: [.selected, .highlighted])
            TrackerGroupHeader(GalleryTasks.header(1, count: 3)) {}
            rows(GalleryTasks.toDo)
            TrackerGroupHeader(GalleryTasks.header(0, count: 2)) {}
            rows(GalleryTasks.backlog)
            TrackerGroupHeader(GalleryTasks.header(3, count: 2))
            rows(GalleryTasks.closed)
            TrackerGroupHeader(TrackerGroupHeaderContent(priority: .urgent, count: 0)) {}
            TrackerGroupHeader(TrackerGroupHeaderContent(name: "Overdue", count: 12))
        }
        .padding(.vertical, Spacing.medium)
        #if os(macOS)
        .padding(.horizontal, Spacing.medium)
        #endif
    }

    private func rows(_ items: [TaskItemContent]) -> some View {
        ForEach(items, id: \.self) { TaskRow($0) }
    }
}

struct BoardGallery: View {
    var columns = 3

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.large) {
            column(1, GalleryTasks.toDo, states: [.highlighted])
            if columns > 1 {
                column(2, GalleryTasks.inProgress, states: [.hovered])
                column(5, GalleryTasks.inReview, states: [.selected, [.selected, .highlighted]])
            }
        }
        .padding(Spacing.large)
    }

    private func column(_ status: Int, _ items: [TaskItemContent], states: [TrackerItemState]) -> some View {
        VStack(spacing: Spacing.small) {
            TrackerGroupHeader(GalleryTasks.header(status, count: items.count), placement: .column) {}
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                TaskBoardCard(item, state: index < states.count ? states[index] : [])
            }
        }
        .frame(maxWidth: .infinity)
    }
}

struct SidebarGallery: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.tiny) {
            TrackerSidebarRow(.today(count: 7), state: .selected)
            TrackerSidebarRow(.allTasks(count: 214), state: .hovered)
            TrackerSidebarRow(.withoutProject(count: 3))
            TrackerSidebarRow(.project(Fixtures.project, count: 42), state: .highlighted)
            TrackerSidebarRow(.project(project("Ремонт квартиры и переезд на новое место")))
            TrackerSidebarRow(.project(project("Family"), count: 5))
        }
        .padding(Spacing.medium)
        .background(ColorRole.sidebar.color)
    }

    private func project(_ name: String) -> Project {
        Project(id: UUID(), name: name, key: "P", createdAt: .distantPast)
    }
}
