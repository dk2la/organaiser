# One command layer shared by the UI and the agent

Every capability of the organizer is an operation in a single command layer (create/move/schedule Task, add/delete Status column, etc.); the SwiftUI interface and the MCP server are thin wrappers over it. A feature may not exist in the UI unless it exists as a command, which guarantees the agent can do everything the user can do by hand.

## Consequences

- Agent changes are applied directly, without confirmation; deletion is soft (trash with restore) and every change is recorded with its author (user or agent) so agent work can be reviewed and undone.
