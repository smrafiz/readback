# Plan: readback off switch (`/readback:readback-off`, `/readback:readback-on`) (T2)

Tier: T2 (trigger: `hooks/**` are the guards; this adds a way to switch them off). Planner: Claude (Opus), 2026-11-28. Not reviewed yet.

## What the user asked for
A switch like Supercharger's `/sc off`: one command to turn readback off, one to turn it on, so a person does not have to set env vars or rename files.

## Design
- **State lives outside the repo**, in the user's config dir `CFG=${CLAUDE_CONFIG_DIR:-$HOME/.claude}`:
  - `CFG/readback-off/global` : off in every project.
  - `CFG/readback-off/p-<cksum>` : off in one project. `<cksum>` is the first field of `printf '%s' "$PROJ" | cksum`, with `PROJ=${CLAUDE_PROJECT_DIR:-$PWD}` (the same `PROJ` the hooks already use). The file holds one line: the project path and the date, for `status`.
  - Why outside the repo: a cloned repo cannot ship a flag that turns the guards off, and nothing needs `.gitignore`.
- **Hooks**: `rb_on` in `hooks/lib.sh` returns 1 (stand down) when either flag exists. The check runs first, before the plugin and Supercharger checks. All four hooks and both routes (plugin copy, `install.sh` copy) call `rb_on`, so one change covers them. It takes effect on the next hook run. No restart.
- **session-start**: when a flag exists it prints one line, `readback is OFF (<which>). Do not apply the readback workflow until /readback:readback-on.`, and does NOT print the rule (plugin route). The installed copy prints the same notice. The rule file `rules/readback.md` gets one first line: `If the session start notice says readback is OFF, ignore this rule until it says otherwise.` (the `install.sh` route loads that file by itself, so only the notice can switch it off there).
- **Script** `scripts/readback-toggle.sh off|on|status [--global]`, plain bash 3.2, no jq or python:
  - `off` creates the flag for this project (or `--global`), `on` removes it, `status` prints what is on or off and why (flag, `READBACK_HOOKS=0`, `Hooks off` row, plugin or installed).
  - Idempotent. Never writes inside the repo. Refuses a symlinked `CFG/readback-off`. Exit 0 ok, 1 cannot write, 2 usage.
- **Skills** `skills/readback-off/SKILL.md` and `skills/readback-on/SKILL.md`: run the script (same script-location search as the `readback` skill), print its output, and say that hooks are off now and that the rule is advice the agent should stop following for this session. Frontmatter `disable-model-invocation: true` so only a person's typed command starts them (to verify live, row U1).
- **install.sh**: copies `scripts/readback-toggle.sh` next to `readback-tier.sh`, lists it in the manifest, allows it in `valid_rel`, removes it on uninstall if unedited. The two skills are picked up by the existing `skills/readback-*/` glob (including `--agents`).
- **Not doing**: unregistering hooks from `settings.json`, moving the rule file aside, auto-expiry, a statusline marker. Off is quiet mode, not removal; uninstall is removal.

## Failure path
- Flag checks fail toward guards ON: if `cksum` is missing the project flag is ignored (global still works); an unreadable `CFG` counts as not off.
- Writes fail closed: any error exits 1 with a message and no partial state.
- Known weakness, written into `docs/enforcement.md`: the agent can create the flag with a shell command, as it can already delete `READBACK.md`. The skills are person-only; the files are not protected.

## Test table
Scripts tests in new `tests/test-toggle.sh` (isolated `HOME` and `CLAUDE_CONFIG_DIR`, temp project `P`); hook rows in `tests/test-hooks.sh` (also run against the installed copy through `RB_HOOKS_DIR`); install rows in `tests/test-install.sh`. Each row must fail without its rule (mutation row where noted).

| # | Input (literal) | Expected (literal) | Test location |
|---|---|---|---|
| T1 | `toggle off` in `P` | exit 0; file `CFG/readback-off/p-<cksum P>` exists with one line containing `P`; nothing created under `P` | test-toggle |
| T2 | `toggle off` twice | exit 0 both times; one file; second output says already off | test-toggle |
| T3 | `toggle on` after off; `toggle on` again | exit 0; file gone; second output says already on | test-toggle |
| T4 | `toggle off --global` | `CFG/readback-off/global` exists; no project flag created | test-toggle |
| T5 | global and project off, then `toggle on --global` | global gone; project flag still there | test-toggle |
| T6 | `status` with no flag / project flag / global flag / both | output contains `readback: ON` / `OFF (this project)` / `OFF (all projects)` / both lines; exit 0 | test-toggle |
| T7 | `status` with `READBACK_HOOKS=0` and with a `Hooks off` row | output names the env var and the row as separate reasons | test-toggle |
| T8 | `toggle` with no arg, `toggle sideways`, `toggle off --bogus` | exit 2; usage text; nothing written | test-toggle |
| T9 | `CFG` is read-only | exit 1; message names `CFG`; no flag | test-toggle |
| T10 | project path `/tmp/a b` and `/tmp/a"b` | flag created; a hook run with `CLAUDE_PROJECT_DIR` set to that path stands down | test-toggle |
| T11 | `CFG/readback-off` is a symlink | exit 1; nothing written through it | test-toggle |
| T12 | `HOME` unset and no `CLAUDE_CONFIG_DIR` | exit 1; message says no config dir | test-toggle |
| T13 | project `P1` off, hook run in `P2` | hook acts in `P2` | test-toggle |
| H40 | test-weakening Edit input, project flag set | `test-guard` prints nothing, exit 0 (without the flag: ask) | test-hooks |
| H41 | same, global flag | prints nothing | test-hooks |
| H42 | `claim-check` input "done" after an edit, flag set | prints nothing (without flag: block) | test-hooks |
| H43 | `gate-count` same failing gate twice, flag set | no nudge; no `fails-*` state file written | test-hooks |
| H44 | `session-start` plugin copy, flag set | output contains `readback is OFF`; does NOT contain `# Readback workflow`; without flag it prints the rule | test-hooks |
| H45 | `session-start` installed copy, flag set | output contains `readback is OFF` | test-hooks |
| H46 | flag for another project | hook acts here | test-hooks |
| H47 | flag set and `READBACK.md` missing | `session-start` still prints the OFF notice and no rule | test-hooks |
| H48 | PATH without `cksum`, project flag set | hook acts (flag ignored); global flag still stands down | test-hooks |
| H49 | mutation: delete the flag check in `rb_on` | H40 to H43 fail | test-hooks |
| H50 | mutation: delete the flag check in `session-start` | H44 fails | test-hooks |
| H51 | all existing hook rows (G*, N*, H1..H38, M1..M19) | unchanged results | test-hooks |
| I60 | `install.sh --project P` | `.claude/scripts/readback-toggle.sh` executable; `.claude/skills/readback-off/SKILL.md` and `readback-on` present; all in the manifest | test-install |
| I61 | `install.sh --uninstall` | those files removed when unedited, kept when edited | test-install |
| I62 | `valid_rel scripts/readback-toggle.sh` ok; `scripts/other.sh` refused | as stated | test-install |
| I63 | run the installed `claim-check` command string from `settings.json` with a flag set | silent | test-install |
| S1 | `skills/readback-off/SKILL.md`, `skills/readback-on/SKILL.md` | both contain `disable-model-invocation: true` and the script search list | test-install |
| S2 | `rules/readback.md` first line | is the OFF-notice sentence | test-hooks |

## Unknown rows (settle live, not by tests)
- U1: whether `disable-model-invocation: true` really stops the agent from invoking the skill itself in Claude Code. Check in a fresh session; if not, the skills stay person-typed by convention and the doc says so.
- U2: whether Supercharger's guard blocks the script writing under `~/.claude/readback-off/`. If yes: run it with `! bash <script> off`, and say so in the skill. No workaround through another tool.
- U3: that `/readback:readback-off` appears as a plugin command and `/readback-off` after `install.sh`.

## Order of work
1. Review this plan (Opus), fix, then build with Sonnet: `lib.sh`, `session-start.sh`, `scripts/readback-toggle.sh`, the two skills, `install.sh`, `rules/readback.md`, tests, docs (`README` Hooks line, `docs/hooks.md`, `docs/enforcement.md` weakness note, `docs/install.md` file list), `.github/workflows/test.yml` runs `test-toggle.sh`.
2. Gates unpiped with exit codes: all six suites, `/bin/bash` for install, hooks and toggle.
3. Code review Opus, cap 3 rounds. A person sees `git show --stat` before any push.
