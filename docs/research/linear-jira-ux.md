# How Linear and Jira handle creation, keyboard, views and the issue card

Research for [#59](https://github.com/dk2la/organaiser/issues/59), part of the Tracker 2.0 map ([#58](https://github.com/dk2la/organaiser/issues/58)). It presents options for the owner; it decides nothing.

**How it was checked.** Vendor docs, changelogs and repositories were read on 2026-12-22. No product was used hands-on. "Screenshot" means a detail read off a picture in the vendor's docs, which may lag behind the live app. "Not documented" means the pages read here do not mention it, not that it is proven absent. Kaneo and Super Productivity links are pinned to the commits read. No third-party code is copied.

Linear says "issue" and Jira says "work item" where Organaiser says Task.

## Short answer

- **Linear is the better model for daily use**: one key per property, the same keys on list and board, properties shown as icon plus value, and personal display options.
- **Neither Linear nor Jira documents typing Project, priority and date in one line.** Both use a small dialog with property controls. The one-line syntax the owner put first comes from Super Productivity.
- **Linear has no documented global hotkey** either. It points to Raycast. Organaiser already has a global hotkey for Capture, so this is a place to do better than the reference.
- **Jira's most useful ideas are about hiding things**: at most a few fields in Quick Create, and empty fields folded under "Show more details".
- **On phones, vendors cut scope.** Linear calls its app a companion; Super Productivity turns every board into a list.

## 1. Quick creation

| | Linear | Jira | Kaneo | Super Productivity |
|---|---|---|---|---|
| Open | `C` ([docs](https://linear.app/docs/creating-issues)) | `C` ([docs](https://support.atlassian.com/jira-software-cloud/docs/use-keyboard-shortcuts/)) | `C` ([docs][k-tasks]) | `Shift+A` ([wiki][sp-keys]) |
| Form | Dialog over the current view | Compact dialog, expandable to a full form | Dialog | One-line bar |
| Properties | Row of property buttons | Up to 3 required, then 3 optional fields | Controls in the dialog | Typed in the title, or buttons |
| Several in a row | "Create more" | "Create another" | "Create more" ([source][k-create]) | Not checked |
| From any other app | Not documented; Raycast suggested | Not documented | Not documented | Global shortcut on desktop, unset by default ([wiki][sp-keys]) |

**Linear**
- Only a title and a status are required ([docs](https://linear.app/docs/creating-issues)); new issues take the team's default status, by default the first Backlog one ([docs](https://linear.app/docs/issue-property)).
- Dialog, top to bottom: team and template; title; description; one row of buttons for status, priority, assignee, project, estimate, label, cycle and "…"; then "Create more" and "Create issue". There are no field captions: a set property shows its value, some unset ones only an icon (screenshot in the [docs](https://linear.app/docs/creating-issues)). Due date is behind the "…" menu ([docs](https://linear.app/docs/issue-property)).
- The dialog keeps you in the current view, and "Create more" carries labels and project over to the next issue ([changelog, 2021](https://linear.app/changelog/2021-03-10-new-issue-creation-ui)).
- Clicking away keeps a local draft. `Esc` offers to save a draft that syncs across clients ([docs](https://linear.app/docs/creating-issues)).
- `+` on a column creates an issue in that column ([docs](https://linear.app/docs/board-layout)).
- For creation from anywhere, Linear recommends giving Raycast's Create Issue command a hotkey ([Linear](https://linear.app/integrations/raycast)). A customer guide published by Linear says it has no global quick-entry hotkey ([Descript guide](https://linear.app/now/descript-internal-guide-for-using-linear)); that guide may be out of date.
- URLs can pre-fill title, status, priority, project, labels, estimate and more ([docs](https://linear.app/docs/creating-issues)).

**Jira** ([create](https://support.atlassian.com/jira-software-cloud/docs/create-a-work-item-and-a-subtask/), [board](https://support.atlassian.com/jira-software-cloud/docs/create-edit-and-delete-work-items-on-the-board/))
- Quick Create shows the summary, the description, up to 3 required fields and 3 optional ones chosen by configuration and usage. The full form is one click away.
- Clicking outside docks the dialog at the bottom of the screen instead of closing it.
- On the board you can create inline in a column or *between two cards*: type a name, press Return. A new item on a filtered board inherits fields from the filter.

**Super Productivity** ([syntax reference][sp-syntax])
- `#tag`, `+project`, `@date`, `!deadline`, `p1` to `p3`, and `30m` or `2h` for the estimate, in any title. `Pay rent @every 15th` makes a repeating task.
- The parsed values also have buttons in the bar, with a clear control ([wiki][sp-add]).
- `@` is when you plan to do it and `!` is when it must be done ([wiki][sp-add]). That matches Organaiser's **Planned date** and **Deadline**; Linear's docs describe only a due date.
- The reference shows the cost of free syntax: rules for e-mail addresses, day/month order, words like "p1" inside names, and date words per language. Deadline syntax is off by default, and priority syntax can be switched off.

## 2. Keyboard and command palette

**Linear acts on "the focused thing".** Hover, or `↑`/`↓` or `J`/`K`, highlights an issue; `X` selects; `Shift` extends; `Esc` clears. Property keys, `Cmd+K` and right-click then act on the highlight or selection ([docs](https://linear.app/docs/creating-issues)).

| Action | Linear | Jira | Kaneo ([source][k-keys]) |
|---|---|---|---|
| Palette | `Cmd+K` | `Cmd+K` | `Cmd+K` |
| Status | `S` | via palette | `S` |
| Priority | `P` | via palette | `P` |
| Labels | `L` | via palette | `L` |
| Due date | `Shift+D` | not checked | `Shift+D` |
| Estimate | `Shift+E` | not checked | none |
| Move to project | `Shift+P` | via palette | `Cmd+Shift+M` |
| New sub-issue | `Cmd+Shift+O` | not checked | `Cmd+Shift+O` |
| Blocked by / blocks / related | `M` then `B` / `X` / `R` | via palette | same as Linear |
| Peek | `Space` | none found | `Space` |
| List or board | `Cmd+B` | none found | `Cmd+B` |
| Filter | `F` | `Shift+F` | `F` |
| Search | `/` | `/` inside the palette | `/` |

Sources for Linear: [properties](https://linear.app/docs/issue-property), [board](https://linear.app/docs/board-layout), [projects](https://linear.app/docs/projects), [sub-issues](https://linear.app/docs/parent-and-sub-issues), [views](https://linear.app/docs/custom-views), [filters](https://linear.app/docs/filters), [search](https://linear.app/docs/search). For Jira: [shortcuts](https://support.atlassian.com/jira-software-cloud/docs/use-keyboard-shortcuts/), [palette](https://support.atlassian.com/jira-software-cloud/docs/what-is-the-command-palette/), [status](https://support.atlassian.com/jira-software-cloud/docs/change-the-status-of-an-issue-with-your-keyboard/), [priority](https://support.atlassian.com/jira-software-cloud/docs/edit-the-priority-of-an-issue-with-your-keyboard/), [labels](https://support.atlassian.com/jira-software-cloud/docs/edit-labels-of-an-issue-with-your-keyboard/), [move](https://support.atlassian.com/jira-software-cloud/docs/move-an-issue-with-your-keyboard/), [links](https://support.atlassian.com/jira-software-cloud/docs/link-and-unlink-an-issue-with-your-keyboard/), [filter](https://support.atlassian.com/jira-software-cloud/docs/manage-custom-filters-in-team-managed-projects/).

- Jira's palette shows the shortcut next to each command, and a chevron marks commands that continue inside the palette (pick "Change status", then the status) ([docs](https://support.atlassian.com/jira-software-cloud/docs/what-is-the-command-palette/)). Its docs tell you to open a work item before editing it this way, so Linear's works in more places.
- Linear's palette takes an issue ID, and one-letter prefixes narrow it: `i` issues, `p` projects, `l` labels ([docs](https://linear.app/docs/search)).
- Linear added hints that teach the shortcut when you click a button instead ([changelog, 2023](https://linear.app/changelog/2023-05-11-issue-drafts)).
- Both Jira (`?`, [docs](https://support.atlassian.com/jira-software-cloud/docs/use-keyboard-shortcuts/)) and Kaneo (`?`, [docs][k-tasks]) have a shortcut sheet. Super Productivity lets users rebind most keys ([wiki][sp-keys]).
- **Manual order by keyboard.** Linear: `Option+↑/↓` moves by one step and `Option+Shift+↑/↓` to top or bottom, given ordering Manual and no grouping ([docs](https://linear.app/docs/creating-issues)). Top and bottom of a column also work on the board ([docs](https://linear.app/docs/board-layout)). Kaneo adds `Option+←/→` to move sideways ([source][k-keys]).

## 3. List, board, grouping, filters, saved views

**Linear**
- List and board are two layouts of one view, with nearly the same functions and shortcuts and a shared ordering ([docs](https://linear.app/docs/board-layout)).
- Display options hold layout, grouping, sub-grouping (swimlanes on a board), ordering, empty groups, sub-issues, and which properties show. Changes are personal until "Set as default" ([docs](https://linear.app/docs/display-options)).
- Dropping an issue into another group gives it that group's property ([docs](https://linear.app/docs/display-options)).
- Columns can be hidden and still accept drops ([docs](https://linear.app/docs/board-layout)).
- A filter reads as a sentence (property, operator, value), each part after the property editable. Typing a value such as "High" finds the filter directly. Advanced filters add nested AND/OR ([docs](https://linear.app/docs/filters)).
- `Option+V` saves a filtered list or board as a view; favorites pin views to the sidebar ([docs](https://linear.app/docs/custom-views)). "Today" filters move with the calendar day.

**Jira**
- Board and backlog are separate screens with separate settings; the backlog has Default and Compact density ([docs](https://support.atlassian.com/jira-software-cloud/docs/customize-your-view-of-the-board-and-backlog/)).
- In team-managed spaces, saved filters live in the List view, while board and backlog have "custom filters" written in JQL ([docs](https://support.atlassian.com/jira-software-cloud/docs/manage-custom-filters-in-team-managed-projects/)). Two mechanisms for one idea: a pattern to avoid.

**Kaneo and Super Productivity**
- Kaneo shows filters as chips with a clickable operator, remembers them per project and applies them to every layout ([docs][k-tasks]). Named saved views were not found in its docs or file names.
- In Super Productivity a saved view *is* a board: each column or section is a set of rules, and one column makes a list. Moving a task into a column changes the task to fit its rules, and a rule no change can satisfy refuses the drop with a message ([wiki][sp-board]). Powerful, but harder to explain than Linear's "group by one property".
- Its Today view keeps its own manual order, apart from the project's order ([wiki][sp-today]).

## 4. The card and the detail view

**What a card shows**

| | Order | Captions |
|---|---|---|
| Linear list row | Priority icon, ID, status icon, title; chips such as project on the right | None |
| Linear board card | Title, assignee at top right, chips below (schematic picture; ID position not visible) | None visible |
| Jira card | Summary; up to 3 added fields; then type, priority, assignee, estimate | Not checked |
| Kaneo card | ID and assignee; title (up to 3 lines); then chips: priority, date, subtasks, checklist, pull requests, labels, custom fields | None in the card layout |

Sources: Linear list row, screenshot in the [issue docs](https://linear.app/docs/creating-issues); Linear board, drawing in the [board docs](https://linear.app/docs/board-layout); Jira [cards](https://support.atlassian.com/jira-software-cloud/docs/customize-cards/); Kaneo [source][k-card].

- Linear never shows descriptions on cards; `Space` peeks at the rest ([docs](https://linear.app/docs/board-layout)). Every property can be switched off per view ([docs](https://linear.app/docs/display-options)).
- Linear's due date is an icon whose color carries the meaning: red for today or overdue, orange within a week, gray otherwise ([docs](https://linear.app/docs/issue-property)).
- Kaneo drops the priority, date and label chips once a task is done ([source][k-card]), which keeps the Done column quiet.
- Jira can color a card's left edge by type, priority, assignee or query, and add covers ([docs](https://support.atlassian.com/jira-software-cloud/docs/customize-cards/)). That works against "dense, calm".

**Detail view**
- Linear (screenshot in the [sub-issue docs](https://linear.app/docs/parent-and-sub-issues)): on the left, a large title, description, sub-issues with progress (0/1), then activity. On the right, a properties sidebar: status, priority, assignee and estimate as icon plus value *without captions*; an unset one reads as an action ("Set priority"). Only the Labels, Cycle and Project sections have a small heading.
- Linear edits title and description in place ([docs](https://linear.app/docs/creating-issues)).
- Jira has the same split, multiline fields left and context fields right, and saves each field when you leave it ([docs](https://support.atlassian.com/jira-software-cloud/docs/update-a-work-items-details/)). Order: pinned fields, fields with a value, then empty ones under "Show more details"; pins are personal ([docs](https://support.atlassian.com/jira-software-cloud/docs/personalize-the-fields-layout-on-your-work-view/)).
- Jira lets the user choose between a side panel and a centered dialog ([docs](https://support.atlassian.com/jira-software-cloud/docs/customize-your-view-of-the-board-and-backlog/)).

**Why Linear looks calm.** Its 2026 refresh names two rules: do not compete for attention you have not earned (dimmer sidebar, fewer and smaller icons, no colored icon backgrounds), and structure should be felt, not seen (fewer, softer separators) ([Linear](https://linear.app/now/behind-the-latest-design-refresh)).

## 5. Subtasks, relations, epics, sprints, estimates

| | Linear | Jira |
|---|---|---|
| Subtask | A full issue with a parent. Inherits team, priority and project, not labels ([docs](https://linear.app/docs/parent-and-sub-issues)) | A subtask work type, nested in the parent's card on the board ([docs](https://support.atlassian.com/jira-software-cloud/docs/create-edit-and-delete-work-items-on-the-board/)) |
| Parent and child status | Optional: close the parent with its last child, or the children with the parent ([docs](https://linear.app/docs/parent-and-sub-issues)) | Not checked |
| Relations | Blocked by, blocking, related, duplicate ([docs](https://linear.app/docs/issue-property)) | 17 listed link names, configurable by admins ([docs](https://support.atlassian.com/jira-software-cloud/docs/link-issues/)) |
| Large body of work | No epic type: Project, with Milestones inside and Initiatives above ([docs](https://linear.app/docs/conceptual-model)) | Epic: a work type that is a parent of others ([docs](https://support.atlassian.com/jira-software-cloud/docs/what-is-an-epic/)) |
| Time box | Cycle: 1 to 8 weeks, created automatically, unfinished work rolls over ([docs](https://linear.app/docs/use-cycles)) | Sprint: completed by hand; you choose where open work goes ([docs](https://support.atlassian.com/jira-software-cloud/docs/complete-a-sprint/)) |
| Estimate | Off until enabled; one scale per team: exponential, Fibonacci, linear or T-shirt ([docs](https://linear.app/docs/issue-property)) | Off until enabled; story points or time ([docs](https://support.atlassian.com/jira-software-cloud/docs/enable-estimation/)) |

- Pasting a list of titles into Linear's sub-issue editor creates one sub-issue per line, and a checklist can be converted to sub-issues ([docs](https://linear.app/docs/parent-and-sub-issues)). Converting is close to Organaiser's "promote a Checklist item".
- Kaneo keeps both: checkboxes for simple steps, subtasks when a piece needs its own owner or progress ([docs][k-tasks]). Organaiser's glossary has only the Checklist item today and lists "subtask" as a word to avoid, so real subtasks need a new term or a changed entry.
- Once a blocker is resolved, Linear moves the relation under Related ([docs](https://linear.app/docs/issue-property)).
- Super Productivity's estimates are durations and feed a day timeline ([wiki][sp-est]). For personal Tasks this may be more useful than points, because time can meet the Calendar.

## 6. Mobile

- **Linear**: a companion "for away from keyboard activities", native Swift on iOS ([Linear](https://linear.app/mobile)). The docs describe Home, Inbox, Create, Search and Settings ([docs](https://linear.app/docs/get-the-app)). The 2025 redesign put "Create Issue" at the top of every screen ([changelog](https://linear.app/changelog/2025-10-16-mobile-app-redesign)), and since 2026 the bottom bar can be rearranged and hold pinned projects ([changelog](https://linear.app/changelog/2026-01-22-customize-your-navigation-in-linear-mobile)). The docs still say "center tab", so they lag behind on this point.
- **Jira**: creates, edits and comments ([App Store](https://apps.apple.com/us/app/jira-cloud-by-atlassian/id1006972087)). Its widgets show counts for chosen filters, or the top five items of one filter ([docs](https://support.atlassian.com/jira-cloud-ios/docs/add-a-widget-to-your-home-screen/)): a saved view doubles as a widget.
- **Kaneo**: the iPhone app covers boards, details, My tasks, inbox and activity ([docs][k-mobile]). Its board pages through one column at a time, with column tabs and a list option (inferred from [source][k-mboard], not seen running).
- **Super Productivity**: below 600 px every board becomes a list with collapsible sections; the saved layout is untouched ([wiki][sp-board]). Long-pressing the app icon offers New Task, Today and Inbox ([wiki][sp-desktop]).

## 7. What suits a personal tracker

Kaneo and Super Productivity are both MIT at their root ([Kaneo][k-lic], [Super Productivity][sp-lic]). Some Kaneo subfolders carry their own license file, so check the folder before reusing code. Both are web stacks (TypeScript), so for a Swift app they are references for behavior more than sources of code.

- **Kaneo** is a small Linear: it confirms which Linear keys and views a small tracker keeps. It still assumes a team.
- **Super Productivity** is built around one person's day: one-line entry, Today with its own order, planned day apart from deadline, durations, repeats. It has more settings and denser menus than the calm look the owner wants.

## Patterns worth considering

1. **One creation bar, two ways in**: typed tokens *and* property buttons, always showing what was understood before Return.
2. **Global hotkey for a new Task**, next to the existing Capture hotkey.
3. **Highlight plus one key per property**, identical on list and board, with the palette and right-click offering the same actions on the same target.
4. **A palette that shows shortcuts** and continues to a second step for values.
5. **List and board as two layouts of one view**, with shared filters and personal display options.
6. **Filters as chips that read as a sentence**, saved in one step as a named view in the sidebar.
7. **Dropping into a group sets that property**, on list and board alike.
8. **Icon plus value, no captions**; unset properties read as actions, and rarely used empty ones stay folded.
9. **Card limited to title, Task key and a few chips**, no description; `Space` to peek.
10. **Opt-in weight**: estimates and sprints off until a Project turns them on, so personal Tasks stay simple.
11. **iPhone as a companion**: create from every screen, board shown as a list or one column at a time, saved view as a widget.

## Open choices for the owner

1. **Token syntax.** Super Productivity's (`+project`, `@planned`, `!deadline`, `p1`), another set, or buttons with shortcuts only, as in Linear? Do date words work in English only, or also in the language the user types in?
2. **Which date does a bare date mean**: Planned date or Deadline?
3. **Priority levels.** Linear has four plus none; Super Productivity has three.
4. **Default layout**: list or board? And does the iPhone show the board at all?
5. **Manual order**: one order everywhere, or a separate one per view (as in Super Productivity's Today)? Linear shares one manual order across the workspace.
6. **Detail view**: side panel, full page, peek, or a mix?
7. **Epics**: Linear's way (a level inside a Project, like a milestone) or Jira's (a Task that is a parent)?
8. **Sprints**: automatic with rollover (Linear) or started and closed by hand (Jira)? Per Project, or one for everything?
9. **Estimates**: points, T-shirt sizes or time?
10. **Subtasks**: next to Checklist items or instead of them, and how many levels?

## Not verified

- The live look of Linear's current board card and issue sidebar. The board picture in the docs is schematic, and Linear mentions a refreshed sidebar that the screenshot may predate.
- That Linear and Jira lack a global hotkey or one-line syntax: absent from the pages read, not tested.
- Jira's complete shortcut list, which is shown only inside the product.
- Whether Linear's iPhone app has a board, widgets for issue lists, or share-sheet creation. The pages read do not say.
- Jira's mobile board and offline behavior.

[k-tasks]: https://github.com/usekaneo/kaneo/blob/5ee922e45f1a4e2e9ce705b16d8fa9247b4e0572/apps/docs/core/functional/plan-and-execute-tasks.mdx
[k-mobile]: https://github.com/usekaneo/kaneo/blob/5ee922e45f1a4e2e9ce705b16d8fa9247b4e0572/apps/docs/core/functional/mobile-app.mdx
[k-create]: https://github.com/usekaneo/kaneo/blob/5ee922e45f1a4e2e9ce705b16d8fa9247b4e0572/apps/web/src/components/shared/modals/create-task-modal.tsx
[k-keys]: https://github.com/usekaneo/kaneo/blob/5ee922e45f1a4e2e9ce705b16d8fa9247b4e0572/apps/web/src/lib/shortcuts/catalog.ts
[k-card]: https://github.com/usekaneo/kaneo/blob/5ee922e45f1a4e2e9ce705b16d8fa9247b4e0572/apps/web/src/components/kanban-board/task-card/task-card-content.tsx
[k-mboard]: https://github.com/usekaneo/kaneo/blob/5ee922e45f1a4e2e9ce705b16d8fa9247b4e0572/apps/mobile/src/app/(app)/board/%5BprojectId%5D.tsx
[k-lic]: https://github.com/usekaneo/kaneo/blob/5ee922e45f1a4e2e9ce705b16d8fa9247b4e0572/LICENSE
[sp-keys]: https://github.com/super-productivity/super-productivity/blob/483ac90cd6a4ad9c22bdb30decaa6ccae05edaf5/docs/wiki/3.03-Keyboard-Shortcuts.md
[sp-syntax]: https://github.com/super-productivity/super-productivity/blob/483ac90cd6a4ad9c22bdb30decaa6ccae05edaf5/docs/wiki/3.04-Short-Syntax.md
[sp-add]: https://github.com/super-productivity/super-productivity/blob/483ac90cd6a4ad9c22bdb30decaa6ccae05edaf5/docs/wiki/2.03-Add-Tasks.md
[sp-board]: https://github.com/super-productivity/super-productivity/blob/483ac90cd6a4ad9c22bdb30decaa6ccae05edaf5/docs/wiki/4.05-Board-View.md
[sp-today]: https://github.com/super-productivity/super-productivity/blob/483ac90cd6a4ad9c22bdb30decaa6ccae05edaf5/docs/wiki/4.01-The-Today-View.md
[sp-est]: https://github.com/super-productivity/super-productivity/blob/483ac90cd6a4ad9c22bdb30decaa6ccae05edaf5/docs/wiki/4.08-Time-Estimates.md
[sp-desktop]: https://github.com/super-productivity/super-productivity/blob/483ac90cd6a4ad9c22bdb30decaa6ccae05edaf5/docs/wiki/3.05-Web-App-vs-Desktop.md
[sp-lic]: https://github.com/super-productivity/super-productivity/blob/483ac90cd6a4ad9c22bdb30decaa6ccae05edaf5/LICENSE
