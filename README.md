# Organaiser

A personal organizer for macOS and iOS: plan your time, track what needs doing and keep valuable ideas — by hand, by voice, or through an AI agent.

> Status: early development. Calendar, Tracker, Notes and dictation work on the Mac and the iPhone, Agent access on the Mac. The throwaway HTML prototype they started from lives in [`prototype/`](prototype/).

## What it does

- **Calendar** — your Events from iCloud and Google calendars, in week and month views.
- **Tracker** — Projects and Tasks on a board, with editable Statuses per Project in five fixed categories (Backlog, Unstarted, Started, Completed, Canceled), Task keys like `ORG-12`, subtasks, Deadlines and Planned dates.
- **Notes** — Markdown notes that can turn into Tasks.
- **Dictation** — say several things at once: AI cleans them up into a Note, and the Tasks and Events found in it are added when you say so. On the Mac ⌥⇧Space does it over any app. Russian and English.
- **Agent access** — everything you can do by hand, an AI agent such as Claude can do through an MCP server built into the Mac app.

## Connect an Agent (Claude) over MCP

The Mac app hosts an MCP server, so an Agent such as Claude can read and change your organizer with the same commands you use by hand. Every command is a tool (`create_task`, `list_tasks`, `list_activity_log`, `undo_change`, …); new commands appear as tools automatically. Agent changes apply directly and show up in the Activity log as made by the Agent, where you can undo them.

1. In Organaiser on the Mac, open **Settings → Agent access** and turn on **Allow Agents to use Organaiser**. It is off until you turn it on.
2. Connect your client to `http://127.0.0.1:47821/mcp`:
   - **Claude Code**: `claude mcp add --transport http organaiser http://127.0.0.1:47821/mcp` (Settings shows this command with a Copy button).
   - **Claude Desktop**: its config file starts local servers over stdio, so bridge to the HTTP endpoint with [`mcp-remote`](https://www.npmjs.com/package/mcp-remote) (needs Node.js). In `~/Library/Application Support/Claude/claude_desktop_config.json`:

     ```json
     {
       "mcpServers": {
         "organaiser": {
           "command": "npx",
           "args": ["-y", "mcp-remote", "http://127.0.0.1:47821/mcp"]
         }
       }
     }
     ```

     Then restart Claude Desktop.

Good to know:

- **It works only while the Mac app is running** and Agent access is on. When the app is closed or the Mac sleeps, the Agent cannot reach your organizer.
- The server listens on `127.0.0.1` only: other devices on your network cannot reach it, and requests from web pages are refused. It has no password, so any app running on your Mac can use it while it is on.
- If port 47821 is taken by another app, Settings shows an error instead of turning on.

## Connect GitHub

In the settings of a Project on the Mac, connect repositories and add a fine-grained personal access token with read access to Pull requests, Issues and Contents. Pull requests that name a Task key then show on the Task and move it by the Status rules of the Project; commits and new issues can be switched on for each repository. Organaiser only reads GitHub and never writes to it.

Good to know:

- **Only the Mac app reads GitHub**, about once a minute while it runs. The iPhone gets what it finds through iCloud. With many busy repositories each one is read less often, to stay well below GitHub's limit of 5,000 requests an hour.
- **A pull request from outside never moves a Task.** It is shown on the Task, but only one by an owner, member or collaborator, or by a person from a branch of the repository itself, changes its Status. Pull requests by apps, such as Dependabot, do not either.
- **A connection is to one repository, not to its name.** After a rename it goes on. If another repository gets the name, reading stops and the settings of the Project say so.
- **A merge completes the Task**, unless somebody closed or reopened it by hand after the merge.
- Known limit: there is **one token for all Projects**. A fine-grained token covers the repositories of one owner, so private repositories of two owners, such as yours and those of an organization, cannot both be read.

## Docs

- [Glossary](GLOSSARY.md) — the words we use and what they mean
- [Releasing](docs/releasing.md): secrets, the Release workflow and the CloudKit steps
- [Contributing / how we work](CLAUDE.md) — git flow, CI, releases

## Development

Native Swift (SwiftUI), macOS and iOS, data in CloudKit, calendars through EventKit. Builds, tests and releases run in GitHub Actions on GitHub-hosted runners; `run.sh` runs the same build and tests locally. Signing credentials and other configuration are GitHub repository secrets and variables.

### Layout

- `project.yml` — the XcodeGen spec for `Organaiser.xcodeproj` (generated, not committed).
- `Apps/Mac`, `Apps/iOS` — the macOS and iOS app targets; `Apps/Shared` — SwiftUI code compiled into both; `Apps/Widgets` and `Apps/Intents` — the iPhone widgets and the App Intents.
- `Packages/OrganaiserKit` — the shared Swift package: `OrganaiserCore` (domain model and command layer), `OrganaiserCloudKit` (storage and sync in CloudKit), `OrganaiserDesign` (design tokens and shared views) and `OrganaiserMCP` (the Mac app's MCP server over the command layer), with their tests.
- `Config/` — xcconfig files. Put your signing team into the gitignored `Config/Signing.local.xcconfig` (`DEVELOPMENT_TEAM = …`) if you need a signed local build: `./run.sh run-mac` then signs the app with that team's Apple Development certificate, so macOS keeps the calendar and microphone permissions. Unsigned Debug builds need nothing.

### `run.sh`

Requirements: Xcode, and `brew install xcodegen swiftlint actionlint gitleaks`.

| Subcommand | What it does |
|---|---|
| `./run.sh lint` | The design guard rail, the tests of the release signing checks, then SwiftLint in strict mode |
| `./run.sh actionlint` | Lints the GitHub Actions workflows |
| `./run.sh secrets` | Scans the repository and its history for secrets (gitleaks) |
| `./run.sh prechecks` | `lint` + `actionlint` + `secrets`; run before every pull request |
| `./run.sh generate` | Generates `Organaiser.xcodeproj` from `project.yml` |
| `./run.sh test` | Runs the shared package tests on macOS |
| `./run.sh test-ios` | Runs the shared package tests on an iOS Simulator (`IOS_SIMULATOR=<name or UDID>` to pick one) |
| `./run.sh build-mac` | Builds the macOS app (Debug, unsigned) |
| `./run.sh build-ios` | Builds the iOS app for the simulator (Debug, unsigned) |
| `./run.sh build` | `build-mac` + `build-ios` |
| `./run.sh run-mac` | Builds and launches the macOS app (signed with your Apple Development certificate when `Config/Signing.local.xcconfig` sets `DEVELOPMENT_TEAM`) |
| `./run.sh run-ios` | Builds and launches the iOS app in a simulator |
| `./run.sh version` | Prints `MARKETING_VERSION` from `project.yml` (the Release workflow uses it) |

Several subcommands can run in one call, e.g. `./run.sh prechecks test build`. CI (`.github/workflows/ci.yml`) runs the same subcommands: `lint`, `actionlint` and `secrets` on `ubuntu-latest`; `test`, `build-mac`, `build-ios` and `test-ios` on `macos-latest`. Releases are built only by `.github/workflows/release.yml` on every push to `master`; see [Releasing](docs/releasing.md#release-workflow).
