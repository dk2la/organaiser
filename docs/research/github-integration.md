# What a GitHub integration can do without our own server

Research for [#62](https://github.com/dk2la/organaiser/issues/62), checked on 2026-12-22. It lays out options; the decision belongs to [#67](https://github.com/dk2la/organaiser/issues/67).

Claims cite the page that owns them. **Inference** marks our own reasoning, **Tested** a read-only API call against this repository, **Unverified** something no primary source settled.

## Summary

| Feature | Apps alone? | What is lost without a server |
|---|---|---|
| Link pull requests, branches and commits by Task key | Yes | Only delay |
| Change Status when a pull request opens or merges | Yes, while some device is awake | Nothing happens while the Mac is off or asleep and the iPhone app is suspended; changes catch up later |
| One-way: GitHub Issues into Tasks | Yes | Delay |
| Two-way sync with GitHub Issues | Possible, but the riskiest part | No atomic writes, no single writer, two devices can both act |

- An app cannot receive GitHub webhooks, so it must poll. For one user and a few repositories, rate limits are not the constraint; device availability is.
- The Mac is the natural poller. The iPhone can refresh when opened and otherwise receive the Mac's results through CloudKit. **That needs iCloud sync in the Mac release, which does not exist yet.**
- The simplest sign-in for one user is a fine-grained personal access token. The most polished is a GitHub App with user sign-in, at the cost of token rotation.

## Where the app stands today

From `develop` at `ec6bc21`:

- **The Mac release build does not sync.** It keeps Tracker data in a local file; only Debug builds and the iOS app have CloudKit ([plan.md, "Release checklist"](../plan.md)). Until that changes, each device has its own Tasks, and each would need its own complete GitHub integration.
- **Keychain.** `KeychainSecretStore` saves keys as synchronizable items in the data protection keychain, so iCloud Keychain carries them between devices. `CaptureSecret` lists only the OpenRouter and ElevenLabs keys, so a GitHub token needs a new case or a more general store.
- **The Mac release may be unable to store any key (Unverified).** Apple says access groups for the data protection keychain come from entitlements that ["must be authorized by a provisioning profile"](https://developer.apple.com/documentation/technotes/tn3137-on-mac-keychains). `plan.md` says the Mac build has no profile. Check this on a release build; it would also affect the existing Capture keys.
- **Sync conflicts are resolved per record.** The record a device is sending replaces the server's copy (`CloudKitTrackerStore.resolve`). A Status change from a device with old data can therefore overwrite a newer title.
- **Only `backlog` and `done` Statuses have a role.** "In Progress" is an ordinary, renamable, deletable Status, so an "on open" rule must store which Status it targets.
- **`Actor` is the user or an Agent.** A change caused by GitHub fits neither.
- iOS has the `remote-notification` background mode but not background fetch (`Apps/iOS/Info.plist`).

## What Linear does

- Linear is a service with a GitHub App and webhooks. Commit linking has the user [add a webhook by hand](https://linear.app/docs/github#enable-commit-linking) with a URL and secret from Linear.
- **Linking:** an issue ID in the [branch name or pull request title](https://linear.app/docs/github#link-through-pull-requests), or a magic word plus ID in the title or description. Commits need a magic word before the ID. Words in pull request comments do not link.
- **Three kinds of words:** closing (`fixes`, `closes`), non-closing (`ref`, `part of`; moves Status but not on merge) and relation (`relates to`; no Status change). `skip ENG-123` or `ignore ENG-123` prevents a link.
- **Status:** configurable for drafted, opened, review requested, ready for merge and merged. The default is ["In Progress" on open and "Done" on merge](https://linear.app/docs/github#issue-status-updates). With several linked pull requests, the last one decides.
- **Rules per target branch**, for example merged to `staging` means "In QA" ([source](https://linear.app/docs/github#branch-specific-rules)).
- **GitHub Issues:** [one-way or two-way per repository](https://linear.app/docs/github#configure-github-issues-sync), new issues only. Title, description, status, assignee, labels, sub-issues, comments and priority sync. Only one repository per team can be two-way.
- Linear itself calls two-way sync ["a temporary transition tool rather than a permanent solution"](https://linear.app/docs/github-to-linear#pre-migration-planning) because of its limitations and potential for confusion.
- Linear also posts [linkback comments](https://linear.app/docs/github#linkbacks) on GitHub.

## Sign-in options

| | Fine-grained personal token | GitHub App, device flow | GitHub App, browser + PKCE | OAuth app |
|---|---|---|---|---|
| Owner registers an app | No | Yes | Yes | Yes |
| User experience | Create a token on GitHub, paste it | Type a code on github.com | Normal sign-in, then install the app on repositories | As the flow used |
| Access | Chosen repositories and permissions of one owner | Chosen repositories and permissions | Same | Broad `repo` scope for private data |
| Secret shipped in the app | None | None | Client secret | Depends on the flow |
| Token lifetime | Set by the user | 8 h, with a 6-month refresh token | Same | Same for new apps from 2027-01-05 |

**Personal access token**
- Limited to [one user or organization, chosen repositories and specific permissions](https://docs.github.com/en/authentication/keeping-your-account-and-data-secure/managing-your-personal-access-tokens#fine-grained-personal-access-tokens). An organization can require approval.
- Known gaps: several organizations with one token, and repositories where the user is an outside collaborator ([source](https://docs.github.com/en/authentication/keeping-your-account-and-data-secure/managing-your-personal-access-tokens#fine-grained-personal-access-tokens-limitations)).
- It does not rotate, so it matches how the app already syncs keys (**inference**).
- GitHub advises a GitHub App for [long-lived integrations](https://docs.github.com/en/apps/creating-github-apps/about-creating-github-apps/deciding-when-to-build-a-github-app#choosing-between-a-github-app-or-a-personal-access-token) and says an app [should never use a personal token](https://docs.github.com/en/apps/creating-github-apps/about-creating-github-apps/best-practices-for-creating-a-github-app#use-the-appropriate-token-type).

**GitHub App with a user access token**
- GitHub [prefers it over OAuth apps](https://docs.github.com/en/apps/oauth-apps/building-oauth-apps/differences-between-github-apps-and-oauth-apps): finer permissions, and issues and pull requests without code access.
- The app's private key [must never ship in a native app](https://docs.github.com/en/apps/creating-github-apps/about-creating-github-apps/best-practices-for-creating-a-github-app#private-keys), so installation tokens, which act without a user, are out.
- **GitHub's own pages disagree on the flow.** One says [desktop applications should use the device flow](https://docs.github.com/en/apps/creating-github-apps/authenticating-with-a-github-app/generating-a-user-access-token-for-a-github-app#using-the-device-flow-to-generate-a-user-access-token). Another says [not to enable it outside constrained environments](https://docs.github.com/en/apps/creating-github-apps/about-creating-github-apps/best-practices-for-creating-a-github-app#dont-enable-device-flow-without-reason), because of phishing, and prefers PKCE.
- PKCE does not remove the client secret: it is still [required](https://docs.github.com/en/apps/creating-github-apps/authenticating-with-a-github-app/generating-a-user-access-token-for-a-github-app#using-the-web-application-flow-to-generate-a-user-access-token), and GitHub accepts that native apps ship it. Our public repository could not contain it; CI would inject it, and it could still be extracted from the app.
- The device flow needs only the client ID, also [for refreshing](https://docs.github.com/en/apps/creating-github-apps/authenticating-with-a-github-app/refreshing-user-access-tokens).
- [`ASWebAuthenticationSession`](https://developer.apple.com/documentation/authenticationservices/aswebauthenticationsession) covers browser sign-in on both platforms. **Unverified:** that GitHub accepts a custom scheme such as `organaiser://` as a callback; its docs only show `https` and loopback URLs.
- A [private GitHub App](https://docs.github.com/en/apps/creating-github-apps/registering-a-github-app/making-a-github-app-public-or-private) installs only on its owner's account. Work organizations or other users of Organaiser need a public one, and an organization may have to approve it.

**Token rotation and two devices**
- Using a refresh token [invalidates it and the old access token](https://docs.github.com/en/apps/creating-github-apps/authenticating-with-a-github-app/refreshing-user-access-tokens#about-user-access-tokens-that-expire). If both devices shared one pair through iCloud Keychain, a refresh on one would break the other until the Keychain caught up, and simultaneous refreshes could sign one out (**inference**).
- The safe design is a separate sign-in per device, stored without Keychain sync (**inference**). GitHub allows [ten tokens per user, app and scope](https://docs.github.com/en/apps/oauth-apps/building-oauth-apps/authorizing-oauth-apps#creating-multiple-tokens-for-oauth-apps) for OAuth apps.
- **From 2027-01-05, newly registered GitHub Apps and OAuth apps [support only expiring tokens](https://docs.github.com/en/apps/creating-github-apps/authenticating-with-a-github-app/refreshing-user-access-tokens#about-user-access-tokens-that-expire).** Plan for rotation whichever app type is chosen.

**Permissions** ([full list](https://docs.github.com/en/rest/authentication/permissions-required-for-fine-grained-personal-access-tokens)): Pull requests read; Contents read for branches and commits; Issues read, or write for two-way sync. Contents read also exposes the source code, so linking pull requests only needs noticeably less access.

## Polling, limits and webhooks

**Webhooks**
- A webhook needs a server that [answers within 10 seconds](https://docs.github.com/en/webhooks/using-webhooks/best-practices-for-using-webhooks#respond-within-10-seconds). Failed deliveries are [not retried automatically](https://docs.github.com/en/webhooks/using-webhooks/handling-failed-webhook-deliveries) and can be [redelivered for 3 days](https://docs.github.com/en/webhooks/testing-and-troubleshooting-webhooks/redelivering-webhooks).
- `gh webhook forward` can deliver to a Mac, but is [not supported for production](https://docs.github.com/en/webhooks/testing-and-troubleshooting-webhooks/using-the-github-cli-to-forward-webhooks-for-testing).

**Limits**
- 5,000 REST requests an hour **per user, shared by all of the user's tokens and apps** ([source](https://docs.github.com/en/rest/using-the-rest-api/rate-limits-for-the-rest-api#primary-rate-limit-for-authenticated-users)). `gh` and coding agents on the same account use the same budget. GraphQL has a separate [5,000 points an hour](https://docs.github.com/en/graphql/overview/rate-limits-and-query-limits-for-the-graphql-api).
- An unchanged answer to a conditional request (`304`) [does not count](https://docs.github.com/en/rest/using-the-rest-api/best-practices-for-using-the-rest-api#use-conditional-requests). **Tested:** two repeats of a pull request list with its ETag returned `304` and the used count stayed at 74.
- Search allows only [30 requests a minute](https://docs.github.com/en/rest/search/search#rate-limit), so do not search once per Task.
- Creating content is limited to about [80 requests a minute and 500 an hour](https://docs.github.com/en/rest/using-the-rest-api/rate-limits-for-the-rest-api#about-secondary-rate-limits), which matters for a first bulk export.
- Ignoring limits [may get the integration banned](https://docs.github.com/en/rest/using-the-rest-api/rate-limits-for-the-rest-api#exceeding-the-rate-limit).

**Budget (inference).** Four lists per repository (pull requests, issues, branches, commits) once a minute is at most 240 requests an hour, plus extra pages. Ten repositories are at most 2,400, and far fewer with ETags. Two devices double that.

**What to poll**

| Need | Endpoint | Notes |
|---|---|---|
| Pull requests | [`GET /repos/{o}/{r}/pulls`](https://docs.github.com/en/rest/pulls/pulls#list-pull-requests), `state=all`, `sort=updated`, `direction=desc` | Title, body, branch, target, draft, `merged_at`. No `since`: read pages until a known time |
| Issues | [`GET /repos/{o}/{r}/issues`](https://docs.github.com/en/rest/issues/issues#list-repository-issues) with `since` | Also returns pull requests. **Tested:** includes `merged_at`, not the branch name |
| Branches | [`GET .../git/matching-refs/heads/{prefix}`](https://docs.github.com/en/rest/git/refs#list-matching-references) | Prefix match only; list `heads/` and match keys locally |
| Commits | [`GET .../commits`](https://docs.github.com/en/rest/commits/commits#list-commits) with `since` | One branch per request |
| Activity | [`GET .../events`](https://docs.github.com/en/rest/activity/events) | Not a reliable trigger, see below |

- The Events API is polling-friendly, but [latency ranges from 30 seconds to 6 hours](https://docs.github.com/en/rest/activity/events#list-public-events) and it keeps at most 300 events from 30 days. **Tested:** its pull request object holds only IDs, number and branches, no title or merge time.
- The Notifications API accepts [only classic personal tokens](https://docs.github.com/en/rest/activity/notifications#about-github-notifications).

## Feature 1: linking by Task key

**Works from the apps alone.** Match Task keys in pull request titles, bodies and branch names, and in commit messages, against known Project keys and aliases.

- **Pull requests** are the strongest source: one list has the title, body, branch and state, and stays available after merge.
- **Branches** help only before a pull request exists, and disappear once deleted. **Tested:** `matching-refs/heads/feature/` returned nothing here, because this repository deletes merged branches. Store the link when first seen.
- **Commits** cost the most: a request per branch and access to code. Commits on the default branch, or those of an already linked pull request, are the cheap subset.
- **False matches (inference).** Tasks without a Project use the prefix `T`, so `T-1` in ordinary text looks like a Task key. Options: map repositories to Projects, require a magic word outside branch names, or ignore `T-`.
- **A Task that changes Project** keeps its old key as an alias, so existing branches still match.
- **A renumbered Task does not.** If two offline devices create the same key, sync gives the later Task a new number, and a branch already named with the old key then points to the other Task (**inference**).
- **"Copy branch name"** needs no network or sign-in and makes linking reliable.
- **Links back from GitHub:** [autolinks](https://docs.github.com/en/repositories/managing-your-repositorys-settings-and-features/managing-repository-settings/configuring-autolinks-to-reference-external-resources) turn a prefix such as `ORG-` into a URL and need repository admin rights. Organaiser has no web page for Tasks. **Unverified:** whether an `organaiser://` target is allowed.
- A comment on the pull request is possible with write access, but in a public repository it would publish the Task title.

## Feature 2: automatic Status changes

**Works from the apps alone, with delay.** The poller compares each linked pull request with its last known state (draft, open, merged, closed) and runs the ordinary move command.

- **Compare states, not events.** After a night offline the app sees only that a pull request is merged. It should go straight to the final Status.
- **Apply each transition once.** Record "merge of pull request 57 applied". Otherwise a Task the user reopens by hand moves back to Done on the next poll.
- **Default rules** could follow Linear: open to In Progress, merged to Done. Open questions are drafts, review requested, closed without merge, and several pull requests per Task.
- **Target branch matters here.** This repository merges features into `develop` and releases into `master`. "Merged" can mean either, so a rule per target branch may be needed.
- **Activity log and undo** should show that GitHub caused the change. That needs a new Actor or a cause field.
- **Delay:** about the polling interval while the Mac is awake; unbounded otherwise.
- **GitHub now does this for its own issues.** [Issue statuses](https://docs.github.com/en/issues/tracking-your-work-with-issues/learning-about-issues/about-issue-statuses) (public preview) move an issue to In progress or In review when a pull request is linked. That helps only Tasks synced with an issue.

## Feature 3: GitHub Issues

### Options

1. **Link only.** Attach an issue to a Task by URL and show its state. Read access, no conflicts.
2. **Import once**, or on request.
3. **One-way, GitHub to Tasks.** New issues become Tasks; GitHub owns the synced fields. Read access.
4. **One-way plus closing.** As 3, and completing the Task closes the issue. One small, repeatable write.
5. **Two-way.** Both sides edit and create.

### Field mapping

| Organaiser | GitHub | Fit |
|---|---|---|
| Title, description | `title`, `body` | Good |
| Status | `open`/`closed` with a reason, plus the preview [`status`](https://docs.github.com/en/rest/issues/issues#update-an-issue) field | Partial: GitHub has a fixed set, Organaiser's are editable. "On Hold" has no match |
| Labels, comments, subtasks (planned) | Labels, comments, [sub-issues](https://docs.github.com/en/rest/issues/sub-issues) | Good |
| Sprint | Milestone | Weak |
| Priority, Deadline, estimate | [Issue fields](https://docs.github.com/en/issues/tracking-your-work-with-issues/using-issues/managing-issue-fields-in-your-organization), where the repository owner has set them up | Partial: fields differ per owner |
| Planned date, Event links, Checklist items | None | Stays local |

### Why two-way is hard without a server

- **No safe overwrite.** GitHub [does not support conditional writes](https://docs.github.com/en/rest/using-the-rest-api/best-practices-for-using-the-rest-api#use-conditional-requests) unless an endpoint says so. Between reading and writing, someone else's edit can be lost. Keeping the last synced value of each field allows a three-way merge and narrows the gap, but does not close it.
- **Duplicate issues.** No idempotency key is documented for creating an issue. Two devices, or a retry after a timeout, can create two (**inference**). A hidden marker in the body lets the app find and repair duplicates; allowing only one device to create them avoids most.
- **Echoes.** The app's own write comes back in the next poll and must be recognized.
- **Deletions and transfers** return [`410`, `404` or `301`](https://docs.github.com/en/rest/issues/issues#get-an-issue) for a single issue. **Inference:** a changed-since list does not show them, so each linked issue needs an occasional check. Trash has no GitHub equivalent.
- **Lost permissions look like deletion:** both can be `404`. Never delete Tasks on a `404`.
- **Silent drops.** Without push access, label, milestone and assignee changes are [silently ignored](https://docs.github.com/en/rest/issues/issues#update-an-issue).
- **Privacy.** Creating issues from Tasks in a public repository publishes them. Two-way sync should be opt-in per Project.

## Mac and iPhone

| | Mac | iPhone |
|---|---|---|
| Runs | While the app is open and the Mac is awake | In the foreground, plus short background slots chosen by iOS |
| Polling | Every minute or so is realistic | Only in the foreground |
| Background | [App Nap](https://developer.apple.com/library/archive/documentation/Performance/Conceptual/power_efficiency_guidelines_osx/AppNap.html) can throttle timers of a hidden app | [`BGAppRefreshTask`](https://developer.apple.com/documentation/backgroundtasks/choosing-background-strategies-for-your-app): up to 30 seconds, at a time the system chooses |
| Fresh data | From its own polling | On opening, or from CloudKit when the Mac has synced |

- On the Mac, [`NSBackgroundActivityScheduler`](https://developer.apple.com/documentation/foundation/nsbackgroundactivityscheduler) suits intervals of 10 minutes or more. Polling each minute needs an activity assertion, at some energy cost.
- On iOS, [`earliestBeginDate`](https://developer.apple.com/documentation/backgroundtasks/bgtaskrequest/earliestbegindate) is a lower bound with no promise the task runs then. The app would also need the background fetch mode.
- `CKSyncEngine` uses [silent notifications](https://developer.apple.com/documentation/cloudkit/cksyncengine-5sie5) to learn about changes, so a Mac update can reach a suspended iPhone app. Its schedule is "indeterminate", and iOS [does not guarantee background notifications](https://developer.apple.com/documentation/usernotifications/pushing-background-updates-to-your-app).
- So "your pull request was merged" cannot be a dependable, prompt iPhone notification without a server.

### If both devices poll

- Requests double. Harmless at this scale.
- Both can see the same merge and both apply it: two Activity log entries, and undo has to handle a pair.
- The device with older data can overwrite newer edits to the Task, because the whole record is replaced.
- A manual move on one device can be reverted by a late automatic move from the other.
- With two-way sync, both can create the same issue.

**Ways to avoid it (inference)**

- **A. Only the Mac polls.** Simplest and safest. The iPhone shows synced results, which go stale while the Mac is off.
- **B. The Mac applies, the iPhone only reads.** The iPhone fetches fresh pull request state for display but never changes a Status or an issue.
- **C. Both apply, safely.** Fixed record IDs per link and transition, such as repository + pull request + "merged", make both devices write the same record. It also needs field-level merging of Tasks.
- **D. A lease in CloudKit.** One device at a time holds the right to apply. CloudKit [rejects a save based on an old version](https://developer.apple.com/documentation/cloudkit/ckerror/code/serverrecordchanged), which can enforce this, but it is more complex, and a suspended iPhone may hold the lease.

A, B and D depend on Mac iCloud sync.

## What only a server can do

- Receive webhooks and react within seconds while every device is off.
- Send prompt push notifications to the iPhone. APNs needs a [signing key](https://developer.apple.com/documentation/usernotifications/establishing-a-token-based-connection-to-apns) that must not ship in the app.
- Act as the app itself, with installation tokens.
- Be the single writer for two-way sync.
- Keep the client secret actually secret.

Middle grounds:

- **A small relay** that turns a webhook into a silent push. It holds no Tasks, but it is still a service to run and secure, and iOS may delay the push.
- **GitHub Actions** in each repository can react to pull requests, but has no good place to deliver to: a CloudKit server-to-server key reaches [only the public database](https://developer.apple.com/library/archive/documentation/DataManagement/Conceptual/CloudKitWebServicesReference/SettingUpWebServices.html), while Tasks live in the private one.
- **The own backend** in [ADR 0001](../adr/0001-cloudkit-and-local-mcp.md) would solve all of it. The GitHub integration alone does not require it.

## Packages for #67

| Package | Contains | Access | Main risk |
|---|---|---|---|
| 0. No sign-in | Copy branch name; paste a pull request or issue URL | None | Entirely manual |
| 1. Links | 0 + automatic pull request links and their state | Read | Low |
| 2. Links and Status | 1 + Status rules, polled by the Mac | Read | Delay; needs a rule for conflicts with manual moves |
| 3. Issues in | 2 + GitHub Issues become Tasks, optionally closed from the Task | Read, or Issues write | Moderate |
| 4. Two-way | 3 + edits and new issues in both directions | Issues write | High: lost edits, duplicates, accidental publishing |

Each package includes the previous one, so they can ship in steps.

## Not verified

- Whether the Mac release build can use the Keychain without a provisioning profile.
- Whether GitHub accepts a custom URL scheme as a callback, or as an autolink target.
- How often iOS would really run a background refresh for this app; Apple gives no number.
- Whether the ten-token limit, documented for OAuth apps, also applies to GitHub App user tokens.
- Nothing was built and no app or token was registered. The sign-in flows come from documentation only.
