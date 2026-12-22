# Can a team share a Tracker without our own server?

Research for [#61](https://github.com/dk2la/organaiser/issues/61), part of the [Tracker 2.0 map](https://github.com/dk2la/organaiser/issues/58). It lays out consequences; the choice is made in [#64](https://github.com/dk2la/organaiser/issues/64). Checked on 2026-12-22 against `develop` at `ec6bc21`, Apple's documentation and the CloudKit headers of the macOS 27.3 SDK. Nothing here was tested with two real iCloud accounts.

Statements marked **Inference** follow from the sources but are not stated by them.

## Answer

Yes, for a small team in which everyone has an Apple device, an iCloud account and Organaiser. CloudKit can share a whole record zone with up to about 100 people, and `CKSyncEngine` can sync zones shared by others.

What CloudKit enforces is only: owner, read-write or read-only, per share. Finer roles would be a convention inside the app. Today's data layout cannot be shared as it is: everything, private Notes and Captures included, is in one zone, and both conflict handling and Task key repair assume one person.

Our own backend removes those limits and is the only one of the three that gives real roles, non-Apple members and an Agent that works without a Mac. It costs hosting, accounts and a new sync layer.

## Comparison

| | CloudKit sharing | Own backend | Single-user, room for people |
| --- | --- | --- | --- |
| Real people in one Tracker | Yes | Yes | No; at most names on Tasks |
| Who can join | iCloud account holders | Anyone we let sign in | Only the user |
| Size limit | About 100 per share | Ours to set | Not applicable |
| Enforced roles | Owner, read-write, read-only; administrator from OS 26 | Any rule we write | None |
| Task keys | Provisional offline, or online allocation | Same choice, but simpler online allocation | As now |
| Agent | Each member's own Mac, with that member's access | Could also run remotely | As now |
| Who holds the data | The share owner's iCloud | Us | The user's iCloud |
| New running costs and duties | None for a server | Hosting, backups, security, accounts, personal data | None |
| ADR 0001 | Amended: no longer only the private database | Superseded | Stands |

## Option 1: CloudKit sharing

### What is shared

- A share covers either a whole custom zone or a hierarchy built with each record's `parent` reference. A record can be in only one share. ([CKShare](https://developer.apple.com/documentation/cloudkit/ckshare))
- One zone holds either a single zone-wide share or one or more hierarchical shares, not both. ([WWDC21, What's new in CloudKit](https://developer.apple.com/videos/play/wwdc2021/10086/))
- The data stays in the owner's private database. A participant sees it as a zone in their *shared* database. ([Shared Records](https://developer.apple.com/documentation/cloudkit/shared-records))
- References cannot cross zones. ([CKRecordZone](https://developer.apple.com/documentation/cloudkit/ckrecordzone))

**The current layout is not shareable.** All records are in one zone, `Tracker` (`CloudKitRecordMapper.swift:17`): Tasks, Projects, Notes, Captures with transcripts, and the Activity log, whose entries hold values before and after each change (`ActivityEntry.swift:13-15`). A zone-wide share exposes every record in the zone. A team needs its own zone, one per team or one per shared Project.

- A zone per Project gives access per Project. Statuses, labels and sprints then have to be repeated in each zone or belong to the Project.
- A zone per team keeps those together, but every member sees every Project in it.
- We found no API that moves a record to another zone. **Inference:** sharing an existing Project means copying its records to a new zone and deleting the originals, not switching a flag.
- Hierarchical sharing would avoid the copy, but Statuses and Task key counters are not children of a Project. **Inference:** it fits this model worse.

### Limits on people and roles

- Apple states a limit of 100 participants per share and says each needs an active iCloud account ([CKShare](https://developer.apple.com/documentation/cloudkit/ckshare)). The error page says limits can change and that CloudKit "generally enforces" 100 ([tooManyParticipants](https://developer.apple.com/documentation/cloudkit/ckerror/code/toomanyparticipants)). Whether the owner counts is not stated.
- Permissions are none, read-only and read-write. A read-write participant can change **or delete** any record in the share. ([CKShare](https://developer.apple.com/documentation/cloudkit/ckshare), [ParticipantPermission](https://developer.apple.com/documentation/cloudkit/ckshare/participantpermission))
- An administrator, who can also manage participants, exists only from macOS 26 and iOS 26 (`CKShareParticipant.h`). Older systems receive such a share as read-only ([administrator](https://developer.apple.com/documentation/cloudkit/ckshare/participantrole/administrator)). Organaiser supports macOS 15 and iOS 18 (`project.yml:5-6`). The page does not make clear whether "read-only" covers only the share record or the data too.
- **Inference:** a role such as "may comment but not edit" or "may not delete" can be hidden in our UI and rejected in our command layer, but the server will not enforce it. The only server-side boundary finer than one share is another zone with its own share.
- We found no API for transferring ownership of a share. If the owner stops sharing, participants lose access.
- Storage counts against the owner. When the owner's iCloud is full, saves by participants fail and only the owner can fix it. ([quotaExceeded](https://developer.apple.com/documentation/cloudkit/ckerror/quotaexceeded))

### Does everyone need an Apple account?

Yes: all access to private and shared databases needs an iCloud account (`CKDatabase.h:55`). An invitation can go to an email address or phone number, and from macOS 15 and iOS 18 also as a one-time link for someone whose address is unknown ([oneTimeURLParticipant](https://developer.apple.com/documentation/cloudkit/ckshare/participant/onetimeurlparticipant())). Joining still needs the account.

A web client is possible with [CloudKit JS](https://developer.apple.com/documentation/cloudkitjs), but its users also sign in with an Apple account, and it would be a separate app to build. We did not verify how well it handles shared zones.

### CKSyncEngine

It supports this. One engine syncs one database, so the app would run two: private and shared. ([CKSyncEngine](https://developer.apple.com/documentation/cloudkit/cksyncengine-5sie5), [WWDC23, Sync to iCloud with CKSyncEngine](https://developer.apple.com/videos/play/wwdc2023/10188/))

The app still has to handle invitations (`CKSharingSupported`, accepting a share), the sharing screen (`UICloudSharingController` on iOS, `NSSharingService` on macOS) and conflicts.

Changes our adapter needs:

| Now | Why it breaks with several people |
| --- | --- |
| One engine on the private database (`CloudKitTrackerStore.swift:113-118`) | Shared zones are never fetched |
| A fixed zone; `TrackerRecordID` has no zone (`CloudKitRecordMapper.swift:17,119-121`; `TrackerRecord.swift:38-50`) | Records from two zones cannot be told apart. Counters are named by prefix, so two zones with an ORG Project collide |
| The local copy wins every conflict except counters, and all known fields are written (`CloudKitTrackerStore.swift:14-15,353-361`; `CloudKitRecordMapper.swift:148-150`) | One person's title edit silently undoes another's Status change on the same Task. Needs a merge per field |
| Checklist, aliases and Event links are JSON inside the Task (`CloudKitRecordMapper.swift:63-64`) | Two people editing the same list lose one edit. Comments stored this way would too |
| A record deleted on the server while a local edit waits is created again (`CloudKitTrackerStore.swift:291-294`) | One person's edit revives what another deleted for good |
| Unknown save errors, including lack of permission, are only logged (`CloudKitTrackerStore.swift:295-297`) | A read-only member sees an edit that never reaches anyone |
| All pending changes go in one batch (`CloudKitTrackerStore.swift:194-212`) | Apple documents a limit of [250 records per batch](https://developer.apple.com/documentation/cloudkit/cksyncengine-5sie5). Copying a Project to a new zone can exceed it. This also applies to today's full re-upload. From reading the code; not reproduced |

### Unique Task keys with several writers

**How it works now.** Each device takes the next number from its local copy of the counter for that Project key (`CreateTask.swift:77-82`), so creation is instant and works offline. If two devices hand out the same number, the earlier Task (by creation time, then ID) keeps it and the later one gets the next free number (`TrackerState+Sync.swift:61-83`). The later Task does not keep the lost key as an alias, because that key now means the other Task.

For one person this is rare. In a team it can happen whenever two members create Tasks in one Project before their devices sync, and `CKSyncEngine`'s schedule is [indeterminate](https://developer.apple.com/documentation/cloudkit/cksyncengine-5sie5). A key already pasted into a branch name, commit or chat can then point to someone else's Task. The order also depends on device clocks.

**Project keys have the same problem.** They must be unique in everything the user sees. If a teammate shares ORG and the user already has ORG, `repairProjectKeys()` renames one of them (`TrackerState+Sync.swift:33-43`), possibly the shared one, for the whole team. Uniqueness has to become per zone.

CloudKit has no server-side "next number". It does have the pieces to build one:

- a save fails with `serverRecordChanged` if someone changed the record first ([ifServerRecordUnchanged](https://developer.apple.com/documentation/cloudkit/ckmodifyrecordsoperation/recordsavepolicy/ifserverrecordunchanged));
- a zone can save several records all-or-nothing ([isAtomic](https://developer.apple.com/documentation/cloudkit/ckmodifyrecordsoperation/isatomic)). In `CKSyncEngine` batches this is [off by default](https://developer.apple.com/documentation/cloudkit/cksyncengine-5sie5/recordzonechangebatch/atomicbyzone).

| Approach | Offline | Keys stay stable | Cost |
| --- | --- | --- | --- |
| Keep repair after the fact | Yes | No | None |
| Save the counter and the Task together, retry on conflict; show a provisional key until confirmed | Yes, without a final key | Yes, once final | Medium: a "no key yet" state in UI, commands and MCP |
| Reserve blocks of numbers per device | Yes, until the block runs out | Yes | Medium: gaps, and numbers out of order |
| Add a member or device mark to the key | Yes | Yes | Low, but the keys look worse |

The second row is an **Inference** from the documented behavior; it needs a two-account prototype.

### The Agent

- The MCP server listens only on `127.0.0.1` inside one person's Mac app (`LocalHTTPServer.swift:8-11`). In a shared Tracker each member's Agent works through that member's own Mac and iCloud account. Nobody's Agent can work while that Mac is off, though its earlier changes reach everyone.
- CloudKit sees the Agent as that member: same permissions, and `lastModifiedUserRecordID` names the member ([CKRecord](https://developer.apple.com/documentation/cloudkit/ckrecord/lastmodifieduserrecordid)). **Inference:** limiting an Agent more than its user is up to our command layer.
- Agent changes apply without confirmation (ADR 0002), so one member's Agent can change or trash everyone's Tasks.
- The Activity log knows only "the user" or "an Agent" (`Actor.swift:2-7`). A team also needs to know *which* person, and whose Agent. Undo needs a rule for changes made by others.

### Releases

Sync is not in the Mac release yet (`docs/plan.md:108`); that is [#60](https://github.com/dk2la/organaiser/issues/60) and a precondition here. Apple lists CloudKit and push notifications as available to [Developer ID apps](https://developer.apple.com/help/account/reference/supported-capabilities-macos/), so sharing does not by itself force the Mac App Store.

## Option 2: our own backend

ADR 0001 already names this (Postgres, an API, remote MCP) as the planned path if a cloud Agent becomes necessary.

**What it gives**

- Real roles: the server checks every request. Postgres can also enforce rules per row ([row security](https://www.postgresql.org/docs/current/ddl-rowsecurity.html)).
- Members without Apple devices, if we build a client for them.
- Simple unique keys: concurrent updates of one counter row wait for each other ([transaction isolation](https://www.postgresql.org/docs/current/transaction-iso.html)). Offline creation still needs a provisional key; a server does not remove that problem.
- An Agent that works with the Mac off, through a remote MCP server. The MCP specification bases authorization for HTTP servers on [OAuth 2.1](https://modelcontextprotocol.io/specification/2025-06-18/basic/authorization).
- A place to receive [GitHub webhooks](https://docs.github.com/en/webhooks/about-webhooks), which are delivered to a web server (see [#62](https://github.com/dk2la/organaiser/issues/62)).

**What it costs**

- A new sync layer. `CKSyncEngine` gives us scheduling, retries and push today; we would write or adopt all of that. The `TrackerStore` boundary (`TrackerStore.swift:3-11`) limits the damage to the adapter, but it has no notion of members, permissions or a rejected change.
- Accounts. An iOS app with account creation must offer deletion in the app, and third-party login brings further rules ([App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/), 4.8 and 5.1.1). Apple's table does not list Sign in with Apple for [Developer ID apps](https://developer.apple.com/help/account/reference/supported-capabilities-macos/), so the Mac app would need another way to sign in, such as a web flow.
- Operations: hosting, backups, monitoring, security fixes, and responsibility for other people's data. Personal Tasks and Notes would move to our server too, unless only team data does.
- Migration out of CloudKit, which has to run on users' devices: a server-to-server key reaches only the [public database](https://developer.apple.com/library/archive/documentation/DataManagement/Conceptual/CloudKitWebServicesReference/SettingUpWebServices.html).

**Mixed forms**

- *Personal data in CloudKit, team data on the server.* Keeps personal data out of our hands, but means two sync systems.
- *CloudKit's public database as the team store.* Its contents are [readable by all users of the app](https://developer.apple.com/documentation/cloudkit/ckcontainer/publicclouddatabase) by default, and `CKSyncEngine` [does not support it](https://developer.apple.com/documentation/cloudkit/cksyncengine-5sie5). Not a serious candidate.

Prices and hosting products were not compared.

## Option 3: single-user, with room for people

Nothing is shared. The question is what to prepare now. Production schema changes are additive only (`docs/plan.md:114`), so adding a field later is cheap; changing how data is split or merged is not.

| Decision | If left for later |
| --- | --- |
| Assignee, creator, member name on a comment | Cheap: optional fields |
| Comments as their own records, not a list inside the Task | Expensive: a migration, and lost comments before it |
| A container above Project (a "space" or team) that owns Statuses, labels and sprints | Expensive: these records would have to be split and copied |
| Key uniqueness per container rather than global | Medium: the rules live in `TrackerState` and its repair code |
| Storage IDs that include a zone | Medium: contained in the adapter and `TrackerRecordID` |
| Merge per field | Medium, and useful already for one person with a Mac, an iPhone and an Agent |
| Actor that can name a person | Cheap if optional; old log entries mean "the owner" |

**Consequences**

- An assignee can exist as a plain name without access, but it notifies nobody and nobody else can update the Task.
- Preparing everything is speculative work if a team never comes. Separate comment records and merge per field pay off without a team; a container above Project mostly does not.
- ADR 0001 and "for a single user" in `GLOSSARY.md:3` stay true.

## What the choice depends on

1. **Will other real people work in the Tracker?** If not, option 3 is enough.
2. **Will all of them have Apple devices and iCloud?** If not, only a backend works.
3. **Must roles be enforced, or is trust enough?** CloudKit enforces only read-only against read-write.
4. **Must an Agent work with the Mac off?** Only a backend allows that, with or without a team.
5. **Who may own the team's data?** With CloudKit it sits in one member's personal iCloud.

Options 1 and 2 share most of their groundwork: a container above Project, keys per container, merge per field, comments as records, named Actors and rejected changes. That work is not wasted if CloudKit comes first and a backend later.

## Not verified

- Behavior with two real accounts: invitations on a Developer ID Mac build, a read-only participant's failed saves, and atomic key allocation through `CKSyncEngine`.
- Whether the owner counts towards the 100, and whether Managed Apple Accounts (work or school) can take part.
- What exactly is read-only on older systems when a share has an administrator.
- The 250-record batch problem in the current adapter.
- That no API exists for transferring a share or moving records between zones: none was found in the documentation or headers read, which is not proof.
