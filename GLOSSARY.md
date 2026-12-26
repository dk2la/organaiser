# Organaiser

A personal organizer for a single user. Two independent areas: **Calendar** (what happens and when) and **Tracker** (what needs to be done), connected by **Notes**, written or dictated, in which Events and Tasks are found.

## Language

### Calendar

**Event**:
Any calendar entry with a specific time: a meeting, a call, a routine such as a run (a recurring Event), or time set aside to work on a Task (the Event then links to it).
_Avoid_: event-task, meeting (as the general term), Routine, habit

### Tracker

**Project**:
A named group of Tasks and Notes with its own Project key, Statuses and planning settings. Work and personal life differ only in how their Projects are set up. Exists only in the Tracker.
_Avoid_: area, category, folder, space, team

**Project key**:
A short prefix of a Project (e.g. ORG, WORK) from which Task keys are built.
_Avoid_: project code, slug

**Task**:
Something the user has to do. Lives in the Tracker, has a Status and can be completed.
_Avoid_: ticket, todo, event-task

**Task key**:
Human-readable identifier of a Task: Project key plus number (ORG-12); Tasks without a Project share the prefix T. An old key stays valid as an alias after the Task moves.
_Avoid_: ID, task number, ticket

**Subtask**:
A Task that is part of another one, its parent. It is a full Task with its own Status, Deadline and Task key, can be in another Project than its parent, and can have subtasks of its own. It goes to Trash and comes back with its parent.
_Avoid_: child task, sub-issue, Checklist item (that is a step without a Status)

**Status**:
The board column a Task is in (e.g. To Do, In Progress). Each Project has its own Statuses, and so do Tasks without a Project.
_Avoid_: stage, phase, column (as a model term)

**Status category**:
The fixed meaning of a Status, whatever its name: Backlog, Unstarted, Started, Completed or Canceled. Several Statuses can share one; views across Projects group Tasks by it.
_Avoid_: role, status type

**Duplicate**:
A reserved Status that a Task marked as a duplicate of another moves to by itself. It counts as Canceled, cannot be changed or chosen, and shows only while a Task is in it.
_Avoid_: duplicate category

**Label**:
A named, colored mark on Tasks, of which a Task can have several (e.g. Bug, Idea). A shared label works on every Task, a label of a Project only on the Tasks of that Project.
_Avoid_: tag, category

**Epic**:
A larger piece of work that gathers Tasks of one Project, with a goal, a state of its own (Backlog, Planned, In Progress, Completed, Canceled), and optional start and target days. It is not a Task and has no Task key; a Task is in at most one.
_Avoid_: project (that is a Project), initiative, theme

**Milestone**:
A stage of an Epic, with an optional day. A Task can be part of one, always of the Epic it is in.
_Avoid_: phase, sub-epic, release

**Progress**:
How much of an Epic, a Milestone or a parent Task is completed, out of all its Tasks that are not canceled. It counts Tasks, or the points of their Estimates where the Project uses them. Of a parent Task only its direct subtasks count.
_Avoid_: completion, percentage, burndown

**Sprint**:
A stretch of one to eight weeks for which a Project plans Tasks. Only Projects that switch sprints on have them; they are numbered and follow each other by themselves, with an optional cooldown in between. A Sprint never changes the Planned date or the Deadline of a Task. While sprints are switched off, past ones can still be read and the Tasks keep theirs hidden.
_Avoid_: cycle, iteration

**Rollover**:
What happens when a Sprint ends: its open Tasks go on to the next one, except those in Backlog, which leave it. The app does it by itself; what the Sprint contained and completed is recorded and stays.
_Avoid_: carry-over, migration

**Scope**:
Everything a Sprint contains except canceled Tasks, in estimate points where the Project uses them and in Tasks otherwise. The target line of a Sprint spreads it evenly over the working days, Monday to Friday.
_Avoid_: total, workload

**Capacity**:
How much fits into an upcoming Sprint: what the last three completed Sprints completed on average.
_Avoid_: velocity, budget

**Estimate**:
How large a Task is, as a value on the scale its Project chose: exponential, Fibonacci, linear or T-shirt sizes. Every value counts as a number of points, and points add up across Tasks. Only Projects that switch estimates on have them; a Task without one counts as 1 point unless the Project leaves such Tasks out.
_Avoid_: story points, size, effort, duration

**Saved view**:
A named set of filters and display options over Tasks (e.g. "Work" for three Projects) that the user can open again on every device. Changes to an open one stay on the device until the user saves or resets them.
_Avoid_: board (as a synonym), custom filter

**Draft**:
A Task that is written but not created: whatever was filled in when the user saved it for later. It syncs, but it is not a Task: it has no Task key and is in no view, search or count. Creating the Task removes it.
_Avoid_: unfinished Task, template

**Backlog**:
The initial Status of a Project: Tasks not yet taken into work. New Tasks land here by default, including those without a Project.
_Avoid_: Inbox

**Checklist item**:
An entry of a simple checklist inside a Task: no Status and no Task key; can be promoted to a Subtask.
_Avoid_: step, to-do item

**Deadline**:
The day by which a Task must be done.
_Avoid_: due date

**Planned date**:
The day the user intends to work on a Task; a reminder fires on that day.
_Avoid_: do date, start date, Slot

**Manual order**:
The user's own order of Tasks: one for the whole Tracker, shared by all views. It starts oldest first and changes when the user moves a Task.
_Avoid_: rank, position, sort order

**Today**:
The list of open Tasks that need attention today, in four groups: overdue, due today, planned for today or earlier, and started. Each Task is in the first group that fits.
_Avoid_: My Issues, agenda

**Relation**:
A link between two Tasks that both of them show: one blocks the other (which is then blocked by it), they are related, or one is a duplicate of the other. A Task has at most one original it is a duplicate of.
_Avoid_: link (that is an Event or a pull request), dependency, reference

**Connected repository**:
A repository on GitHub that a Project is connected to, whatever its name becomes. The Mac app reads its pull requests and links them to the Tasks they name. Where the user switches it on, its new issues become Tasks of the Project.
_Avoid_: integration, repo, remote

**Pull request link**:
Shows on a Task a pull request that names it by its Task key, with the state it has on GitHub. It is made automatically; one the user or an Agent removed stays removed.
_Avoid_: attachment, Relation (that is between two Tasks)

**GitHub issue**:
An issue of a connected repository that a Task follows, one way: what changes on GitHub changes on the Task, and nothing is written to GitHub. An edit of the Task stays until the same thing changes on GitHub.
_Avoid_: ticket, synced Task, import

**Status rule**:
Says to which Status the Tasks of a Project go when something happens to their pull requests (drafted, opened, review requested, ready for merge, merged), for every target branch or for those that fit a pattern. Without one a Task goes to the first Started Status when its pull request opens and to the first Completed one when it merges.
_Avoid_: automation, workflow, trigger

**Commit link**:
Shows on a Task a commit that names it after a magic word; only where that is switched on for the connected repository. A pushed commit counts as an opened pull request, one on the default branch as a merged one.
_Avoid_: commit reference

**Magic word**:
A word before a Task key in the title or description of a pull request, or in a commit message, that says what merging means for the Task, e.g. "Fixes ORG-12" or "Part of ORG-12". "Skip" and "ignore" prevent the link.
_Avoid_: keyword, command

**Blocked**:
Said of an open Task while at least one Task that blocks it is open too. It is worked out from the Relations, never set; a blocker that is closed or in Trash does not count.
_Avoid_: on hold, stuck

**Comment**:
A remark on a Task in Markdown, by the user or an Agent; everyone may edit and delete it. It is shown and does nothing: its text never triggers a change. It goes to Trash and comes back with its Task.
_Avoid_: message, reply, note

**Timeline**:
The Comments on a Task and the changes to it in one list, oldest first. The changes come from the Activity log, told from the Task's point of view.
_Avoid_: history, feed, activity

**Note**:
Free-form text in the Tracker with an optional Project. Its first line is its title, and one left without any text is not kept, not even in Trash. Tasks and Events can be found in it: they stay with it as Proposals until the user adds them, and an added Task links back to it. A Note can also be dictated: it holds the words at once, then AI cleans up its text, unless the user changed it meanwhile, and its Capture keeps the words as they were said. Every Capture made before Notes could be dictated is such a Note too, dated as the Capture.
_Avoid_: memo

### Capture

**Capture**:
What was said in one dictation, word for word, and the Proposals found in it. It is kept behind its Note and has no place of its own in the app: whatever leads to a Capture opens the Note. The Capture stays as it is when the Note is edited or deleted. Agents make Captures and decide on their Proposals through commands. To dictate is what the user does; the Capture is what is kept of it.
_Avoid_: recording, voice note

**Proposal**:
A single change suggested from a Capture or a Note (e.g. "create Event"), that the user confirms, edits or discards before it is applied. Under a Note it is a row that the user adds, edits or dismisses.
_Avoid_: item, card (as a model term), suggestion, draft

### Agents

**Agent**:
An external AI assistant (e.g. Claude) that works with the organizer with the same capabilities as the user. A Task can name the Agent it is for; that only tells whose it is, Organaiser never starts an Agent.
_Avoid_: bot, assistant, integration

**Actor**:
Whoever made a change: the user, an Agent, or an automatic change that names its rule (e.g. the sprint rollover or GitHub). What follows directly from a command belongs to that command and its Actor.
_Avoid_: author, source

**Activity log**:
A chronological list of all changes with their Actor, used to review and undo them.
_Avoid_: history, audit, changelog

**Trash**:
Where deleted Tasks, Notes and Projects go before permanent deletion; they can be restored from it. Deleting a Task moves its subtasks to Trash with it, and restoring it brings back those that went with it. Deleting a Project moves its Tasks and Notes to Trash with it, and restoring the Project brings them back. A Project in Trash keeps its Project key, and Task keys of Tasks in Trash (or deleted permanently) are never reused.
_Avoid_: archive, bin

**Trash entry**:
One item listed in Trash: a Task, a Note or a Project (the Tasks and Notes that went to Trash with a Project, and the subtasks that went with a Task, are counted on its entry, not listed on their own).
