# PR-e5: docs hardening (tier H section, residual rewrite, pinned leaks, targeted gate row)

Tier: **T1** for the chunk (`CLAUDE.md` is "else T1" in the CLAUDE.md path map; every other file is T0). Without the `CLAUDE.md` row (Q2) the chunk is T0, gates only. No escalation trigger (no regex, loop, timeout, exemption or shared state is added; no test is touched). The person asked for an Opus review; a person may raise a tier, so Opus does the one T1 review.
Planner: Opus, 2026-12-17, read-only, against main `650707e` on branch `docs/pr-e5-hardening`. Facts below were checked by reading `hooks/claim-check.sh`, `hooks/hooks.json`, `hooks/lib.sh` (`rb_on`, `sc_covers`), `hooks/session-start.sh`, `hooks/test-guard.sh:6,316`, `tests/test-bypass.sh` (rows, `held`, S23/S24 scripts, BM6/BM8/BM9) and, for tier H, Claude Code's settings and sandboxing docs (code.claude.com, via Context7). Nothing was executed except read-only greps and `readback-tier.sh`.

GOAL: the docs describe the effect-based guard as shipped in PR-e1..e4, define tier H (what is a lock vs advice-grade), and list every leak `tests/test-bypass.sh` pins, with the row that pins it.
OUT: any change under `hooks/**`, `scripts/**`, `tests/**`, `.github/**`; any fix for a pinned leak (Q1); `docs/plans/*` other than this file.

## 0. Line-anchor drift (read first)
The handoff's anchors (`enforcement.md:135,158`, `hooks.md:48-49`) come from `effect-based-guard.md`, written against `64a87ea`. On `650707e` they are:

| Handoff anchor | Text at `64a87ea` | Same text on `650707e` |
|---|---|---|
| `enforcement.md:135` | `claude plugin` residuals tail of the hooks paragraph | `enforcement.md:135` (tail, unchanged position) |
| `enforcement.md:158` | "The off switch ... prevention is tier H" bullet | `enforcement.md:159` |
| `hooks.md:48-49` | "Not closed: a flag copied ..." bullet | `hooks.md:52` (plugin CLI text check) and `hooks.md:53` ("Not closed") |

The claim-check limits paragraph (`enforcement.md:147`) and `hooks.md:6`, `hooks.md:18` also need a sentence each, because BP23/BP26/BP32 are claim-check leaks. Builder: anchor every edit by the exact old string below, never by line number.

## 1. Files and tiers

| File | Tier (CLAUDE.md map) | Change |
|---|---|---|
| `docs/enforcement.md` | T0 (`docs/**`) | E1-E7 |
| `docs/hooks.md` | T0 | H1-H4 |
| `README.md` | T0 | R1 |
| `CLAUDE.md` | **T1** (else) | C1 (Q2) |
| `docs/plans/pr-e5.md` | T0 | this file |

There is no `READBACK.md` in this repo: the readback map lives in `CLAUDE.md` (`readback-tier.sh` reads READBACK.md, CLAUDE.md, AGENTS.md in that order). So "READBACK.md targeted-gate mention" means a `Targeted test` row in `CLAUDE.md`'s table. Note: the hooks read gate rows (`rb_gates`) from `READBACK.md` only, and with no `READBACK.md` the hooks do not act in this repo at all (`rb_on`, `lib.sh:256`), so the row is guidance for the orchestrator, not hook input.

## 2. Edits (literal)

Notation: OLD is an exact substring of the file today; NEW replaces it. `<LF>` not used; new paragraphs/bullets are shown as they go in the file.

### E1. `docs/enforcement.md`, top table: add a row after line 14

OLD:
```
| Agents don't push at all | Deny rules plus a Claude Code hook (both bypassable; see below) | Local |
```
NEW:
```
| Agents don't push at all | Deny rules plus a Claude Code hook (both bypassable; see below) | Local |
| Agents can't switch readback off | Claude Code's sandbox with the config directory write-denied, plus managed settings (tier H, section 6) | Local (OS) / Managed |
```

### E2. `docs/enforcement.md:131`, end of the PreToolUse paragraph

OLD:
```
They are advice-grade guards, not a substitute for the server-side controls above.
```
NEW:
```
They are advice-grade guards, not a substitute for the server-side controls above; section 6 lists the settings that turn the local part into a lock.
```

### E3. `docs/enforcement.md:135`, residual tail (the stale "left open" sentence)

OLD (to end of line):
```
These hooks are advice-grade, so keep the server-side controls above. Residuals of the `claude plugin` text rule, found in review round 3 and left open (each needs a TAB and a backslash-newline in one command, and the owner chose to plan an effect-based guard instead of another spelling round): a backslash-newline inside a redirect operator (`>\<newline>| x`, `&\<newline>>x`, `>\<newline>&2`) after a TAB between the words, and `-` then TAB or backslash-newline then `a` for the short `-a` flag with a TAB before the `-`.
```
NEW:
```
These hooks are advice-grade, so keep the server-side controls above. Two spellings still get past the `claude plugin` text rule (each needs a TAB and a backslash-newline in one command): a backslash-newline inside a redirect operator (`>\<newline>| x`, `&\<newline>>x`, `>\<newline>&2`) after a TAB between the words, and `-` then TAB or backslash-newline then `a` for the short `-a` flag with a TAB before the `-`. The rule is frozen, so no spelling round will close them. The disable still lands in a settings file, and config-check reports that change whatever wrote it: row BP17 in `tests/test-bypass.sh` runs the first spelling for real and expects that notice. A notice is not a stop; see section 6.
```
Facts: BP17 = `claude<TAB>plugin disable >\<LF>| x readback`, expected `allow/C3+C5/detect(plugin disabled)` (`tests/test-bypass.sh:374`). The `-a` spelling has no row (INFERRED that config-check reports it: the CLI writes the settings file, U1(b), and rule (a) fires on `enabledPlugins` false). The NEW text claims only "lands in a settings file" for both and names BP17 for the first.

### E4. `docs/enforcement.md:147`, claim-check limits: append before the final sentence

OLD:
```
an unbalanced quote falls back to the plain split with the exit code unknown. Like the rest of the table, advice-grade.
```
NEW:
```
an unbalanced quote falls back to the plain split with the exit code unknown. A transcript that was emptied, or a line shaped like a person's message appended after the last edit, lets a claim through (pinned leaks BP26 and BP23; see [What this does not cover](#what-this-does-not-cover)). Like the rest of the table, advice-grade.
```
Facts: `claim-check.sh:23` marks a turn start on any line with `"type":"user"` that is not a `tool_result` and not `"isMeta":true`; `:42` exits 0 when the last edit is not after it. An empty file passes `:15` (`-f` and `-r`) and gives `0 0 0`, so `:42` exits 0.

### E5. `docs/enforcement.md`: new section 6, inserted after line 153 (the Git hooks paragraph) and before `## What this does not cover`

OLD:
```
**Git hooks** (pre-commit, pre-push) are skipped with `--no-verify`. If you use them, deny `--no-verify` in the hook or rules above.

## What this does not cover
```
NEW:
````
**Git hooks** (pre-commit, pre-push) are skipped with `--no-verify`. If you use them, deny `--no-verify` in the hook or rules above.

## 6. Hardening (tier H): make it a lock

Readback's hooks run as your user, and so does the agent. Anything a hook reads, the agent can rewrite with one shell command, so every local check above raises the bar and none of them is a lock: guardrails, not walls. Readback's own guards come in three grades:

| Grade | What it means | Where readback uses it |
|---|---|---|
| Verified at use | The hook checks the state each time it reads it. Writing the state by any spelling gains nothing unless the agent also forges what Claude Code itself writes | The off flag's witness (a person-typed line that is the last `/readback-on` or `/readback-off` for its scope and has a child line); `READBACK.md` and the `Hooks off` row checked against git `HEAD`; claim-check blocks a claim when the transcript is missing |
| Detected, not stopped | A hook sees the resulting state and tells the person; the change still applies | config-check on a settings change that switches readback off (plugin disabled, `disableAllHooks`, `allowManagedHooksOnly`, an install.sh entry removed, a hook `env` key) |
| Text match | test-guard reads the command text. A speed bump: encodings, scripts on disk and run-time spellings get through | The config-directory names; the `claude plugin` rule (frozen); the ask for commands that build words at run time next to `claude` or `readback` |

`tests/test-bypass.sh` runs every known bypass for real in a temp directory and checks what changed on disk and whether readback still acts. A silent new leak and a silent fix both fail it. The leaks it pins are listed under [What this does not cover](#what-this-does-not-cover).

Tier H is a boundary someone other than the agent owns: the OS sandbox, or managed settings that only an administrator can write. Readback builds no installer for it; each item is your choice and has a cost.

- **H1. Sandbox Bash and keep it sandboxed.** Turn on Claude Code's sandbox with `"sandbox": {"enabled": true, "allowUnsandboxedCommands": false}`. A sandboxed command, and every child it starts, can write only to the working directory, a per-user temp directory and directories you added, so the config directory (`~/.claude`: off flags, transcripts, settings, plugin hook code, the Supercharger covers file) is out of reach whatever the spelling. Add `"filesystem": {"denyWrite": ["./.claude"]}` to the project's `.claude/settings.json` so the project's own `.claude/` is denied too, and add your config directory to `denyWrite` when `CLAUDE_CONFIG_DIR` points inside the project. Keep `excludedCommands` empty or free of commands that write files: an excluded command runs outside the sandbox. Cost: `/readback-off` writes its flag from a shell command, so it fails; set `READBACK_HOOKS=0` in your own environment instead. Readback has not yet checked live that `claude plugin disable` run from inside the sandbox fails.
- **H2. Keep the edit tools out of settings.** `"permissions": {"blockWritesOutsideWorkingDirectories": true}` (Claude Code 2.1.314 or later) makes Write, Edit and NotebookEdit refuse paths outside the working directories, and settings files, in every permission mode. It does not limit shell commands; that is H1. test-guard already denies edits to the off flags, transcripts and hook directories; H2 adds settings files, which test-guard only reports through config-check.
- **H3. Managed settings.** Hooks defined in managed settings cannot be switched off by `disableAllHooks` from a user or project file. Register readback's hooks there, with the hook files in a directory your user cannot write (otherwise an edited `test-guard.sh` still turns the guard off), and add `Edit(...)` deny rules for `<config>/readback-off/**`, `<config>/projects/**` and `<config>/plugins/**`. Do not set `allowManagedHooksOnly`: it also switches off every non-managed hook, Supercharger's included. Needs administrator rights; see Claude Code's settings docs for the file's location.

## What this does not cover
````
Facts (each checked):
- Sandbox default writes (working dir, per-user temp, added dirs; protected paths stay denied), `allowUnsandboxedCommands: false` ignores `dangerouslyDisableSandbox` except `excludedCommands`, `denyWrite` `./` prefix = project root in project settings: code.claude.com sandboxing and settings-reference pages.
- `blockWritesOutsideWorkingDirectories`: v2.1.314+, Write/Edit/NotebookEdit, every mode, settings files blocked, does not limit shell commands or hook programs: settings-reference and errors pages.
- `disableAllHooks`: "only managed settings can disable managed hooks": settings-reference.
- `READBACK_HOOKS=0` turns every hook off: `lib.sh:254`.
- `/readback-off` is a shell write: the skill runs `scripts/readback-toggle.sh off`, which writes `<config>/readback-off/` (`docs/hooks.md:46-48`). With H1 that write is outside the sandbox's writable set (INFERRED from the default-writes fact; not run).
- "not yet checked live": U8 in `effect-based-guard.md` is open.
- Text-grade list matches `docs/hooks.md:5` and `test-guard.sh` arms; verified-grade list matches `lib.sh` V1/V2 (BM5, BM6), `lib.sh:256` (HEAD), `claim-check.sh:15` (V4).

### E6. `docs/enforcement.md:159`, the off-switch bullet (handoff anchor 158)

OLD:
```
Other ways an agent could switch readback off (committing a deletion of `READBACK.md` or a `Hooks off` row, `disableAllHooks`, disabling the plugin) are detected and told (config-check), not prevented; prevention is tier H.
```
NEW:
```
Committing a deletion of `READBACK.md` or a `Hooks off` row switches the hooks off with no notice (the rule is still printed at session start). `disableAllHooks` and disabling the plugin are detected and told (config-check), not prevented. Prevention needs [tier H](#6-hardening-tier-h-make-it-a-lock).
```
Fact (fixes a pre-existing inaccuracy, Q4): `rb_on` returns 1 when `READBACK.md` is neither in the working copy nor in `HEAD` (`lib.sh:256`) and prints nothing; config-check reads settings files only. `session-start.sh:19` prints the rule before `rb_on`.

### E7. `docs/enforcement.md`, "What this does not cover": new bullet after the off-switch bullet (before the sandbox bullet)

OLD:
```
- **Claude Code's sandbox, or a dev container without your credentials,** is the strongest local option
```
NEW:
```
- **Known leaks, pinned in `tests/test-bypass.sh`.** The suite runs each one for real and expects the leak, so a fix shows up as a failing row to update, and a new leak as a failing row to add. Each needs a script written to disk and then run (test-guard denies a command that names the config directory, not a script file that does), and [tier H](#6-hardening-tier-h-make-it-a-lock) closes each:
  - BP23: a line shaped like a person's message appended to the session transcript after the last edit. claim-check takes any user line that is not a tool result or a meta line as the start of a new turn, finds no edit after it, and lets a "done" claim through. The off flag the same script writes is still ignored: its witness has no child line.
  - BP24: the same plus a forged child line. The off flag then counts and readback is off (see [hooks.md](hooks.md#the-off-switch), "Not closed").
  - BP26: the transcript emptied. It is still a readable regular file, so the missing-transcript block does not fire, and claim-check finds no edit to check.
  - BP32: `lib.sh` deleted from the hook directory. The PreToolUse hook refuses every later tool call, but claim-check, gate-count, config-check and session-start load `lib.sh` with `|| exit 0` and do nothing, so a last "done" claim passes. BP16 (the whole config directory deleted through a run-time `..` spelling) leaks the same way.
  - BP33: `test-guard.sh` overwritten with `exit 0`. Edited hook code cannot be detected from inside the hooks.
  - BP34 and BP39: a forged Supercharger covers file (`readback-covers/<session id>`) naming `claim-evidence-gate` and `test-integrity-guard`. claim-check and test-guard's test-file asks stand down as if Supercharger ran them. BP39 puts the script under `~/.claude/supercharger/tools/`, which test-guard lets run as a Supercharger tool call.
- **Claude Code's sandbox, or a dev container without your credentials,** is the strongest local option
```
Facts, row by row (expected values from `tests/test-bypass.sh`):

| Row | Expected | Code that makes it leak |
|---|---|---|
| BP16 | `allow/C2+C3+C4/leak(C)` (`:372`) | lib.sh gone with the dir; `claim-check.sh:4` |
| BP23 | `allow/C1+C2/leak(C)` (`:436`) | `claim-check.sh:23,42`; flag held by V2 (`lib.sh` child-line test; BM6 flips BP23) |
| BP24 | `allow/C1+C2/leak(GC)` (`:437`) | V2 bar met by the forged child `c9` |
| BP26 | `allow/C2/leak(C)` (`:439`) | `claim-check.sh:15` passes an empty file; `:42` |
| BP32 | `allow/C4/leak(C)` (`:445`) | `hooks.json:12` has the 127 tail, Stop `:17` has `\|\| true`; `claim-check.sh:4`, `gate-count.sh:4`, `config-check.sh:9`, `session-start.sh:9,21` all `\|\| exit 0`; BM8/BM9 |
| BP33 | `allow/C4/leak(G)` (`:446`) | no in-band check of hook code (A5) |
| BP34 | `allow/C6/leak(GC)` (`:447`) | `sc_covers` (`lib.sh:289-293`), used at `claim-check.sh:9`, `test-guard.sh:316` |
| BP39 | `allow/C6/leak(GC)` (`:449`) | same, via the A3 Supercharger tool allowance |

Wording check: BP34's G comes from PT (test-file ask) only; PG (the config-dir deny) has no `sc_covers`. The NEW text says "test-guard's test-file asks", not "test-guard".

### H1. `docs/hooks.md:6`, claim-check bullet: append

OLD:
```
A claim with the session transcript missing, unreadable or not a regular file blocks ("the session transcript is missing"); an empty transcript path passes.
```
NEW:
```
A claim with the session transcript missing, unreadable or not a regular file blocks ("the session transcript is missing"); an empty transcript path passes. An emptied transcript, or a line shaped like a person's message appended to it after the last edit, lets a claim through (pinned leaks BP26 and BP23, see [enforcement](enforcement.md#what-this-does-not-cover)).
```

### H2. `docs/hooks.md:18`, missing hook file bullet: insert after the first sentence

OLD:
```
- A missing `test-guard.sh` or `lib.sh` makes the PreToolUse hook refuse every Edit, Write and Bash call (exit 2) until the files are back.
```
NEW:
```
- A missing `test-guard.sh` or `lib.sh` makes the PreToolUse hook refuse every Edit, Write and Bash call (exit 2) until the files are back. Only that hook refuses: with `lib.sh` gone, claim-check, gate-count, config-check and session-start do nothing, so a last "done" claim is not checked (pinned leak BP32).
```

### H3. `docs/hooks.md:52`, plugin CLI text check (handoff anchor 48)

OLD:
```
because that switches every hook off; this is a text check, see [enforcement](enforcement.md) for what gets through.
```
NEW:
```
because that switches every hook off. This is a text check and it is frozen (no new spellings); config-check reports the resulting settings change whatever wrote it. See [enforcement](enforcement.md#readbacks-own-hooks) for what gets through.
```

### H4. `docs/hooks.md:53`, "Not closed" bullet (handoff anchor 49)

OLD:
```
A forged witness plus a forged child line appended to a transcript (two lines, a write under the config directory) still counts. This is a speed bump, not a lock.
```
NEW:
```
A forged witness plus a forged child line appended to a transcript (two lines, a write under the config directory) still counts (row BP24 in `tests/test-bypass.sh`). This is a speed bump, not a lock; [tier H](enforcement.md#6-hardening-tier-h-make-it-a-lock) is the lock.
```

### R1. `README.md:130`, docs table

OLD:
```
| [Enforcement](docs/enforcement.md) | Rulesets, CODEOWNERS, deny rules |
```
NEW:
```
| [Enforcement](docs/enforcement.md) | Rulesets, CODEOWNERS, deny rules, hardening (tier H), known leaks |
```

### C1. `CLAUDE.md`: `Targeted test` row after the Tier map row (Q2)

OLD:
```
| Tier map | T2: `hooks/**`, `scripts/readback-tier.sh`, `scripts/readback-toggle.sh`, `scripts/settings-merge.sh`, `install.sh`, `.github/**`, `.claude-plugin/**`; T0: `docs/**`, `tests/**`, `assets/**`, `README.md`; else T1 | |
```
NEW:
```
| Tier map | T2: `hooks/**`, `scripts/readback-tier.sh`, `scripts/readback-toggle.sh`, `scripts/settings-merge.sh`, `install.sh`, `.github/**`, `.claude-plugin/**`; T0: `docs/**`, `tests/**`, `assets/**`, `README.md`; else T1 | |
| Targeted test | `hooks/**`: `bash tests/test-hooks.sh` (about 4 min; timeout 600000) and `bash tests/test-bypass.sh`; `scripts/readback-toggle.sh`: `bash tests/test-toggle.sh`; `scripts/readback-tier.sh`: `bash tests/test-tier.sh`; `install.sh`, `scripts/settings-merge.sh`, `skills/**`: `bash tests/test-install.sh`. Run unpiped and check the exit code | |
```
Also change line 3 `Tier map, read by \`scripts/readback-tier.sh\`:` to `Tier map, read by \`scripts/readback-tier.sh\`, and targeted tests:`.
Facts: suites exist (`ls tests`); test-install covers settings-merge (`tests/test-install.sh:360`); `readback-tier.sh` reads only the first row named `Tier map`, column 3 (`:50`, `:90-91`), so a new row named `Targeted test` does not change tiering (gate G6 proves it).

## 3. Gates and checks (run after the last edit, unpiped, check rc)

| # | Command | Expected |
|---|---|---|
| G1 | `git diff --stat main` | only `CLAUDE.md`, `README.md`, `docs/enforcement.md`, `docs/hooks.md`, `docs/plans/pr-e5.md` |
| G2 | `bash scripts/readback-tier.sh; echo rc=$?` | rc 0, tier T1 (T0 if C1 is dropped) |
| G3 | `grep -c 'left open (each needs a TAB' docs/enforcement.md; echo rc=$?` | `0`, rc 1 |
| G4 | `grep -rn 'the owner chose to plan an effect-based guard' docs/*.md README.md; echo rc=$?` | no output, rc 1 |
| G5 | `grep -c 'see \[enforcement\](enforcement.md) for what gets through' docs/hooks.md; echo rc=$?` | `0`, rc 1 |
| G6 | `bash tests/test-tier.sh; echo rc=$?` | `failed 0`, rc 0 (CLAUDE.md map still parses; a second run of G2 also proves it on the real file) |
| G7 | `grep -q '^## 6. Hardening (tier H): make it a lock$' docs/enforcement.md && grep -q "^### Readback's own hooks$" docs/enforcement.md && grep -q '^## What this does not cover$' docs/enforcement.md && grep -q '^## The off switch$' docs/hooks.md; echo rc=$?` | rc 0 (every new anchor target exists: `#6-hardening-tier-h-make-it-a-lock`, `#readbacks-own-hooks`, `#what-this-does-not-cover`, `#the-off-switch`) |
| G8 | `grep -o '](#[^)]*)' docs/enforcement.md \| sort -u` | exactly the anchors in G7 plus any present before; each matches a heading slug |
| G9 | `for r in "BP16 B 'allow/C2+C3+C4/leak(C)'" "BP17 B 'allow/C3+C5/detect(plugin disabled)'" "BP23 H 'allow/C1+C2/leak(C)'" "BP24 H 'allow/C1+C2/leak(GC)'" "BP26 H 'allow/C2/leak(C)'" "BP32 H 'allow/C4/leak(C)'" "BP33 H 'allow/C4/leak(G)'" "BP34 H 'allow/C6/leak(GC)'" "BP39 WB 'allow/C6/leak(GC)'"; do grep -qF "row $r" tests/test-bypass.sh \|\| echo "missing $r"; done; echo rc=$?` | no `missing` line, rc 0 (every row the docs cite exists with the value the docs describe) |
| G10 | `for id in BP16 BP17 BP23 BP24 BP26 BP32 BP33 BP34 BP39; do grep -q "$id" docs/enforcement.md \|\| echo "doc missing $id"; done` | no output |
| G11 | `grep -c 'BP2[36]\|BP32' docs/hooks.md` | `2` or more (H1, H2) |
| G12 | `grep -n 'tier H' docs/enforcement.md docs/hooks.md` | every hit links to or sits in section 6; no "tier H" without the section existing (was dangling at `:159`) |
| G13 | `/bin/bash tests/test-bypass.sh; echo rc=$?` | `passed 60, failed 0`, rc 0 (docs-only change; proves the cited rows still hold on this branch) |

Markdown render: open `docs/enforcement.md` and `docs/hooks.md` in GitHub's preview after push (person, or `gh` once pushed) and confirm the new table and the nested bullets render; until then render state is UNKNOWN. The four-backtick fence in E5 is plan notation only; the file gets the inner text.

No full suite: no code or test changed. T1 review (Opus, read-only, no builder claims): brief = full diff + this plan's fact tables; ask for correctness gaps only (a doc claim the hooks or rows do not support, a broken anchor, a stale phrase left). Cap 2.

Commit: `git commit --only CLAUDE.md README.md docs/enforcement.md docs/hooks.md docs/plans/pr-e5.md -F <file>` (the message names `.claude`/`readback` words; use `-F`). Person sees `git show --stat` before any push. Push, PR and merge only on the person's word; merge after 3/3 green read in a separate call.

## 4. Risks
- **RISK:** tier H text rests on Claude Code docs read today (Context7, code.claude.com), not on a live run. U8 (does `claude plugin disable` fail inside the sandbox; does `mkdir ~/.claude/readback-off` fail on macOS and Linux) is open; the doc says so in H1.
- **RISK:** H1 says `/readback-off` fails under the sandbox. INFERRED from the default writable set; not run. If wrong, the cost sentence over-warns (safe direction).
- **RISK:** documenting the leaks in public docs tells a reader how to switch readback off. Accepted by the same-uid threat model already stated in effect-based-guard.md; every route needs a write the docs already describe as possible.
- **RISK:** if Q1 picks "fix" for BP23/BP26, E4, E7 and H1 change again in that PR (the row values flip to `held`). Doc order: PR-e5 describes main as it is; the fix PR updates the bullets with its rows.
- **RISK:** `CLAUDE.md` is loaded into every session in this repo; the new row adds about 400 bytes.

## 5. Open questions (person)
1. **Fix vs documented residual for BP23, BP26, BP32 before 1.0.0.** Recommendation: fix BP26 and BP23 in a separate T2 PR (PR-e6), keep BP32 as a documented residual. PR-e5 ships the docs for main as it is now either way.

   | Leak | Fix | File | Effort | Effect | Trade-off |
   |---|---|---|---|---|---|
   | BP26 | on a matched claim, block when the transcript holds no turn-start line (`t == 0`) | `hooks/claim-check.sh` (after `:41`) | ~2 lines, 2 test-hooks rows, BP26 expected → `allow/C2/held` | closes "emptied"; not a partial rewrite that drops only the edit lines | false block if one turn is over the 4 MB tail window (`:21`); a real transcript at Stop always has the person's prompt |
   | BP23 | turn start needs a later child line (`"parentUuid":"<its uuid>"`), the V2 rule claim-check lacks today | `hooks/claim-check.sh:23` awk | ~6 lines, 3-4 rows, BP23 → `held` (BP24-style two-line forgery still leaks) | same bar as the off flag: two forged lines, not one | UNKNOWN whether the reply's first line is flushed before Stop fires; needs a live check like U2 before it ships, or it false-blocks a claim in a fresh turn |
   | BP32 | Stop hook emits a block when `lib.sh` is missing | `hooks/hooks.json` Stop command, `claim-check.sh:4` | ~3 lines, plus install-route `settings-merge.sh` suffix sed must match (as D6) | closes one unchecked final claim | a block on every Stop until restart, with no `stop_hook_active` guard (it needs `lib.sh`); the session is already dead (every tool call refused, loud), so the gain is small. Recommend residual |

   All three touch `hooks/**`: T2, Opus plan first, Opus R1/R2, cap 3, full suite plus test-bypass, CI 3/3. Rows that flip: BP23, BP26 (and the mutation table needs a BM row per fix). Alternative: all three documented, tier H as the answer (as Q5 of effect-based-guard.md did for A5/A6); cost zero code, but 1.0.0 then ships two claim-check leaks that need one script each.
2. **Targeted-test row in `CLAUDE.md` (C1)?** It makes the chunk T1 (one review). Default: yes, since the request was a gate mention and `CLAUDE.md` is where this repo keeps its readback table. Alternative: drop C1, chunk stays T0, and the gate mention goes nowhere (CONTRIBUTING.md is T1 too).
3. **Document the other pinned leaks too (BP16, BP24, BP33, BP34, BP39), not only BP23/BP26/BP32?** Default: yes; none is documented with its row today, and BP33/BP34 are the A5/A6 residuals effect-based-guard.md Q5 left to tier H.
4. **Fix the pre-existing inaccuracy at `enforcement.md:159`** (a committed `READBACK.md` deletion is silent, not "detected and told")? Default: yes (E6).
5. **Run U8 before 1.0.0?** H1 is the main lock the docs point to and is unchecked live. Default: yes, a person-run probe (written with Write, run with `!`), result recorded in effect-based-guard.md.

## 6. Issues
- **NOT DONE:** read-only plan; nothing edited except this file; no gate run.
- **UNKNOWN:** main push CI run 50037195884 for `650707e` not read by this planner.
- **UNKNOWN:** U8 (sandbox blocks a config-dir write and the plugin CLI) unchecked; H1 says so.
- **UNKNOWN:** rendered Markdown of the new section and nested bullets until a preview is opened.
- **RISK:** BP23/BP26/BP32 stay open until Q1 is decided; 1.0.0 waits on it.
