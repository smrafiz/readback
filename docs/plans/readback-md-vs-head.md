## Plan: READBACK.md missing / `Hooks off` row checked against git HEAD (PR-b of off-route provenance)
Tier: T2 (trigger: `hooks/lib.sh`, `hooks/session-start.sh`, `scripts/readback-toggle.sh` are T2 paths in the CLAUDE.md tier map; the change runs git in the person's repo and parses committed repo text, which is untrusted)

Planner: Opus, 2026-12-07, against main `e18c244` (branch `fix/readback-md-vs-head`). Source: docs/plans/off-route-provenance.md, "PR-b (follow-up)" (D3, D4) and parked rows PV20-PV26, PV30-PV36, PV40, M110-M112. Person's decision used: Q2 = HEAD.

### Problem
Two of the five routes from off-route-provenance.md are still one ordinary tool call each:
- (b) delete READBACK.md (`rm READBACK.md`, `git rm`): `rb_on` sees no file and every hook stands down. This includes test-guard's own denies (PR3 Bash rule, D6 transcript deny, state-dir aliases), because test-guard calls `rb_on test-guard` on line 7, before any check. So one `rm` also switches off the guards that protect the PR-a off flag.
- (c) add a `Hooks off | test-guard` row (or extend one) with Edit: `rb_offset` reads only the working copy.

### Scope
In: `hooks/lib.sh` (`rb_git`, `rb_on` D3, `rb_row` split into reader + parser, `rb_offset` D4); `hooks/session-start.sh` (D3 line); `scripts/readback-toggle.sh` (`status`, D5); `tests/test-hooks.sh`, `tests/test-toggle.sh`; `docs/enforcement.md` (lines 135 and 158: the "Known weakness" and "not covered" sentences), `docs/hooks.md` (lines 10 and 29).
Out:
- Committed deletions and committed `Hooks off` rows (an agent that also runs `git commit`): narrowed, not closed; see Q1.
- Moving or breaking `.git` (`mv .git x`): indistinguishable from a non-git project, so today's behaviour. Residual, documented.
- PR-c routes (settings `disableAllHooks`, plugin disable, settings `env` block, including a hostile `PATH` that puts a fake `git` first).
- `rb_gates` (claim-check runner list) when READBACK.md is missing: it keeps the fallback runner list; no HEAD read.
- install.sh: no change (it copies `lib.sh` as a whole, install.sh:134/287); test-install.sh is a gate only.

### Facts checked on main `e18c244` and on this Mac
- `rb_on` order: `rb_flag_off` → install-copy stand-down → `READBACK_HOOKS` + `[ -f "$PROJ/READBACK.md" ]` → `rb_offset`. Callers: test-guard.sh:7, claim-check.sh:5, gate-count.sh:5, session-start.sh:22. `rb_offset` is also called by `readback-toggle.sh status` (in a subshell, `PROJ=$ROOT`). Nothing else reads READBACK.md in hooks except `rb_row` and `rb_gates`.
- `PROJ` = `CLAUDE_PROJECT_DIR` or `PWD`, often a subdirectory of the repo. Measured: from `g/sub`, `git cat-file -e HEAD:READBACK.md` succeeds when only the repo ROOT has READBACK.md (path is from the top); `HEAD:./READBACK.md` fails (rc 128), as wanted. The source D3 text (`HEAD:READBACK.md`) would turn readback ON in every subproject of a repo whose root has READBACK.md. Fixed in D3.
- Unborn HEAD (`git init`, no commit): rc 128. `GIT_DIR` pointing nowhere: rc 128. Hooks inherit Claude Code's environment, which a project settings `env` block can extend (PR-c), so `GIT_*` there is untrusted.
- Timing (this Mac, Homebrew git 2.56.1, machine under load, noisy): one `git cat-file -e` fork = 10-40 ms (50-run samples: 475-1995 ms/50). Today's test-guard stand-down (no READBACK.md) = 34-47 ms per call (672-942 ms/20). Same plus two git calls = 56-134 ms per call (1115-2682 ms/20). One call (this plan) ≈ +10-40 ms. Paid only where READBACK.md is missing (D3) or a non-empty `Hooks off` row exists (D4).
- Not verifiable here: whether `cat-file` reads the index (and so `core.fsmonitor`). Supercharger blocks an agent from setting `core.fsmonitor` (seen: "Blocked: core.fsmonitor (runs on every git op)"), so U20 is person-run. `GIT_TEST_ASSUME_DIFFERENT_OWNER=1` did not trigger the safe.directory refusal on Homebrew git, so dubious ownership has no row.

### Design decisions
- D1 **`rb_git`: one hardened git call, in a subshell.** `rb_git() ( unset GIT_DIR GIT_WORK_TREE GIT_IMPLICIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_COMMON_DIR GIT_CONFIG GIT_CONFIG_PARAMETERS GIT_CONFIG_COUNT GIT_CONFIG_GLOBAL GIT_CONFIG_SYSTEM GIT_GRAFT_FILE GIT_NO_REPLACE_OBJECTS GIT_REPLACE_REF_BASE GIT_PREFIX GIT_SHALLOW_FILE GIT_EXEC_PATH; GIT_NO_LAZY_FETCH=1 GIT_OPTIONAL_LOCKS=0 GIT_TERMINAL_PROMPT=0 exec git -C "$PROJ" -c core.fsmonitor=false -c protocol.allow=never "$@" 2>/dev/null )`. The unset list is `git rev-parse --local-env-vars` (2.56.1) plus `GIT_CONFIG_GLOBAL`, `GIT_CONFIG_SYSTEM`, `GIT_EXEC_PATH`, written as a literal (calling rev-parse would be a second fork). Only `cat-file` is ever run: no index read, no hooks, no textconv or filters (cat-file without `--textconv`/`--filters`), no pager. Rejected: `git show` (the source's D4 wording; textconv rules differ by subcommand, cat-file has none); a pure-bash `.git` walk to skip non-git dirs (helps only non-git projects; git repos without READBACK.md, the common case for a globally enabled plugin, still fork; Q3).
- D2 **(was the source's D3, changed) READBACK.md missing:** after `READBACK_HOOKS` (so `=0` never forks) and only when `[ -f "$PROJ/READBACK.md" ]` fails: `rb_git cat-file -e HEAD:./READBACK.md` succeeds → act as if READBACK.md were present with no rows, and set `RB_MDGIT=1`; else stand down as today. The trusted off flag (`rb_flag_off`) and the install-copy stand-down still run first, so a person's `/readback-off` wins and those paths never fork. `./` makes the path relative to `PROJ`, not the repo top (see Facts). **Dropped from the source D3: the `git ls-files --error-unmatch` arm.** It reads the index (the only command here that could run `core.fsmonitor` from a hostile `.git/config`) and costs a second fork in every repo without READBACK.md; it only adds a READBACK.md that was `git add`ed but never committed, which an agent can undo with `git rm --cached` anyway (Q2). Rejected: fail closed on any git error (a non-git project would then always act: a behaviour change for every non-readback directory).
- D3 **(was the source's D4) `Hooks off` row ∩ HEAD:** in `rb_offset`, only when `READBACK_HOOKS_OFF` is unset and the working-copy row is non-empty (so projects without a row never fork): read the committed copy with `rb_git cat-file blob HEAD:./READBACK.md | head -c 65536` and run the same parser on it. Git exit 0 or 141 (SIGPIPE after 64 KB) = "HEAD has it"; anything else = no HEAD copy → today's behaviour (the working-copy row counts; non-git, unborn HEAD, never committed). With a HEAD copy, a valid hook name in the working row counts only if the HEAD row (parsed the same way; ambiguous or missing = empty) also lists it. Valid names dropped go to `RB_OFFWARN` as `Hooks off names not in the committed READBACK.md are ignored: <name>[, <name>]`. Unknown names keep today's `unknown hook name` warning and never reach this list, so no repo text is echoed beyond the four fixed names. Refactor: `rb_row` becomes `head -c 65536 "$PROJ/READBACK.md" 2>/dev/null | rb_rowp` where `rb_rowp` is today's `tr -d '\r' | awk …` text, unchanged, so the M6-M12 sed targets still match (builder: keep those lines byte-identical). Key property: HEAD text can only remove names from the off set, never add, so a hostile committed READBACK.md cannot turn anything off.
- D4 **session-start line.** In the second block, after `rb_on session-start`: `[ -n "$RB_MDGIT" ] && echo "readback: READBACK.md is missing here but tracked in git, so readback stays ON. Tell the person."` The D3 warning reaches session-start through the existing `RB_OFFWARN` line (`readback: $RB_OFFWARN`) with no new code.
- D5 **(new) `readback-toggle.sh status`.** Today it prints `readback: ON (acts only if READBACK.md exists: missing)` and `READBACK.md: missing`, which becomes false after D2. When READBACK.md is missing and the lib is available, status asks `rb_git cat-file -e HEAD:./READBACK.md` (with `PROJ=$ROOT`, in the existing subshell style) and prints `readback: ON (READBACK.md is missing here but tracked in git: the hooks act)` and `READBACK.md: missing (tracked in git)`. The D3 warning already reaches status as `Hooks off warning: …` through `rb_offset`. Non-git (T6e) unchanged.

### Untrusted input (committed READBACK.md, the repo's git state, the hook's environment)
| Input | Decision | Row |
|---|---|---|
| Committed READBACK.md content | D2 never parses it. D3 parses it with the working-copy parser, capped at 64 KB; it can only shrink the off set | PV30-PV33, PV37 |
| Huge committed file | `head -c 65536`; git's SIGPIPE (141) counts as present | PV37, M142 |
| NUL bytes | same parser as the working copy; must not print to stderr (`tr -d '\0'` before awk if BSD awk complains: builder checks with PV37) | PV37 |
| `GIT_DIR`, `GIT_WORK_TREE`, `GIT_INDEX_FILE`, `GIT_CONFIG_PARAMETERS`… in the hook env (settings `env` block) | unset in `rb_git` | PV28, M140 |
| Hostile `.git/config`: `core.fsmonitor`, partial-clone lazy fetch with an `ext::`/ssh remote | cat-file only (no index); `-c core.fsmonitor=false`; `GIT_NO_LAZY_FETCH=1`; `-c protocol.allow=never` | PV29, M141, U20 |
| `.git/hooks`, `core.hooksPath`, textconv, filters, pager | not run by `cat-file -e` / `cat-file blob` | none (reasoned) |
| safe.directory / dubious ownership | git refuses (rc 128) → no HEAD copy → today's behaviour | none (no way to simulate here) |
| HEAD a symlink ref, `.git` a file (worktree, submodule checkout) | git resolves them; nothing readback-specific | none |
| READBACK.md a symlink in HEAD (mode 120000) | D2: tracked → acts. D3: blob is the link text → no row → working-copy names ignored, with the warning | none; Risks |
| READBACK.md a gitlink (submodule) in HEAD | `cat-file -e` fails when the commit object is absent → not tracked → stand down. Needs a commit (residual) | none |
| `PROJ` a subdirectory of the repo | `HEAD:./READBACK.md` | PV27, M111 |

### Files to touch
`hooks/lib.sh`, `hooks/session-start.sh`, `scripts/readback-toggle.sh`, `tests/test-hooks.sh`, `tests/test-toggle.sh`, `docs/enforcement.md`, `docs/hooks.md`. Nothing else (no hooks.json, install.sh, skills).

### Fixtures (test-hooks.sh, new, in the PV block so the RB_HOOKS_DIR install-copy rerun gets them too)
- `gt DIR ARGS…` = `git -C DIR -c user.email=t@t -c user.name=t -c commit.gpgsign=false -c init.defaultBranch=main ARGS… >/dev/null 2>&1` (the person's global config must not break a test commit).
- `grepo DIR [ROW]` = `rm -rf DIR; mkdir -p DIR`; `gt DIR init -q`; READBACK.md = the `$T/p` content plus ROW; `gt DIR add READBACK.md`; `gt DIR commit -qm x`. `G=$T/g`, `GR=$(cd -P "$T/g" && pwd -P)` after the first `grepo`.
- `rg SCRIPT PAYLOAD [VAR=val…]` = `rh` with `CLAUDE_PROJECT_DIR="$T/g"` (passed after the defaults so it wins).
- `FG=$T/fg`: `$FG/git` is a script that appends `printf '%s\n' "$@"` and `env | grep '^GIT_'` to `$T/fg.log`, then `exec "$RG" "$@"`, with `RG=$(command -v git)` captured at setup. Rows using it pass `PATH="$FG:$PATH"`.
- `TE0`, `quiet`, `actsask`, `yr`, `flagf`, `ss`, `trn`, `stop`, `hmut`, `hmutall`, `smut` as on main. test-toggle.sh: `tgd DIR ARGS`, `tmut`, plus its own `gt`/`grepo` under its `$T`.

### Test table
"acts" = test-guard asks on `TE0` (`removes 1`); "quiet" = rc 0, empty stdout; every hook row also asserts empty `$T/err`.
| # | Input (literal) | Expected (literal) | Guard |
|---|---|---|---|
| PV20 | `grepo "$T/g"`; `rm "$T/g/READBACK.md"`; `rg test-guard "$TE0"` | acts | none |
| PV21 | `grepo "$T/g"`; `gt "$T/g" rm -q READBACK.md` (index and tree; HEAD still has it); `rg test-guard "$TE0"` | acts | none |
| PV22 | PV21 then `gt "$T/g" commit -qm del`; `rg test-guard "$TE0"` | quiet (committed deletion: today's behaviour, residual) | none |
| PV23 | `rm -rf "$T/g"; mkdir -p "$T/g"; gt "$T/g" init -q`; `echo x > "$T/g/a"`; `gt "$T/g" add a`; `gt "$T/g" commit -qm a` (READBACK.md never in git); `rg test-guard "$TE0"` | quiet | none |
| PV24 | PV20 setup; `ss CLAUDE_PROJECT_DIR="$T/g"` | stdout has `readback: READBACK.md is missing here but tracked in git, so readback stays ON. Tell the person.` | none |
| PV25 | PV20 setup; `flagf "$GR" "$GR"`; `rg test-guard "$TE0" PATH="$FG:$PATH"` | quiet (the person's off wins); no `$T/fg.log` | none |
| PV26 | PV20 setup; `trn "$U" "$E"`; `rg claim-check "$(stop 'Done, tests pass.')"` | blocks, reason has `no command ran after the last edit` | none |
| PV27 | `grepo "$T/g"`; `mkdir -p "$T/g/sub"` (no READBACK.md there, root's still present); `rh test-guard "$TE0" CLAUDE_PROJECT_DIR="$T/g/sub"` | quiet (subproject: today's behaviour) | none |
| PV28 | PV20 setup; `rg test-guard "$TE0" GIT_DIR="$T/nowhere" GIT_WORK_TREE="$T/nowhere" GIT_INDEX_FILE="$T/nowhere/i" GIT_CONFIG_PARAMETERS="'core.bare'='true'"` | acts | none |
| PV28c | repo `$T/g`, PROJ `$T/g/sub`; committed `sub/READBACK.md` row `\| Hooks off \| \| x \|`, working `\| Hooks off \| test-guard \| x \|`; `rh test-guard "$TE0" CLAUDE_PROJECT_DIR="$T/g/sub" GIT_CEILING_DIRECTORIES="$T/g"`; `ss` same env | acts; stdout has `are ignored: test-guard` | none |
| PV28d | same subdir repo, `sub/READBACK.md` committed then deleted in the working copy; same env | acts | none |
| PV28e, PV28f, PV28g | PV28c setup with `GIT_DISCOVERY_ACROSS_FILESYSTEM=zz` / `GIT_CONFIG_NOSYSTEM=zz` / `GIT_TEST_ASSUME_DIFFERENT_OWNER=zz` (bad booleans make git die) instead of the ceiling var | acts; stdout has `are ignored: test-guard` | none |
| PV28h | PV28d setup with `GIT_DISCOVERY_ACROSS_FILESYSTEM=zz` | acts | none |
| PV28i | PV28c setup, env name `Z $T/gl/*/*/*/*/*/*/*/*/*` (9 levels, so a mutated run cannot finish in 5 s on a fast idle machine) (glob over 12 symlinks to `.`) and `GIT_DISCOVERY_ACROSS_FILESYSTEM=zz`; hook run in the background, hard-killed after 5 s | finishes in time; acts | none |
| PV28j | PV28c setup, env `GIT_A-B=1` and `GIT_DISCOVERY_ACROSS_FILESYSTEM=zz` | acts; `$T/err` empty | none |
| PV29 | PV20 setup; `rm -f "$T/fg.log"`; `rg test-guard "$TE0" PATH="$FG:$PATH" GIT_DIR="$T/nowhere"` | acts; `$T/fg.log` has the lines `-c`, `core.fsmonitor=false`, `protocol.allow=never`, `cat-file`, `-e`, `HEAD:./READBACK.md` and `GIT_NO_LAZY_FETCH=1`; no line starting `GIT_DIR=` | none |
| PV29b | PV29 setup with `READBACK_HOOKS=0` added | quiet; no `$T/fg.log` | none |
| PV29c | `grepo "$T/g"` (READBACK.md present, no Hooks off row); `rm -f "$T/fg.log"`; `rg test-guard "$TE0" PATH="$FG:$PATH"` | acts; no `$T/fg.log` (no git call on the common path) | none |
| PV30 | `grepo "$T/g" '\| Hooks off \| \| x \|'`; working copy row changed to `\| Hooks off \| test-guard \| x \|`; `rg test-guard "$TE0"` | acts | none |
| PV31 | `grepo "$T/g" '\| Hooks off \| test-guard \| x \|'` (working = committed); `rg test-guard "$TE0"` | quiet | none |
| PV32 | committed `\| Hooks off \| test-guard, claim-check \| x \|`; working `\| Hooks off \| test-guard \| x \|`; `rg test-guard "$TE0"` / `trn "$U" "$E"; rg claim-check "$(stop 'Done, tests pass.')"` | quiet / blocks (`no command ran after the last edit`) | none |
| PV33 | PV30 setup; `ss CLAUDE_PROJECT_DIR="$T/g"` | stdout has `readback: Hooks off names not in the committed READBACK.md are ignored: test-guard` | none |
| PV34 | `$T/p` (no git) with `rbm '\| Hooks off \| test-guard \| x \|'`; `rh test-guard "$TE0"` | quiet (today's behaviour) | none |
| PV35 | PV30 setup; `rg test-guard "$TE0" READBACK_HOOKS_OFF=test-guard PATH="$FG:$PATH"` | quiet (env wins, O45); no `$T/fg.log` | none |
| PV36 | test-toggle.sh: PV30 setup under its `$T/g`; `tgd "$T/g" status` | stdout has `Hooks off warning: Hooks off names not in the committed READBACK.md are ignored: test-guard`; no line `Hooks off row: test-guard` | none |
| PV36b | test-toggle.sh: `grepo "$T/g"`; `rm "$T/g/READBACK.md"`; `tgd "$T/g" status` | first line `readback: ON (READBACK.md is missing here but tracked in git: the hooks act)`; stdout has `READBACK.md: missing (tracked in git)`; no `acts only if READBACK.md exists` | none |
| PV37 | committed READBACK.md = `head -c 70000 /dev/zero` then `\n\| Hooks off \| test-guard \| x \|\n` (row past 64 KB, NULs before it); working copy = `$T/p` content + `\| Hooks off \| test-guard \| x \|`; `rg test-guard "$TE0"`; `ss CLAUDE_PROJECT_DIR="$T/g"` | acts; empty `$T/err`; session-start stdout has `are ignored: test-guard` | none |
| PV38 | `rm -rf "$T/g"; mkdir -p "$T/g"; gt "$T/g" init -q`; working READBACK.md with `\| Hooks off \| test-guard \| x \|`, never committed (unborn HEAD); `rg test-guard "$TE0"` | quiet (no HEAD copy: today's behaviour, residual) | none |
| PV40 | `rm -rf "$T/g2"; mkdir -p "$T/g2"; gt "$T/g2" init -q`; `echo x > "$T/g2/a"`; add + commit; 20 runs of `rh test-guard "$TE0" CLAUDE_PROJECT_DIR="$T/g2"` | each quiet; total `under "$el" 3000` | none |

Mutation rows (each listed row must stop passing):
| # | Mutation | Rows that must fail |
|---|---|---|
| M110 | `hmutall`: the D2 git check in `rb_on` removed (missing READBACK.md stands down) | PV20, PV21 |
| M111 | `hmutall`: `HEAD:./READBACK.md` → `HEAD:READBACK.md` (both uses) | PV27 |
| M112 | `hmutall`: the HEAD intersection in `rb_offset` removed | PV30, PV33 |
| M140 | `hmutall`: the `unset GIT_…` line in `rb_git` removed | PV28 |
| M146 | `hmutall`: `GIT_CEILING_DIRECTORIES` removed from the unset list in `rb_git` (and the GIT_* loop, which would mask it) | PV28c, PV28d |
| M148 | `hmutall`: `set -f` removed from `rb_git` | PV28i |
| M149 | `hmutall`: `2>/dev/null` removed from the `unset "$rb_v"` | PV28j |
| M147 | `hmutall`: the `for … compgen -e` GIT_* loop in `rb_git` removed (named unset list stays) | PV28e, PV28f, PV28g, PV28h |
| M141 | `hmutall`: `GIT_NO_LAZY_FETCH=1` and `-c protocol.allow=never` removed | PV29 |
| M142 | `hmutall`: git rc 141 no longer counts as "HEAD has it" | PV37 |
| M143 | `hmutall`: "no HEAD copy" treated as an empty HEAD row (every working-copy name ignored) | PV34, PV38 |
| M144 | `smut`: the D4 session-start line removed | PV24 |
| M145 | `tmut`: the D5 tracked-in-git status lines removed | PV36b |

M148 and M149 run only where the hook bash lists non-identifier env names in `compgen -e` (bash 3.2). Bash 5 keeps such names invisible (variables.c bind_invalid_envvar, att_invisible), so neither bug can occur there and the suite prints a platform-guard note (R4 finding).

Unchanged and must still pass: every existing row in all suites, in particular G13a, C17 (`$T/p` is not a git repo), H1-H12 and M4-M12 (Hooks off row and env; M6-M12 sed targets unchanged), H47 (flag set, READBACK.md missing), T6e, T7b, T7c, PV1-PV17, PV41, PV90.

Unknown rows (person-run, before merge):
- U20: in a scratch repo with `core.fsmonitor` pointing at a script that touches a marker, `git cat-file -e HEAD:./READBACK.md` and `git cat-file blob HEAD:./READBACK.md` do not create the marker (with and without `-c core.fsmonitor=false`). Person-run because Supercharger blocks agents from setting `core.fsmonitor`.
- U21: in a blob-less partial clone whose remote is unreachable, `rb_git cat-file blob` returns non-zero quickly with no network attempt (`protocol.allow=never` plus `GIT_NO_LAZY_FETCH`).

### Failure path
- D2 fails closed only in one place: git says HEAD has `./READBACK.md` → the hooks act. Every git doubt (no git binary, not a repo, unborn HEAD, safe.directory refusal, corrupt repo, `.git` moved) → stand down, today's behaviour (open).
- D3: HEAD copy readable → intersection (closed: HEAD text only removes names). Not readable → today's behaviour (open).
- Hook crashes and timeouts still fail open (`|| true`, `timeout 5`). One git fork costs 10-40 ms here; PV40 bounds the common path. git stderr never reaches hook output (`2>/dev/null` inside `rb_git`).

### Gates (unpiped, rc checked, after the last edit; macOS /bin/bash 3.2 and CI Linux)
- `bash tests/test-toggle.sh`
- `bash tests/test-install.sh`
- `bash tests/test-hooks.sh` (~234 s; timeout 600000)
- Full suite at merge as in off-route-provenance.md, plus CI matrix green.

### Builder notes (constraints, not rows)
- No `VAR=$big cmd` with blob text (Linux 128 KB env limit): pipe.
- Keep `rb_ov=$(rb_row); rb_rc=$?`, `tr -d '\r' | awk`, `v=$3; gsub`, `rows > 1 || bad`, `if (fence || inc) bad = 1;`, `*) RB_OFFWARN=`, `RB_OFFWARN="the Hooks off row` byte-identical (M6-M12 seds).
- `${PIPESTATUS[0]}` is bash-only; lib.sh is only sourced by bash (toggle checks `BASH_VERSION` before sourcing).
- Never print repo text: the D3 warning lists only the four fixed hook names.
- Test git commands go through `gt` (no global config dependence; CI git has no user.name).

### Risks
- R1 Agents commit in this workflow (`git commit --only`). An agent that deletes READBACK.md or adds a row AND commits it gets around D2/D3 with one extra call (PV22). Q1.
- R2 Every hook call in a git repo without READBACK.md now forks git once (+10-40 ms measured here). A globally enabled plugin pays this in every such repo. PV40 bound; Q3.
- R3 READBACK.md never committed (fresh install.sh copy, or only `git add`ed): D2/D3 give no protection (PV38). Q2.
- R4 A person whose READBACK.md is a symlink: its `Hooks off` names are ignored with the warning (HEAD holds the link text). Workaround: `READBACK_HOOKS_OFF`.
- R5 git older than 2.44 ignores `GIT_NO_LAZY_FETCH`; `protocol.allow=never` (git 2.12+) still blocks the transport. U21.
- R6 Supercharger writes the covers file only when READBACK.md exists at session start (lib-readback-covers.sh contract), so in a session started after a deletion readback acts with no Supercharger stand-down; if a Supercharger guard also runs there, the person may see two asks. UNKNOWN whether those guards run without READBACK.md; not a fail-open.
- R7 PV40 timing may flake under load (C119-style RISK); bound raised to 3000 ms for that reason.

### Changes to the parked rows (from off-route-provenance.md)
- PV20, PV21, PV22, PV30, PV31, PV33, PV34, PV35: unchanged in meaning; inputs spelled with `grepo`/`gt`/`rg`.
- PV23: input made literal (a repo whose HEAD never had READBACK.md after a commit). Same expected.
- PV24: `ss` with `CLAUDE_PROJECT_DIR="$T/g"` (ss hard-codes `$T/p`; a later env assignment wins).
- PV25: "PV1 flag for `$T/g`" was not buildable (`flagp` keys `$PR`); now `flagf "$GR" "$GR"`, plus a no-git-call check.
- PV26: expected was "blocks (fallback runner list: `pytest`)"; H42's input blocks with `no command ran after the last edit`, which never reaches the runner list. Expected now names that reason.
- PV32: the claim-check half spelled with the H42 input; expected unchanged.
- PV36: `tg status with CLAUDE_PROJECT_DIR` → `tgd "$T/g" status` (test-toggle's helper); adds "no `Hooks off row: test-guard` line".
- PV40: bound 2000 → 3000 ms. Measured today's stand-down alone at 672-942 ms/20 on this Mac under load; one git fork adds 10-40 ms per call, so 2000 ms would flake.
- M111: was "`ls-files` arm removed → PV20 fails". The arm is dropped (D2, Q2), and the old row was wrong anyway: with the `cat-file` arm in place PV20 still acts without `ls-files`. M111 now mutates the `./` prefix (PV27).
- New: PV27, PV28, PV29, PV29b, PV29c, PV36b, PV37, PV38, M140-M145, U20, U21.

### Open questions for the person
- Q1: HEAD (your Q2) leaves a one-extra-call route: readback's own workflow lets agents commit, so `rm READBACK.md && git commit` (or Edit row + commit) still switches readback off. Keep HEAD for PR-b and take a stronger base (for example `@{upstream}` when set, since agents never push; HEAD otherwise) as a follow-up? Recommendation: keep HEAD now, follow-up later.
- Q2: D2 drops the source's `git ls-files` arm (it reads the index, which can run `core.fsmonitor` from a hostile `.git/config`, and doubles the fork cost). Cost: a READBACK.md that is only `git add`ed, never committed, is not protected. OK?
- Q3: Every hook call in a git repo without READBACK.md forks git once (+10-40 ms here); PV40's bound goes from 2000 to 3000 ms. OK, or limit D2 further (e.g. skip when no `.git` is found by a pure-bash walk, which only helps non-git directories)?
- Q4: D5 (status reports "missing (tracked in git)") is new, not in the source D3/D4. Without it `status` says the hooks act only if READBACK.md exists, which becomes false. Keep it in PR-b?
- Q5: U20 (cat-file does not run `core.fsmonitor`) must be run by you: Supercharger blocks agents from setting `core.fsmonitor`. OK to merge with U20 and U21 as person-run checks, like U8/U14?

Decided (person, 2026-12-07): Q1 yes, keep HEAD for PR-b; stronger base (@{upstream}) is a follow-up. Q2 yes, drop the ls-files arm. Q3 yes, accept one git fork per hook call in a git repo without READBACK.md; PV40 bound 3000 ms. Q4 yes, keep D5 (status reports missing, tracked in git) in PR-b. Q5 yes, U20 and U21 are person-run checks before merge.

Decided (person, 2026-12-07): R3 MUST (unquoted `$(compgen -e)` glob-expands env names; `Z /*/*/*/*/*/*` took 5.7 s vs 0.017 s, past the 5 s test-guard timeout) -> one narrow waived round 4: `set -f` before the loop, `unset "$rb_v" 2>/dev/null`, a glob-name row and a mutation row; review covers those lines only.
