# READBACK.md (copy to the repo root, or paste into CLAUDE.md/AGENTS.md; fill in once per project)

The builder and orchestrator read this. Give the reviewer only the brief, not this file.

| Item | Your value | Example |
|---|---|---|
| Tier map | | T2: `auth/**`, `payments/**`, `migrations/**`, `.github/**`; T0: `docs/**`, `tests/**`; else T1 |
| T1 reviewer: | mid-tier | mid-tier (default) or stronger |
| Targeted test | | `npm test -- <file>` |
| Full suite | | `npm test` (merge and milestones only; run unpiped, check the exit code) |
| New dependency check | | `npm view <pkg>@<version> version` (non-zero on a miss); `pip index versions <pkg> \| grep -wF <version>`; `cargo info <pkg>@<version>` (an agent can name a package that does not exist) |
| Secret scan | | a secret scanner on the diff (e.g. gitleaks, trufflehog); a hit fails the gate |
| New warnings | | linter or static analysis on changed files; a warning the base did not have fails the gate |
| Plan folder | | `docs/plans/` (where readback-plan saves T2 plans) |
| Rendered check | | open the page on the dev server; screenshot |
| Platform CI | | how to trigger every OS / browser job that pull-request CI skips |
| Domain hunt list | | the 5 mistakes this codebase makes most (e.g. missing auth check, missing escaping) |
| Escalation triggers | | regex, input loop, timeout, exemption, task/spawn/async callback, shared mutable state, state machine (defaults; your list replaces them, so keep the ones you still want) |
| Test-weakening rule | | a diff that deletes, skips or weakens tests is T1 at least, even under `tests/**` (T0) |
| Models | | builder: Sonnet; reviewer/planner: Opus (substitute equivalents) |

<!-- Local model policy (example, optional): never use model X unless the user explicitly asks in that request. -->
