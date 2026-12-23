# Releasing

The repository secrets, the Release workflow and the CloudKit steps. The git flow is in [CLAUDE.md](../CLAUDE.md).

## GitHub secrets and variables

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
- Each environment has its own file in Application Support, because the file holds the sync engine's state and the server's record metadata: `Tracker-CloudKit.json` for Development (Debug builds) and `Tracker-CloudKit-Production.json` for Production (Release builds).
- The first start of a build that syncs imports `Tracker.json`, the file of builds without sync, once per environment (`SyncFileOnDisk`). It only reads that file; if it cannot, the app says so and tries again at the next launch. Where iCloud already has the same record, iCloud's copy wins. Known limit: when the file is imported a second time (a second Mac set up from the first, a lost sync file), Tasks permanently deleted since then come back.
- A new device adds the default Statuses (and an updated one the default Status of any category it lacks) as provisional records and uploads nothing until it has fetched everything once, so it never resets the Statuses in iCloud (`ProvisionalRecords`).
- Every Project has its own Statuses (`Status.projectID`); a Status without it belongs to the Tasks without a Project. A Project from a version with one shared set gets copies of that set. Their ids are derived from the Project and the original Status, so every device makes the same records; they are provisional until everything was fetched, and iCloud's version of a record always wins. Tasks are not saved for this: a Task that still names an original Status is read as being in its Project's copy.
- Errors that do not go away by themselves (a full iCloud storage, a field missing in the Production schema) are shown above every Area; the refused records are sent again when the app becomes active.
- Sync runs only in signed builds (they carry the iCloud entitlement; Swift sees `CLOUDKIT_SYNC`, see `Config/Base.xcconfig`). Unsigned builds from `run.sh` and CI keep the data in a local file, and so does `./run.sh run-mac`: it signs the app with the Apple Development certificate but without a provisioning profile, so the app keeps calendar and microphone permissions but has no iCloud entitlement. For a local build that syncs put `DEVELOPMENT_TEAM = …` into the gitignored `Config/Signing.local.xcconfig` and run from Xcode; automatic signing registers the container and the iCloud and push capabilities for the bundle ID.
- Before the first TestFlight or Developer ID release with sync, the owner deploys the schema in CloudKit Console (Development → "Deploy Schema Changes…" to Production). The Development schema is created by the first records a debug build saves. Production schema changes are additive only: never rename or remove a field.

OpenRouter and STT keys are the user's runtime keys, entered in the app; they are not CI secrets unless an integration test needs them.
