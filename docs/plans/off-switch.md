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

## Amendments after plan review R1 (Opus, read-only)
1 MUST, 9 SHOULD, 6 CONSIDER. These replace the matching text above. M1 reproduced by me: the Bash tool env has no `CLAUDE_PROJECT_DIR`, and the `cksum` key differs by cwd (`/repo` 2371724225, `/repo/docs` 3382705098), trailing slash (478855545) and symlink path (3096165234 vs 2371724225 for the physical path).

- **M1 one project root, both sides.** `rb_root` (new, in `hooks/lib.sh`, copied into the script): `CLAUDE_PROJECT_DIR` if set, else the nearest parent of `PWD` that holds `READBACK.md`, else `git rev-parse --show-toplevel`, else `PWD`; then `cd -P "$d" && pwd -P` (physical, no trailing slash). The flag key is the `cksum` of that string. The flag file's first line is that physical path. `on` and `status` also list and remove any `p-*` flag whose stored path equals the root or is a parent of `PWD`.
- **C1 the hook compares the stored path** to its own `rb_root`; a `cksum` collision is therefore harmless. An unreadable flag file, or a first line that differs, counts as NOT off (guards stay on). This replaces "a flag that is unreadable counts as off".
- **S1 empty key.** The script exits 1 without writing when `cksum` is missing or prints nothing. The hook never tests a path ending in `p-`; an empty key means the project flag is ignored.
- **S2 session-start order.** Put the check in `lib.sh` as `rb_flag_off`. `session-start.sh` runs `( . "$D/lib.sh" && rb_flag_off )` in a subshell before printing anything; if sourcing fails or the check fails, it prints the rule as today. Only a clean "off" prints the notice and skips the rule.
- **S3 and C2 notice text by route, from the copy that would act.** Plugin copy: `readback is OFF (<this project|all projects>). Tell the person once. Do not apply the readback workflow until /readback:readback-on.` Installed copy: same with `/readback-on`, and it prints only when it is not standing down for an enabled plugin or a user-scope copy (so one notice, never two).
- **S4 visibility.** The notice asks the agent to tell the person in its first reply. `status` shows the state. `docs/enforcement.md` says the flag leaves no trace in the repo.
- **S5** `--global` prints: `this also silences sessions that are already running`. One doc line in `docs/hooks.md`.
- **S6** the rule's first line reads: `If the readback SessionStart hook output says readback is OFF, ignore this rule until it says otherwise.` `docs/enforcement.md` notes that text from a repo or a tool could imitate that sentence (advice-grade; the hooks are the real switch). Docs also say existing `install.sh` users keep the old rule file until `--force`.
- **S7 `--agents`.** The off and on skills and `scripts/readback-toggle.sh` are Claude Code only: `install_skills` skips them for the `agents` root, and `valid_rel` allows `scripts/readback-toggle.sh` for the claude root only. Row I64.
- **S8 `status` tells the whole truth.** It sources `lib.sh` (next to the script, else `<CFG>/hooks/readback/`, else `.claude/hooks/readback/`) and prints one line per reason: flag, `READBACK_HOOKS=0`, `Hooks off` row, `READBACK.md` missing, plugin enabled and installed, installed copy standing down, Supercharger covers. When `lib.sh` is not found it prints `hooks: not found`. It never prints a bare `ON` when some reason makes the hooks quiet: it prints `ON (acts only if READBACK.md exists: missing)` and so on.
- **S9 table fixes**: literal expected strings below; H50 mutates `rb_flag_off` in `lib.sh` (so `hmut` works); docs list gains `hooks/session-start.sh:3` comment, `docs/hooks.md:8`, `README.md:131`, `docs/enforcement.md:142` (the "rule print is outside every off switch" claims; say there are two meanings of off: the `Hooks off` row never hides the rule, the flag does).
- **C3** the hook treats a symlinked flag file or a symlinked `readback-off` directory as not off. `CFG` itself may be a symlink (dotfiles) and works.
- **C4** `install.sh --uninstall` prints any leftover flag under `CFG/readback-off/` and does not delete it.
- **C5** note in `docs/hooks.md`: SessionStart matches `startup|clear|compact`, so a resumed session keeps the old context until the next clear.
- **C6** fix the wording: the flag check runs first in `rb_on`, before the plugin and `rb_dup_user` checks. (`sc_covers` runs later, in each hook.)
- **Supercharger**: its claim-evidence-gate readback arm keys on `READBACK.md`, not on this flag; readback off does not silence it. Documented; Supercharger has its own `SUPERCHARGER_CLAIM_READBACK_ARM=0`.

### Added and changed test rows (literal)
| # | Input | Expected |
|---|---|---|
| T2 | `toggle off` twice | second run prints `readback: already OFF (this project)`, exit 0, one file |
| T3 | `toggle on` twice | second run prints `readback: already ON (this project)`, exit 0 |
| T6 | `status`, no flag, `READBACK.md` present | prints `readback: ON` and `READBACK.md: present`; no flag: prints `readback: ON (acts only if READBACK.md exists: missing)` when absent |
| T7 | `status` with `READBACK_HOOKS=0` | prints `READBACK_HOOKS=0: hooks off`; with a `Hooks off` row `claim-check`: prints `Hooks off row: claim-check` |
| T14 | script run with `env -u CLAUDE_PROJECT_DIR` from `P/sub` after `P` has `READBACK.md` | flag key equals the key from `P`; a hook with `CLAUDE_PROJECT_DIR=P` stands down |
| T15 | same project reached through a symlink `L -> P` and through `P/` | same flag file as `P` |
| T16 | `toggle on` from `P/sub` after `off` from `P` | flag removed; hook acts again |
| T17 | PATH without `cksum` | `toggle off` exits 1, message names `cksum`, nothing written; hooks ignore the project flag |
| T18 | `CFG` path contains a space | `off`, `status`, `on` work |
| T19 | `CFG/readback-off/p-<key>` is a directory | `off` exits 1; hook treats as not off; `status` says `flag is not a regular file` |
| T20 | `off`, `on` run concurrently 20 times | ends with exactly one state (file present or absent), never a partial file; writes use temp plus `mv` |
| T21 | `--global` off | output contains `this also silences sessions that are already running` |
| H44 | plugin `session-start`, flag set | output contains `readback is OFF`, contains `/readback:readback-on`, does not contain `Readback workflow`; without flag it contains `# Readback workflow` |
| H45 | installed `session-start`, flag set, plugin not enabled | contains `/readback-on`, no `/readback:`, exactly one `readback is OFF` line, no Supercharger note |
| H45b | installed copy and plugin both enabled and installed | the installed copy prints nothing; the plugin copy prints one notice |
| H52 | `lib.sh` unreadable, flag set | `session-start` prints the rule |
| H53 | flag file first line is another project's path (same key) | hook acts |
| H54 | flag is a symlink | hook acts |
| H55 | `HOME` and `CLAUDE_CONFIG_DIR` both unset, hook run | exit 0, no error output, hook acts |
| H56 | `lib.sh` mutation: `rb_flag_off` returns 1 | H40 to H44 fail |
| I64 | `install.sh --project P --agents` | `.agents/` has no `readback-off`, `readback-on` or `readback-toggle.sh`; `.claude/` has them |
| I65 | `install.sh --uninstall` with a leftover flag | prints the flag path; the flag stays |
