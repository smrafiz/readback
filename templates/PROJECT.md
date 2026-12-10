# READBACK.md (copy to the repo root, or paste into CLAUDE.md/AGENTS.md; fill in once per project)

The builder and orchestrator read this. Give the reviewer only the brief, not this file.

Tier map format (scripts/readback-tier.sh reads column 3 and nothing else; any other form is an error, never a guessed tier): ``T2: `glob`, `glob`; T0: `glob`; else T1``, no note in the cell. Globs are relative to the repo root: `**` any depth, `*` within one folder, trailing `/` a prefix; nothing else. The highest matching tier wins.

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
| Escalation triggers | | regex, input loop, timeout, exemption, task/spawn/async callback, shared mutable state, state machine (the defaults always run as a floor; your text is applied by reading the diff) |
| Test-weakening rule | | a diff that deletes, skips or weakens tests is T1 at least, even under `tests/**` (T0) |
| Hooks off | | `test-guard, claim-check` (names from test-guard, claim-check, gate-count, session-start, config-check; the env var READBACK_HOOKS_OFF wins; leave empty to keep all on) |
| Models | | builder: Sonnet; reviewer/planner: Opus (substitute equivalents) |

<!-- Local model policy (example, optional): never use model X unless the user explicitly asks in that request. -->
