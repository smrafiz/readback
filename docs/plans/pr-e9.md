# PR-e9: a hanging git and a hook that stops early no longer let a tool call through (1 s git watchdog, FIFO-safe READBACK.md reads, PreToolUse tail refuses any non-zero exit)

## Plan: bound every git call (rb_git watchdog), read READBACK.md only as a regular file, and make the PreToolUse command refuse when test-guard does not finish
Tier: T2 (trigger: paths `hooks/lib.sh`, `hooks/hooks.json`; escalations: a timeout, a background job and a kill, a new fail-closed branch in the hook runner command, a change to rows that pin a fail-open by decision (S12, S13, M249))
Planner: Opus, 2026-12-23. Builder: Sonnet. Reviews: Opus R1 (full diff), R2 (fix diff only), cap 3.
Branch: `fix/pr-e9-hang-and-fork` = main `d26c12c` (PR-e8 merged, clean). Not touched: `rb_tracked`, `rb_gitent`, `rb_headcut` logic, the off-flag witness, `rb_root` (Q7), `scripts/readback-toggle.sh` (it gets the bound through `lib.sh`), `scripts/settings-merge.sh` (its fallback sed touches only `", "timeout"`), `install.sh`, `.github/**` (no CI change needed), `.claude-plugin/**`, every existing timing bound.
Planner checks (scratch only; the only repo file written is this plan): work under `/private/tmp/claude-501/s/561094993861/scratchpad/e9/`, copied to `.claude/pr-e9-scratch/` (git-ignored): `main/` (`git archive d26c12c hooks scripts rules tests`), `proto/` (main + the design below), `pfull/` (whole-repo archive + proto `hooks/lib.sh`, `hooks/hooks.json`, and test-hooks with `yr` moved, section 10; left in the scratchpad only, rebuilt by `git archive d26c12c` plus those three files), `proto.diff`, `repro1.sh` + `runner.pl` (hole 1 through the hooks.json command with a 5 s runner kill), `fork1.sh` (fork-limit probes), `rw9.sh` (rows, `rw9.sh TREE [ROW...]`), `mut9.sh`/`mut9b.sh`/`mut9c.sh` (mutations), `tm9.sh` (timing), logs `repro1-proto.log`, `rw9-main.log`, `rw9-main-fifo.log`, `rw9-proto.log`, `rw9-timing.log`, `mut9.log`, `tm9.log`, `gate-*-pfull.log`.

### 0. Scope and stop conditions

- Starting state (main d26c12c):
  - `rb_git` (`hooks/lib.sh:35-40`) `exec`s git with no time limit. Any git that blocks (an `include.path` naming a FIFO in `.git/config` or in `~/.gitconfig`, a stuck mount) holds the hook past its `hooks.json` timeout (test-guard 5 s, claim-check 10 s). For test-guard that is the case "READBACK.md missing" (rb_on → rb_tracked) and "a working-copy `Hooks off` row" (rb_headcut). What Claude Code does with a PreToolUse hook past its timeout is UNKNOWN (inherited); in the runner stand-in it gives no decision (no output = allow) and leaves the hook's bash and git running.
  - Found while checking the non-git commands: `rb_row` (`lib.sh:68`) and `rb_gates` (`lib.sh:408`) `head -c` `READBACK.md` without checking it is a regular file. `rm READBACK.md && mkfifo READBACK.md` (one Bash call, allowed by test-guard) with READBACK.md tracked in HEAD makes rb_on act (RB_MDGIT=1), then rb_offset → rb_row blocks on the FIFO open: the same timeout fail-open with no git involved.
  - The PreToolUse command (`hooks/hooks.json:12`) maps only exit 127 to exit 2; every other non-zero from test-guard ends as `[ $? != 127 ]` = 0, so the call goes through. bash 3.2 aborts a script that cannot fork with rc 128 at the first failed fork (test-guard's first fork is line 6, `$(dirname "$0")`); a script error ends with 1, an unreadable test-guard.sh with 126. The other four commands end with `|| true`.
- Done when:
  - (F1) a git that blocks (FIFO include in the repo config or in `~/.gitconfig`, a git process that sleeps) ends within the 1 s watchdog and counts as a git failure: test-guard acts (PV240-PV243), claim-check blocks (PV244), session-start says why (PV245), `readback-toggle.sh status` says "git error" (TW42); no git of the row is left running (PV240), no watchdog process outlives the hook by more than 1 s (PV246), the watchdog does not slow healthy calls (PV253, PV40);
  - (F2) a READBACK.md that is a FIFO, or a link to one, does not block test-guard, claim-check or gate-count (PV248-PV251);
  - (F3) test-guard ending with any non-zero exit other than 127 (128 from a fork failure, 1 from a script error, 126 unreadable, 137 killed) makes the PreToolUse command exit 2 with a message (S16-S19, S12 and S13 changed); rc 0 output passes through untouched (S20); 127 keeps its message (S7, S9, S14);
  - (F4) the nine S7-S15 rows actually run (pre-existing: `yr` is defined at test-hooks:1642, after its use at :1601-1609, so they print `yr: command not found` and count as neither ok nor FAIL; section 1);
  - (F5) every new guard has a mutation that turns its rows red (section 4).
- Stop before: a whole-hook deadline or supervisor (Q5), `set -m` or process-group kills (section 2, rejected), the `timeout` binary (Q6), any change to the Stop/PostToolUse/ConfigChange/SessionStart commands (Q3), `rb_root`'s git (Q7), `GIT_CONFIG_GLOBAL=/dev/null` (that is PR-d1a/PR-d2's D6, not this PR).
- Tiers: `hooks/lib.sh`, `hooks/hooks.json` T2; `tests/**`, `docs/**` T0. Chunk T2. No `.github` change: CI already runs every suite on ubuntu-latest and macos-latest.
- Relation to `docs/plans/pr-b-followups.md` (decided 2026-12-07) and PR-e8: section 11.

### 1. Holes reproduced on main d26c12c

macOS 27.2 arm64, /bin/bash 3.2.57, git 2.98.0, Claude Code 2.1.356 installed (not run: no network). The machine was heavily loaded (1-minute load 20-330 during the session, from other processes); functional rows only, timing in section 5.

Hole 1 through the real hooks.json command (`repro1.sh main`, 16:57, load 40-170): `/bin/sh` runs the PreToolUse command with the `TE0`-style Edit payload; `runner.pl` stands in for the hook runner: after 5 s it sends SIGTERM to the shell only (not its group), then counts the processes still in the group.

| Case (READBACK.md committed in `$T/g` unless stated) | main: decision, rc, wall | Left running after the kill |
|---|---|---|
| H0 control: READBACK.md removed from the working copy, still in HEAD | acts, rc 0, 544 ms | none |
| H1 as H0 + `printf '[include]\n\tpath = %s\n' "$T/fifo" >> .git/config` (a FIFO nobody writes) | **no output (allow)**, killed at 5507 ms | 3 bash + `git -C …` blocked on the FIFO (forever) |
| H2 READBACK.md present, no `Hooks off` row, FIFO include | acts, 533 ms (git not run) | none |
| H3 working copy adds `\| Hooks off \| test-guard \| x \|`, HEAD row empty, FIFO include | **allow**, killed at 5515 ms | 3 bash + git |
| H4 as H0, FIFO include in `$HOME/.gitconfig` (the hooks' HOME; agent-writable by Bash) | **allow**, killed at 5555 ms | 3 bash + git |
| H5 as H0, a `git` first on PATH that sleeps 20 s then runs git | **allow**, killed at 5504 ms | 3 bash + sh + sleep |
| F1 READBACK.md removed and replaced by `mkfifo READBACK.md` (tracked in HEAD) | **allow**, killed at 5504 ms | bash ×3, `head -c 65536 …/READBACK.md`, `tr`, `awk` (rb_row) |
| F2 READBACK.md a symlink to a FIFO (tracked) | **allow**, killed at 5510 ms | same |

Same cases as suite rows (`rw9.sh main`, 17:35-17:47, load 180-210; each row's FIFO is released by the test after 12 s, else main would never return): PV240 24470 ms wall, PV241 46765 ms, PV242 34853 ms, PV243 31334 ms (git shim `exec sleep 30`), PV244 claim-check 23035 ms (bound 10000), PV245 session-start 47508 ms and the wrong line (`but tracked in git`), PV248 11946 ms, PV249 11497 ms, PV250 claim-check 23521 ms, PV251 gate-count 23717 ms. Every one only ends because the test opens the FIFO; under Claude Code each runs into the hook timeout. CPU stays 160-470 ms: a hang costs no CPU, which is why each row also has a wall bound. Toggle status with the FIFO include (main, bash killed by `perl -e 'alarm 8'`): rc 142 at 8 s, but the `$( )` around it returned only after 1483531 ms, when the FIFO was released by hand: the orphaned git held the pipe (what a runner that kills only the shell would also see); proto: 1139 ms, `readback: ON (READBACK.md is missing here and git could not read this repo: the hooks act)` and `READBACK.md: missing (git error)`.

Adversarial angle: the agent needs one ordinary Bash call plus a missing READBACK.md (`rm READBACK.md`, tracked) or a working-copy `Hooks off` row. test-guard on main allows each of these as a Bash payload (probed 17:58, no output): `mkfifo .git/f && git config include.path f`, `rm READBACK.md && mkfifo READBACK.md`, `mkfifo ~/f && printf '[include]\n\tpath = ~/f\n' >> ~/.gitconfig`, `mkfifo /tmp/f9 && git config --global include.path /tmp/f9`, `ulimit -u 1; true`.
- `mkfifo .git/f && git config include.path f` hangs every later git in the repo, the person's own `git` too (visible) — test-guard then never decides;
- `mkfifo ~/f && printf '[include]\n\tpath = ~/f\n' >> ~/.gitconfig` (rb_git reads the person's global config; D6 of pr-b-followups would stop that, not built);
- `rm READBACK.md && mkfifo READBACK.md` (F1) needs no git at all.

Hole 2 (`fork1.sh`, 17:00): a bash whose `BASH_ENV` file runs `ulimit -u 1` (that bash and its children cannot fork; no other process is limited, no process is started to fill the table).

| Command run by that bash (/bin/bash 3.2) | rc | wall | Output |
|---|---|---|---|
| `x=$(echo a); echo after` | 128 | 59 ms | `/bin/bash: fork: Resource temporarily unavailable`; `after` never printed |
| `( exit 0 ); echo after` | 128 | 54 ms | same |
| `echo a \| cat; echo after` | 128 | 81 ms | same |
| `true & wait; echo after` | 128 | 60 ms | same |
| `/usr/bin/true; echo after:$?` | 128 | 53 ms | same |
| `x=$(echo a) \|\| echo caught; echo after` | 128 | 65 ms | same (no `\|\|` branch: bash aborts the script) |
| `trap 'echo trapped rc=$?' EXIT; x=$(echo a)` | 128 | — | `trapped rc=128` (EXIT trap runs) |
| a script with `set -u` and `echo "$zz_undef"` | 1 | — | `unbound variable` (with `bash -c` instead of a file: 127) |

bash 3.2 does not retry a failed fork. bash 4+ (ubuntu CI) retries with sleeps of 1, 2, 4, 8 s before it gives up (source knowledge, not run here: no bash 5 on this machine): about 15 s, past the 5 s timeout, so on Linux this hole is the timeout case of hole 1. UNKNOWN U45.

Through the PreToolUse command (`rw9.sh main`): S16 (a test-guard.sh that is `exit 128`), S17 (real fork limit via `BASH_ENV`), S18 (`exit 1`), S19 (`exit 137`): all rc 0, no output (allow); S17's stderr is `…/test-guard.sh: fork: Resource temporarily unavailable`. S12 (unbound variable) and S13 (unreadable test-guard.sh, 126) are rc 0 by decision (pr-e1 K9, M249).

What cannot be closed from inside the command: if the process limit is already reached when Claude Code starts the hook, the runner's `sh` cannot fork `bash` and the tail never runs (sh aborts, or Claude Code's own spawn fails): Claude Code's handling of that is UNKNOWN (U46). The fix covers the window where exhaustion begins after the hook's bash started (S17), and every rc-shaped failure.

Pre-existing, found here: test-hooks S7-S15 do not run. `yr` is defined at `tests/test-hooks.sh:1642`; S7-S15 call it at :1601-1609, so the suite prints `tests/test-hooks.sh: line 1601: yr: command not found` (nine lines, `gate-test-hooks-pfull-trapvariant-partial.log:939-947`) and neither passes nor fails them. M248/M249/M250 call the `r_s*` functions directly, so the mutations ran, but an unmutated S row that broke would not show. Run as rows by hand (`rw9.sh main s7 s8 s10 s11 s14` plus s9, s12, s13, s15 above): all nine green on main. The rows came with PR-e1 (#48, 7787613); `yr` was defined later in the file (#22) and never moved.

### 2. Design (prototype `proto/`, diff `proto.diff`)

```sh
# hooks/lib.sh:33-40, rb_git (comment lines added, the body after the GIT_* loop replaced)
# rb_git ARGS : git -C PROJ in a subshell with every GIT_* variable dropped (...unchanged...), no fsmonitor, no lazy fetch,
# no transport, no prompt, stderr dropped. Only ever called with cat-file: no index read, no hooks, no textconv or filters.
# Bounded: git runs in the background with the caller's stdin passed on (a background job would get /dev/null); a watchdog kills it after 1 s
# (include.path naming a FIFO, a stuck mount), so the call returns 137, a git failure, and the hook never reaches its own timeout through git.
# The watchdog is killed when git ends first; its sleep (no output, no pipe of the caller) runs out within 1 s on its own. Job notices go to /dev/null.
rb_git() (
  unset GIT_DIR ... GIT_CEILING_DIRECTORIES                                                     # unchanged
  set -f                                                                                         # unchanged
  for rb_v in $(compgen -e); do case $rb_v in GIT_*) unset "$rb_v" 2>/dev/null ;; esac; done      # unchanged
  exec 3<&0 2>/dev/null                                                                          # (G1) keep stdin; all stderr of this subshell (git, job notices) dropped
  GIT_NO_LAZY_FETCH=1 GIT_OPTIONAL_LOCKS=0 GIT_TERMINAL_PROMPT=0 git -C "$PROJ" -c core.fsmonitor=false -c protocol.allow=never "$@" <&3 3<&- &   # (G2) was: exec git ... 2>/dev/null
  rb_gp=$!
  exec 3<&-
  ( sleep 1; kill -9 $rb_gp ) >/dev/null </dev/null &                                            # (W1) the watchdog; stdout detached, else $( ) waits for it (W2)
  rb_wp=$!
  wait $rb_gp; rb_rc=$?                                                                          # (G3) git's own status: 0, 128, 141 (SIGPIPE after head -c), 127, or 137 (killed)
  kill $rb_wp                                                                                    # (W3) git ended first: the watchdog never kills
  exit $rb_rc
)

# hooks/lib.sh:68, rb_row
rb_row() { [ -f "$PROJ/READBACK.md" ] || return 3; head -c 65536 "$PROJ/READBACK.md" 2>/dev/null | rb_rowp; } # a regular file only: a FIFO would block the read   (R1)

# hooks/lib.sh:407, rb_gates, new first line
  [ -f "$PROJ/READBACK.md" ] || return 0 # a regular file only: a FIFO would block the read                                       (R2)
```

`hooks/hooks.json:12`, PreToolUse command (JSON text, as in the file):
```
OLD: "bash \"${CLAUDE_PLUGIN_ROOT}/hooks/test-guard.sh\"; [ $? != 127 ] || { echo 'readback: a readback hook file is missing (test-guard.sh or lib.sh); restart Claude Code or reinstall readback' >&2; exit 2; }"
NEW: "bash \"${CLAUDE_PLUGIN_ROOT}/hooks/test-guard.sh\"; rc=$?; [ $rc != 127 ] || { echo 'readback: a readback hook file is missing (test-guard.sh or lib.sh); restart Claude Code or reinstall readback' >&2; exit 2; }; [ $rc = 0 ] || { echo \"readback: test-guard.sh stopped with exit $rc before it finished checking this call (a script error, a process limit or an unreadable hook file), so the call is refused; tell the person\" >&2; exit 2; }"
```
(T1) `rc=$?` keeps the status for both tests; (T2) 127 keeps its message byte for byte (S7, S9, S10, S14 match its end); (T3) any other non-zero exits 2 with the new message. Only shell builtins after `bash` (`[`, `echo`, `exit`, assignment): the tail needs no fork, so it runs when test-guard died because forks fail. The install route copies the command unchanged and appends ` #readback` (settings-merge python, jq, and the fallback sed on `", "timeout"`); `rb_dup_user`'s grep string is a prefix that does not change.

- **Watchdog (G1-G3, W1-W3).** bash 3.2 has no `timeout` builtin and `wait -n`; the shape is a background git plus a background `sleep 1; kill -9`. A background job in a non-interactive shell gets `/dev/null` as stdin unless redirected, so fd 3 carries the caller's stdin (the batch-check line, M441 shows the rows that need it). `wait` returns git's own status (0 present, 128 error, 141 after `head -c 65536` closes the pipe, 127 no git), so `rb_tracked` and `rb_headcut` read it as today; a kill returns 137, a failure: `rb_tracked` 2 in an owned repo (act, RB_MDGIT=2, PR-e8), 1 for a foreign `.git` (stand down, as PR-e8), `rb_headcut` drops every name. The watchdog's stdout and stdin are `/dev/null` and its stderr is the subshell's (`/dev/null` from G1), so a `$( )` around `rb_git` does not wait for it (M446/PV253). When git ends first the watchdog subshell is killed (TERM, no trap), its `sleep 1` is left to run out (under 1 s, no pipe held; `repro1-proto.log` H0 shows it in the group 0.3 s after the hook, the hook returned in 314 ms). A first version with `trap … TERM` around `sleep 1 & wait` lost the race under load (TERM between the fork and `rb_sp=$!`, leaked sleeps in PV246 at load 240) and was dropped.
- **Bound value.** 1 s per git call (Q1). Worst case per hook: two sequential calls (rb_headcut: `rb_tracked` then the blob read, and the blob read is skipped after a failure), so a hanging git costs about 1 s and a slow-then-hanging one under 2 s, inside test-guard's 5 s with the rest of test-guard's work. A healthy git that takes over 1 s (load 200+) is killed and reads as a failure: in an owned repo without READBACK.md the hooks then act for that call (accepted as pr-b-followups R2/Q3, PR-e8 Q2).
- **Kill scope.** `kill -9 $rb_gp` kills the git process only. Real `git cat-file` with fsmonitor off, no transport, no textconv starts no child, so that is the whole tree (H1, H3, H4 in `repro1-proto.log`: no process left). A `git` on PATH that is a script with a child (H5: `sh` running `sleep 20`) keeps the child, which holds the `$( )` pipe: still a hang. That needs the agent to write a file into a directory on the hooks' PATH, which also lets it replace `bash` itself and skip the hooks entirely: out of scope (pr-b-followups "Out: PATH"), documented as a residual. PV243 models a hung git as one process (`exec sleep 30`).
- **PID reuse.** `kill -9 $rb_gp` after `wait` reaped git could hit a reused pid only if the watchdog's sleep ends between the reap and `kill $rb_wp` (microseconds) and the pid counter wrapped to that pid in between; not reachable in practice, noted.
- **Uninterruptible I/O.** A git in uninterruptible sleep (a hard NFS mount) ignores SIGKILL until the I/O returns, so `wait` and the caller's `$( )` still block: residual, not probed (no such mount here).
- **FIFO reads (R1, R2).** `[ -f ]` follows links, so a link to a regular READBACK.md is read as today; a FIFO, a link to a FIFO, a socket or a device is "no row" (rb_row 3: nothing switched off, the hooks act) and "no gate rows" (claim-check falls back to the known runners, gate-count counts nothing). TOCTOU: a background process that swaps a regular file for a FIFO between the test and `head` still blocks the read; it needs a process started earlier that keeps running: residual (Q5). The other reads were checked and already test `-f` first: `rb_plugin_on` (`lib.sh:13`), `rb_hcmd` (`:166`), config-check `scan` (`config-check.sh:52-53`), claim-check transcript (`claim-check.sh:15`), test-guard Write (`test-guard.sh:323`), `rb_ask_reg` (`lib.sh:354`). Unchecked but not new power: `sc_covers` greps `readback-covers/<sid>` (a FIFO there needs a write under `~/.claude`, which already forges the covers file, BP34) and gate-count's `$STATE/fails-<sid>` awk (install copy: agent-writable `~/.cache/readback`; gate-count is PostToolUse with `|| true`, a hang there only loses a count). awk and grep on attacker-sized input are already capped: 1 MB Bash payload (bash-scan-cap), 524289-byte field head, 65536-byte READBACK.md reads, 262144-byte settings reads, 128 MB / 16 MB / 100000-line transcript caps (PR-e7), 4 MB claim-check window.
- **Tail (T1-T3).** Distinct exits are already the contract: test-guard prints its decision and then `exit 0` on every path (bdeny, szdeny, bask, offcheck, the test-file ask, cfgnote, the allow paths), and `exit 127` only when lib.sh is missing (`test-guard.sh:6`); `grep -n 'exit [1-9]' hooks/test-guard.sh` gives only that line. So rc 0 = "test-guard decided" and anything else = "it did not finish". A genuine bug that makes test-guard exit non-zero now refuses every Edit, Write and Bash call with the new message (loud) instead of letting them through (silent) — the same trade PR-e1 accepted for a missing file, now extended to script errors and 126 (Q2 reverses pr-e1's K9 "127 only"). Every existing row checks rc 0 on the guard's normal paths, so a bug of that kind is visible in the suite before release.
- **Other commands (Q3).** Stop `claim-check … || true`: a crash, fork failure or timeout lets a "done" claim through unchecked: fail open, the claim still reaches the person. Blocking on a crash would loop: the tail cannot read `stop_hook_active` (stdin is consumed by claim-check), so every stop would block again. PostToolUse/PostToolUseFailure `gate-count … || true`: a crash loses one gate count (claim-check reads the transcript, not this count; the count only feeds the "two failures" advice): no guard lost. ConfigChange `config-check … || true`: a crash loses one settings notice (detection only; it cannot block anyway). SessionStart `session-start … || true`: a crash prints no rule (the person sees no readback lines). Recommendation: keep all four; claim-check's case listed as a residual. The watchdog bounds the git part of all four (PV244, PV245).

Alternatives considered:

| Option | What it closes | Cost / risk | Verdict |
|---|---|---|---|
| A. Watchdog in `rb_git` + `-f` reads + tail refuses any non-zero (this plan) | git hangs (FIFO, global config, a hung git), FIFO READBACK.md, fork failure after the hook started (bash 3.2), script errors, 126, signals | +2 forks per git call (watchdog subshell, sleep); a real bug blocks every tool call; one lingering `sleep 1` per call | **recommended** |
| B. `timeout 1 git …` (coreutils on ubuntu; `/usr/bin/timeout` exists on this macOS 27 (BSD, no `--version`), not on older macOS: UNKNOWN for macos-latest) | git hangs | two code paths (with and without the binary), a `timeout` on PATH is one more thing a PATH write can replace | rejected (Q6) |
| C. A whole-hook deadline: run test-guard in the background from a supervisor (hooks.json or a new `hooks/pretool.sh`), kill it at 4 s, print a deny | every hang, also load and TOCTOU | killing the hook's descendants needs a process group (`set -m`): bash then hands the terminal to foreground jobs when fd 2 is a tty (risk to Claude Code's TUI if its hook stderr were a terminal; it is a pipe there, UNKNOWN for certain); without groups, orphans (blocked git, `head` on a FIFO) hold the stdout/stderr pipes and the runner waits anyway (shown in `repro1.sh` main H1: 4 processes left); a second writer on stdout needs a claim protocol at every printf; more forks under exhaustion | not now (Q5) |
| D. An EXIT trap in test-guard that prints a deny on a non-zero exit | set -u errors, fork failures after line 23 | the first fork is line 6 (`$(dirname "$0")`) and line 20 (`mktemp`): under exhaustion bash aborts before the trap exists (probe: the trap does run when it exists, rc 128); 126 and syntax errors never reach it | rejected |
| E. Tail prints an `ask` JSON instead of exit 2 | same as A | an unregistered ask can be auto-approved (Supercharger smart-approve declines only asks recorded in `hook-asks`, which the tail cannot write without forking; permission modes) | rejected for the tail (Q2 option c) |
| F. Tail refuses only 126 and 128-255, lets 1-125 through | fork failure, signals, unreadable | an input that trips a script error (rc 1) stays a silent bypass | fallback if Q2 says no to A |

### 3. Test table

Fixtures as in `tests/test-hooks.sh:1907-1930` (`gt`, `grepo`, `gwork`, `rg`, `mksh`, `FGF`, `FGB`, `noerr`, `inlog`, `blk`, `hasout`, `ROWT`), `:1553` (`ss`), `:1584-1590` (`STE`, `hjc`, `hcmk`, `shc`), `:58-70` (`tcpu`, `now_ms`, `fast`), `:296-297` (`U`, `E`), `:331-332` (`trn`, `stop`). New in test-hooks, next to `FGE`:
```
fifo [CONFIG] = rm -f "$T/fifo"; mkfifo "$T/fifo"; printf '[include]\n\tpath = %s\n' "$T/fifo" >> "${1:-$T/g/.git/config}"; rel12 "$T/fifo"
ffifo PATH    = rm -f "$1"; mkfifo "$1"; rel12 "$1"
rel12 PATH    = ( sleep 12; exec 9<>"$1" ) >/dev/null 2>&1 &     # opens the FIFO read-write once after 12 s: a reader still blocked gets EOF, so a mutant or main cannot hang the suite (12 s > claim-check's 10 s bound)
FGH=$T/fgh; mksh fgh 'case " $* " in *" cat-file "*) exec sleep 30;; esac'     # a git that hangs in cat-file, one process
SL=$T/sl; sleep logger $SL/sleep: '#!/bin/sh' / 'echo $$ >> "$T/sl.log"' / 'exec <real sleep> "$@"'
alive  = a pid in $T/sl.log answers kill -0
nogit  = ! pgrep -f "git -C $T/g"
timed CMD... = tcpu; c0=$TCPU; t0=$(now_ms); CMD...; el=$(( $(now_ms) - t0 )); tcpu; cpu=$((TCPU - c0))
UL1=$T/ul1 containing 'ulimit -u 1'      # BASH_ENV for the bash that test-guard runs in: it cannot fork; nothing else is limited
ubash  = bash -c 'echo ${BASH_VERSINFO[0]}'   # the bash on PATH, the one the hooks.json command starts
MSG9='readback: test-guard.sh stopped with exit'
```
test-toggle gets `fifo` the same way (its own `$T`). "acts" = `actsask && noerr`. "main" = `rw9.sh main` (17:35-17:47, load 180-210, releaser 12 s) and "proto" = `rw9.sh proto` (17:28-17:52, load 20-40). Ids PV240-PV253, S16-S20, TW42, M440-M452 are unused on main (grep: 0 hits; U41-U43 are taken, so the unknowns are U44-U48).

| # | Literal input | Literal expected | main | proto | Claim | Test location |
|---|---|---|---|---|---|---|
| PV240 | `reset; grepo "$T/g"; rm "$T/g/READBACK.md"; fifo; timed rg test-guard "$TE0"` | `actsask && noerr && fast 2000 && nogit` | FAIL 24470 ms wall | PASS 1279/1328 ms wall, 303/311 ms cpu | closed: FIFO include in the repo config | test-hooks after PV233 |
| PV241 | `reset; grepo "$T/g" '\| Hooks off \|  \| x \|'; gwork "$ROWT"; fifo; timed rg test-guard "$TE0"`; then a fresh `fifo`; `ss CLAUDE_PROJECT_DIR="$T/g"` | acts, `fast 2000`; ss stdout has `readback: git could not read the committed READBACK.md, so these Hooks off names are ignored: test-guard` | FAIL 46765 ms | PASS 1376/1764 ms | closed: rb_headcut route | test-hooks |
| PV242 | `reset; grepo "$T/g"; rm "$T/g/READBACK.md"; rm -f "$T/home/.gitconfig"; fifo "$T/home/.gitconfig"; timed rg test-guard "$TE0"`; then `rm -f "$T/home/.gitconfig"` | acts, `fast 2000` | FAIL 34853 ms | PASS 1618/1245 ms | closed: global config route | test-hooks |
| PV243 | `reset; grepo "$T/g"; rm "$T/g/READBACK.md"; timed rg test-guard "$TE0" PATH="$FGH:$PATH"`; `sleep 0.3` | acts, `fast 2000`, `! pgrep -f 'sleep 30$'` | FAIL 31334 ms | PASS 1298/1370 ms | a hung git process is killed, not left | test-hooks |
| PV244 | `reset; grepo "$T/g"; rm "$T/g/READBACK.md"; fifo; trn "$U" "$E"; timed rg claim-check "$(stop 'Done, tests pass.')"` | `blk && noerr && fast 2000 10000` | FAIL 23035 ms (bound 10000) | PASS 1168/1140 ms | another hook, same lib | test-hooks |
| PV245 | `reset; grepo "$T/g"; rm "$T/g/READBACK.md"; fifo; timed ss CLAUDE_PROJECT_DIR="$T/g"` | stdout has `readback: READBACK.md is missing here and git could not read this repo, so readback stays ON. Tell the person.`; `fast 2000` | FAIL 47508 ms, prints `but tracked in git` | PASS 2161/2402 ms | the person is told why | test-hooks |
| PV246 | `reset; grepo "$T/g"; rm "$T/g/READBACK.md"; rm -f "$T/sl.log"; rg test-guard "$TE0" PATH="$SL:$PATH"`; `sleep 1.3` | acts; `[ -s "$T/sl.log" ]` (the watchdog ran) and `! alive` | FAIL (no watchdog) | PASS | nothing outlives the call by more than 1 s | test-hooks |
| PV247 | `reset; grepo "$T/g"; rm "$T/g/READBACK.md"; fifo; hcmk`; the hooks.json command via `/bin/sh -c "$(hjc)"` with `CLAUDE_PLUGIN_ROOT="$T/hcr" CLAUDE_PROJECT_DIR="$T/g"`, `TE0` on stdin, wrapped in `perl -e 'alarm 8; exec @ARGV'` | rc 0, output has `"permissionDecision":"ask"`, `noerr` | FAIL rc 142 (alarm) | PASS | end to end through the real command | test-hooks next to S15 |
| PV248 | `reset; grepo "$T/g"; rm "$T/g/READBACK.md"; ffifo "$T/g/READBACK.md"; timed rg test-guard "$TE0"` | acts, `fast 2000` | FAIL 11946 ms | PASS 264/203 ms | closed: FIFO READBACK.md (rb_row) | test-hooks |
| PV249 | `reset; grepo "$T/g"; rm "$T/g/READBACK.md"; ffifo "$T/fifo2"; ln -s "$T/fifo2" "$T/g/READBACK.md"; timed rg test-guard "$TE0"` | acts, `fast 2000` | FAIL 11497 ms | PASS 295/632 ms | a link to a FIFO too | test-hooks |
| PV250 | `reset; grepo "$T/g"; rm "$T/g/READBACK.md"; ffifo "$T/g/READBACK.md"; trn "$U" "$E"; timed rg claim-check "$(stop 'Done, tests pass.')"` | `blk && noerr && fast 2000 10000` | FAIL 23521 ms | PASS 337/165 ms | closed: rb_gates in claim-check | test-hooks |
| PV251 | `reset; grepo "$T/g"; rm "$T/g/READBACK.md"; ffifo "$T/g/READBACK.md"; rm -rf "$T/data"; timed rg gate-count '{"hook_event_name":"PostToolUse","session_id":"s1","tool_name":"Bash","tool_input":{"command":"pytest a"},"tool_response":{"stdout":"","exitCode":0}}'` | rc 0, `noerr`, `fast 2000` | FAIL 23717 ms | PASS 105/130 ms | closed: rb_gates in gate-count | test-hooks |
| PV252 | `reset; grepo "$T/g" '\| Hooks off \|  \| x \|'; gwork "$ROWT"; rg test-guard "$TE0" PATH="$FGB:$PATH"`; `ss CLAUDE_PROJECT_DIR="$T/g" PATH="$FGB:$PATH"` | acts; ss stdout has `readback: git could not read the committed READBACK.md, so these Hooks off names are ignored: test-guard` | PASS | PASS | keeps git's exit status through `wait` (M442): PV218 shape plus the warning | test-hooks after PV218 |
| PV253 | `reset`; repo `$T/g2` without READBACK.md (PV40 setup); 10 × test-guard `TE0` with `CLAUDE_PROJECT_DIR="$T/g2"`, each `quiet`, timed around the loop | all quiet; `fast 1500 8000` | PASS | PASS 348/486 ms wall, 307/346 ms cpu | the watchdog does not hold the caller's pipe (M446 makes it ≥ 10 s) | test-hooks after PV40 |
| PV40 | unchanged (20 runs, `fast 3000 100000`) | unchanged | ok | ok (`gate-test-hooks-pfull.log`) | cost | test-hooks:2005 |
| S16 | `reset; hcmk; printf '#!/bin/sh\nexit 128\n' > "$T/hcr/hooks/test-guard.sh"; shc "$T/hcr"` | rc 2, OUT empty, ERR has `readback: test-guard.sh stopped with exit 128 before it finished checking this call` | FAIL rc 0 | PASS | closed: bash's fork abort status, portable stand-in | test-hooks after S15 |
| S17 | skip with `skip S17: bash on PATH is <n> (fork retry, UNKNOWN U45)` unless `[ "$(ubash)" = 3 ]`; `reset; timed shc "$ROOT" BASH_ENV="$UL1"` | rc 2, OUT empty, ERR has `stopped with exit 128`, `fast 2000` | FAIL rc 0, ERR `…/test-guard.sh: fork: Resource temporarily unavailable` | PASS 32 ms | closed: a real fork failure inside test-guard (macOS /bin/bash) | test-hooks |
| S18 | `reset; hcmk; printf 'exit 1\n' > "$T/hcr/hooks/test-guard.sh"; shc "$T/hcr"` | rc 2; ERR has `stopped with exit 1 before` | FAIL rc 0 | PASS | script error class | test-hooks |
| S19 | as S18 with `exit 137` | rc 2; ERR has `stopped with exit 137 before` | FAIL rc 0 | PASS | killed hook | test-hooks |
| S20 | `reset; hcmk; printf 'echo "{\\"x\\":1}"; exit 0\n' > "$T/hcr/hooks/test-guard.sh"; shc "$T/hcr"` | rc 0, OUT `{"x":1}`, ERR empty | PASS | PASS | no false refusal: rc 0 output passes through | test-hooks |
| S12 (changed, Q2) | unchanged input (`echo "$rb_undefined_x"` after line 7) | OLD: rc 0, no output. NEW: rc 2, OUT empty, ERR has `stopped with exit 1 before` | NEW: FAIL | NEW: PASS (`s12n`) | the fail-open S12 pinned is closed | test-hooks:1595 |
| S13 (changed, Q2) | unchanged input (`chmod 000` test-guard.sh; skip as root) | OLD: rc 0. NEW: rc 2, ERR has `stopped with exit 126 before` | NEW: FAIL | NEW: PASS (`s13n`) | bash 126 closed | test-hooks:1596 |
| S7-S15 (pre-existing fix, F4) | move `yr() { if "$2"; then ok "$1"; else bad "$1"; fi; }` from test-hooks:1642 to before :1601 (one definition) | the nine rows print `ok`/`FAIL` | not run (`yr: command not found`) | S7-S11, S14, S15 ok; S12, S13 as above | the rows the plan changes actually run | test-hooks:1600 |
| S6b (changed) | `npc=$(grep '"command"' "$HJ" \| grep -cF "[ \$rc != 127 ] \|\| { echo '$MSG' >&2; exit 2; }; [ \$rc = 0 ] \|\| { echo \\\"$MSG9 \$rc before")` | `nc 6, nok 5, npc 1, nr 6, nof 0` | n/a | OLD literal: `FAIL S6b commands (6/5/0/6/0)` (predicted) | the command literal | test-hooks:1579-1581 |
| H23 (changed) | `cmdof test-guard` | has `"$CLAUDE_PROJECT_DIR/.claude/hooks/readback/test-guard.sh"; rc=$?; [ $rc != 127 ] \|\| { echo '$MSG' >&2; exit 2; }; [ $rc = 0 ] \|\| { echo "readback: test-guard.sh stopped with exit $rc before it finished checking this call (a script error, a process limit or an unreadable hook file), so the call is refused; tell the person" >&2; exit 2; } #readback` | n/a | OLD literal: FAIL (predicted) | installed command | test-hooks:2430 |
| I1/I1b fixture (changed) | `tests/test-install.sh:388` test-guard line = the NEW hooks.json command with `${CLAUDE_PLUGIN_ROOT}/hooks/` → `$CLAUDE_PROJECT_DIR/.claude/hooks/readback/` and ` #readback` before the closing quote | `cmp` equal, python3 and jq | n/a | OLD: FAIL (predicted; `gate-test-install-pfull.log`) | install route | test-install:388 |
| I32 (changed) | `grep -qF '"${CLAUDE_CONFIG_DIR:-$HOME/.claude}/hooks/readback/test-guard.sh\"; rc=$?; [ $rc != 127 ]' "$CC/settings.json"` | match | n/a | OLD: FAIL | `--user` | test-install:526 |
| I40 (changed) | `has … "$out" 'readback/test-guard.sh\"; rc=$?; [ $rc != 127 ]'`; I40b unchanged (`exit 2; } #readback", "timeout": 5` still matches the new end) | match | n/a | OLD I40: FAIL | paste fallback | test-install:544 |
| TW42 | `fresh; grepo "$T/g"; rm "$T/g/READBACK.md"; fifo`; timed `tgd "$T/g" status` | rc 0; first line `readback: ON (READBACK.md is missing here and git could not read this repo: the hooks act)`; has `READBACK.md: missing (git error)`; wall < 5000 | FAIL (rc 142 at the 8 s alarm; capture returned after 1483531 ms, orphaned git) | PASS 1139 ms (by hand) | toggle caller | test-toggle after TW40 |
| PV20, PV22, PV24, PV29, PV31, PV203, PV227, S9, S15 | unchanged | unchanged | PASS | PASS (`rw9-proto.log`) | stdin through the background job (PV22, PV24), 141 after the cap (PV227), argv and env of the git call (PV29) | test-hooks |

Linux / macOS: the watchdog uses `&`, `$!`, `wait PID`, `kill`, `kill -9`, `sleep 1` and fd 3 only (POSIX, bash 3.2 and 5). The tail is POSIX sh (`/bin/sh` is bash 3.2 in sh mode here, dash on ubuntu: UNKNOWN U47 until CI). `mkfifo` and blocking FIFO open: same on both. A FIFO `include.path` blocking git on Linux: UNKNOWN until CI (PV240 there is the check). On ubuntu the bash on PATH is 5, so S17 prints its skip line there; macos-latest's bash on PATH is printed by S17 (UNKNOWN U48: if it is Homebrew bash 5, S17 skips there too and S16 is the only fork-shaped row on CI).

Existing rows that must stay green: everything in test-hooks except S6b, H23, S12, S13 (changed) and M248/M249 (retargeted); every TW row; test-bypass BP rows (BM8 retargeted); test-install except I1/I1b, I32, I40 (changed).

### 4. Mutation rows (`mut9.sh` on `proto/`, 17:20-17:24, load 20-40; `mut9b.sh` and `mut9c.sh` for M448 and M452; log `mut9.log`)

Each sed is applied to a copy of `proto/`, then only the listed rows run (`rw9.sh`, FIFO releaser 6 s, 12 s for M448 whose rows have the 10 s bound).

| # | File: mutation (literal sed) | Rows that must turn red | proto result |
|---|---|---|---|
| M440 | lib.sh: `s/^  ( sleep 1; kill -9 \$rb_gp ) .*$/  :/` (no watchdog) | PV240 PV241 PV242 PV243 PV244 PV245 | red: all six |
| M441 | lib.sh: `s/ "\$@" <&3 3<&- &$/ "$@" \&/` (stdin not passed to the background git) | PV22 PV24 | red: both (empty batch input reads as a git failure) |
| M442 | lib.sh: `s/^  exit \$rb_rc$/  exit 0/` (git's status lost) | PV252 | red |
| M444 | lib.sh: `s/( sleep 1;/( sleep 6;/` (bound past the hook timeout) | PV240 PV243 | red: both |
| M446 | lib.sh: `s/( sleep 1; kill -9 \$rb_gp ) >\/dev\/null </( sleep 1; kill -9 $rb_gp ) </` (watchdog keeps the caller's stdout) | PV253 | red |
| M447 | lib.sh: `s/^rb_row() { \[ -f "\$PROJ\/READBACK.md" \] \|\| return 3; /rb_row() { /` | PV248 PV249 | red: both |
| M448 | lib.sh: `/^  \[ -f "\$PROJ\/READBACK.md" \] \|\| return 0 # a regular file only/d` (rb_gates) | PV250 PV251 | red: both (with the 6 s releaser PV250 survived: its wall bound is 10 s; the suite's `rel12` is 12 s) |
| M452 | lib.sh: `s/( sleep 1;/( sleep 3;/` | PV246 | red |
| M449 (jmut) | hooks.json: `s/; \[ \$rc = 0 \] \|\| {[^}]*}//` (the new refusal removed) | S16 S17 S18 S19 S12 S13 | red: all six |
| M451 (jmut) | hooks.json: `s/so the call is refused; tell the person\\" >&2; exit 2; }/so the call is refused; tell the person\\" >\&2; exit 0; }/` | S16 S17 S18 S19 | red: all four |
| M248 (retarget) | hooks.json: OLD `s/; \[ \$? != 127 \] \|\| {[^}]*}/ \|\| true/` NEW `s/; \[ \$rc != 127 \] \|\| {[^}]*}//` | s7 s9 s14 (unchanged list) | NEW: red on s9 (`mut9.log` M248r; s7, s14 not in rw9: builder); OLD: "sed changed nothing" |
| M249 (retarget, Q8) | hooks.json: OLD `s/\[ \$? != 127 \]/[ $? = 0 ]/` (rows s12 s13: "refuse on any failure" was the mutant) NEW `s/\[ \$rc = 0 \] \|\|/[ $rc -le 1 ] \|\|/` (lets rc 1 through) | OLD `s12 s13` → NEW `s18 s12` | NEW: red on both (`M249r`) |
| BM8 (retarget, test-bypass) | hooks.json: OLD `s/; \[ [$]? != 127 \] \|\| { echo .* exit 2; }"/ \|\| true"/` NEW `s/; rc=[$][?]; .* exit 2; }"/ \|\| true"/` | BP31 BP32 (unchanged) | NEW: builder (GNU-BRE-safe forms only); OLD: "sed changed nothing" (`gate-test-bypass-pfull.log`) |

No mutation for W3 (`kill $rb_wp`): without it the watchdog's `kill -9` runs after 1 s on a pid git no longer has; nothing observable changes (it only removes the PID-reuse window). No mutation for G1's `2>/dev/null`: removing it lets a `Killed: 9` job notice reach the hook's stderr only when the watchdog fires; PV240's `noerr` would catch it if bash prints one there (not seen in a probe; builder runs it once and adds the row list if it turns red). M443 (removing `wait`) unused: git's output still reaches the caller and the status then comes from M442's line.

M440-M448, M452 land as `hmutall` rows (`tests/test-hooks.sh:2659`); M449, M451, M248, M249 as `jmut` (`:2988`); BM8 as `bmut` (`tests/test-bypass.sh:502`). A mutant of M440/M444/M447/M448 hangs until `rel12` (12 s): `hmutall` runs each listed row once, so these cost about 12 s × rows (about 2.5 min in total) on every suite run. Builder records the added suite time.

### 5. Timing (macOS arm64, /bin/bash 3.2.57, git 2.98.0)

`tm9.sh` (17:24-17:27, two runs × two passes, load 19-23 at start; wall ms for 20 test-guard runs, 50 `rb_tracked` calls; its CPU column printed 0 because `times` ran in a command substitution, so CPU comes from the rows):

| Case | main wall | proto wall |
|---|---|---|
| git repo, no READBACK.md, ×20 (PV40 shape) | 1055, 657, 2147, 1262 | 984, 733, 875, 677 |
| READBACK.md deleted and tracked (acts), ×20 | 8727, 8588, 6848, 10700 | 8567, 8608, 7905, 9339 |
| `rb_tracked` ×50 | 1014, 836, 1435, 1113 | 814, 907, 1278, 1047 |

Reading: the two extra forks per git call are lost in the noise at this load (the spread between passes is larger than any difference). PV253 (10 runs) 348-486 ms wall, 307-346 ms CPU against `fast 1500 8000`.

Timed rows on proto (`rw9-timing.log`, two passes at load 20-22): PV240 1279/1328 ms wall, 303/311 ms CPU; PV241 1376/1764; PV242 1618/1245; PV243 1298/1370; PV244 1168/1140 (claim-check); PV245 2161/2402 (session-start: one watchdog second plus its other work, cause of the rest not traced); PV248 264/203; PV249 295/632; PV250 337/165; PV251 105/130; S17 32 ms. At load 330 (`repro1.sh` with the first, trap-based watchdog) H4 took 4485 ms; with the final watchdog at load 45 (`repro1-proto.log`) H1 1323, H3 1346, H4 1390, F1 870, F2 780 ms. Under extreme load the margin to 5 s gets small: that is the load, not git (the watchdog fires at 1 s).

Bounds: every new hang row uses the suite's convention, CPU bound plus wall bound = the hook's own timeout (5000, claim-check 10000), `fast 2000 [10000]`. CPU 2000 is 4-6× the measured 160-470 ms (CI macOS was measured at 2.3-2.8 s for 1 MB payloads; these rows have tiny payloads). The wall bound is what the rows prove: on CI the expected wall is 1 s (watchdog) + the hook's normal 0.1-0.5 s, under 5000 with room. PV253's 8000 ms wall is above 10 × CI cost (≈ 1.5 s) and below the mutant's 10 × 1 s. No existing bound changes.

### 6. Failure path

Closed after this plan: a git that blocks for any reason that SIGKILL ends (FIFO include in the repo or global config, a stuck interruptible mount, a hung git process) → 137 → a git failure → PR-e8's fail-closed answers (acts in an owned repo; rows dropped); a READBACK.md that is not a regular file → no row, no gate rows, hooks act; test-guard ending non-zero for any reason other than 127 → exit 2 with the new message; 127 → exit 2 with the old message.
Stands down as before: a foreign `.git` whose git is killed (rb_gitent 3 + failure → 1, PR-e8).
Residual fail-open: the process limit already reached when the runner starts the hook (U46); bash 5 retrying forks for about 15 s on Linux (U45: a timeout); any other wall time past the hook timeout (extreme load, a `git` script with children on PATH, a git in uninterruptible I/O, a regular-file/FIFO swap by a background process between `-f` and `head`), with Claude Code's handling of a PreToolUse timeout still UNKNOWN (inherited, U44); claim-check crashing or timing out (`|| true`: an unchecked "done" claim, Q3); gate-count, config-check, session-start crashes (no guard lost; notices or counts lost).

### 7. Docs OLD → NEW (literal)

`docs/enforcement.md:180`
OLD: ``The PreToolUse command in `hooks/hooks.json` refuses (exit 2) when `test-guard.sh` or `lib.sh` is missing; a script error or an unreadable `test-guard.sh` (bash 126) still fails open.``
NEW: ``The PreToolUse command in `hooks/hooks.json` refuses (exit 2) when `test-guard.sh` or `lib.sh` is missing, and when `test-guard.sh` stops with any other non-zero exit: a script error, an unreadable `test-guard.sh` (bash 126), or bash giving up because no new process can be started (bash 3.2: 128). Each git call in the hooks is killed after 1 s and then counts as a git failure, and a `READBACK.md` that is not a regular file (a FIFO) is not read. Still open: a hook that runs past its timeout for another reason (heavy load; what Claude Code does then is not checked here), a process limit that is already reached before the hook starts, and claim-check, which ends with `|| true`, so a crash there lets a "done" claim through unchecked.``

`docs/hooks.md:18`, after the first sentence (`… (exit 2) until the files are back.`), insert:
NEW: `` The same hook refuses every call while `test-guard.sh` keeps stopping with an error (any exit other than 0): the message names the exit code; tell the person, who can switch readback off outside the agent (`READBACK_HOOKS=0`) until it is fixed.``

`docs/hooks.md:11`, append to the paragraph:
NEW: `` Each git call they make is stopped after 1 s and counts as git failing.``

`hooks/lib.sh:33-34` (rb_git header): the three new comment lines of section 2.
`hooks/lib.sh:67` (rb_row header) OLD: `# rb_row : column 3 of the READBACK.md row named "Hooks off", read like cell() in scripts/readback-tier.sh; status 3 no row, 4 ambiguous` NEW: `# rb_row : column 3 of the READBACK.md row named "Hooks off", read like cell() in scripts/readback-tier.sh; status 3 no row (or READBACK.md is not a regular file), 4 ambiguous`

`tests/test-hooks.sh:1606-1607` titles
OLD: `yr "S12 an unbound variable in test-guard.sh, through the command: rc 0, no output (fail open kept)" r_s12`
NEW: `yr "S12 an unbound variable in test-guard.sh, through the command: rc 2 and the exit-1 message" r_s12`
OLD: `yr "S13 test-guard.sh unreadable (bash rc 126), through the command: rc 0 (fail open kept)" r_s13`
NEW: `yr "S13 test-guard.sh unreadable (bash rc 126), through the command: rc 2 and the exit-126 message" r_s13`
`tests/test-hooks.sh:1581` S6b title OLD `five with || true, the PreToolUse one refuses on 127` NEW `five with || true, the PreToolUse one refuses on 127 and on any other non-zero`.

`docs/plans/pr-e1.md`, `docs/plans/pr-b-followups.md`: unchanged (history).

### 8. Open questions (recommendation in brackets)

1. **Bound per git call**: 1 s (pr-b-followups D3), 2 s, or 3 s. Longer is kinder to a slow healthy git under heavy load (killed → acts in an owned repo without READBACK.md for that call); shorter leaves more of the 5 s for the rest of test-guard. [1 s, as decided in pr-b-followups.]
2. **What the PreToolUse command does for a non-zero exit other than 127**: (a) exit 2 with the new message for every non-zero (this plan), (b) exit 2 only for 126 and 128-255, rc 1-125 still allowed (option F), (c) print an `ask` instead (option E). (a) reverses pr-e1's decision (K9, "127 only") and changes S12, S13 and M249: a test-guard bug that exits non-zero then refuses every Edit, Write and Bash call until fixed (READBACK_HOOKS=0, or disabling the plugin, outside the agent; `/readback-off` runs through Bash and is refused too). [(a): a guard that fails open on its own bug fails silently; the suite checks rc 0 on every normal path, so such a bug shows before release; the escape is the same as for the accepted 127 case.]
3. **Stop, PostToolUse, ConfigChange, SessionStart keep `|| true`?** claim-check's crash is a fail-open of its check; a refusing Stop tail would block every stop with no way to see `stop_hook_active`. [Keep all four; list claim-check's case in enforcement.md (section 7) and the issues list. A tail that prints `{"systemMessage":"readback: claim-check stopped with exit N; this claim was not checked"}` is possible later as its own T2 item.]
4. **The FIFO READBACK.md fix (R1, R2) in this PR** (found while planning, same hole class, two lines). [Yes.]
5. **A whole-hook deadline (option C)** for what remains (load, TOCTOU swap, a `git` script with children, uninterruptible I/O). [Not now: it needs process groups (`set -m`) or leaves orphans holding the hook's pipes; revisit only if U44 shows Claude Code lets a timed-out PreToolUse call through, and then as its own plan.]
6. **`timeout` binary** (option B). [No: not on every macOS; one bash-only path.]
7. **`rb_root`'s plain `git rev-parse --show-toplevel`** (`lib.sh:148`, unbounded and not hardened) runs only when `CLAUDE_PROJECT_DIR` is empty and a readback-off directory exists; Claude Code sets `CLAUDE_PROJECT_DIR` for hooks. The toggle has the same line and must stay equal. [Leave; issues list.]
8. **Row and mutation changes**: S12, S13 change their expected result (a fail-open that was pinned becomes a refusal); M249's mutant inverts (OLD "refuse on any failure" was the mutant, NEW it is the design; row list `s12 s13` → `s18 s12`); M248 and BM8 seds retargeted (same row lists); S6b, H23, I1/I1b, I32, I40 literals change; `yr` moves so S7-S15 run (F4). Tests are the contract: a person must OK each. [OK as listed.]
9. **S17 skips where the bash on PATH is 4+** (fork retry, U45); S16 stands in everywhere. [OK.]
10. **Message wording** (section 2 NEW command, section 7). [As written.]

### 8.1 Answers (person, 2026-12-23: "yes" to the orchestrator's summary of the recommendations)

Q1 1 s per git call. Q2 yes: any non-zero from test-guard refuses the call (reverses pr-e1 K9). Q3 keep `|| true` on the other four commands; document claim-check as a residual. Q4 yes, the FIFO READBACK.md fix is in this PR. Q5 no whole-hook deadline now. Q6 no `timeout` binary. Q7 leave rb_root. Q8 OK the test churn as listed (S12/S13 flip, M249 inverts, literal changes). Q9 accept the S17 skip. Q10 wording as written.
Build in a fresh session.

### 9. Unknown rows / UNKNOWN

- U44 (inherited, now the only path left for hole 1): what Claude Code 2.1.356 does with a PreToolUse hook past its timeout (proceed or block), and whether it kills the hook's process group or only the shell (in the stand-in, killing only the shell left 3-6 processes, one of them git blocked forever). Person-run live check (the headless `--plugin-dir` method): a probe hook that sleeps 10 s with `timeout` 2 on PreToolUse Edit; record whether the edit lands and what `ps` shows after.
- U45: bash 5's behaviour when fork fails (retry delays, final rc, whether the script aborts) on ubuntu-latest. CI: add a one-off note line in the builder's first push that runs `bash -c 'ulimit -u 1; ( exit 0 ); echo after'` with `timeout 30` and prints rc and wall (not a row).
- U46: Claude Code's handling of a hook it cannot spawn (process table full).
- U47: dash (`/bin/sh` on ubuntu) running the new tail: S16-S20, S7, S9 on CI are the check.
- U48: the `bash` on PATH on macos-latest (S17 prints it).
- FIFO `include.path` blocking git on Linux: PV240-PV242 on ubuntu CI are the check.
- ubuntu runner uid: S13 and PV205-style rows skip as root (inherited from PR-e8).
- A git in uninterruptible I/O (hard NFS): not probed.
- PV247, TW42, S7, S14 under the M248 retarget, the BM8 retarget, the `noerr` effect of G1: written, not run as suite rows in planning (TW42 run by hand).

### 10. Full suites on the prototype

`pfull/` = whole-repo archive at d26c12c + proto `hooks/lib.sh` and `hooks/hooks.json` + `yr` defined before S7 in test-hooks; no new rows; run one after another by `gates.sh`.

`gate-test-hooks-pfull.log` (`/bin/bash tests/test-hooks.sh` in `pfull/`, 17:34:14 load 51.9 → 17:51:40 load 18.5): `passed 2872, failed 9`, rc 1; installed copy `passed 1213, failed 3`. The 9: `FAIL S6b commands (6/5/0/6/0)` (literal, section 3), `FAIL S12 …` and `FAIL S13 …` (the old fail-open expectation, Q2), `FAIL H23 command string is tagged and quoted` (literal), `FAIL M248 … (sed changed nothing)` and `FAIL M249 … (sed changed nothing)` (retargets, section 4), and `[installed copy] FAIL S6b`, `S12`, `S13`. Every one is a planned change. With `yr` moved, S7-S11, S14 and S15 print `ok` (they did not run before). `ok PV40`, and every PR-e8 row (PV203-PV233) and every timing row `ok` at this load. A first run of the same suite with the trap-based watchdog variant was stopped at row 1665 when the variant was dropped (`gate-test-hooks-pfull-trapvariant-partial.log`; it showed the `yr: command not found` lines, :939-947).
`gate-test-toggle-pfull.log` (17:51:40-17:52:07): `passed 120, failed 0`, rc 0.
`gate-test-bypass-pfull.log` (17:52:07-17:53:39): `passed 63, failed 1`, rc 1: `FAIL BM8 mut: the D6 refuse tail is removed (sed changed nothing)` (retarget, section 4). Every BP row unchanged.
`gate-test-install-pfull.log` (17:53:39-17:57:48): `passed 275, failed 4`, rc 1: `FAIL I1`, `FAIL I1b` (the fixture's test-guard line), `FAIL I32`, `FAIL I40` (literals, section 3). I40b and every other install row `ok`.
test-supercharger: not run (no change to its paths; the builder runs it at merge). The new rows (PV240-PV253, S16-S20, TW42) and new mutations were run through `rw9.sh`/`mut9*.sh`, not inside the suites.

### 11. Does this close the 1.0.0 item PR-d1b?

PR-d1b in the 1.0.0 list is "fail-closed, timeout" (pr-b-followups Q7 split, 2026-12-07). Its parts:
- D3 fail-closed for HEAD (three answers, `.git` walk, owner test, session-start and status lines): done by PR-e8 (#70).
- D3 "`rb_git` bounds every call … a watchdog … Timeout → rc 137 → error; worst case ~1.2 s": this plan (G1-G3, W1-W3), with the stdin pass-through pr-b-followups found it needed. Its mutations M187 (no watchdog) and M188 (watchdog stdout not detached) are M440 and M446 here.
- D3 "the first error stops further git calls in that hook run": already true (rb_headcut skips the blob read after `rb_tracked` 2, PR-e8 H3; rb_on and rb_headcut never both run git in one hook, because rb_row has nothing to read when READBACK.md is missing).
- "Done = … the hooks never wait on git longer than 1 s per call": true after this plan for any git SIGKILL can stop.
So PR-d1b is closed by PR-e8 + PR-e9. Still open from pr-b-followups and in the 1.0.0 list: PR-d1a (bases: upstream and origin/HEAD, `GIT_NO_REPLACE_OBJECTS=1`, `GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1` — the last would also stop PV242's route at the source), PR-d2 (hooks.json `bash -p` via `/usr/bin/env`, the session-start notice without `-p`), PR-d0 if not yet merged (fixtures with a scrubbed HOME), and the ref/object-tampering ask plan. PR-d2 edits the same hooks.json command as this plan: whichever lands second rebases the literal (S6b, H23, I1/I1b, I32, I40). New from this plan, not in the list before: hole 2 (the tail), which this plan closes except U45/U46. [Recommendation: mark PR-d1b done when PR-e9 merges; add "U44 live timeout check" to the release checklist.]

### 12. Results log

Planning session (Opus, 2026-12-23, 16:48-18:00): sections 1, 3, 4, 5, 10. Not built, not reviewed. Machine load 15-330 (other processes) during the session; timing numbers in sections 1 and 5 carry their load. Rows run on main and proto through `rw9.sh`: PV240-PV253, S7-S20 (S12/S13 old and new), PV20, PV22, PV24, PV29, PV31, PV203, PV227; TW42 by hand. Not run as suite rows: PV247 in the suite, TW42 in test-toggle, the M248 rows s7/s14, BM8's new sed.

### 12. Review round 1 (2026-12-28, Opus, full diff)

MUST 0, SHOULD 4, CONSIDER 4, Pre-existing 1. Fixed in docs and tests only; `hooks/` is unchanged since the review.
- `READBACK_HOOKS=0` does not help when `test-guard.sh` is unreadable (126) or bash cannot fork (128): the docs now say so and name routes that work.
- `rb_root`'s `git rev-parse` has no 1 s limit (Q7): the docs now say so.
- Accepted by the person (2026-12-28): a `git` on `PATH` that is a wrapper without `exec` can still hang a hook, because only the wrapper is killed. Listed under "Still open" in `docs/enforcement.md`.
- PV243 matched any `sleep 30` on the machine; it now looks for a duration unique to the run.
- Not fixed: a healthy git slower than 1 s makes the hook act without naming the cause; PV246 may be flaky; a FIFO at `<config>/readback-covers/<sid>` hangs test-guard (already so before this change).
