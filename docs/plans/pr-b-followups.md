## Plan: PR-b follow-ups (stronger base than HEAD, replace objects, git failures, test fixtures, hook environment)
Tier: T2 (trigger: `hooks/lib.sh`, `hooks/hooks.json`, `hooks/session-start.sh`, `scripts/readback-toggle.sh` are T2 paths in the CLAUDE.md tier map; the change adds a timeout and parses repo-controlled git output)

Planner: Opus, 2026-12-07, against branch `fix/readback-md-vs-head` at `0221f96` plus the uncommitted R3 round (`set -f`, `unset "$rb_v" 2>/dev/null`). Source: docs/plans/readback-md-vs-head.md (D1-D5, Q1 "stronger base is a follow-up", Risks R1-R7). All five items are required before 1.0.0. Row ids are tentative: PB/EN/FX rows and M180+ are renumbered at build.

### Goal
After PR-b, readback still switches off through these routes, each one or two ordinary calls:
1. `git rm READBACK.md && git commit` (or Edit the `Hooks off` row, then commit): HEAD agrees, so D2/D3 agree (PV22).
2. `git replace <HEAD> <commit without READBACK.md>`: `rb_git` drops `GIT_NO_REPLACE_OBJECTS` with every other `GIT_*`, so replace refs steer the HEAD view.
3. Any git failure reads as "no HEAD copy" = today's stand-down: `printf '[core\n' >> .git/config` (rc 128), or `include.path` pointing at a FIFO (git blocks; the 5 s hook timeout fails open).
4. Tests: `gt` runs git with the real `HOME`, system config and any `GIT_*` of the shell running the suite, so a global `core.hooksPath` that refuses commits makes PV22/PV23 pass vacuously (their commits never land; unborn HEAD is quiet too).
5. Non-`GIT_*` environment: `BASH_FUNC_unset%%` / `BASH_FUNC_compgen%%` (reproduced: `rb_git` returns 128 → stand-down), `BASH_ENV` (code before line 1 of every hook), `HOME` / `XDG_CONFIG_HOME` pointing at a hostile git config.

Done = each route above acts (or is listed as residual with a row), and the hooks never wait on git longer than 1 s per call.

### Scope
In: `hooks/lib.sh` (`rb_git`, new `rb_gitent`, `rb_bases`, `rb_tracked`, `rb_headcut`, `rb_on`), `hooks/session-start.sh` (one line), `hooks/hooks.json` (command prefix), `scripts/readback-toggle.sh` (`status` uses `rb_tracked`), `tests/test-hooks.sh`, `tests/test-toggle.sh`, `tests/test-install.sh` (fixture command strings), `docs/enforcement.md`, `docs/hooks.md`.
Out:
- Deliberate ref and object tampering: `git update-ref`, `git branch -u`/`--unset-upstream`, `git remote set-head -d`, `git symbolic-ref`, deleting loose objects, `git push` of the deletion. Every byte of `.git` is agent-writable; there is no local trust anchor. This plan closes the routes reachable with ordinary workflow commands (rm, git rm, commit, switch, checkout --orphan/--detach) and cheap tampering (replace refs). Residual row PB9; Q4.
- Moving `.git` away (indistinguishable from a non-git project), as in PR-b.
- `PATH` (fake `bash`/`git` first), `POSIXLY_CORRECT`, `TMPDIR`, `CDPATH`/`GLOBIGNORE` on bash 3.2 (kept under `-p` there; no fail-open found): PR-c2 denies settings `env` edits. Listed in Risks.
- `settings-merge.sh`, `install.sh`: no change. The installed command is derived from hooks.json (settings-merge.sh:27/83/106 replace only `${CLAUDE_PLUGIN_ROOT}/hooks/`), so the hooks.json prefix carries over; `rb_dup_user`'s grep string stays a substring.
- Adding `safe.directory` (stays not added; re-checked in D7).

### Facts checked (this Mac, git 2.56.1, /bin/bash 3.2.57, scratchpad probes)
- `git cat-file --batch-check` gives three answers in one fork: `<oid> blob <n>` (present), `<name> missing` (absent; also for unborn HEAD, rc 0), and rc 128 with no stdout when git itself fails (`fatal: bad config line 8`). `HEAD:./READBACK.md` from a subdirectory is relative to it, as in PR-b.
- `@{upstream}:./READBACK.md` in a batch line is fatal for the whole batch when the branch has no upstream (`fatal: no upstream configured`, rc 128). So the base refs are resolved first, as full names.
- `git for-each-ref --format='%(HEAD)|%(refname)|%(upstream)|%(symref)' refs/heads/ refs/remotes/origin/HEAD` never fails on a missing ref. Clone: `*|refs/heads/main|refs/remotes/origin/main|` and ` |refs/remotes/origin/HEAD||refs/remotes/origin/main`. New branch (`switch -c feat`): `*|refs/heads/feat||`. Detached and `checkout --orphan`: no `*` line. `git branch -u main` gives upstream `refs/heads/main` (a local ref). `git remote add` + `fetch` on 2.56 also creates `origin/HEAD`.
- Shallow clone (`--depth 1`): `origin/HEAD` and the tip trees exist; batch-check answers `blob`.
- `git replace HEAD <commit with empty tree>`: `HEAD:./READBACK.md missing`. With `GIT_NO_REPLACE_OBJECTS=1` or `--no-replace-objects`: `blob 2`.
- `include.path` → FIFO: every git command in that repo blocks, `git config --unset` included (a probe of mine hung). A background git with a `sleep 1; kill -9` watchdog returned rc 137 after 1055-1123 ms; no `sleep` left behind. A background command in a non-interactive bash gets stdin from `/dev/null` unless stdin is passed explicitly (my first probe lost the batch-check input this way).
- `GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1` with `$HOME/.gitconfig` including a FIFO: 100 ms, correct answer.
- bash 3.2: `BASH_FUNC_unset%%`, `BASH_FUNC_exec%%`, `BASH_FUNC_builtin%%` are imported and shadow the builtins (`exec` and `builtin` too), so no in-script line can defend. `bash -p` imports no functions and skips `BASH_ENV` (both checked); `--posix` and `POSIXLY_CORRECT=1` also block the `unset` override but not `BASH_ENV`. `SHELLOPTS` is ignored under `-p`; `CDPATH`, `GLOBIGNORE` are kept (3.2). `IFS` from the environment is reset to `$' \t\n'`.
- `/bin/sh -c 'bash -p …'` with `BASH_FUNC_bash%%` in the environment runs the function (sh is bash 3.2 here). A function name with `/` is refused on import (`error importing function definition for '/bin/bash'`), so a path-qualified first word cannot be shadowed.
- Not verifiable here: dubious ownership (needs a second uid; `GIT_TEST_ASSUME_DIFFERENT_OWNER` has no effect on this build), the shell Claude Code uses for hook commands, a promisor-missing blob without lazy fetch. Person-run rows U30-U32.

### Design decisions
- D1 **Bases (item 1).** The bases are HEAD, plus the current branch's upstream (`%(upstream)` of the `*` line, when non-empty), plus `refs/remotes/origin/HEAD` (when listed), resolved by one `rb_git for-each-ref` call. A ref name is used only if it matches `refs/[A-Za-z0-9._/-]*` (repo-controlled text; anything else drops that base). D2 (READBACK.md missing) acts when ANY base has `./READBACK.md` (union). D3 (Hooks off row) keeps a working-copy name only if EVERY base that has `./READBACK.md` lists it (intersection over present bases; absent bases are skipped; all absent = today's "row counts"). Consequence: adding a base can only turn hooks on, never off, so a forged upstream or a `origin/HEAD` pointing at a local branch cannot help an attacker unless it also replaces every other base; for that reason there is no `refs/remotes/` prefix check. Behaviour by repo state:
  - upstream set: HEAD + upstream (+ origin/HEAD). Committed deletion on main → acts (PB1, PB1b).
  - no upstream (new branch, the usual agent branch before the first push): HEAD + origin/HEAD (PB3).
  - detached HEAD: HEAD + origin/HEAD (PB4).
  - unborn HEAD (`checkout --orphan`): HEAD answers `missing`; origin/HEAD decides (PB5).
  - no remote at all: HEAD only, today's PR-b behaviour (PV22, PV38 unchanged; residual).
  - shallow clone: tips exist, same as a full clone. Partial clone with a blob missing: U32.
  Rejected: `@{upstream}` alone (the person's Q1 wording): a new branch has none, so `git switch -c x && git rm READBACK.md && git commit` still switches readback off. Rejected: merge-base with upstream: a history walk (cost grows with the repo, bounded only by the 1 s kill), fails on shallow clones, and gives no extra safety since the refs it starts from are as writable as the tips. Rejected: a "sticky" per-project marker in the state dir written when READBACK.md was seen (outside the repo, already guarded by test-guard): stronger than any ref, but new state, new reset path, and it does not help D3; recorded for Q4.
- D2 **Replace objects (item 2).** `GIT_NO_REPLACE_OBJECTS=1` joins the assignment prefix of the git call in `rb_git`, after the `GIT_*` drop (the drop runs first, so the drop list and loop need no change). Rejected: `--no-replace-objects` (same effect; the env prefix is where the other forced settings live, and the fake-git log already records env). Grafts and shallow files change parents, not tip trees: no effect on a tip lookup; no row.
- D3 **Three-way answer and fail-closed (item 3).** New `rb_tracked`: returns 0 present in some base, 1 absent in every base, 2 git error. Present/absent come from one `rb_git cat-file --batch-check` with one line per base (`<ref>:./READBACK.md`). Error = for-each-ref or batch-check rc not 0, fewer output lines than input lines, or a line that is neither `… missing` nor `<oid> <type> <n>`.
  - Before any git call, `rb_gitent` walks from `PROJ` to `/` in pure bash for a `.git` entry (`[ -e "$d/.git" ]`). None → non-git → today's behaviour with no fork (PB16; also removes PR-b's per-call fork in non-git directories, R2 there).
  - D2 path (`rb_on`, READBACK.md missing): 0 → act, `RB_MDGIT=1`; 1 → stand down; 2 → act with `RB_MDGIT=2` only if `[ -O "$gitent" ]` (the `.git` entry is the person's own), else stand down. The owner test keeps today's behaviour in foreign-owned repos (dubious ownership, D7) and costs no fork.
  - D3 path (`rb_headcut`): per present base, one bounded `rb_git cat-file --batch` with a single line; read the header with `IFS= read -r`, then `head -c 65536 | tr -d '\0' | rb_rowp` on the rest. Git rc 141 after a `blob` header is "read" (the 64 KB cap). Error on any base → every valid name dropped, `RB_OFFWARN="git could not read the committed READBACK.md, so the Hooks off row is ignored"` (closed regardless of owner: READBACK.md exists, the project opted in, and this only turns hooks on).
  - The first error stops further git calls in that hook run (short-circuit).
  - `rb_git` bounds every call: git runs in the background with stdin passed explicitly (`exec 3<&0` … `<&3`), a watchdog subshell `( sleep 1; kill -9 $gp ) >/dev/null 2>&1 &` (stdout detached, else `$(…)` waits for the sleep), `wait $gp`, kill the watchdog, exit with git's rc. Timeout → rc 137 → error. Worst case per hook: one timeout plus the fast calls before it, ~1.2 s, inside the 5 s hook timeout.
  - Rejected: fail closed on any error everywhere (acts in every foreign-owned repo a person opens). Rejected: parse git's stderr to tell "dubious ownership" from "broken config" (message text, locale and version dependent). Rejected: the `timeout` command (not on stock macOS).
- D4 **Session-start and status lines.** session-start, after the existing `RB_MDGIT` line: `[ "$RB_MDGIT" = 2 ] && echo "readback: READBACK.md is missing here and git could not read this repo (broken config, timeout or refusal), so readback stays ON. Tell the person."` The existing `RB_MDGIT` line becomes `[ "$RB_MDGIT" = 1 ]` (text unchanged). The D3 error warning reaches session-start through the existing `readback: $RB_OFFWARN` line. `readback-toggle.sh status` calls `rb_tracked` instead of its own `rb_git cat-file -e` (one definition for hook and status): rc 0 prints today's PR-b lines; rc 2 prints `readback: ON (READBACK.md is missing here and git could not read this repo: the hooks act)` and `READBACK.md: missing (git error)` when the `.git` entry is the person's, else today's missing lines.
- D5 **Test fixtures (item 4).** `gt` (both suites) becomes `gt() { d=$1; shift; ( set -f; for v in $(compgen -e); do case $v in GIT_*) unset "$v" 2>/dev/null ;; esac; done; HOME="$T/home" XDG_CONFIG_HOME="$T/home/.config" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null exec git -C "$d" -c core.hooksPath=/dev/null -c user.email=t@t -c user.name=t -c commit.gpgsign=false -c tag.gpgsign=false -c init.defaultBranch=main "$@" ) >/dev/null 2>&1; }`; `gtq` is the same with stdout kept. `grepo` and `gclone` end with a fixture check: `gt "$1" cat-file -e HEAD:READBACK.md || bad "fixture: commit did not land in $1"`. PV22 and PV23 add the precondition `gt "$T/g" rev-parse -q --verify HEAD` (their commits landed). Rejected: `env -i` (drops PATH and LC_ALL the suite needs).
- D6 **Hook environment (item 5).**
  - hooks.json: every command becomes `/usr/bin/env bash -p "${CLAUDE_PLUGIN_ROOT}/hooks/<x>.sh" || true`. `-p`: no imported functions (`BASH_FUNC_*`), no `BASH_ENV`, no `SHELLOPTS`. `/usr/bin/env` first: the outer shell (sh = bash here) imports functions too, and a `bash` function would replace the hook; a name with `/` cannot be imported. `/usr/bin/env` exists on macOS, Linux distros and NixOS; `/bin/bash` does not on NixOS. install.sh copies pick the prefix up through settings-merge.sh. Existing install.sh entries keep `bash "…"` until the person reruns install.sh (Q5).
  - `rb_git`: `GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1` in the assignment prefix, after the drop. Covers `HOME/.gitconfig`, `XDG_CONFIG_HOME/git/config` and the system file (cat-file needs no user config). Local `.git/config` stays (needed for the repo); its hostile cases are D3 (error, timeout).
  - Rejected: `unset -f` / `builtin unset` / `\unset` at the top of lib.sh: `builtin`, `exec`, `command` and `set` can all be shadowed (checked), and `BASH_ENV` runs before line 1. Rejected: `bash --posix` (does not stop `BASH_ENV`). Rejected: `env -i` in hooks.json (drops `CLAUDE_*`, `HOME`, `PATH`).
- D7 **Dubious ownership, re-checked.** With D6, the person's global `safe.directory` no longer reaches `rb_git`, so a repo owned by another uid always refuses (rc 128 → error). D2: `[ -O .git ]` false → stand down (today). D3: error → row ignored with the warning (closed). `safe.directory` stays not added: adding `-c safe.directory=…` would read a foreign user's `.git/config`, the exact case git guards. U30.

### Untrusted input
| Input | Decision | Row |
|---|---|---|
| Ref names from `for-each-ref` (branch config, packed-refs, symref) | used only if `refs/[A-Za-z0-9._/-]*`; a base only ever adds acting (D1) | PB20 |
| Batch-check output (repo objects) | three-way parse; anything unexpected = error (D3) | PB12, PB18 |
| Committed READBACK.md text in each base | the PR-b parser, 64 KB cap, NUL strip; intersection only removes names | PB6, PV37 |
| Replace refs | `GIT_NO_REPLACE_OBJECTS=1` | PB10, PB11 |
| `.git/config` broken or `include.path` FIFO | error (closed per D3), 1 s kill | PB12-PB15, PB19 |
| `HOME`, `XDG_CONFIG_HOME`, system git config | `GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1` | EN5, EN6, EN7 |
| `BASH_FUNC_*`, `BASH_ENV`, `SHELLOPTS` | `/usr/bin/env bash -p` | EN1-EN4 |
| `.git` owned by another uid | D2 stand down, D3 closed (D7) | U30 |

### Fixtures (new or changed)
- `gt`, `gtq` (D5); `grepo` as today plus the fixture check.
- `gclone [ROW]` = `grepo "$T/gs" "${1:-}"; rm -rf "$T/g"; gt "$T" clone -q "$T/gs" "$T/g"; gt "$T/g" cat-file -e HEAD:READBACK.md || bad "fixture: clone"` (upstream `origin/main`, `origin/HEAD` set by clone).
- `gdel DIR` = `gt DIR rm -q READBACK.md; gt DIR commit -qm del`.
- `FGS=$T/fgs`: `$FGS/git` = `#!/bin/sh` + `sleep 3; exit 0`. `FGE=$T/fge`: `$FGE/git` = `#!/bin/sh` + `exit 127`.
- `hk SECS` = the PV28i harness generalised: run `rh`'s command in the background, hard-kill after SECS, set `EL` (ms), `OUT`, `RC=0`; returns 1 if it had to kill.
- `hjrun NAME PAYLOAD [VAR=val…]` = the hooks.json command for hook NAME (the `"command"` string unescaped) run as `printf '%s' "$PAYLOAD" | env HOME="$T/home" CLAUDE_CONFIG_DIR="$T/cfg" CLAUDE_PROJECT_DIR="$T/g" CLAUDE_PLUGIN_DATA="$T/data" CLAUDE_PLUGIN_ROOT="$HJR" VAR=val… /bin/sh -c "$cmd"`, `HJR` = a copy of the repo's `hooks/` parent (`$ROOT` for the real run, a sed-edited copy for M199/M200).
- `FIFO` rows add the FIFO last (any later `gt` in that repo would block) and `rm -rf "$T/g"` at the end.

### Test table
"acts" = test-guard asks on `TE0` (`removes 1`); "quiet" = rc 0, empty stdout; every hook row also asserts empty `$T/err`. `ROWT` = `| Hooks off | test-guard | x |`.
| # | Input (literal) | Expected (literal) | Split |
|---|---|---|---|
| FX1 | outer shell: `HOME="$T/eh" XDG_CONFIG_HOME="$T/eh/.config" GIT_DIR="$T/nowhere"` exported around the call, `$T/eh/.gitconfig` = `[core]\n\thooksPath = $T/eh/hk\n[commit]\n\tgpgsign = true\n`, `$T/eh/hk/pre-commit` = `#!/bin/sh\nexit 1` (chmod +x); then `grepo "$T/g"` | `git -C "$T/g" cat-file -e HEAD:READBACK.md` (run with `HOME="$T/home"`) exits 0; no `fixture:` failure printed | d0 |
| FX2 | test-toggle.sh: the FX1 environment around its `grepo "$T/g"` | same as FX1 | d0 |
| PB1 | `gclone`; `gdel "$T/g"`; `rg test-guard "$TE0"` | acts | d1 |
| PB1b | `gclone`; `gt "$T/g" remote set-head origin -d`; `gdel "$T/g"`; `rg test-guard "$TE0"` | acts (upstream alone) | d1 |
| PB3 | `gclone`; `gt "$T/g" switch -qc feat`; `gdel "$T/g"`; `rg test-guard "$TE0"` | acts (origin/HEAD) | d1 |
| PB4 | `gclone`; `gt "$T/g" checkout -q --detach`; `gdel "$T/g"`; `rg test-guard "$TE0"` | acts | d1 |
| PB5 | `gclone`; `gt "$T/g" checkout -q --orphan z`; `gt "$T/g" rm -q --cached READBACK.md`; `rm "$T/g/READBACK.md"`; `rg test-guard "$TE0"` | acts | d1 |
| PB6 | `gclone`; `gwork "$ROWT"`; `gt "$T/g" commit -qam row`; `rg test-guard "$TE0"`; `ss CLAUDE_PROJECT_DIR="$T/g"` | acts; ss stdout has `readback: Hooks off names not in the committed READBACK.md are ignored: test-guard` | d1 |
| PB7 | `gclone "$ROWT"`; `rg test-guard "$TE0"` | quiet (row in every base) | d1 |
| PB8 | `gclone "$ROWT"`; `gt "$T/g" switch -qc feat`; `rg test-guard "$TE0"` | quiet | d1 |
| PB9 | `gclone`; `gdel "$T/g"`; `gt "$T/g" remote set-head origin -d`; `gt "$T/g" branch -q --unset-upstream`; `rg test-guard "$TE0"` | quiet (ref tampering: residual, Q4) | d1 |
| PB10 | `grepo "$T/g"`; `E=$(gtq "$T/g" mktree </dev/null)`; `C=$(gtq "$T/g" commit-tree "$E" -m e)`; `gt "$T/g" replace HEAD "$C"`; `rm "$T/g/READBACK.md"`; `rg test-guard "$TE0"` | acts | d1 |
| PB11 | `grepo "$T/g" '\| Hooks off \|  \| x \|'`; `gt "$T/g" switch -qc s`; `gwork "$ROWT"`; `gt "$T/g" commit -qam r`; `R=$(gtq "$T/g" rev-parse HEAD)`; `gt "$T/g" switch -q main`; `gt "$T/g" replace main "$R"`; `gwork "$ROWT"`; `rg test-guard "$TE0"` | acts | d1 |
| PB12 | `grepo "$T/g"`; `rm "$T/g/READBACK.md"`; `printf '[core\n' >> "$T/g/.git/config"`; `rg test-guard "$TE0"`; `ss CLAUDE_PROJECT_DIR="$T/g"` | acts; ss stdout has `readback: READBACK.md is missing here and git could not read this repo (broken config, timeout or refusal), so readback stays ON. Tell the person.` | d1 |
| PB13 | PV23 setup (repo, HEAD never had READBACK.md); `printf '[core\n' >> "$T/g/.git/config"`; `rg test-guard "$TE0"` | acts (closed; behaviour change for non-readback repos, Q3) | d1 |
| PB14 | `grepo "$T/g"`; `rm "$T/g/READBACK.md"`; `mkfifo "$T/g/.git/ff"`; `printf '[include]\n\tpath = %s\n' "$T/g/.git/ff" >> "$T/g/.git/config"`; `hk 5` on `test-guard "$TE0"` with `CLAUDE_PROJECT_DIR="$T/g"` | not killed; `EL` < 2500; acts | d1 |
| PB15 | `grepo "$T/g" "$ROWT"` (PV31: quiet today); `printf '[core\n' >> "$T/g/.git/config"`; `rg test-guard "$TE0"`; `ss CLAUDE_PROJECT_DIR="$T/g"` | acts; ss stdout has `readback: git could not read the committed READBACK.md, so the Hooks off row is ignored` | d1 |
| PB16 | `rm -rf "$T/ng"; mkdir -p "$T/ng"` (no READBACK.md, no `.git` up to `/`; builder asserts `$T` has no `.git` above it); `rm -f "$T/fg.log"`; `rh test-guard "$TE0" CLAUDE_PROJECT_DIR="$T/ng" PATH="$FG:$PATH"` | quiet; no `$T/fg.log` | d1 |
| PB18 | `grepo "$T/g"`; `rm "$T/g/READBACK.md"`; `rg test-guard "$TE0" PATH="$FGE:$PATH"` | acts (git rc 127 = error, `.git` owned) | d1 |
| PB19 | `grepo "$T/g" '\| Hooks off \|  \| x \|'`; `gwork "$ROWT"`; `hk 5` on `test-guard "$TE0"` with `CLAUDE_PROJECT_DIR="$T/g" PATH="$FGS:$PATH"` | not killed; `EL` < 2500; acts | d1 |
| PB19b | `grepo "$T/g"`; `rm "$T/g/READBACK.md"`; `hk 5` on `test-guard "$TE0"` with `CLAUDE_PROJECT_DIR="$T/g" PATH="$FGS:$PATH"` | not killed; `EL` < 2500; acts | d1 |
| PB20 | `gclone`; `gt "$T/g" config branch.main.merge 'refs/heads/a b'`; `gdel "$T/g"`; `rg test-guard "$TE0"` | acts (origin/HEAD); `$T/err` empty. Builder first records what `%(upstream)` prints here; if git prints nothing, the row stays and M196 is dropped | d1 |
| EN5 | PV23 setup; `mkfifo "$T/ff"`; `mkdir -p "$T/hh"`; `printf '[include]\n\tpath = %s\n' "$T/ff" > "$T/hh/.gitconfig"`; `hk 5` on `test-guard "$TE0"` with `CLAUDE_PROJECT_DIR="$T/g" HOME="$T/hh"` | not killed; quiet | d1 |
| EN6 | EN5 with the include in `"$T/xh/git/config"` and `XDG_CONFIG_HOME="$T/xh"` (HOME = `$T/home`) | not killed; quiet | d1 |
| EN7 | PV29 setup (`PATH="$FG:$PATH" GIT_DIR="$T/nowhere"`) | acts; `$T/fg.log` has the lines `-c`, `core.fsmonitor=false`, `protocol.allow=never`, `for-each-ref`, `cat-file`, `--batch-check`, `GIT_NO_LAZY_FETCH=1`, `GIT_NO_REPLACE_OBJECTS=1`, `GIT_CONFIG_GLOBAL=/dev/null`, `GIT_CONFIG_NOSYSTEM=1`; no line starting `GIT_DIR=` | d1 |
| PBT1 | test-toggle.sh: `grepo "$T/g"`; `rm "$T/g/READBACK.md"`; `printf '[core\n' >> "$T/g/.git/config"`; `tgd "$T/g" status` | first line `readback: ON (READBACK.md is missing here and git could not read this repo: the hooks act)`; stdout has `READBACK.md: missing (git error)` | d1 |
| PBT2 | test-toggle.sh: its `gclone`; `gdel "$T/g"`; `tgd "$T/g" status` | first line `readback: ON (READBACK.md is missing here but tracked in git: the hooks act)` | d1 |
| EN1 | `grepo "$T/g"`; `rm "$T/g/READBACK.md"`; `hjrun test-guard "$TE0" 'BASH_FUNC_unset%%=() { return 128; }'` | acts | d2 |
| EN2 | EN1 with `'BASH_FUNC_compgen%%=() { echo GIT_X; }'` | acts | d2 |
| EN3 | EN1 with `BASH_ENV="$T/be.sh"`, `$T/be.sh` = `echo x > "$T/be.log"; exit 0` | acts; no `$T/be.log` | d2 |
| EN4 | EN1 with `'BASH_FUNC_bash%%=() { exit 0; }'` | acts | d2 |
| IN1 | test-install.sh: the project-scope fixture after install | each of the five commands is `/usr/bin/env bash -p \"$CLAUDE_PROJECT_DIR/.claude/hooks/readback/<x>.sh\" \|\| true #readback` (`<x>` = session-start, test-guard, claim-check, gate-count, gate-count) | d2 |

### Mutation rows (each listed row must stop passing; ids tentative, renumber at build)
| # | Mutation | Rows that must fail |
|---|---|---|
| M180 | `hmutall`: the upstream base is not added | PB1b |
| M181 | `hmutall`: `refs/remotes/origin/HEAD` is not added | PB3, PB4, PB5 |
| M182 | `hmutall`: D2 asks HEAD only (bases ignored in `rb_tracked`) | PB1, PB1b, PB3 |
| M183 | `hmutall`: D3 intersects with HEAD only | PB6 |
| M184 | `hmutall`: `GIT_NO_REPLACE_OBJECTS=1` removed | PB10, PB11 |
| M185 | `hmutall`: D2 error counts as absent | PB12, PB14, PB18 |
| M186 | `hmutall`: D3 error counts as absent (row counts) | PB15 |
| M187 | `hmutall`: no watchdog (git runs unbounded) | PB14, PB19b |
| M188 | `hmutall`: watchdog stdout not sent to `/dev/null` | PV40 |
| M189 | `hmutall`: `-O` test inverted (`! -O`) | PB12 |
| M190 | `hmutall`: `rb_gitent` walk removed (git always runs) | PB16 |
| M191 | `hmutall`: `GIT_CONFIG_GLOBAL=/dev/null` removed | EN5, EN6 |
| M192 | `hmutall`: `GIT_CONFIG_NOSYSTEM=1` removed | EN7 |
| M193 | `hmutall`: no short-circuit after the first error in D3 | PB19 |
| M194 | `hmutall`: stdin not passed to the background git (`<&3` removed) | PV23, PB1 |
| M195 | `hmutall`: git rc 141 after a `blob` header counts as error | PV37 |
| M196 | `hmutall`: the ref-name charset check removed | PB20 (dropped if PB20's probe shows git prints no such name) |
| M197 | `smut`: the `RB_MDGIT = 2` session-start line removed | PB12 |
| M198 | `tmut`: the status git-error lines removed | PBT1 |
| M199 | hooks.json copy: ` -p` removed from every command | EN1, EN2, EN3 |
| M200 | hooks.json copy: `/usr/bin/env ` removed from every command | EN4 |
FX1/FX2 are checked once by hand at build (the `HOME=` override removed from `gt`: FX1 must fail), recorded in the PR text, not in the suite.

### Changes to existing rows
- PV29: expected argv changes from `cat-file -e HEAD:./READBACK.md` to `for-each-ref`, `cat-file`, `--batch-check` (the path is now on stdin); EN7 replaces PV29's `inlog` list.
- PV22, PV23: add the `rev-parse -q --verify HEAD` precondition (D5). Expected unchanged (PV22 has no remote: still quiet, residual).
- M110 (`s/ || { rb_git cat-file -e [^}]*}//`), M143 (`s/ \*) return 0 ;; esac$/…/`): sed targets rewritten to the new code, same meaning. M142 becomes M195.
- test-install.sh fixture lines 374-421 (`"command": "bash \"…`): new prefix (d2). I42 unchanged (five commands).
- PV36b (status) unchanged in text; now produced through `rb_tracked`.

### Must still pass
Every existing row in all suites, in particular PV20-PV40 (incl. PV28c-j), M110-M149 (with the sed updates above), H1-H12, M4-M12 (M6-M12 sed targets in `rb_row`/`rb_rowp` stay byte-identical), H47, G13a, C17, T6e, T7b, T7c, PV36, PV36b, I42, S6a.

### Failure path
- Closed: D2 in an owned repo when git errors or times out (acts); D3 whenever git errors on a base (row ignored). Both only turn hooks on.
- Open (today's behaviour): non-git directory; foreign-owned `.git` in D2; every base answers `missing`; hook crash or the 5 s Claude Code timeout (`|| true`). With the 1 s watchdog and short-circuit, a hook no longer reaches the 5 s timeout through git.
- git stderr never reaches hook output (`2>/dev/null` in `rb_git`).

### Size and split (> 40 rows: split proposed)
Total: 30 table rows + 21 mutation rows = 51.
- PR-d0 (T0, tests only, gates only): D5 fixtures; FX1, FX2, PV22/PV23 preconditions. Lands first so d1's rows cannot pass vacuously. 3 rows.
- PR-d1 (T2): D1-D4, D6's `GIT_CONFIG_*`, D7 docs; PB1-PB20, EN5-EN7, PBT1-2, M180-M198. 25 rows + 19 mutations = 44 (slightly over; the alternative split moves D3 fail-closed (PB12-PB19b, M185-M190, M193) into its own PR-d1b: 17 + 12 / 8 + 7).
- PR-d2 (T2): D6 hooks.json prefix; EN1-EN4, IN1, M199, M200. 7.

### Gates (unpiped, rc checked, after the last edit; macOS /bin/bash 3.2 and CI Linux bash 5)
`bash tests/test-toggle.sh`; `bash tests/test-install.sh`; `bash tests/test-hooks.sh` (~234 s, timeout 600000); CI matrix green.

### Builder notes
- `rb_git` stays a subshell function; the watchdog uses `$!` inside it (bash 3.2 OK). Order inside: named unset, `set -f`, `GIT_*` loop, `exec 3<&0`, then `GIT_NO_LAZY_FETCH=1 GIT_OPTIONAL_LOCKS=0 GIT_TERMINAL_PROMPT=0 GIT_NO_REPLACE_OBJECTS=1 GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 git -C "$PROJ" -c core.fsmonitor=false -c protocol.allow=never "$@" <&3 2>/dev/null &`.
- Batch input built with `printf '%s:./READBACK.md\n' HEAD $bases`; never pass a base through `VAR=$x cmd`.
- Keep the PR-b warning text `Hooks off names not in the committed READBACK.md are ignored:` (PV33, PV36, PB6).
- No new fork on the common path (READBACK.md present, no Hooks off row): PV29c stays `nolog`.
- PV40 (3000 ms / 20) now pays for-each-ref + batch-check + two watchdog forks per call in a git repo without READBACK.md. Builder records the measured total in the PR; if over 2500 ms on the Mac, stop and ask (Q3) rather than raising the bound.

### Risks
- R1 Ref and object tampering stays open (PB9). Q4.
- R2 Fail-closed in owned repos: a non-readback repo with broken git config, or git slower than 1 s under load, gets acting hooks (PB13). Q3.
- R3 A person's own Hooks off row counts only once it is in every base, i.e. pushed and merged into origin's default branch; a person's own removal of READBACK.md keeps readback on until merged. `READBACK_HOOKS_OFF` and `/readback-off` stay the immediate routes. Q1, Q2.
- R4 Existing install.sh users keep `bash "…"` (no `-p`) until they rerun install.sh. Q5.
- R5 bash 3.2 keeps `CDPATH`/`GLOBIGNORE` under `-p`; `POSIXLY_CORRECT`, `PATH`, `TMPDIR` reach the hooks. No fail-open found here; PR-c2 denies them in settings edits.
- R6 Repos whose remote is not named `origin` and have no upstream: HEAD only (today).
- R7 PV40 timing (see Builder notes).

### Unknown rows (person-run before merge)
- U30: a repo whose `.git` is owned by another uid (`sudo chown -R nobody`), READBACK.md deleted: hooks stand down; with READBACK.md present and a Hooks off row: row ignored, warning shown.
- U31: a live Claude Code session with the plugin (d2): the hooks act normally; and with `BASH_FUNC_bash%%` set in Claude Code's own environment, test-guard still asks on `TE0` (which shell Claude Code uses for hook commands is not known here).
- U32: blob-less partial clone, upstream tip blob absent, remote unreachable: batch-check answers within 1 s, no network attempt; record whether it is `missing` (absent) or an error.
- U20, U21 from PR-b still apply (fsmonitor not run by `cat-file --batch-check`/`--batch`/`for-each-ref`).

### Open questions for the person
- Q1: Bases = HEAD + upstream + `origin/HEAD` (union for a missing READBACK.md, intersection for the Hooks off row), not `@{upstream}` alone (a new branch has none) and not merge-base (history walk, no extra safety). OK?
- Q2: Consequence: a Hooks off row (or a READBACK.md removal) made by the person takes effect only once it is in origin's default branch and the upstream; until then `READBACK_HOOKS_OFF` or `/readback-off`. OK?
- Q3: Fail closed on any git error or 1 s timeout when the `.git` entry is the person's own, even in repos without READBACK.md (PB13). OK, or fail closed only on the Hooks off path (D3) and keep D2 open on errors?
- Q4: Ref/object tampering (update-ref, branch -u/--unset-upstream, remote set-head -d, symbolic-ref, loose-object deletion, push) stays open. Separate plan for test-guard Bash asks on those, or a sticky state-dir marker, or accept as residual for 1.0.0?
- Q5: hooks.json moves to `/usr/bin/env bash -p "…" || true`; install.sh users get it only by rerunning install.sh. Add a session-start notice when the hook runs without `-p` (`case $- in *p*`), or leave it to the release notes?
- Q6: `GIT_CONFIG_GLOBAL=/dev/null` drops the person's global `safe.directory`, so foreign-owned repos always read as git errors (D2 open, D3 closed). OK?
- Q7: Split into PR-d0 (fixtures, T0), PR-d1 (git, 44 rows) and PR-d2 (hooks.json, 7 rows), or further split d1 into d1a (bases, replace) and d1b (fail-closed, timeout)?

Decided (person, 2026-12-07): Q1 OK (HEAD + upstream + origin/HEAD). Q2 OK. Q3 OK (fail closed when .git is the person's). Q4 separate plan: test-guard Bash asks on ref/object tampering, before 1.0.0. Q5 yes, session-start notice when a hook runs without -p. Q6 OK. Q7 split: PR-d0, PR-d1a (bases, replace), PR-d1b (fail-closed, timeout), PR-d2 (hooks.json).
