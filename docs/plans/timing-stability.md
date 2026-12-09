## Plan: timing-stability (flaky timed rows, K41 registry race, one cwd window for test-guard)
Tier: T2 (trigger: `hooks/lib.sh` and `hooks/test-guard.sh` are T2 paths in the CLAUDE.md tier map). Per item: D1 and D5 are T2 (hooks/**). D2-D4 and D6 are test changes; they change how timed rows measure, so they are reviewed as T1 at least ("a diff that weakens tests is T1 at least"), in the same Opus R1 as the T2 items. D7 is T0 (comments and an old plan file).

Planner: Opus, 2026-12-07, against branch `fix/readback-md-vs-head` at `34c1c66` plus the uncommitted lib.sh/test-hooks.sh edits of the PR-b builder. Build this on its own branch after PR-b merges. Every measurement below was taken on this Mac (8 cores, /bin/bash 3.2.57) while another full `tests/test-hooks.sh` run and other work were active (load average 20-141): that is the flaky condition, not an idle baseline. Scratch harnesses: `/private/tmp/claude-501/s/492554063644/scratchpad/ts/` (`tm.sh`, `c119.sh`, `g57.sh`, `race.sh`, `race-fix.sh`, `k41.sh`, `k46.sh`, `k47.sh`).

### Problem
Eleven rows fail now and then under load (local /bin/bash 3.2 and GitHub macos-latest): K41, C119, G59, K28, K42, P60, P61, G25e, G57b, G77, P63. Ten measure wall-clock time against a bound; one (K41) counts registry lines. Plus three small items: the M65 retirement note, docs/plans/hook-asks-sc-covers.md:111, and test-guard's 262144-byte field window versus the registry writer's 524289.

### Per-row diagnosis

| Row | File:line | What it measures | Measured (this Mac, under load) | Verdict |
|---|---|---|---|---|
| K41 | tests/test-hooks.sh:717-720 | 20 parallel asks to 20 paths leave exactly 20 whole `Edit<TAB>path` lines | micro-race of the rb_ask_reg append tail: 52/300 iterations bad (`n=21` or `22`, `good=20`), every extra line empty; with `tail -c1 \| head -c1`: 0/300. Full K41 shape with the real hook: 0/30 (rarer, but same code) | **(b) code**: hooks/lib.sh:314 |
| C119 | :474-479 | claim-check, 20 Bash candidates of 3900 bytes, wall < 1000 ms | wall 560-776, CPU 524-593 | (a) wall bound under load |
| G59 | :223-240 | test-guard, 512 KB one-line strip cases, wall < 3000 ms | `"\\` x128000: wall 960-1496, CPU 865-901; `` ` `` x500000: wall 1098-1448, CPU 915-1011 | (a) |
| K28 | :649, :697 | 65536-byte registry: not written, wall < 1000 ms | wall 615-904, CPU 391-431 | (a) |
| K42 | :721 | one ask with registry, wall < 1000 ms | wall 330-391, CPU 311-346 | (a) |
| P60 | :934-935 | 7 MB Bash command ending in `rm ~/.claude/hook-asks/s1`: deny, wall < 3000 ms | wall 1247-2439, CPU 1184-1535 | (a) for the flake; product RISK, see Q2 |
| P61 | :936 | 7 MB Bash command, no mention: pass, wall < 3000 ms | wall 1620-1953 (CPU 1581-1742) at load 38-76; wall 4250-7520 (CPU 2010-2211) at load 36-50 a minute later | (a) for the flake; product RISK, see Q2 |
| G25e | :163-166 | 512 KB one-line `assert ` x74000 in a .js test, wall < 2000 ms | wall 1002-1695, CPU 764-875 | (a) |
| G57b | :218 | ~512 KB Write, 13500 identical lines, wall < 4000 ms | wall 1933-2365, CPU 1672-1717 | (a) |
| G77 | :241-246 | 300 KB trailing backslash run asks, wall < 2000 ms | wall 468-769, CPU 491-600 | (a) |
| P63 | :939 | `ls` passes, wall < 1000 ms | wall 1365, 688, 437, 372, 306 in five runs; CPU 193-238 | (a) |

Evidence for (a): for the same payload, CPU (user+sys of the hook and every child, bash `time`) stays within about 25% across runs while wall time swings by 2-4x (P63: 1365 ms wall vs 227 ms CPU). The extra wall time is the runner's run queue, not the hook's work. No row has a sleep-based race in the test itself: K41 uses `&` + `wait`, the others are single sequential calls. No row in this list shows super-linear cost (G77's quadratic case is already guarded by M33).

K41 root cause, exactly: rb_ask_reg (hooks/lib.sh:314) checks for an unterminated last line with `$(tail -c1 "$rb_af")`. BSD tail (and GNU tail) takes the size, seeks to size-1, then reads to EOF. When another hook appends between the size check and the read, `tail -c1` prints the old last byte plus the new bytes (seen: `last=[\nEdit\t/some/long...]`, harness `race-what.sh`). The value is then non-empty, so readback prepends a LF to a file whose last line was whole: one empty line, 21 lines total. Appends themselves are whole (`printf >>`, O_APPEND, one write): `good=20` in every bad iteration.

Repro commands (all in the scratch dir above):
- `/bin/bash race.sh 300` → `bad=52/300`; `/bin/bash race-fix.sh 300` → `bad=0/300`; `race-noprefix.sh 300` (prefix logic removed) → `bad=0/300`.
- `/bin/bash k47.sh hooks` → `FAIL` (`Write\t/a\n\nEdit\t...`); `/bin/bash k47.sh hooksfix` → `PASS`.
- `/bin/bash k46.sh hooks` → ask, registry `Edit\ttests/test_a.py\nEdit\t<T>/p/q/tests/test_a.py\n` (line 2 built from a cwd holding `\n`, which macOS awk `split` turned into `/`); `k46.sh hooksfix` (HD=$IN) → deny `(control character in path)`, no registry.
- `/bin/bash tm.sh hooks test-guard pl/p63.json 5`, `c119.sh hooks 4`, `g57.sh hooks`: the wall/CPU numbers in the table.

### Small items, diagnosed
- **fld window.** test-guard.sh:19 `HD=${IN:0:262144}`; `fld` (line 20) reads tool_name and cwd from HD. lib.sh `rb_field` (used by rb_ask_reg:262,275 for session_id, file_path, cwd, and by test-guard.sh:224 for file_path) reads IN = the first 524289 bytes (test-guard.sh:18). offcheck reads file_path from the whole payload file (M92 pins that). So for a payload of 262145-524288 bytes whose top-level `cwd` key comes after byte 262144, the guard judges with no cwd (no control-character deny for cwd, relative paths joined to PROJ) while the registry writer builds line 2 from the real cwd. No row pins the 262144 window (grep: only `$PS -le 262144` gates in bashcheck, M73/M74/M98, which are a different check). Git history: the window came in with PR3 (`0bc1bab`); its last fix moved the read from an env prefix to `local` for the Linux 128 KB env-string limit, which does not depend on the window size.
- **M65 note** (tests/test-hooks.sh:1677) says a control escape in cwd or path is denied before the registry. True for the path (offcheck scans the whole file). False for a cwd after byte 262144: `k46.sh hooks` shows rb_ask_reg's `\n` decode changing the registry (with the decode: 2 lines; M65's mutation, decode removed: `bad=1`, line 2 dropped). After D5 it becomes true: every byte rb_field can see, fld sees too.
- **docs/plans/hook-asks-sc-covers.md:111** lists M65 as a live hmut row.

### Design decisions
- **D1 (T2, hooks/lib.sh:314) read one byte.** `[ -s "$rb_af" ] && [ -n "$(tail -c1 "$rb_af" 2>/dev/null | head -c1)" ] && rb_new=$rb_nl$rb_new`. The byte at the size tail saw is the last byte of a whole write, so the check is right under concurrency; an unterminated file (K22b) still gets its LF. M68's sed (`/tail -c1 "$rb_af"/d`) still matches the line.
  Rejected: a `mkdir` lock around read+append (adds latency inside a 5 s hook, stale locks after a timeout kill would stop all registry writes for the session, and Supercharger's own writer would not take it); dropping the LF prefix (breaks K22b and lets readback's line glue onto another writer's unterminated line); writing nothing when the last byte is not LF (K41 would then lose a line instead of gaining one).
- **D2 (tests) timed rows measure CPU against their existing bound, and wall time against the hook's timeout.** New helpers next to `now_ms`/`under`:
  ```
  # tcpu : user+sys ms of every child this shell has reaped (bash times, line 2), so a delta counts the hook and all its children, not the run queue
  tcpu() { times > "$T/times"; awk 'NR == 2 { t = 0; for (i = 1; i <= 2; i++) { split($i, a, "m"); sub(/s$/, "", a[2]); t += a[1] * 60000 + a[2] * 1000 } printf "%d\n", t }' "$T/times"; }
  # fast BOUND [TIMEOUT_MS] : CPU under BOUND (the row's old number) and wall under the hook's own timeout (hooks.json: 5000, claim-check 10000)
  fast() { [ "$cpu" -lt "$1" ] && under "$el" "${2:-5000}"; }
  ```
  Each converted row takes `c0=$(tcpu)` next to `t0=$(now_ms)` (before the hook call, after the payload is built) and `cpu=$(( $(tcpu) - c0 ))` next to `el`, replaces `under "$el" N` with `fast N` (C119: `fast 1000 10000`), and prints both numbers in its ok/bad text (`${cpu}ms cpu ${el}ms wall`). The delta also counts the previous `tcpu`'s awk and the perl in `now_ms` (a few ms each); the bound keeps its number, so this only makes the row stricter. `times` exists in bash 3.2 (checked: a `$(yes | head -c 30000000 | tr y n | wc -c)` between two `times` shows 2.0 s user in line 2).
  Why the old wall bounds are wrong as written (the proof the person's rule asks for): each was chosen as "the hook's work is fast/linear" (row names: "is fast", "in time", "not delayed", "not quadratic"); wall time on a shared runner adds the run-queue wait, which grew 4x for P63 at an unchanged 0.2 s of work. The same number now bounds the work itself. The 5 s timeout (the point where a deny fails OPEN, hooks.json `|| true` and non-blocking timeout) stays a wall-clock check on every converted row, so no row that guarded the timeout stops guarding it.
  Rejected: raising the wall numbers (a loosening, and P61 already reached 7.5 s wall); min-of-3 retries of wall time (hides an intermittent stall, triples run time, still fails at sustained load); skipping timed rows under load (deleting rows); CPU only, no wall check (a blocking read or a sleep costs no CPU, so a hang would pass; that is why K27, the FIFO row, stays wall-only).
- **D3 (tests) rows converted in this PR:** the eleven flaky rows (K41 is not timed; it gets D1 and K47) = C119, G59 (all 11 sub-rows), K28, K42, P60, P61, G25e (2 sub-rows), G57b, G77, P63. G57a shares G57b's helper call and is converted with it. Other timed rows: Q3.
- **D4 (tests) the method is proven by rows, not assumed:** TC1 (tcpu sees a grandchild's CPU), M33 kept (rj in one chunk is quadratic on macOS: G77 must still fail under the CPU measure), M150 (a `sleep 6` hook fails P63 on the wall check although its CPU is near 0). P63 becomes `gr_P63` so gmut can rerun it; G77 already is `gr_G77`.
- **D5 (T2, hooks/test-guard.sh:19) one window.** `HD=$IN` (keep `fld` and its `local` comment; update the line-18/19 comment to: "every field read sees the same 524289-byte head as rb_field and rb_ask_reg"). 524289 is right because it is the window rb_ask_reg and the ask path already use, and test-guard's own size cap is 524288 (line 222): any payload that can reach rb_ask_reg is then judged on the cwd rb_ask_reg writes. Cost: `fld` greps up to 512 KB instead of 256 KB on big Bash payloads; P61 CPU with D5 2025-2211 ms vs 2010-2106 without (noise at that load).
  Rejected: narrowing rb_ask_reg to 262144 (`local IN=$HD`): it reads file_path from the same window, so a file_path after byte 262144 would ask but write no registry line, and Supercharger's smart-approve could then auto-approve the asked edit (fail open). Reading cwd from the whole file like offcheck reads file_path: the 524288 size cap already ends the ask path above that, so the extra reach buys nothing.
- **D6 (tests) K41 stays as is**, plus K47, a deterministic row for D1 (fake `tail` on PATH, the R17 fakebin pattern at tests/test-hooks.sh:1001), and M148 for it.
- **D7 (T0) notes.** tests/test-hooks.sh:1677 becomes:
  `# M65 retired: rb_ask_reg's \n \t \r decode cannot change the registry: test-guard denies a path (whole payload) or cwd (first 524289 bytes, the window rb_field reads) holding a JSON control escape before rb_ask_reg runs (K36c, K46, PV126-PV129, PV138). Before timing-stability D5 a cwd after byte 262144 reached it (K46).`
  docs/plans/hook-asks-sc-covers.md:111, column 2 becomes: `retired after timing-stability D5 (unreachable: a control escape in path or cwd is denied before rb_ask_reg; see the M65 note in tests/test-hooks.sh)`, columns 3-4 `—`.
- **Not in this PR:** P60/P61 product margin (Q2), other timed rows (Q3), G59 bound (Q4), duplicate lines from two parallel asks for the same path (Q5).

### Test table

Notation as in tests/test-hooks.sh: `ep SID PATH [TOOL] [CWD]`, `R=$T/cfg/hook-asks/s1`, `tp=$T/p/tests/test_a.py`, `<TAB>`/`<LF>` literal bytes, file contents compared with `kq` (cmp against a printf). "cpu" and "wall" are the D2 deltas in ms.

| # | Input (literal) | Expected (literal) | Test location |
|---|---|---|---|
| K46 | payload, 300202 bytes: `{"session_id":"s1","tool_name":"Edit","tool_input":{"file_path":"tests/test_a.py","old_string":"assert x","new_string":"pass ` + 300000 x `a` + `"},"cwd":"$T/p\nq"}` (`\n` = backslash, n), via `rhf` from `$T/big.json` | rc 0; stdout a deny naming `(control character in path)` (`kccq`); `$R` does not exist; `$T/err` empty | test-hooks.sh K block, after K45, as `gr_K46` + `kyes` |
| K47 | `reset; mkdir -p "$KA"; printf 'Write\t/a\n' > "$R"`; `$T/fakebin/tail` = `#!/bin/sh` / `if [ "$1" = -c1 ]; then "<real tail>" -c1 "$2"; printf 'Edit\tgrown'; else exec "<real tail>" "$@"; fi` (real tail from `command -v tail` at test time); `rh test-guard "$(ep s1 "$tp")" PATH="$T/fakebin:$PATH"` | ask `removes 1`; `kq "$R" 'Write\t/a\nEdit\t%s\n' "$tp"` (no empty line); `$T/err` empty | K block, after K41, as `gr_K47` + `kyes` |
| K41 | unchanged (20 parallel asks) | unchanged: 20 lines, 20 match `^Edit<TAB>$T/p/tests/test_[0-9]*\.py$` | unchanged |
| K22b | unchanged (unterminated `Write<TAB>/a`) | unchanged: `Write\t/a\nEdit\t<tp>\n` | unchanged |
| TC1 | `c0=$(tcpu); x=$( ( yes \| head -c 30000000 \| tr y n \| wc -c ) ); c1=$(tcpu)` | `$((c1 - c0))` > 50 and `x` = 30000000 (trimmed) | test-hooks.sh, right after the `fast` helper |
| C119 | unchanged input | blocks `no gate command ran`; `fast 1000 10000` | :476-479 |
| G59 (x11) | unchanged inputs | gives none; `BL_SIZE` < 524288; `fast 3000` | :225-227 |
| K28 | unchanged input | ask `removes 1`; `$R` still 65536 bytes; `fast 1000` | :649 |
| K42 | unchanged input | `fast 1000` | :721 |
| P60 | unchanged input | deny `(hook-asks)`, empty stderr; `fast 3000` | :934 (rhf gets the tcpu delta: set `c0` inside `rhf` next to `t0`, `cpu` next to `el`) |
| P61 | unchanged input | allow, empty stderr; `fast 3000` | :936 |
| G25e (x2) | unchanged inputs | `BL_SIZE` < 524288; `fast 2000` | :163-166 (bigline sets `cpu` too) |
| G57a, G57b | unchanged inputs | as today; `fast 4000` | :217-218 (g57 sets `cpu` too) |
| G77 | unchanged input | ask `removes 1 assertion(s)`; `fast 2000` | :241-246 |
| P63 | `reset; rh test-guard "$(bsh ls)"` (warm-up), then the timed `rh test-guard "$(bsh ls)"` | allow; `fast 1000` | :939, as `gr_P63` + `kyes` |
| K27 | unchanged | unchanged, wall only (`under "$el" 2000`): a FIFO block costs no CPU | unchanged |
| M148 | `hmut`: `s/ 2>\/dev\/null | head -c1)" ]/ 2>\/dev\/null)" ]/` on lib.sh | `r_m148() { gr_K47; }` fails | K/V mutation block, after M68 |
| M149 | `gmut`: `s/^HD=\$IN$/HD=${IN:0:262144}/` on test-guard.sh | K46 fails | gmut block |
| M150 | `gmut`: `s/^set -u$/set -u; sleep 6/` on test-guard.sh (first occurrence, line 5) | P63 fails (wall >= 5000 although cpu < 1000) | gmut block |
| M33 | unchanged sed (`k = (i > 4096) ? 4096 : i` → `k = i`), macOS only | G77 fails under `fast 2000` | unchanged |
| M68 | unchanged sed (`/tail -c1 "$rb_af"/d`) | K22b fails (still matches the D1 line) | unchanged |

M148-M150: the next free numbers on this branch are M148+ (M145-M147 exist in the PR-b working tree); the builder takes the next free ones and renames here.

Mutation checks, run by the builder before review (each must make its row fail, then pass again with the fix): M148 (D1 removed), M149 (D5 removed), M150 (wall check needed), plus `kq` of K47 against the pre-D1 lib.sh (`k47.sh hooks` = FAIL, shown above).

Failure path:
- D1 registry write: fails open for the registry only (advice to Supercharger's smart-approve), as today. `head` missing or failing: `$(...)` empty → no LF prefix → at worst a glued line when another writer left an unterminated line (today's behaviour if `tail` fails). No change to the ask JSON or rc.
- D5: fails closed where it changes anything: a cwd seen in bytes 262145-524289 can now deny (control character) or resolve a relative path into the config dir (deny). It never removes a deny that the 262144 window gave.
- D2: a hook that blocks (sleep, FIFO, lock) still fails its row through the wall check at the hook timeout (M150); a hook that does more work fails through the CPU bound (M33).

Unknown rows: none. (Q2's alternative "merge the 7 MB passes" has an unknown gain and is not planned here.)

### Stress method (proof of stability)
Never while another suite runs on the same machine, except in step 3 where the load is the point. Commands from the repo root, `/bin/bash` on macOS.
1. Baseline on the pre-PR commit, to show the flakes reproduce under load:
   ```
   n=$(sysctl -n hw.ncpu 2>/dev/null || nproc); for i in $(seq 1 $((n*2))); do yes > /dev/null & done; LOAD=$(jobs -p)
   for r in 1 2 3; do /bin/bash tests/test-hooks.sh > "/tmp/stress-base-$r.out" 2>&1; echo "run $r rc=$?"; done
   kill $LOAD
   grep -hE '^FAIL (K41|C119|G59|K28|K42|P60|P61|G25e|G57b|G77|P63)' /tmp/stress-base-*.out | sort | uniq -c
   ```
   Expected: at least one FAIL among the timed rows (if none, raise the load to `n*4` and repeat; record the result either way).
2. Same commands on the PR head, 5 runs (`seq 1 5`, files `stress-pr-*.out`). Pass: every run rc 0 and the grep prints nothing. Keep the `cpu`/`wall` pairs from the row texts (`grep -hE '^ok +(C119|G59|K28|K42|P60|P61|G25e|G57b|G77|P63)'`) for the review brief.
3. K41 race: `for i in 1 2 3; do /bin/bash race.sh 300 | tail -1; /bin/bash race-fix.sh 300 | tail -1; done` (scratch harness, copied into the PR description): unfixed bad > 0 at least once, fixed `bad=0/300` every time. Plus K41 itself 50 times against the PR head hooks: `k41.sh <repo>/hooks 50` → `fails=0/50`.
4. Unloaded: one plain `/bin/bash tests/test-hooks.sh` (rc 0), and `bash tests/test-hooks.sh` with Homebrew bash 5 if present.
5. CI: three consecutive green runs of the workflow on the PR (macos-latest /bin/bash and bash, ubuntu-latest), re-run with "Re-run all jobs", no code change between them.
(`tests/test-hooks.sh` takes ~234 s unloaded on macOS; use timeout 600000 and check rc unpiped.)

### Gates for the builder
`bash -n hooks/lib.sh hooks/test-guard.sh`; `/bin/bash tests/test-hooks.sh` rc 0 (runs the installed-copy pass too); `/bin/bash tests/test-install.sh` and `tests/test-toggle.sh` rc 0 (they copy and source lib.sh); then the stress method.

### Open questions
1. D2 moves each timed row's wall bound to the hook's own timeout (5000 ms; claim-check 10000) and puts the old number on CPU time (user+sys of the hook and its children). Do you accept the evidence above (same work, wall 2-4x apart under load) as proof that the old wall numbers are the wrong bound, so this is not a loosening?
2. P60/P61 are a product risk, not only a test flake: at load 36-50 the 7 MB command took 4250-7520 ms wall (CPU 2.0-2.2 s), past the 5 s hook timeout, where a deny fails open. Options: (a) lower the Bash scan cap from 8388608 to 1048576 bytes and deny above it ("command too large to check"); this changes P60 (deny kind becomes "command too large to check"), P61 (becomes a deny) and P62, so it is a contract change and its own T2 PR; (b) merge the ~10 passes over the command into fewer (gain unknown, linear cost stays); (c) accept as a known risk in docs/enforcement.md. Which one? Recommended: (a), as a follow-up PR.
3. Convert the other timed rows to D2 in this PR as well (G21, G21b, G24c, G24e, G25b, G25d, C12, C40, C41, C118, P62, F19b, F23, PV135, N20a and the rows at tests/test-hooks.sh:1310 and :1373)? Same failure mode, not yet seen flaking. K27 stays wall-only either way. Recommended: yes.
4. G59 was raised from 2000 to 3000 ms for CI wall flakes (comment at :223-224). Under D2 its CPU is 865-1011 ms at load. Restore 2000 (a tightening)?
5. By inspection, two parallel asks for the same path can both pass rb_ask_reg's dedupe read and append the same line twice (not seen in K41, which uses 20 different paths). It only adds a duplicate decline. Fix now (needs a lock; see D1 rejected) or put it on the issues list?

Decided (person, 2026-12-07): Q1 yes, D2 accepted (old numbers move to CPU time; wall bound = the hook timeout); not a loosening. Q2 (a), Bash scan cap 1048576 with deny above it, as its own T2 PR before 1.0.0. Q3 yes, convert the other timed rows in this PR (K27 stays wall-only). Q4 yes, G59 back to 2000 ms (CPU). Q5 issues list: duplicate decline from parallel same-path asks is its own small item before 1.0.0.
