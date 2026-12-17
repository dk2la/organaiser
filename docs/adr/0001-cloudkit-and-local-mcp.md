# CloudKit storage, agent access through a local MCP server on the Mac

Tasks, Projects and Notes live in the user's private CloudKit database; Events stay in the external calendars (EventKit). Agents (Claude) reach the organizer through an MCP server hosted by the running Mac app, working on its local, iCloud-synced copy. We accept that an agent can only act while the Mac is on and the app is running: the single user works from the Mac or from the phone via Remote Control to that Mac, so this is enough.

## Considered Options

- **Own backend (Postgres + server with API and remote MCP).** Agent reachable from anywhere (cloud Claude, scheduled cloud runs), but needs hosting, auth and offline support in the apps. Rejected for now; it is the planned migration path if a cloud agent becomes necessary.

## Consequences

- Moving to Postgres later means migrating data out of CloudKit and replacing the sync layer: keep CloudKit specifics behind the storage boundary so that move stays affordable.
