# What the Mac release needs to sync through iCloud

Research for [#60](https://github.com/dk2la/organaiser/issues/60), part of the [Tracker 2.0 map](https://github.com/dk2la/organaiser/issues/58). Code facts refer to `develop` at `ec6bc21`. Nothing here was built, signed or run against CloudKit: the code was traced, and the Apple facts come from the linked pages.

## Answer

- **Signing.** CloudKit and push are allowed for Developer ID apps, but both are restricted entitlements, so the app needs an embedded Developer ID provisioning profile. The change is one entitlements file, a few lines in `project.yml`, one profile in the repository secrets, and edits to the export options and the Release workflow.
- **Existing Mac Tasks are ignored: neither uploaded nor deleted.** A build without sync uses `Tracker.json`; a build with sync uses `Tracker-CloudKit.json`. No code reads the first into the second. The user would see an empty Tracker while the old file stays on disk. An import step is needed.
- **Turning sync on as the code is now can damage data that is already in iCloud.** A new device writes the default Statuses before it has fetched anything, and its copy wins: renamed or reordered default Statuses go back to the defaults, and deleted ones come back.
- **Large uploads can fail.** The app hands all pending records to CloudKit in one batch. Above CloudKit's limit the batch fails, and the app only logs it.
- **No release has shipped yet.** The only Release run (0.1.0) stopped because every secret and variable was missing. If sync goes into the first published Mac build, only data from local builds needs importing.

## 1. Signing: what is needed and why

| Fact | Source |
|---|---|
| Developer ID supports "iCloud: CloudKit" and "Push notifications" | [Supported capabilities (macOS)](https://developer.apple.com/help/account/reference/supported-capabilities-macos/) |
| Restricted entitlements must be authorized by a provisioning profile; the unrestricted ones are get-task-allow, app groups, App Sandbox and Hardened Runtime | [TN3125, "Entitlements on macOS"](https://developer.apple.com/documentation/technotes/tn3125-inside-code-signing-provisioning-profiles) |
| The profile is at `Contents/embedded.provisionprofile` | [TN3125, "Profile location"](https://developer.apple.com/documentation/technotes/tn3125-inside-code-signing-provisioning-profiles) |
| `CKSyncEngine` requires the CloudKit and remote notification entitlements | [CKSyncEngine](https://developer.apple.com/documentation/cloudkit/cksyncengine-5sie5) |
| A Developer ID profile is valid for 18 years. It is checked at every launch, and once it expires the app no longer launches | [Developer ID certificates](https://developer.apple.com/help/account/certificates/create-developer-id-certificates/) |
| Enabling or disabling app services invalidates a profile; it must be regenerated | [Edit, download, or delete profiles](https://developer.apple.com/help/account/provisioning-profiles/edit-download-or-delete-profiles/) |
| `com.apple.developer.icloud-container-environment` is `Development` or `Production` | [Entitlement reference](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.icloud-container-environment) |
| The export option `iCloudContainerEnvironment` sets that entitlement and defaults to Production for distribution signing | `xcodebuild -help`, Xcode 27.3 |
| `com.apple.developer.aps-environment` is `development` or `production` | [Entitlement reference](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.aps-environment) |

Today:

- The Mac target has the iCloud entitlements and `ORGANAISER_CLOUDKIT: YES` in Debug only (`project.yml:71-79`).
- The workflow archives with manual Developer ID signing and no profile (`.github/workflows/release.yml:129-139`). The export is manual and has no `provisioningProfiles` key (`Config/ExportOptions-mac.plist`).
- `CLOUDKIT_SYNC` needs both `ORGANAISER_CLOUDKIT = YES` and code signing (`Config/Base.xcconfig`), so unsigned CI builds stay local after the change.

### Profile in a secret, or automatic signing?

`docs/plan.md:106` offers both. **Use a manual profile in a secret.**

- It keeps the current manual signing and the existing certificate, and does not depend on Apple creating anything during a release.
- The automatic route is uncertain. `xcodebuild -help` says that exporting a manually signed archive with automatic signing creates profiles and cloud-managed certificates. Cloud-managed Developer ID certificates are a [separate permission for Admins](https://developer.apple.com/help/account/access/roles/). Two Apple Developer Forums threads ([701722](https://developer.apple.com/forums/thread/701722), [750283](https://developer.apple.com/forums/thread/750283)) report that Developer ID export with an API key fails. I saw only search excerpts of them, and they are old, so this is a reason for caution, not proof.
- The App Store Connect API can also create the profile: it has the type [`MAC_APP_DIRECT`](https://developer.apple.com/documentation/appstoreconnectapi/profilecreaterequest/data-data.dictionary/attributes-data.dictionary). That is a later option if handling the file by hand becomes a nuisance.

### The profile also fixes API key storage

`KeychainSecretStore` always uses the data protection keychain (`Packages/OrganaiserKit/Sources/OrganaiserCore/Capture/Settings/KeychainSecretStore.swift:59-68`). Its access groups come from entitlements that [a profile must authorize](https://developer.apple.com/documentation/technotes/tn3137-on-mac-keychains). A Mac release without a profile therefore most likely cannot save the OpenRouter and ElevenLabs keys. This follows from the documentation and the code's own comment (lines 7-9); it was not tested. It contradicts the v0.1.0 release notes and means the profile is needed even without sync.

## 2. What happens to Tasks already on the Mac

1. The store and its file are chosen at compile time: `Tracker-CloudKit.json` with sync, `Tracker.json` without (`Apps/Shared/AppDependencies.swift:21-25`). Both are in the same Application Support folder (`:103-105`).
2. `CloudKitTrackerStore` reads only its own file; if it is missing, it starts empty (`CloudKitTrackerStore.swift:81-89`). Nothing else mentions `Tracker.json`. The formats differ too: an array of records against a `SyncFile` (`FileTrackerStore.swift:47-51`, `CloudKitTrackerStore.swift:365-369`).
3. Result: Tasks, Projects, Notes, Captures and the Activity log disappear from the screen but stay in `Tracker.json`. Going back to a build without sync shows them again, and the two files then diverge.

`./run.sh run-mac` builds without sync (`run.sh:195-217`), so it writes `Tracker.json` as well.

### When the iPhone already has data

| Data | What the code does | Verdict |
|---|---|---|
| Tasks, Notes, Captures | Records are identified by UUID, so both sides are kept (`TrackerRecord.swift:14-24`) | Safe. The same Task typed on both devices stays as two Tasks |
| Duplicate Task keys | The earlier Task (creation time, then id) keeps the key; the later one gets the next number (`TrackerState+Sync.swift:61-83`). Tested in `SyncTests.swift:47-113` | Safe, but the old key is **not** kept as an alias, so a written reference to it now finds the other Task |
| Task key counters | The higher number wins (`CloudKitTrackerStore.swift:353-360`) | Safe |
| Projects with the same key | Both stay; the later one gets a new key (`ORG` becomes `ORGA`) and its Tasks keep aliases (`TrackerState+Sync.swift:33-43`) | Safe, but the user has two Projects to merge by hand, and there is no command for that |
| Default Statuses | Fixed IDs, so no duplicate columns (`Status.swift:28-38`) | **Not safe, see below** |

### Risk 1: a new device resets the Statuses

1. On first launch the sync file is empty, so `load()` returns nothing (`CloudKitTrackerStore.swift:35-38`).
2. The command layer adds the five defaults and saves them (`CommandLayer.swift:137-146`, `TrackerState+Sync.swift:23-27`). That queues five uploads (`CloudKitTrackerStore.swift:46-55`).
3. When the server's Statuses arrive, a record with a pending upload keeps the **local** value (`:255-259`). If the upload goes first, the server reports a conflict and the local value wins again (`:308-318`, `:353-360`).

So a default Status renamed or moved on the iPhone returns to its default name and position on both devices, and a deleted "To Do", "In Progress" or "On Hold" is created again. Statuses the user added are not affected. This hits **every** new device, including a second iPhone or a reinstall, and importing `Tracker.json` as it is would do the same. No test covers it.

### Risk 2: big first uploads

`nextRecordZoneChangeBatch` puts all pending changes into one batch with `RecordZoneChangeBatch(recordsToSave:recordIDsToDelete:)` (`CloudKitTrackerStore.swift:191-213`). Apple's limit is [250 records per batch for the sync engine](https://developer.apple.com/documentation/cloudkit/cksyncengine-5sie5) (the [error's page](https://developer.apple.com/documentation/cloudkit/ckerror/limitexceeded) gives 400 records and 2 MB as guidelines); above it the send fails with `limitExceeded`. That error is not among those the engine retries by itself, and the app only logs it (`:295-297`), although the comment there says the engine retries. The data stays on the device but does not reach iCloud. Every command adds an Activity log record, so 250 is easy to reach in an import. `init(pendingChanges:recordProvider:)` stays within the limit automatically.

The same branch swallows any other permanent error, for example a rejected field when the Production schema was not deployed.

### Risk 3: signing out of iCloud

Sign-out and account switch delete the local copy (`:220-222`, `:330-337`), including changes not uploaded yet. Apple says to [delete the previous account's data](https://developer.apple.com/documentation/cloudkit/cksyncengineaccountchangetype), but its [sample](https://github.com/apple/sample-cloudkit-sync-engine/blob/main/SyncEngine/SyncedDatabase.swift) names unsent data as an open question. So `Tracker.json` must be kept as a backup after the import.

### Risk 4: Debug and Release share one sync file

Debug from Xcode uses the Development environment and Release would use Production, but both use `Tracker-CloudKit.json`, which holds the engine state and the server's record metadata. Records already sent to Development are no longer pending, so a Release build that opens the file would not upload them to Production. The same applies to an iPhone that goes from an Xcode build to TestFlight. How CloudKit reacts to the foreign engine state is not verified. Use a separate file per environment.

## 3. Checking the claims in `docs/plan.md`

| Claim | Result |
|---|---|
| The iCloud entitlement needs a profile (line 108) | Correct |
| Switch to automatic signing with the API key, or use a profile secret (106) | The secret route fits; the automatic route is doubtful for Developer ID |
| Add a Release entitlements file with Production values and set `ORGANAISER_CLOUDKIT = YES` (108) | Correct but incomplete: it leaves out the import, the Status reset, the batch limit and the file per environment |
| The Mac app will need a profile when it "gains" keychain access groups (106) | It most likely needs one already, for the API keys |
| TestFlight and App Store builds use Production (98) | Correct ([Apple](https://developer.apple.com/documentation/cloudkit/deploying-an-icloud-container-s-schema)). The Developer ID build must be set to Production too |
| Production schema changes are additive only (104, 114) | Correct (same page) |
| Deploy the schema before the release (98-102) | Correct. Note that a field exists in Development only after a record with a value in it was saved, or after a schema import, so optional fields such as `deletedAt`, `noteID` and `aliases` need a value once |

`release/0.1.1` and `release/0.2.0` change none of this.

## 4. Changes, in order

App code first: with today's code, turning on signing alone would hide the Mac's Tasks and reset Statuses.

1. **Batches.** Build them with `init(pendingChanges:recordProvider:)`. On `limitExceeded`, queue the records again. Show permanent sync errors to the user instead of only logging them.
2. **Statuses.** Treat the defaults a device adds by itself as provisional: the server's copy wins, and after the first complete fetch, defaults the server does not have are dropped if it has Statuses at all. Move any Task whose Status no longer exists to Backlog, because the board shows only Tasks with a known Status (`ListBoard.swift:44-48`). Add tests.
3. **Separate sync files** for Development and Production.
4. **Import `Tracker.json` once** when a sync build first starts:
   - read it into the sync store and queue every record for upload, with Statuses following rule 2;
   - keep the UUIDs, so a repeated import does not duplicate Tasks;
   - save a marker together with the imported data, so a later start does not bring back deleted Tasks;
   - never delete `Tracker.json`; at most rename it to a backup;
   - if the file cannot be read, say so and leave it alone;
   - work without an iCloud account too: Tasks must be visible at once, not after the first sync.
5. **Task keys (optional).** Keep the old key as an alias when a duplicate is renumbered, as moving a Task already does.
6. **Entitlements.** Add `Config/OrganaiserMac-Release.entitlements`: the contents of `OrganaiserMac-CloudKit.entitlements` with `com.apple.developer.aps-environment = production` and `com.apple.developer.icloud-container-environment = Production`.
7. **`project.yml`**, Mac target, Release configuration: `CODE_SIGN_ENTITLEMENTS` set to the new file, `ORGANAISER_CLOUDKIT: YES`, and `PROVISIONING_PROFILE_SPECIFIER: "$(ORGANAISER_MAC_PROFILE)"`. Pass `ORGANAISER_MAC_PROFILE` on the command line. Passing `PROVISIONING_PROFILE_SPECIFIER` itself would apply it to the Swift package targets too, which is [reported to fail](https://forums.swift.org/t/xcode-14-beta-code-signing-issues-when-swiftpm-targets-include-resources/59685).
8. **`Config/ExportOptions-mac.plist`**: add `provisioningProfiles` (`com.dk2la.organaiser` → profile name) and `iCloudContainerEnvironment = Production`.
9. **`.github/workflows/release.yml`**, Mac job:
   - require the new secret `DEVELOPER_ID_PROFILE_BASE64`;
   - decode it, install it in Xcode's provisioning profile folder, read its name, and remove it in the cleanup step;
   - pass the name to the archive and the export;
   - after the export, fail unless `embedded.provisionprofile` exists, and unless the signature has the container, `Production` for iCloud, `production` for push, and `com.apple.application-identifier`;
   - start the exported app on the runner and check that it stays running. An app whose entitlements the profile does not cover is expected to be killed at launch, and notarization is not known to catch that.
10. **A dry run.** The workflow runs only on a push to `master`, so the first test of this signing would be a real release. Add a manual run that builds, signs and checks but does not tag or publish.
11. **Docs.** Update `docs/plan.md` (secrets table, lines 106-114), the comments in `project.yml` and the release notes.

Steps 1 to 3 also matter for the iPhone and can ship before Mac sync.

## 5. Only the owner can do

1. Create the **Developer ID Application certificate** and export it as a `.p12`, if not done yet. Only the [Account Holder](https://developer.apple.com/help/account/access/roles/) can create it.
2. In Certificates, Identifiers & Profiles, check that the App ID `com.dk2la.organaiser` has **iCloud (CloudKit) with the container `iCloud.com.dk2la.organaiser`** and **Push Notifications** ([Account Holder or Admin](https://developer.apple.com/help/account/identifiers/enable-app-capabilities/)). Do this before step 3, because changing it invalidates profiles.
3. Create a **Developer ID provisioning profile** for that App ID with the same certificate that is in the `.p12`, and download it.
4. Add the **repository secrets**: the new `DEVELOPER_ID_PROFILE_BASE64`, and the variable and secrets already listed in `docs/plan.md`. The repository had none of them when this was written.
5. Create the full schema in Development with a signed Debug build (or with `cktool import-schema`), then **deploy it to Production** in [CloudKit Console](https://developer.apple.com/documentation/cloudkit/deploying-an-icloud-container-s-schema).
6. Before the first sync build, **copy `Tracker.json`** from `~/Library/Application Support/com.dk2la.organaiser/` to a safe place.
7. After the release, check on real devices, signed in to the same Apple Account: old Mac Tasks appear on the iPhone, renamed Statuses keep their names, and an edit on each device reaches the other.

## 6. Not verified

- Signing, export and launch of a Developer ID build with this profile, and sync between two real devices.
- The App ID's current capabilities, and whether the Development schema exists. Both need the owner's account.
- Whether `CKSyncEngine` sends a sign-in event on its very first start. The app queues everything again on sign-in (`CloudKitTrackerStore.swift:217-219`), and an account change [clears pending changes](https://developer.apple.com/documentation/cloudkit/cksyncengine-5sie5/event/accountchange), so the import must work in both cases.
- Whether changes that failed with `limitExceeded` stay pending in the engine.
- That macOS kills the app at launch without a matching profile: Apple's [forum post on code signing crashes](https://developer.apple.com/forums/thread/706427) says so in a search excerpt, but the page could not be opened.
- The installed Xcode's profile folder on the GitHub runner. On Xcode 27.3 locally it is `~/Library/Developer/Xcode/UserData/Provisioning Profiles`.

## 7. New questions

- Should the import run by itself, or ask first? Asking helps if the Mac holds only test data.
- Should Mac sync ship before Tracker 2.0? Its new fields need another schema deployment, but shipping sync first means the Tracker 2.0 migration deals with one copy of the data, not two.
