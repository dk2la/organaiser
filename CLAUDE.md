# Working in this repo

Organaiser: a personal organizer for macOS and iOS (Calendar, Tracker, Notes with dictation, Agent access over MCP). Vocabulary is in `GLOSSARY.md`, specs and plans in GitHub Issues, the release setup in `docs/releasing.md`.

## Language

- Talk to the owner in the language they write in.
- Everything written to the repo is in English: code, comments, docs, glossary, commit messages, branch names, PR descriptions, release notes. The app UI is English only.

## Git flow

Claude has full access to every branch, `master` included (merge, push, tag), and uses it to follow git flow, not to bypass it. Changes normally land through pull requests.

- `master` holds released code only: it changes only by merging a `release/*` or `hotfix/*` branch.
- `develop` is the integration branch.
- `feature/<short-name>` for new work and `bugfix/<short-name>` for fixes: branch from `develop`, open a pull request into `develop`.
- `release/<version>`: branch from `develop` when it is ready to ship, open a pull request into `master`.
- `hotfix/<version>`: branch from `master` for an urgent fix to released code, open a pull request into `master`.
- Do branch work in a separate git worktree, not by switching branches in the owner's checkout.
- No force push.
- GitHub branch protection enforces this on `master` and `develop`, for admins too: changes only through a pull request, no force push, no deletion. Required status checks: all of CI on `master`; only SwiftLint, actionlint and gitleaks on `develop`.

## Pull requests

- Before opening one, run the local prechecks (below); they must pass.
- Into `develop`: merge as soon as SwiftLint, actionlint and gitleaks pass. Do not wait for the macOS and iOS builds; they are not required there while the app is being rebuilt.
- Into `master`: merge only when every check is green.
- Never make the owner wait for CI: do not block the session watching a run.
- Merge with a merge commit (`gh pr merge --merge --delete-branch`), not squash or rebase, so the branch history stays visible.
- Claude merges its own pull requests, including into `master`, without waiting for the owner.
- A pull request into `master` lists `Closes #N` for every issue it finishes.

## Releases

- Every merge into `master` is a release. On the release branch, bump `MARKETING_VERSION` in `project.yml` (own commit "Set the version to X.Y.Z", patch bump unless told otherwise) and add release notes in `docs/release-notes/vX.Y.Z.md`.
- If the release adds or changes CloudKit record types or fields, the owner deploys the schema to Production before the release branch is merged: TestFlight builds use Production (`docs/releasing.md`, "Release checklist: CloudKit schema").
- Release notes say what changed for someone using Organaiser, grouped as Added, Changed and Fixed, with the pull request numbers; leave out internal refactors.
- The Release workflow builds only a version that has no tag yet; it tags `vX.Y.Z`, publishes the GitHub Release with those notes, ships the Mac build (Developer ID, notarized) and uploads the iOS build to TestFlight.
- After a release or hotfix, merge `master` back into `develop` through a pull request so the two do not drift.
- Every merge into `master` gets an annotated tag `vX.Y.Z` on the merge commit — no exceptions. If the Release workflow did not create it, Claude creates and pushes it (`git tag -a vX.Y.Z -m "…"`, `git push origin vX.Y.Z`).
- Tags are the revert points: to undo a bad release, go back to the previous tag.
- A release is not finished until: workflow green, tag and GitHub Release published, merge-back PR opened.

## Builds and tests

- GitHub Actions is the source of truth: releases are built only there, and a pull request merges once the checks its target branch requires are green.
- CI runs on GitHub-hosted runners only: `ubuntu-latest` for lint and security, `macos-latest` for build, tests and release. Never set up the owner's Mac as a self-hosted runner.
- Local builds and tests on the owner's Mac are allowed when they speed up the work, but only through the repo's `run.sh` script — the same build and test steps CI runs.
- Before opening a pull request, run the local prechecks: SwiftLint, `actionlint` on workflows, `gitleaks` secret scan.
- To see a CI result, read the workflow run (`gh run watch`, `gh run view --log-failed`).

## Secrets and configuration

- The repository is public. Nothing secret is ever committed: no keys, certificates, tokens or personal data.
- Everything CI needs lives in GitHub repository secrets (sensitive) or variables (non-sensitive); `docs/releasing.md` lists them. Workflows fail loudly when one is missing instead of shipping a broken build.
- Local-only values go into gitignored files (e.g. `*.local.xcconfig`), never into tracked files.
- Users' own API keys (OpenRouter, STT) are entered in the app and stored in the Keychain, never in the repo or CI.

## Agent skills

### Issue tracker

Issues and specs live in GitHub Issues on `dk2la/organaiser`, managed with the `gh` CLI. See `docs/agents/issue-tracker.md`.

### Triage labels

The five default triage labels (`needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`). See `docs/agents/triage-labels.md`.

### Domain docs

Single-context: `GLOSSARY.md` at the repo root. See `docs/agents/domain.md`.
