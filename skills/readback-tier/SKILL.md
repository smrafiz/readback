---
name: readback-tier
description: Use at the start of any change, and again when the diff grows, to classify it T0, T1 or T2 by file path and escalate on risky constructs.
---
# readback-tier

Tiers are set by path and by what the diff adds, never by the author's opinion.

## Steps
1. Read the tier map in the per-project table: `READBACK.md` at the repo root, or the readback section of CLAUDE.md/AGENTS.md. If missing, ask the user to fill in the template next to this skill ([PROJECT.md](PROJECT.md)) and save it as `READBACK.md` first.
2. Define `<base>` as the merge-base with the target branch (`git merge-base HEAD <target>`).
3. List changed files: `git diff --name-only <base>`, plus `git status --short` for uncommitted and untracked files.
4. Match each file to the map. The change takes the highest tier of any file.
5. Scan the added lines for escalation triggers: the `Escalation triggers` row of the per-project table if filled in (it replaces the defaults), else the defaults below. Any hit raises T1 to T2:
   - a new regular expression
   - a new loop over input you do not control
   - a new timeout or time budget
   - a new exemption, allowlist or bypass
   - new concurrency: a task, thread, spawn or async callback
   - new shared mutable state, a state machine, or a handler that can re-enter during its own update
6. A diff that deletes, skips or weakens tests is T1 at least, even when the files sit under a T0 path.
7. A person may raise a tier, never lower it. The builder cannot lower one.

## Tier process
- T0 (docs, tests, copy): automated gates only.
- T1 (features, refactors): gates, one fresh review.
- T2 (auth, payments, security checks, migrations, input parsing, CI/deploy): readback-plan, gates, reviews as capped in readback-triage.

## Output format
```
## Tier: <T0|T1|T2>
Base: <sha>
Files: <file -> tier, one per line>
Escalations: <trigger and file:line, or none>
Process: <one line>
```
