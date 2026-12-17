# Organaiser

A personal organizer for macOS and iOS: plan your time, track what needs doing and keep valuable ideas — by hand, by voice, or through an AI agent.

> Status: design phase. A throwaway HTML prototype lives in [`prototype/`](prototype/); the apps are not built yet. See the [plan](docs/plan.md).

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
