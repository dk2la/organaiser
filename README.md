# Organaiser

A personal organizer for macOS and iOS: plan your time, track what needs doing and keep valuable ideas — by hand, by voice, or through an AI agent.

> Status: early development. The apps show empty Calendar, Tracker and Notes areas; a throwaway HTML prototype lives in [`prototype/`](prototype/). See the [plan](docs/plan.md).

## What it does

- **Calendar** — your Events from iCloud and Google calendars, in week and month views.
- **Tracker** — Projects and Tasks on a board with editable Statuses (Backlog → To Do → In Progress → On Hold → Done), Task keys like `ORG-12`, Deadlines and Planned dates.
- **Notes** — Markdown notes that can turn into Tasks.
- **Voice Capture** — dictate several things at once; each one becomes a Proposal (Event, Task or Note) you confirm before it's added. Russian and English.
- **Agent access** — everything you can do by hand, an AI agent such as Claude can do through an MCP server built into the Mac app.

## Docs

- [Plan and milestones](docs/plan.md)
- [Glossary](GLOSSARY.md) — the words we use and what they mean
- [Architecture decisions](docs/adr/)
- [Contributing / how we work](CLAUDE.md) — git flow, CI, releases

## Development

Native Swift (SwiftUI), macOS and iOS, data in CloudKit, calendars through EventKit. Builds, tests and releases run in GitHub Actions on GitHub-hosted runners; `run.sh` runs the same build and tests locally. Signing credentials and other configuration are GitHub repository secrets and variables.

### Layout

- `project.yml` — the XcodeGen spec for `Organaiser.xcodeproj` (generated, not committed).
- `Apps/Mac`, `Apps/iOS` — the macOS and iOS app targets; `Apps/Shared` — SwiftUI code compiled into both.
- `Packages/OrganaiserKit` — the shared Swift package: domain model and command layer, with its tests.
- `Config/` — xcconfig files. Put your signing team into the gitignored `Config/Signing.local.xcconfig` (`DEVELOPMENT_TEAM = …`) if you need a signed local build; unsigned Debug builds need nothing.

### `run.sh`

Requirements: Xcode, and `brew install xcodegen swiftlint actionlint gitleaks`.

| Subcommand | What it does |
|---|---|
| `./run.sh lint` | SwiftLint in strict mode |
| `./run.sh actionlint` | Lints the GitHub Actions workflows |
| `./run.sh secrets` | Scans the repository and its history for secrets (gitleaks) |
| `./run.sh prechecks` | `lint` + `actionlint` + `secrets`; run before every pull request |
| `./run.sh generate` | Generates `Organaiser.xcodeproj` from `project.yml` |
| `./run.sh test` | Runs the shared package tests on macOS |
| `./run.sh test-ios` | Runs the shared package tests on an iOS Simulator (`IOS_SIMULATOR=<name or UDID>` to pick one) |
| `./run.sh build-mac` | Builds the macOS app (Debug, unsigned) |
| `./run.sh build-ios` | Builds the iOS app for the simulator (Debug, unsigned) |
| `./run.sh build` | `build-mac` + `build-ios` |
| `./run.sh run-mac` | Builds and launches the macOS app |
| `./run.sh run-ios` | Builds and launches the iOS app in a simulator |
| `./run.sh version` | Prints `MARKETING_VERSION` from `project.yml` (the Release workflow uses it) |

Several subcommands can run in one call, e.g. `./run.sh prechecks test build`. CI (`.github/workflows/ci.yml`) runs the same subcommands: `lint`, `actionlint` and `secrets` on `ubuntu-latest`; `test`, `build-mac`, `build-ios` and `test-ios` on `macos-latest`. Releases are built only by `.github/workflows/release.yml` on every push to `master`; see [the plan](docs/plan.md#release-workflow).
