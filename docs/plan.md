# Plan

What we are building and in what order. Vocabulary is defined in [GLOSSARY.md](../GLOSSARY.md); architectural decisions are in [docs/adr](adr/).

## Product in one paragraph

A personal organizer for a single user on macOS and iOS (built in parallel). Two independent areas, each in its own tab: **Calendar** (Events, stored in the user's external calendars) and **Tracker** (Projects, Tasks, Notes, stored in CloudKit). Voice **Capture** turns one dictation into Proposals the user confirms. Everything the user can do by hand, an **Agent** (Claude) can do through an MCP server hosted by the Mac app. UI is English only; voice understands Russian and English.

## Decisions so far

### Tracker
- Task: title, description, Project (optional), Status, priority (none / Low / Medium / High), Checklist items, Deadline, Planned date, Task key (`ORG-12`; `T-41` without a Project; old key kept as an alias after a move).
- Statuses: one global, user-editable set; default Backlog → To Do → In Progress → On Hold → Done. Backlog and Done can be renamed but not deleted; deleting another column moves its Tasks to Backlog.
- New Tasks land in Backlog. A Task without a Project is "untriaged" — a filter, not a separate place.
- Done shows only Tasks completed in the last 7 days; older ones stay searchable.
- Planned date fires one morning notification (09:00, configurable) listing the day's Tasks.
- Notes: flat Markdown list with an optional Project; Tasks generated from a Note go through Proposals and link back to it.

### Calendar
- Events live in external calendars, read and written through EventKit (Google via the system account). Full create / edit / move / delete.
- Recurring Events cover routines; no habit tracking.
- No Projects on Events; color comes from the calendar.
- Tasks are never shown in the calendar. "Schedule" on a Task creates an Event that links to it; the two stay independent.
- Showing two tabs side by side: later.

### Capture
- See [ADR 0003](adr/0003-capture-pipeline.md): cloud streaming STT (ElevenLabs Scribe realtime by default, behind an adapter) → one OpenRouter LLM call (default Claude Haiku) with the create commands as tools → Proposals.
- MVP creates only: Events, Tasks (with their Deadline and Planned date), Notes, and a Project with starter Tasks only when the user explicitly gives the instruction "new project …". It never changes existing items (no Deadline or Planned date for an existing Task). The LLM picks existing Projects, never invents them.
- Every Capture step is a command (`capture_transcript`, `confirm_proposal`, `discard_proposal`, `change_proposal_type`, `retry_capture`, `generate_tasks_from_note`, `list_captures`), so it is logged, undoable and open to the Agent. Captures (transcripts, statuses, Proposals and links to created items) and Note → Tasks generations are Tracker records and sync through CloudKit (record type `Capture`).
- Offline: audio queued on the recording device, deleted right after transcription; only that device transcribes it. The transcript is kept and linked to everything created from it.
- Entry points: Mac — global hotkey + menu bar icon; iPhone — in-app button + App Intent (Action Button, widget, Control Center, Siri).
- API keys in the Keychain, synced via iCloud Keychain.

### Agents
- See [ADR 0001](adr/0001-cloudkit-and-local-mcp.md) and [ADR 0002](adr/0002-single-command-layer.md): one command layer, UI and MCP are thin wrappers; MCP server runs inside the Mac app.
- Agent scope: Tracker, Notes and Calendar.
- Agent writes directly; safety nets are Trash (soft delete) and the Activity log (every change with its Actor, undoable).

### Design
- See [ADR 0004](adr/0004-design-direction.md): the prototype is the design. Native macOS/iOS base; identity from the red Capture button, calendar-colored Events, Tracker cards with Task keys and pills, and Proposal cards. Light and dark, following the system.
- One shared design layer, the `OrganaiserDesign` target in `Packages/OrganaiserKit`; the design lint (`Tools/design_lint.py`, run by `./run.sh lint`) flags raw colors and fonts outside it. It is a plain scanner, not the SwiftLint custom rule ADR 0004 first named, because CI's Linux SwiftLint skips custom rules.
- Every area pull request shows side-by-side screenshots (app next to prototype, Mac and iPhone, light and dark), checked by the owner.

### Deferred
Automated snapshot tests of the design, Jira / Notion integration, Jev as a splitter stage before the LLM, editing existing items by voice, side-by-side tabs, own backend (Postgres) for cloud Agents.

## Milestones

0. **Repository setup.** *(done)* Public GitHub repo, `develop` branch, branch protection on `master` and `develop`, CLAUDE.md, README, repository secrets and variables (see below).
1. **Prototype iteration 3.** Update the HTML prototype to the model above (Events-only calendar, Backlog and editable Statuses, Task keys, Proposals, English UI) and check it by hand.
2. **Project skeleton and CI.** XcodeGen `project.yml`; a shared Swift package (domain model + command layer); macOS and iOS app targets; `run.sh` for local build and tests (same steps as CI); CI: lint and security on `ubuntu-latest`, build and tests on `macos-latest`; make its checks required status checks on `master` and `develop`.
3. **Tracker MVP.** Projects, Tasks, Statuses, Task keys, Checklist items, Deadline, Planned date + notification, Notes; CloudKit storage behind one storage boundary; Trash; Activity log.
4. **Calendar.** EventKit read/write, week and month views, Schedule action.
5. **Agent access.** MCP server in the Mac app exposing the whole command layer.
6. **Capture.** STT adapter, OpenRouter client, Proposals UI, offline queue, Mac hotkey and menu bar, iOS App Intents, Note → Tasks.
7. **Release pipeline.** Mac: Developer ID signing + notarization → GitHub Release. iOS: TestFlight upload. Release notes for every release.
8. **Design (0.2.0).** Prototype iteration 4 (iPhone screens, dark theme, app icon) signed off by the owner; then the `OrganaiserDesign` target; then each area restyled to match: Calendar, Tracker, Notes, Capture, and Settings / Trash / Activity log.

## GitHub secrets and variables (expected)

The owner has a paid Apple Developer account, so signing, notarization, CloudKit, App Intents and TestFlight are all available.


Nothing secret is ever committed (the repository is public). CI reads:

| Name | Kind | Purpose |
|---|---|---|
| `APPLE_TEAM_ID` | variable | Signing team (not a secret: it is in every signature) |
| `DEVELOPER_ID_P12_BASE64`, `DEVELOPER_ID_P12_PASSWORD` | secret | Mac release signing |
| `APP_STORE_CONNECT_KEY_P8`, `APP_STORE_CONNECT_KEY_ID`, `APP_STORE_CONNECT_ISSUER_ID` | secret | Notarization and TestFlight upload |
| `IOS_DISTRIBUTION_P12_BASE64`, `IOS_DISTRIBUTION_P12_PASSWORD` | secret | iOS signing for TestFlight (Apple Distribution certificate) |

Formats: `DEVELOPER_ID_P12_BASE64` and `IOS_DISTRIBUTION_P12_BASE64` are the exported `.p12` (certificate + private key) as one base64 line (`base64 -i cert.p12 | pbcopy`). `APP_STORE_CONNECT_KEY_P8` is the `AuthKey_<id>.p8` file, either its text as is or base64-encoded. The App Store Connect API key is a team key with the Admin role: notarization and the TestFlight upload need Developer or higher, but automatic signing of the iOS build (`-allowProvisioningUpdates`) creates provisioning profiles, which needs Admin.

### Release workflow

`.github/workflows/release.yml` runs on every push to `master`:

1. Reads `MARKETING_VERSION` (`./run.sh version`). If the tag `vX.Y.Z` exists, the run stops there: nothing to release. Otherwise `docs/release-notes/vX.Y.Z.md` must exist.
2. Checks every secret and variable above that it needs, and fails with one error per missing name.
3. Mac: archives the Release build (Developer ID, hardened runtime, secure timestamp), exports it with `Config/ExportOptions-mac.plist`, notarizes it with the App Store Connect key, staples the ticket and checks it with Gatekeeper (`spctl`).
4. iOS (in parallel with the Mac job): archives the Release build with automatic signing (`-allowProvisioningUpdates` and the App Store Connect key, so Xcode creates or downloads the App Store provisioning profile), then exports it with `Config/ExportOptions-ios.plist` (`method` `app-store-connect`, `destination` `upload`), which uploads it to App Store Connect. TestFlight processing finishes on Apple's side after the run (usually 5–30 minutes); internal testers then get the build.
5. Only when both builds succeed: tags the pushed merge commit with the annotated tag `vX.Y.Z` and publishes the GitHub Release with the notes and `Organaiser-X.Y.Z.zip`.

The build number (`CURRENT_PROJECT_VERSION`) is `run_number × 100 + run_attempt`, the same for the Mac and iOS builds, so it grows with every run and re-run and App Store Connect never sees a duplicate. App Store Connect must not renumber builds (`manageAppVersionAndBuildNumber` is `false`).

The iOS app declares `ITSAppUsesNonExemptEncryption = NO` (it uses only HTTPS), so TestFlight does not ask the export compliance question for every build.

### One-time owner setup for TestFlight

1. In App Store Connect, create the iOS app with the bundle ID `com.dk2la.organaiser` (register the bundle ID under Certificates, Identifiers & Profiles first if it is not there).
2. In TestFlight, add yourself to an internal testing group, and install TestFlight on the iPhone.
3. Create an Apple Distribution certificate, export it with its private key as a `.p12`, and store it as `IOS_DISTRIBUTION_P12_BASE64` / `IOS_DISTRIBUTION_P12_PASSWORD`.
4. Make sure the App Store Connect API key has the Admin role. Xcode's automatic signing on the runner may also create an Apple Development certificate for the archive step ("Created via API"); revoke old ones if they pile up.

### Release checklist: CloudKit schema

TestFlight and App Store builds always use the **Production** CloudKit environment; Debug builds from Xcode use Development. Record types and fields created while developing exist only in Development until they are deployed. So, before merging a release whose build adds or changes CloudKit record types, fields or indexes (including the first release that uses CloudKit at all):

1. Run a Debug build against the Development environment and exercise every new record type and field, so the schema exists there.
2. In CloudKit Console (icloud.developer.apple.com), container `iCloud.com.dk2la.organaiser`, open Schema → "Deploy Schema Changes…", review the diff and deploy it to Production.
3. Only then merge the release branch into `master`.

Production schema changes are additive only: record types and fields can be added but never deleted or renamed, so review the diff before deploying.

The Mac build is signed manually with the Developer ID certificate and has no provisioning profile. When the Mac app gains entitlements that need one (iCloud/CloudKit, keychain access groups), the export has to switch to automatic signing with `-allowProvisioningUpdates` and the App Store Connect key (or a Developer ID provisioning profile secret).

**CloudKit sync is not in the Mac release yet.** The iCloud entitlement needs a provisioning profile, so `project.yml` gives the Mac target `Config/OrganaiserMac-CloudKit.entitlements` (and `ORGANAISER_CLOUDKIT = YES`) for Debug only; the Release build keeps Tracker data in a local file. To ship sync on the Mac: switch the export as described above, add a Developer ID entitlements file with `com.apple.developer.icloud-container-environment = Production` and `com.apple.developer.aps-environment = production`, and set it with `ORGANAISER_CLOUDKIT = YES` for the Mac Release configuration. The iOS target has the entitlements in every configuration; its TestFlight build must be signed with a profile that includes iCloud (automatic signing creates it).

### CloudKit

- Container: `iCloud.com.dk2la.organaiser` (not a secret). Tracker data lives in the custom zone `Tracker` of the user's private database, one record per Task, Status, Task key counter and Activity log entry (`Packages/OrganaiserKit/Sources/OrganaiserCloudKit`).
- Sync runs only in signed builds (they carry the iCloud entitlement; Swift sees `CLOUDKIT_SYNC`, see `Config/Base.xcconfig`). Unsigned builds from `run.sh` and CI keep the data in a local file, and so does `./run.sh run-mac`: it signs the app with the Apple Development certificate but without a provisioning profile, so the app keeps calendar and microphone permissions but has no iCloud entitlement. For a local build that syncs put `DEVELOPMENT_TEAM = …` into the gitignored `Config/Signing.local.xcconfig` and run from Xcode; automatic signing registers the container and the iCloud and push capabilities for the bundle ID.
- Before the first TestFlight or Developer ID release with sync, the owner deploys the schema in CloudKit Console (Development → "Deploy Schema Changes…" to Production). The Development schema is created by the first records a debug build saves. Production schema changes are additive only: never rename or remove a field.

OpenRouter and STT keys are the user's runtime keys, entered in the app; they are not CI secrets unless an integration test needs them.
