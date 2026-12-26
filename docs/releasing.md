# Releasing

How Organaiser is released. The git flow is in [CLAUDE.md](../CLAUDE.md).

The first release with sync on the Mac, from top to bottom:

1. [One-time setup](#one-time-setup) (owner)
2. [Dry run of the builds](#dry-run-of-the-builds)
3. [CloudKit schema](#release-checklist-cloudkit-schema) (owner), then merge the release branch into `master`
4. [Checks on the Mac and the iPhone](#checks-on-the-mac-and-the-iphone) (owner)

Later releases need step 2 only when signing changed, and step 3 only when CloudKit record types or fields changed. The rest of this page is reference.

## One-time setup

Only the owner can do this, in the Apple Developer account and the repository settings. Keep the order: a change to the App ID invalidates existing profiles, and the profile is tied to the certificate.

1. **Back up the Tracker file of the Mac.** Quit Organaiser and copy the files in `~/Library/Application Support/com.dk2la.organaiser/` whose names start with `Tracker.` to a safe place, all of them together: `Tracker.sqlite` with `Tracker.sqlite-wal` and `Tracker.sqlite-shm`, and `Tracker.json` if the Mac had version 0.2.0 or older. The first build that syncs, a signed Debug build included, imports them. It never changes them, but this is the only copy of the old Tasks.
2. **App ID.** In Certificates, Identifiers & Profiles → Identifiers, open `com.dk2la.organaiser` (register it if it is not there). Turn on **iCloud** with CloudKit support and the container `iCloud.com.dk2la.organaiser` (create it if needed), and **Push Notifications**. Save.
3. **Developer ID Application certificate** (only the Account Holder can create it). Create it under Certificates, install it, and export it from Keychain Access together with its private key as a `.p12` with a password.
4. **Developer ID provisioning profile.** Under Profiles, create a profile of the distribution type **Developer ID** for macOS, for the App ID from step 2 and **the same certificate as in the `.p12`** from step 3. Download the `.provisionprofile`. Create it again whenever the App ID's capabilities or the certificate change.
5. **Apple Distribution certificate** for TestFlight. Create it and export it as a `.p12` in the same way.
6. **App Store profiles** for TestFlight. Create two profiles of the distribution type **App Store Connect** with the certificate from step 5: one for `com.dk2la.organaiser` and one for `com.dk2la.organaiser.widgets` (register that App ID without capabilities if it is not there). Download both. They expire with the certificate, after a year at most; create them again then.
7. **App Store Connect API key.** Create a team key with the **Developer** role (Users and Access → Integrations) and download `AuthKey_<id>.p8`; it can be downloaded only once. Note the key ID and the issuer ID.
8. **TestFlight.** In App Store Connect, create the iOS app with the bundle ID `com.dk2la.organaiser`, add yourself to an internal testing group, and install TestFlight on the iPhone.
9. **Repository secrets.** Store everything; `gh` asks for the values that are not files:

   ```sh
   gh variable set APPLE_TEAM_ID
   base64 -i developer-id.p12 | gh secret set DEVELOPER_ID_P12_BASE64
   gh secret set DEVELOPER_ID_P12_PASSWORD
   base64 -i Organaiser.provisionprofile | gh secret set DEVELOPER_ID_PROFILE_BASE64
   base64 -i ios-distribution.p12 | gh secret set IOS_DISTRIBUTION_P12_BASE64
   gh secret set IOS_DISTRIBUTION_P12_PASSWORD
   base64 -i Organaiser_iOS_App_Store.mobileprovision | gh secret set IOS_APP_PROFILE_BASE64
   base64 -i Organaiser_Widgets_App_Store.mobileprovision | gh secret set IOS_WIDGETS_PROFILE_BASE64
   gh secret set APP_STORE_CONNECT_KEY_P8 < AuthKey_XXXXXXXXXX.p8
   gh secret set APP_STORE_CONNECT_KEY_ID
   gh secret set APP_STORE_CONNECT_ISSUER_ID
   ```

   Keep these files outside the repository folder. From here on, a push to `master` with a version that has no tag yet really ships.

## Dry run of the builds

A dry run builds and exports the iPhone app with the real certificate and profiles. It also builds the Mac app, signs it with the real certificate and profile, checks its entitlements, and checks that it starts and stays running. Do one after the one-time setup and after every change to the certificate, the profile, the App ID or the entitlements:

```sh
gh workflow run release.yml --ref <branch>
gh run list --workflow release.yml
```

or Actions → Release → Run workflow. It takes no inputs and cannot tag, upload or publish: everything that does runs only for a push to `master`. A manual run uses the workflow and the code of the branch it is started on, so a branch can be checked before it is released.

GitHub offers a manual run only for a workflow that is on the default branch, `master`. If it refuses the first one because `release.yml` on `master` has no manual trigger yet, do not merge into `master` only to get it: that push is itself a release.

It does not cover:

- notarization, because that uploads the app to Apple. It only checks that Apple's notary service accepts the App Store Connect key. If notarization fails in a release, nothing is tagged or published, so the run can be repeated.
- the upload to TestFlight.

When a check fails, the run names the cause: the missing secret, a profile made with another certificate, or the entitlement that is missing, wrong or not allowed by the profile.

## Release checklist: CloudKit schema

TestFlight, App Store and Developer ID builds of Organaiser use the **Production** CloudKit environment; Debug builds from Xcode use Development. Record types and fields created while developing exist only in Development until they are deployed. So, before merging a release whose build adds or changes CloudKit record types, fields or indexes (including the first release that uses CloudKit at all):

1. Run a signed Debug build from Xcode (with `DEVELOPMENT_TEAM = …` in the gitignored `Config/Signing.local.xcconfig`), signed in to iCloud, and exercise every new record type and field. A field appears in Development only after a record with a value in it was saved, so optional fields need a value once.
2. In CloudKit Console (icloud.developer.apple.com), container `iCloud.com.dk2la.organaiser`, open Schema → "Deploy Schema Changes…", review the diff and deploy it to Production.
3. Only then merge the release branch into `master`. An app that writes a field Production does not know shows a sync error, and those records stay on the device.

Production schema changes are additive only: record types and fields can be added but never deleted or renamed, so review the diff before deploying.

The first deployment needs everything in `CloudKitRecordMapper.schema(for:)`: the record types `Status`, `Task`, `Project`, `Note`, `Label`, `Epic`, `Milestone`, `SprintPlan`, `SprintResult`, `Comment`, `Relation`, `TaskKeyCounter`, `ActivityEntry`, `Capture`, `ConnectedAgent`, `SavedView`, `TaskDraft`, `ConnectedRepository`, `StatusRule`, `GitHubLink`, `GitHubLinkRemoval` and `GitHubIssue` with all their fields. Easy to miss, because they need an action of their own:

| Fields | How to give them a value |
|---|---|
| `Task.doneAt`, `Task.canceledAt` | Move a Task to a Completed and another to a Canceled Status |
| `Task.aliases` | Move a Task with a Task key to another Project |
| `Task.checklist`, `description`, `priority`, `deadline`, `plannedDate` | Fill them in |
| `Task.manualOrder` | Drag a Task to another place in a view with the Manual order |
| `Task.labelIDs`, `Label.projectID` | Create a label of a Project and set it on a Task |
| `Label.mergedInto` | Create a label with the same name on two devices while both are offline, then connect them |
| `Epic`, `Milestone` (all fields), `Task.epicID`, `Task.milestoneID` | Create an epic with every field and a milestone with a description and a day, and put a Task in that milestone |
| `Task.agent` | Give a Task an Agent |
| `Task.parentID`, `Task.deletedWithTask` | Create a subtask, and move its parent to the Trash |
| `Project.closesParents`, `Project.closesSubtasks` | Create or change any Project |
| `Project.usesEstimates`, `Project.estimateScale`, `Project.extendsEstimates`, `Project.allowsZeroEstimates`, `Project.countsUnestimated` | Create or change any Project |
| `Task.estimate` | Switch estimates on for a Project and estimate a Task |
| `SprintPlan` (all fields), `Task.sprintID` | Switch sprints on for a Project, for example with the tool `set_up_sprints`, and put a Task in the current sprint |
| `SprintResult` (all fields) | Switch sprints off again on another day than the sprint started, while a Task is in it: that ends the sprint |
| `Comment.editedAt`, `ActivityEntry.relatedTasks` | Write a Comment on a Task and edit it |
| `ActivityEntry.content` | Change many Tasks with long descriptions in one step, for example with the tool `update_tasks`, so that the entry is larger than 100 KB. The field is an asset |
| `Relation` (all fields; `previousStatusID` is set only on a duplicate) | Mark a Task as a duplicate of another with `add_relation` |
| `SavedView` (all fields) | Create a Saved view with an icon other than the default |
| `TaskDraft` (all fields) | Save a draft of a new Task, e.g. with `save_draft` |
| `ConnectedRepository` (all fields) | Connect a Project to a repository in the GitHub settings of the Project, and switch on linking its commits, that new issues become Tasks and that older open ones do too. `gitHubID` gets its value when the repository is read for the first time, which needs a GitHub token |
| `StatusRule` (all fields) | Set a Status rule for a target branch in the GitHub settings of the Project |
| `Project.startsWithBranchName` | Create or change any Project |
| `GitHubLink` (all fields) | Set a Status rule for “Ready for merge”. Open a pull request as a draft with a Task key in its title, then make it ready, request a review, wait until its checks pass and merge it, refreshing GitHub in between |
| `GitHubLinkRemoval` (all fields) | Remove a link from a Task |
| `GitHubIssue` (all fields), `Comment.gitHubAuthor` | With that switched on, open an issue with a description, a label, a parent issue and a comment, then close it, refreshing GitHub in between |
| `ConnectedAgent` (all fields) | Connect an Agent to the Mac app |
| `Task.eventLinks`, `ActivityEntry.eventChanges` | Schedule a Task as an Event |
| `Task.noteID`, `Capture.noteID` | Find Tasks and Events in a Note, and add a Task |
| `Capture.proposals`, `Capture.rejectedCalls` | Dictate a Note with a Task in it, and check in the Console that both fields are there |
| `deletedAt` of `Task`, `Project` and `Note` | Move one of each to the Trash |
| `deletedWithProject` of `Task` and `Note` | Move a Project with a Task and a Note to the Trash |

`Status.role` is read only from data of older builds and never written, so it does not have to be there.

## Checks on the Mac and the iPhone

After the first release with sync on the Mac, with the Mac app from the GitHub Release and the iPhone app from TestFlight, both signed in to the same Apple Account. The steps start with the Mac because that checks the most. It is not a requirement: if the iPhone syncs first, the Mac still brings in all its old Tasks, and every Status with Tasks in it, such as On Hold. Only changes to the default Statuses for Tasks without a Project (say, a new name) and an empty On Hold give way to what iCloud has.

Before you start: the backup of the Tracker file exists, and in CloudKit Console the Production environment has no `Tracker` zone in your private database. If it has one, an iPhone build synced already; the checks still hold except the one in step 3 that the Mac creates the zone.

1. **Mac, signed out of iCloud.** Start the app. The old Tasks show at once, without an account. (Signing out affects the whole Mac; to skip this, start signed in and check the Tasks right after the launch.)
2. **Mac, API keys.** In Settings, save an OpenRouter or ElevenLabs key, quit and start again: the key is still there.
3. **Mac, signed in to iCloud.** Sign in and bring the app to the front. In CloudKit Console, the zone `Tracker` appears with the Statuses and the Tasks, and no sync error shows.
4. **Mac, Status editor.** The Status editor and the Canceled column look right. Rename a default Status, for example To Do.
5. **iPhone.** Install the TestFlight build and start it. The old Mac Tasks appear, and the renamed Status has its new name.
6. **Mac again.** The Status still has its new name: the iPhone did not bring the default back.
7. **iPhone, Statuses.** The Project settings on the iPhone show the Project's Statuses with the note “Statuses are set up on the Mac.”; they cannot be edited there.
8. **Both ways.** Edit a Task on the Mac: the edit reaches the iPhone. Edit another on the iPhone: it reaches the Mac.
9. **Sync error banner.** It shows above every Area, so if one appears during these checks, look at it on that device. To see it on the Mac on purpose, use a separate macOS user account: put a text file that is not JSON at `~/Library/Application Support/com.dk2la.organaiser/Tracker.json`, with no `Tracker.sqlite` beside it, and start the app there. On the iPhone it shows for example when the iCloud storage is full.

## GitHub secrets and variables

Nothing secret is ever committed (the repository is public). CI reads:

| Name | Kind | Purpose |
|---|---|---|
| `APPLE_TEAM_ID` | variable | Signing team (not a secret: it is in every signature) |
| `DEVELOPER_ID_P12_BASE64`, `DEVELOPER_ID_P12_PASSWORD` | secret | Mac release signing |
| `DEVELOPER_ID_PROFILE_BASE64` | secret | Developer ID provisioning profile of the Mac app: it allows iCloud, push and the Keychain |
| `APP_STORE_CONNECT_KEY_P8`, `APP_STORE_CONNECT_KEY_ID`, `APP_STORE_CONNECT_ISSUER_ID` | secret | Notarization and TestFlight upload |
| `IOS_DISTRIBUTION_P12_BASE64`, `IOS_DISTRIBUTION_P12_PASSWORD` | secret | iOS signing for TestFlight (Apple Distribution certificate) |
| `IOS_APP_PROFILE_BASE64`, `IOS_WIDGETS_PROFILE_BASE64` | secret | App Store provisioning profiles of the iPhone app and its widgets |

Formats: `DEVELOPER_ID_P12_BASE64` and `IOS_DISTRIBUTION_P12_BASE64` are the exported `.p12` (certificate + private key) as one base64 line (`base64 -i cert.p12`), and the three `…_PROFILE_BASE64` are the downloaded profiles encoded the same way. `APP_STORE_CONNECT_KEY_P8` is the `AuthKey_<id>.p8` file, either its text as is or base64-encoded. The App Store Connect API key is a team key with the Developer role, which is enough for notarization and the TestFlight upload. The profiles are made beforehand because creating them during the build would need an Admin key.

### Release workflow

`.github/workflows/release.yml` runs on every push to `master`, and by hand as a [dry run](#dry-run-of-the-builds):

1. Reads `MARKETING_VERSION` (`./run.sh version`). If the tag `vX.Y.Z` exists, the run stops there: nothing to release. Otherwise `docs/release-notes/vX.Y.Z.md` must exist.
2. Checks every secret and variable above that it needs, and fails with one error per missing name.
3. Mac: checks the provisioning profile (type, team, expiry, certificate, entitlements), archives the Release build (Developer ID, hardened runtime, secure timestamp) and exports it with `Config/ExportOptions-mac.plist`. Checks that the exported app has the expected entitlements and an embedded profile that allows them, and that it stays running for 20 seconds. Then notarizes it with the App Store Connect key, staples the ticket and checks it with Gatekeeper (`spctl`).
4. iOS (in parallel with the Mac job): checks that the two profiles are for the app and its widgets, archives the Release build with manual signing, exports it with `Config/ExportOptions-ios.plist` and uploads it to App Store Connect with `altool`. TestFlight processing finishes on Apple's side after the run (usually 5–30 minutes); internal testers then get the build.
5. Only when both builds succeed: tags the pushed merge commit with the annotated tag `vX.Y.Z` and publishes the GitHub Release with the notes and `Organaiser-X.Y.Z.zip`.

The build number (`CURRENT_PROJECT_VERSION`) is `run_number × 100 + run_attempt`, the same for the Mac and iOS builds, so it grows with every run and re-run and App Store Connect never sees a duplicate. App Store Connect must not renumber builds (`manageAppVersionAndBuildNumber` is `false`).

The iOS app declares `ITSAppUsesNonExemptEncryption = NO` (it uses only HTTPS), so TestFlight does not ask the export compliance question for every build.

### Signing of the Mac build

The Mac build is signed manually with the Developer ID certificate and a Developer ID provisioning profile, which is embedded in the app. macOS starts an app with iCloud, push or an application identifier only when the embedded profile allows them. The application identifier is also the app's Keychain access group, so without the profile the app could not save API keys either.

- `Config/OrganaiserMac-Release.entitlements` holds the Production values. `project.yml` sets it and `ORGANAISER_CLOUDKIT = YES` for the Release configuration; Debug uses `Config/OrganaiserMac-CloudKit.entitlements` with Development values.
- The workflow passes the profile's UUID to the archive (`ORGANAISER_MAC_PROFILE`) and to the export options.
- `Tools/mac_signing.py` does the checks. Its list of entitlements is separate from the entitlements file on purpose: when the app gains an entitlement, change both. `./run.sh lint` runs its tests.
- A Developer ID profile is valid for 18 years. The installed app does not start any more once it expires.

The iOS target has its entitlements in every configuration; `Config/OrganaiserIOS-Release.entitlements` holds the Production values. The workflow passes the UUIDs of its two profiles as `ORGANAISER_IOS_PROFILE` and `ORGANAISER_WIDGETS_PROFILE`.

### CloudKit

- Container: `iCloud.com.dk2la.organaiser` (not a secret). Tracker data lives in the custom zone `Tracker` of the user's private database, one record per Task, Project, Status, Activity log entry and so on; the [release checklist](#release-checklist-cloudkit-schema) lists all record types (`Packages/OrganaiserKit/Sources/OrganaiserCloudKit`).
- The Tracker data on a device is a SQLite file in Application Support, so that a change writes only what it changed (`TrackerDatabase`): `Tracker.sqlite` for builds without sync. Copy it only together with the files that end in `-wal` and `-shm`: the latest changes can still be in there.
- Each environment has its own file, because the file holds the sync engine's state and the server's record metadata: `Tracker-CloudKit.sqlite` for Development (Debug builds) and `Tracker-CloudKit-Production.sqlite` for Production (Release builds).
- Versions up to 0.2.0 kept JSON files with the same names. The first launch reads them into the SQLite files, once. `Tracker.json` stays as it is; `Tracker-CloudKit….json` is removed when everything is safely in the new file, because it holds the data of an iCloud account. An older version started after that does not see what the newer one stored: it goes on with `Tracker.json`, or fetches everything from iCloud again.
- The first start of a build that syncs imports `Tracker.sqlite`, the file of builds without sync, or an older `Tracker.json`, once per environment (`SyncFileOnDisk`). It only reads that file; if it cannot, the app says so and tries again at the next launch. Where iCloud already has the same record, iCloud's copy wins. Known limit: when the file is imported a second time (a second Mac set up from the first, a lost sync file), Tasks permanently deleted since then come back.
- A new device adds the default Statuses (and an updated one the default Status of any category it lacks) as provisional records and uploads nothing until it has fetched everything once, so it never resets the Statuses in iCloud (`ProvisionalRecords`). A default Status that iCloud replaced is dropped then, unless Tasks are in it.
- Every Project has its own Statuses (`Status.projectID`); a Status without it belongs to the Tasks without a Project. A Project from a version with one shared set gets copies of that set. Their ids are derived from the Project and the original Status, so every device makes the same records; they are provisional until everything was fetched, and iCloud's version of a record always wins. Tasks are not saved for this: a Task that still names an original Status is read as being in its Project's copy.
- An Activity log entry too large for a CloudKit record (a change of hundreds of Tasks) has its long values in a file, `ActivityEntry.content` (`LargeValues`).
- A deletion that waits to be sent wins over a change of the same record on another device.
- Signing out of iCloud, or switching accounts, removes the account's data from the device. Changes and deletions that had not reached iCloud are kept next to the sync file in `…-unsent-<account digest>-….json` and come back as unsent changes when the same account signs in; no other account gets them. If that file cannot be written at sign-out, the data stays on the device for that account and the app shows a problem. If the imported Tracker file had not been uploaded completely, it is imported again (`SyncFile+Account`).
- Errors that do not go away by themselves (a full iCloud storage, a field missing in the Production schema) are shown above every Area; the refused records are sent again when the app becomes active.
- Sync runs only in signed builds, on the Mac and the iPhone (they carry the iCloud entitlement; Swift sees `CLOUDKIT_SYNC`, see `Config/Base.xcconfig`). Unsigned builds from `run.sh` and CI keep the data in a local file, and so does `./run.sh run-mac`: it signs the app with the Apple Development certificate but without a provisioning profile, so the app keeps calendar and microphone permissions but has no iCloud entitlement. For a local build that syncs put `DEVELOPMENT_TEAM = …` into the gitignored `Config/Signing.local.xcconfig` and run from Xcode; automatic signing registers the container and the iCloud and push capabilities for the bundle ID.

OpenRouter and STT keys are the user's runtime keys, entered in the app; they are not CI secrets unless an integration test needs them.
