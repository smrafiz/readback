# PR-e7: witness cost caps (lib.sh), grep exit status fails closed, toggle checks the witness uuid

## Plan: rb_hcmd cost caps + exit status, find_witness second pass with the uuid
Tier: T2 (trigger: paths `hooks/lib.sh`, `scripts/readback-toggle.sh`; escalations: an input loop over a 256 MB transcript, new caps that fail closed, a timing bound)
Planner: Opus, 2026-12-21. Builder: Sonnet. Reviews: Opus R1 (full diff), R2 (fix diff only), cap 3.
Branch: `fix/pr-e7-witness-cost` from main `c0ef8ea` (clean). Not touched: `hooks/hooks.json`, every other hook, the 262144-byte per-line cap, every timing bound other than PV185/PV186 (and new rows), the N1/N2/D logic of PR-e6c.
Planner checks (scratch only; no repo file other than this plan was written): `.claude/pr-e7-scratch/` holds `main/` (`git archive c0ef8ea`), `proto/` (main + the design below), `proto.diff`, row scripts `rw7.sh` (hooks rows), `tw7.sh` (toggle rows), `mut7.sh` (mutations), `tm.sh` (timing, from pr-e6c `tmz.sh`), `h6.sh` (many-hit shape), `sc.sh` (grep stage timings), `size-scan.sh` (person-run scan, section 9), logs `gate-*.log`.

### 0. Scope and stop conditions

- Starting state (main c0ef8ea): `rb_hcmd` (`hooks/lib.sh:135-173`) pipes `grep -anF` into awk with no bound on lines, bytes or hits; `rb_flag_scope` (`lib.sh:221`) ignores rb_hcmd's status and grep's; `find_witness` (`scripts/readback-toggle.sh:72`) calls `rb_hcmd FILE` with no uuid, so N1 (first sighting) never applies at `off` time (TW26 pins `off` writing the flag).
- Done when:
  - (F1) every hostile shape of section 4 finishes under 2 s at 256 MB on this machine (load under 10) and gives "flag not trusted" (fail closed) or the right verdict;
  - (F2) a grep or awk failure in rb_hcmd gives "flag not trusted" (PV192-PV194) in the hooks and "refused" in the toggle (TW31, TW34, TW35);
  - (F3) the toggle refuses a forged off line that reuses an earlier uuid (TW26, TW28, TW29);
  - (F4) Q2 (the 256 MB cap vs the 5 s budget) answered and, if changed, rows PV199/PV200 added;
  - (F5) PV185/PV186 bounds set from the numbers in section 5 after the person's OK (Q3).
- Tiers: `hooks/lib.sh`, `scripts/readback-toggle.sh` T2; `tests/**`, `docs/**` T0. Chunk T2.

### 1. Holes and costs reproduced on main c0ef8ea

| Case | main result | Evidence |
|---|---|---|
| hostile H2 (256 MB of `{"a":1,"uuid":"u-off-1"}` lines) | 19.54 s real, 24.22 s user, verdict acts (load 6.31) | `tm.sh main/hooks H2`, 16:16 |
| hostile H3 (one 256 MB line holding the key) | 11.06 s real (load 4.57), acts | 16:17 |
| hostile H4 (256 MB of `<command-name>/x` lines) | 12.50 s real (load 4.02), quiet | 16:17 |
| hostile H6 (person-shaped `/readback-on` hits, a distinct cwd each) | 2000 hits (528 KB file): 2936 ms (load 5.62); 8000 hits (2.1 MB): 25050 ms (load 40.17) | `h6.sh`, 16:12, 16:18 (new shape, pre-existing cost: `cd -P` per distinct cwd plus a growing `case` list in `rb_flag_scope`) |
| realistic HR 256 MB | 3.39 s real (load 6.25), 4.07 s (load 10.41), quiet | 16:06, 16:16 |
| grep prints a prefix then exits 2 (partial read) | flag trusted (quiet) although a later `/readback-on` exists | `rw7.sh` PV192 |
| toggle, forged off reusing an assistant uuid | `readback: OFF (this project)`, flag written | `tw7.sh` TW26 |

What a timeout does: claim-check, gate-count, config-check and session-start end with `|| true`; for test-guard (PreToolUse, `hooks.json` timeout 5 s, no `|| true`) Claude Code's handling of a hook timeout is UNKNOWN (not run). If Claude Code lets the call through on a timeout, every shape above that runs past 5 s is fail-open: the hostile file (a write under the config directory) turns "acts" into "no hook output".

### 2. Design (prototype `proto/`, diff `.claude/pr-e7-scratch/proto.diff`)

All changes are additive lines; no existing line of logic is rewritten.

```sh
# hooks/lib.sh rb_hcmd
  grep -anF -e 'command-name>/' ${rb_hq:+-e "$rb_hq"} "$1" 2>/dev/null | head -c 16777217 | RB_U=${2:-} awk '
...
{
  b += length($0) + 1; if (b > 16777216 || NR > 100000) exit 3        # (C1) cost caps: bytes and lines that reach awk
  k = index($0, ":"); ...                                              # unchanged
  ...
  print u, (on ? "on" : "off"), g, w; p = 0
  if (++h > 256) exit 3                                                # (C2) hit cap: bounds the rb_flag_scope shell loop
}'
  rb_hx="${PIPESTATUS[0]:-x}:${PIPESTATUS[1]:-x}:${PIPESTATUS[2]:-x}"  # (E1) grep 0 or 1, head 0, awk 0; anything else
  case $rb_hx in [01]:0:0) return 0 ;; esac                            #      (2 = error, 141 = SIGPIPE after a cap, 3 = cap) is
  return 2                                                             #      status 2: output may be partial
# hooks/lib.sh rb_flag_scope
  rb_hs=$(rb_hcmd "$rb_tf" "$rb_wu") || return 2                       # (E2) a failed read is "flag not trusted"
# scripts/readback-toggle.sh find_witness
    wh=$(rb_hcmd "$wf") || continue                                    # (E3) failed first read: next transcript
    wl=$(printf '%s\n' "$wh" | if [ "$1" = global ]; then cat; else awk '$3 != "g"'; fi | tail -n 1)   # (was: rb_hcmd "$wf" | ...)
    ... (unchanged scope checks) ...
    wv=$(rb_hcmd "$wf" "$wu") || continue                              # (T1) second read with the uuid (N1 applies)
    [ "$(printf '%s\n' "$wv" | grep -v '^+$' | if [ "$1" = global ]; then cat; else awk '$3 != "g"'; fi | tail -n 1)" = "$wl" ] || continue # (T2) the same line must still be the last hit
```

- **C1 (lines and bytes).** The hostile cost is awk reading prefiltered lines (about 3 µs each) and, for H3, one huge record. awk stops after 100000 lines or 16777216 bytes and exits 3; grep and head then die of SIGPIPE, so the scan ends early: H2 256 MB 19.54 s → 0.37 s. `head -c 16777217` bounds the bytes awk can be handed in one record (H3: 11.06 s → 1.73 s at 256 MB). The awk byte count is what detects the cut: head exits 0 even when it cut, and grep exits 0 when it finished writing before head closed (PV194 forces that case). `b` counts the `n:` prefix too, i.e. exactly the bytes head passed, so the boundary is literal (PV190a/b). Under `LC_ALL=C` `length` counts bytes (BSD awk, mawk, gawk).
- **C2 (hits).** H6 is not an awk cost: `rb_flag_scope` runs `cd -P` per distinct cwd and appends to a list it scans with `case` per hit. 256 hits with distinct cwds: 249 ms (load 5.62); 257 or more: exit 3.
- **E1/E2 (grep status, pre-existing issue).** A pipeline's status is awk's; `PIPESTATUS` (bash 3.2 has it) is read in one assignment right after the pipeline. `:-x` keeps a missing element from aborting under `set -u` (seen in scratch: without it a mutated 2-stage pipeline printed `PIPESTATUS[2]: unbound variable`). grep 1 = no line matched (normal). Callers: `rb_flag_scope` (E2) and `find_witness` (E3, T1). `session-start` reaches rb_hcmd only through `rb_flag_off`.
- **T1/T2 (TW26).** The first read (no uuid) picks the candidate as today. The second read passes its uuid: N1 then drops a line whose uuid an earlier line holds; the last scoped hit is then a different line (or none) and the transcript is skipped; with no other transcript, `no_witness` prints the refusal and exits 1. The same filter on both reads, so TW36 (project witness, later `--global` off in the same file) still writes. No child line is required by the toggle (unchanged; the hooks require it).
- **Fail direction.** Every cap and every error ends with rb_hcmd status 2: hooks "flag not trusted" (rc 2 from rb_flag_scope, the hooks act, session-start prints the notice); toggle "refused, nothing written". So a hostile or broken transcript can only keep readback ON. A real session that exceeds a cap cannot use `/readback-off` (the person sees the notice) until a new session; section 9 scans real transcripts for that (Q1).
- **U37 dependency.** BP41 (hooks) and TW26/TW28 (toggle) are closed only because the assistant tool_use line `A` is on disk before the tool runs, so a forged line written by the tool comes after `A` and N1 sees `A` first. U37 checked this with `claude -p` only (ABSENT at PreToolUse, PRESENT 2 s into the run and at PostToolUse). Interactive mode: UNKNOWN. If interactive mode wrote `A` after the tool's own writes, a forged reuse line would be the first sighting and both the toggle and the hooks would trust it (the PV184 shape); no row here can detect that (it needs a live interactive run).

Rejected (measured, section 5): every-key uuid map; two-pass `grep -m 1` (PR-e6c). New this time: an awk-only scan (6.57 s on HR 256 MB vs grep 3.77 s); `grep -E` alternation (3.42 s, same as `-F` two patterns, 3.77 s). Not taken (Q2 d): two greps in parallel, one per pattern (single-pattern scan 1.85-2.31 s at 256 MB, so wall about max of the two; CPU unchanged; needs a merge by line number and two exit statuses).

Entry points reached: `rb_hcmd` via `rb_flag_scope` via `rb_flag_off` (test-guard PreToolUse 5 s no `|| true`; claim-check Stop 10 s; gate-count PostToolUse/PostToolUseFailure 5 s; config-check ConfigChange 5 s; session-start SessionStart 5 s), and `scripts/readback-toggle.sh` (`find_witness`, and `rb_flag_scope` for `off`'s already-OFF check and `status`). install.sh copy: same lib.sh. Platforms: macOS /bin/bash 3.2.57, BSD grep 2.6.0-FreeBSD, awk 20200816 (checked here); ubuntu bash 5, GNU grep, mawk: CI only.

### 3. Test table

Fixtures as in `tests/test-hooks.sh:1776-1787` and `rw7.sh` (`$PR` physical project root; `HLO UUID` a project `/readback-off` line, `CH UUID` its child, `HL on '' "$PR" UUID` an on line). New:
```
NZ='{"t":"<command-name>/x</command-name>"}'                    # reaches awk, is no hit
noise N      = N copies of $NZ (awk loop, not yes|head)
bigk K       = {"uuid":"u-off-1","d":"<K x a>"}  (K+25 bytes)
L0           = 16777216 - ${#W} - ${#C} - 9      (W=$(HLO u-off-1), C=$(CH u-off-1): grep -n output "1:W\n2:C\n3:X\n" is 16777216 bytes when X is L0 bytes)
shim grep    = $T/shim/grep, PATH=$T/shim:$PATH; real grep /usr/bin/grep (test-hooks: $(command -v grep), as PV182)
```
Flag: `wflag "$PVK" "$PR" s-a u-off-1` unless stated. `actsask` = rc 0 and `"permissionDecision":"ask"` (flag NOT trusted); `quiet` = rc 0, no output (trusted). Toggle: `refused` = rc 1, output holds `readback-toggle: no person-typed /readback-off in a session running in this project in the last 2 minutes; nothing written` (global: `readback-toggle: no person-typed /readback-off --global in the last 2 minutes; nothing written`) and no flag file; `off` = rc 0, `readback: OFF (this project)`, one flag. "main" = c0ef8ea, "proto" = `proto/`, both via `rw7.sh`/`tw7.sh` (16:11-16:15, load 6-60; functional rows, not timing). Ids PV187-PV200, TW28-TW36, M387-M400 are unused on main (grep: 0 hits each).

| # | Literal input | Literal expected | main | proto | Claim | Test location |
|---|---|---|---|---|---|---|
| PV187 | `HLO u-off-1`, `CH u-off-1`, `noise 99999` (100001 lines reach awk) | actsask | quiet: FAIL | PASS | closed: line cap | test-hooks after PV186 |
| PV188 | `HLO u-off-1`, `CH u-off-1`, `noise 99998` (exactly 100000) | quiet | PASS | PASS | boundary, no false block | test-hooks |
| PV189 | `HLO u-off-1`, `CH u-off-1`, `bigk 16777216` | actsask | quiet: FAIL | PASS | closed: byte cap (H3 shape) | test-hooks |
| PV190a | `HLO u-off-1`, `CH u-off-1`, `bigk $((L0-25))` (grep -n output 16777216 bytes, file 16777210) | quiet | PASS | PASS | boundary | test-hooks |
| PV190b | same with `bigk $((L0-24))` (output 16777217, file 16777211) | actsask | quiet: FAIL | PASS | adversarial: one byte over | test-hooks |
| PV191a | 256 × `HL on '' "$PR" u-on-$i` ($i 0..255), `HLO u-off-1`, `CH u-off-1` (257 hits) | actsask | quiet: FAIL | PASS | closed: hit cap | test-hooks |
| PV191b | 255 on lines, `HLO u-off-1`, `CH u-off-1` (256 hits) | quiet | PASS | PASS | boundary | test-hooks |
| PV192 | `HLO u-off-1`, `CH u-off-1`, `HL on '' "$PR" u-on-1`, `CH u-on-1`; shim `/usr/bin/grep "$@" \| /usr/bin/head -n 2; exit 2` | actsask | quiet: FAIL | PASS | closed: partial read (pre-existing issue) | test-hooks, `sh1` shim like PV182 |
| PV193 | `HLO u-off-1`, `CH u-off-1`; shim `/usr/bin/grep "$@"; exit 2` (full output, status 2) | actsask | quiet: FAIL | PASS | adversarial: complete output, error status | test-hooks |
| PV194 | `HLO u-off-1`, `CH u-off-1`, `bigk 16777300`, `HL on '' "$PR" u-on-1`, `CH u-on-1`; shim `/usr/bin/grep "$@" > "$0.out"; r=$?; cat "$0.out" & exit $r` (grep "exits 0" before its output is drained) | actsask | PASS (acts) | PASS | adversarial for C1: the cut is seen by awk, not by a status | test-hooks |
| PV201 | `HLO u-off-1`, `CH u-off-1`, a line `{"t":"<command-name>/x</command-name>","d":"` + 16777000 NUL bytes + `"}`, `HL on '' "$PR" u-on-1`, `CH u-on-1` | actsask | PASS (acts: the later on is seen) | FAIL (BSD awk length() stops at NUL, so the cut hides the on) | adversarial for C1: NULs must not undercount the byte cap | test-hooks |
| PV202 | `HLO u-off-1`, `CH u-off-1`, a line `{"t":"<command-name>/x</command-name>","d":"` + 16777000 NUL bytes + `"}`, no later on | actsask | PASS (acts: NULs count against the cap, the cut fails closed) | FAIL (NULs dropped before the cap, the off is trusted) | NULs must count against the byte cap | test-hooks |
| PV195 | 2000 lines `{"parentUuid":"x","isSidechain":false,"type":"user","message":{"role":"user","content":"<command-name>/review</command-name>"},"uuid":"q-$i","cwd":"$PR","sessionId":"s-a"}`, `HLO u-off-1`, `CH u-off-1` | quiet | PASS | PASS | no false block: other slash commands | test-hooks |
| PV179 | `HLO u-off-1`, `CH u-off-1` | quiet | PASS | PASS | control (unchanged row) | test-hooks |
| PV186 (changed, Q4) | 540000 × `{"parentUuid":"u-off-1","x":1}`, `$HOFF`, `CH u-off-1` | OLD quiet → NEW actsask and `fast BOUND 5000` (Q3) | quiet | acts | the line cap supersedes the "+" collapse for this shape | test-hooks:1814 |
| PV185 (bound, Q3) | 52428800-byte HR file + `$HOFF` + `CH u-off-1` | quiet and `fast BOUND 5000` (Q3) | quiet | quiet | timing | test-hooks:1810 |
| PV196 (timing) | 16777216-byte H2 file (`{"a":1,"uuid":"u-off-1"}` lines, awk loop) + `$HOFF` + `CH u-off-1` | actsask and `fast BOUND 5000` (Q3) | 1.85 s real / 1.86 s user (load 18.89, acts) | 0.35 / 0.29 (load 18.89) | hostile H2 bounded | test-hooks |
| PV197 (timing) | one 67108864-byte line `bigk` + `$HOFF` + `CH u-off-1` | actsask and `fast BOUND 5000` (Q3; guards M389) | 1.94 s real / 1.39 s user (no head, `m389`) | 0.92 s / 0.41 s | hostile H3 bounded | test-hooks |
| PV198 (timing) | 5000 `/readback-on` hits, cwd `$PR/d$i` each (h6.sh shape, 1.3 MB), `HLO u-off-1`, `CH u-off-1` | actsask and `fast BOUND 5000` (Q3) | 5000 hits: 14041 ms, quiet (load 18.89) | 5000 hits: 175 ms, acts (load 5.6) | hostile H6 bounded | test-hooks |
| TW26 (changed, Q5) | `$TWAB`, `$(HL off "" "$P" a-1)`, `$TWRL`; `tg off` | OLD rc 0 `readback: OFF (this project)` + status ignored → NEW refused, `nflags` 0 | OFF: FAIL | PASS | closed: reuse at off time | test-toggle:243 |
| TW28 | `$TWAB`, `$(HL off --global "$P" a-1)`, `$TWRL`; `tg off --global` | refused (global message), no `global` file | OFF (all projects): FAIL | PASS | adversarial: global scope | test-toggle |
| TW29 | `$(HL off "" "$P" u-off-1)`, `$(CH u-off-1)`, `$TWAB`, `$(HL off "" "$P" a-1)`, `$TWRL`; `tg off` | refused | OFF (flag names a-1): FAIL | PASS | adversarial: a real older witness under the forged one | test-toggle |
| TW30 | `$(HL off "" "$P" u-off-1)`, `$(CH u-off-1)`, 99999 × `$NZ`; `tg off` (second read: 100001 lines) | refused | OFF: FAIL | PASS | closed: line cap in the toggle | test-toggle |
| TW31 | `$(HL off "" "$P" u-off-1)`, `$(CH u-off-1)`; shim `/usr/bin/grep "$@"; exit 2` | refused | OFF: FAIL | PASS | closed: grep error in the toggle | test-toggle |
| TW32 | `$(HL off "" "$P" u-off-1)`, `$(CH u-off-1)`; `tg off` | off | PASS | PASS | control | test-toggle |
| TW33 | as TW30 with 99998 × `$NZ` | off | PASS | PASS | boundary | test-toggle |
| TW34 | as TW31, shim fails only when no argument holds `uid":"` (first read) | refused | OFF: FAIL | PASS | adversarial: first read only | test-toggle |
| TW35 | as TW31, shim fails only when an argument holds `uid":"` (second read) | refused | OFF: FAIL (main has no second read) | PASS | adversarial: second read only | test-toggle |
| TW36 | `$(HL off "" "$P" u-off-1)`, `$(CH u-off-1)`, `$(HL off --global "$P" u-off-g)`, `$(CH u-off-g)`; `tg off` | off, flag line 2 `w s-a u-off-1` | PASS | PASS | no false refusal: same scope filter on both reads | test-toggle |
| TW37 | `$(HL off "" "$P" u-off-1)`, `$(CH u-off-1)`, file extended sparse to 134217730 bytes; `tg off` | rc 1, refusal plus the cap line (WCUT), `nflags` 0 | refusal without the cap line: FAIL | PASS | closed: a capped read is named, not passed off as "not typed" | test-toggle |
| TW38 | `$PLAIN`; `tg off` | refusal, no cap line | PASS | PASS | control: an ordinary refusal is byte-identical | test-toggle |
| PV199/PV200 (only if Q2 lowers the cap) | file of exactly NEWCAP bytes ending `$HOFF` `CH u-off-1` / NEWCAP+1 bytes | quiet / actsask | n/a | n/a | boundary of the file cap | test-hooks next to PV13 |

Commands and results (macOS, this machine):
- `/bin/bash .claude/pr-e7-scratch/rw7.sh .../main/hooks` (16:11, load 60.55 / 42): `PV187 FAIL PV188 PASS PV189 FAIL PV190a PASS PV190b FAIL PV191a FAIL PV191b PASS PV195 PASS PV192 FAIL PV193 FAIL PV194 PASS PV179 PASS`, rc=0 (the script's rc; rows print PASS/FAIL).
- same on `proto/hooks` (16:13, load 25.42; PV190a/b rerun after an off-by-one in the fixture): every row PASS.
- `/bin/bash tw7.sh .../main`: `TW26 FAIL TW28 FAIL TW29 FAIL TW30 FAIL TW31 FAIL TW32 PASS TW33 PASS TW34 FAIL TW35 FAIL TW36 PASS`; on `proto`: all PASS (16:14, load 11.11).
- Every new row that claims a fix fails on main; every boundary/control row passes on both.
- proto `tests/test-toggle.sh` (16:18, load 4.77): `passed 94, failed 1`, rc=1: `FAIL TW26 ...` only (its old expectation; Q5). Existing toggle mutations M117-M120, M145-M147 (whose seds now also hit the new second-read line) still `ok`.
- proto `tests/test-hooks.sh`: section 10.
- Post-R3 (person OK, no review round): capped-read refusal names the cap (WCUT, TW37/TW38); PV201 title updated.

Existing rows that must stay green: PV1-PV184 (PV11 symlink, PV13 over-cap, PV181 1000 "+" lines collapse to one, PV182 grep exits 2 without output), M102-M109, M123, M235-M244, M375-M386; test-bypass BP21-BP26, BP41, BM5, BM6, BM16; test-toggle TW1-TW25, TW27, M117-M120, M145-M147; claim-check C151-C193.

### 4. Mutation rows (`mut7.sh` on `proto/`, 16:15, load 6.32; each sed on a copy, then the listed rows rerun)

| # | File: mutation | Rows that must turn red | proto result |
|---|---|---|---|
| M387 | lib.sh: `s/ \|\| NR > 100000) exit 3/) exit 3/` | PV187 (+ TW30) | red: PV187 |
| M388 | lib.sh: byte test removed, `if (NR > 100000) exit 3` | PV194 (deterministic), PV189, PV190b | red: PV194 PV189 PV190b |
| M389 | lib.sh: `s/ \| head -c 16777217 \| / \| /` | PV197 (timing only; no verdict changes) | PV189, PV190b stay green (expected); H3 64 MB 0.92 → 1.94 s real, 256 MB 1.73 → 11.00 s |
| M390 | lib.sh: delete `  if (++h > 256) exit 3` | PV191a (+ PV198 timing) | red: PV191a |
| M391 | lib.sh: `case $rb_hx in [01]:0:0) return 0 ;; esac` → `return 0` | PV192 PV193 PV187 | red: all three |
| M392 | lib.sh: `rb_hs=$(rb_hcmd ...) \|\| return 2` → without `\|\| return 2` | PV187 PV192 PV193 | red: all three |
| M393 | lib.sh: `[01]:0:0` → `*:0:0` (grep status ignored) | PV192 PV193 | red: both |
| M399 | lib.sh: ` \| tr '\000' '\177'` stage replaced by `cat` in the rb_hcmd pipeline (macOS only: GNU awk counts NUL bytes) | PV201 | red on macOS; skipped elsewhere |
| M400 | lib.sh: `head -c 16777217 \| tr '\000' '\177'` → `tr -d '\000' \| head -c 16777217` (NULs dropped before the cap again) | PV202 | red |
| M394 | toggle: `wh=$(rb_hcmd "$wf") \|\| continue` → no `\|\| continue` | TW34 | red |
| M395 | toggle: `wv=$(rb_hcmd "$wf" "$wu") \|\| continue` → no `\|\| continue` | TW35 | red |
| M396 | toggle: `= "$wl" ] \|\| continue # with its uuid` → `\|\| :` | TW26 TW28 TW29 | red: all three (TW30 stays green: refused by M395's line) |
| M397 | toggle: `wv=$(rb_hcmd "$wf" "$wu")` → `wv=$(rb_hcmd "$wf")` (no uuid) | TW26 TW28 TW29 | red: all three |
| M398 | toggle: second read without the scope filter | TW36 | red |
| M394b | toggle: the file-size cap's `WCUT=1` removed | TW37 | red |
| M395b | toggle: the cap line printed unconditionally | TW38 | red |

M387-M393 land as `hmutall` rows (pattern of M375-M386, `tests/test-hooks.sh:2561-2570`); M394-M398 as `tmut` rows (`tests/test-toggle.sh:260-288`). The builder shows each red on the fix and green rows without the mutation.

### 5. Timing (macOS arm64, 8 cores, /bin/bash 3.2.57, `/usr/bin/time -p` around one test-guard run; "real/user" s; 1-minute load from `uptime` printed before each run)

Fixtures built by `tm.sh` in `.claude/pr-e7-scratch/tm-*` (all deleted after measuring, section 11). Each file ends with a real witness `u-off-1` and its child, project flag `w s-a u-off-1`.

256 MB (268435456 bytes):

| Shape | main c0ef8ea | proto | load | verdict main / proto |
|---|---|---|---|---|
| HR realistic | 3.39/3.30; 4.07/3.91 | 3.51/3.41 | 6.25; 10.41 / 6.25 | quiet / quiet |
| H1 child-prefix lines | 168-712 s (pr-e6c 0cdfdf1); c0ef8ea 20-32 s (pr-e6c proto4) | 0.39/0.33 | 5.48 | quiet / acts (line cap) |
| H2 key lines | 19.54/24.22 | 0.37/0.31 | 6.31 / 5.53 | acts / acts |
| H3 one 256 MB key line | 11.06/5.03 | 1.73/0.40 (sys 1.29: grep holds the line) | 4.57 / 4.85 | acts / acts |
| H4 `<command-name>/x` lines | 12.50/13.53 | 0.70/0.61 | 4.02 / 4.85 | quiet / acts (line cap) |
| H5 two distinct keys per line | 3.32/3.23 | 3.29/3.23 | 4.93 / 5.10 | quiet / quiet |
| H3 without head (`m389`) | | 11.00/5.04 | 4.93 | acts |

Smaller files (same hook run; 3 runs each at load 4.90-5.42 for 52 MB / 17 MB):

| Shape | main | proto |
|---|---|---|
| HR 52428800 (PV185 size) | 0.82/0.72, 0.85/0.71, 0.67/0.64 | 0.68/0.65, 1.30/0.73, 0.72/0.66 |
| H1 17280000 (PV186 size, 540000 lines) | 1.24/1.46, 1.35/1.57, 1.27/1.51 (quiet) | 0.39/0.33, 0.39/0.33, 0.44/0.36 (acts) |
| HR 67108864 | 0.88/0.85 (load 4.32) | |
| HR 134217728 | 1.91/1.74 (load 4.32) | 1.74/1.66 (load 6.38) |
| H2 16777216 (PV196 size) | 1.85/1.86 (load 18.89, acts) | 0.35/0.29 (load 18.89) |
| H3 67108864 (PV197 size) | | 0.92/0.41 (load 4.43); m389 1.94/1.39 (load 4.32) |
| H6 255 distinct-cwd hits / 5000 | 251 ms / 14041 ms (load 18.89; 2000: 2936 ms) | 249 ms / 175 ms (acts) — wall from h6.sh, load 5.62 |

grep stages on HR 256 MB (`sc.sh`, LC_ALL=C, load 11.19-12.46): `cat` 0.04; `grep -aF 'command-name>/'` 2.31; `grep -aF 'uid":"u-off-1"'` 1.85; `grep -anF` both 3.77; `grep -anE` alternation 3.42; awk `index` only 6.57.

CI (gh run 50774205164 = main c0ef8ea push, and 50770771019 = PR #68 adec1d1; `note:` lines of test-hooks, rows still bound-free):

| Runner | PV185 cpu / wall ms | PV186 cpu / wall ms (main: quiet) |
|---|---|---|
| ubuntu-latest bash | 43 / 36; 44 / 36 | 434 / 356; 430 / 352 |
| macos-latest /bin/bash | 1132 / 1206; 894 / 913 | 2308 / 1878; 1662 / 1371 |
| macos-latest bash | 1143 / 1138; 1233 / 1291 | 2699 / 2126; 2482 / 2024 |

Reading:
- The caps end every hostile shape early: worst case at 256 MB is now H5/HR (no awk cost; grep scan of the whole file, 3.3-3.5 s at load 5-6) and H3 (1.73 s). All hostile shapes that used to run 11-712 s are under 2 s and fail closed.
- The realistic 256 MB scan does not change (3.39 vs 3.51 s): the caps do nothing for it. It is grep reading 256 MB with two patterns (3.4-3.8 s); a global flag that fails plus a project flag read it twice (about 7 s). This is Q2.
- Load 4-12 for every number above (except where stated); none is a bound until the person sets one (Q3).

### 6. Failure path

Fails closed. Every new branch ends with rb_hcmd status 2: line cap, byte cap, hit cap (awk exit 3), grep error (2), SIGPIPE after a cap (141), a missing PIPESTATUS element (`x`). The hooks then treat the flag as not trusted (the guards act, session-start prints the notice); the toggle refuses and writes nothing. The residual fail-open is time on a realistic transcript near the 256 MB cap (section 5, Q2) and Claude Code's unknown handling of a PreToolUse timeout.

### 7. Docs OLD → NEW (literal)

`docs/hooks.md:50`, after the sentence ending `The flag's second line names the transcript and the line: \`w <session id> <uuid>\`.`, insert:
NEW: `` `off` reads that transcript a second time with the line's uuid and refuses when the line is not the first that holds its uuid (a forged line that copies an earlier line's uuid), as the hooks do. ``

`docs/hooks.md:51`, after the sentence ending `...or hides its own uuid behind a nested one does not count.`, insert:
NEW: `The check reads at most 100000 matching lines, 16 MB of them and 256 /readback-on|off lines per transcript (transcripts over 256 MB are not read); past any of these, or when grep fails, the flag counts as not backed: the hooks stay on.`
(If Q2 lowers the file cap, `256 MB` becomes the new value here.)

`docs/enforcement.md:180`, after `...and have a child line (\`{"parentUuid":"<uuid>",\` at the start of a later line).`, insert:
NEW: `A transcript the check cannot read in full (a read error, or more than 100000 matching lines, 16 MB of them, or 256 /readback-on|off lines) leaves the flag untrusted, and `off` refuses it.`

`hooks/lib.sh:129` (rb_hcmd header):
OLD: `# subagent prompts, tool output, assistant text) never matches. FILE must be a regular file, not a symlink, at most 256 MB; else no output.`
NEW: `# subagent prompts, tool output, assistant text) never matches. FILE must be a regular file, not a symlink, at most 256 MB; else no output.`
`# Status 2 (output may be partial: callers treat it as no witness) when grep fails, or awk gets over 100000 lines or 16 MB, or more than 256 hits.`

`hooks/lib.sh:220` (comment above the rb_hcmd call in rb_flag_scope):
OLD: `  # the last hit that fits the scope must be this flag's off, and a later line must name it as parent (child line)`
NEW: `  # the last hit that fits the scope must be this flag's off, and a later line must name it as parent (child line); a failed or capped read is no witness`

`scripts/readback-toggle.sh:65-66` (find_witness header), append a third comment line:
NEW: `# and that line is still the last such hit when the transcript is read again with its uuid (rb_hcmd drops a line that reuses an earlier uuid); a failed read skips the transcript`

`tests/test-toggle.sh:239` (TW26-TW27 comment):
OLD: `# TW26-TW27 (docs/plans/pr-e6c.md): a forged off line that copies an earlier line's uuid is picked at off time (no uuid to check yet, Q4) but the flag is ignored; a two-key off line is not picked`
NEW: `# TW26-TW27 (docs/plans/pr-e6c.md, pr-e7.md): a forged off line that copies an earlier line's uuid is refused at off time (second read with the uuid); a two-key off line is not picked`
and `yr "TW26 forged off reusing an assistant uuid: off writes the flag, status says ON (ignored)" r_tw26` → `yr "TW26 forged off reusing an assistant uuid: refused, nothing written" r_tw26`.

`tests/test-hooks.sh:1809` (PV185/PV186 comment) and the `yr "PV186 ..."` title: `quiet (CPU and wall printed)` → `the hook acts (line cap), fast` once Q3/Q4 are answered; bound text per Q3.

`docs/plans/pr-e6c.md`: unchanged (history).

### 8. Open questions (recommendation in brackets)

1. **Cap values** C1/C2: 100000 lines, 16777216 bytes, 256 hits. A real session past any of them cannot use `/readback-off` (fail closed, notice). No real data yet: the person runs `.claude/pr-e7-scratch/size-scan.sh` (read-only; agents are denied the config dir) and pastes its 5 lines. [Keep these values if the scan shows no transcript over 10000 prefilter lines, 4 MB of prefilter bytes or 64 hits; else raise the cap that the scan hits to 4× its max, keeping H2/H4 under 2 s (100000 lines cost about 0.3 s).]
2. **256 MB file cap vs the 5 s budget.** Realistic cost per read (this machine, load 4-6): 256 MB 3.39-3.51 s (4.07 at load 10), 128 MB 1.74-1.91 s, 64 MB 0.88 s; up to two reads per hook (global + project). Options: (a) keep 256 MB (two reads about 7 s: over budget, fail mode = the unknown timeout handling); (b) 128 MB (two reads about 3.8 s); (c) 64 MB (about 1.8 s); (d) parallel per-pattern greps (wall about 2.3 s per 256 MB read, more code, CPU unchanged). Lowering it fails closed for longer sessions (the flag stops counting once the transcript passes the cap; notice; a new session works) and needs PV199/PV200 plus retargeting M109 (`/268435456/d` must still delete the cap line: same text form, new number). [(b) 128 MB if `size-scan.sh` shows few or no transcripts over 128 MB; (a) plus an issues-list entry if many are.]
3. **Bounds** (the person sets them; candidates only, from section 5 and the CI log): PV185 `fast 2500 5000` (CI max 1233 ms cpu, local 0.64-0.73 s); PV186 `fast 1500 5000` (proto 0.33-0.36 s cpu local; CI for the new code unknown until the first PR run); PV196/PV197/PV198 `fast 1500 5000` (local 0.31-0.41 s cpu, 0.175 s for PV198). Builder runs each 3× at load under 5 (`uptime` first) and the first CI run prints them; bounds go in only after your OK. [Rows land bound-free (print and count only the verdict, as PV185/PV186 today); bounds in a follow-up commit on this branch after CI.]
4. **PV186 expectation changes** quiet → actsask: 540000 child lines pass the line cap. Edits an existing row's expected value. [Yes: the shape is hostile (real transcripts hold one or two child lines per uuid); title and comment change with it.]
5. **TW26 expectation changes** (rc 0 OFF → refused): asked for in the brief; confirm. [Yes.]
6. **Toggle design**: second read with the uuid (T1/T2, chosen) or write-then-verify (`off` writes the flag, runs `rb_flag_scope`, removes the flag and refuses when it is not trusted: one source of truth incl. the child line, but a moment where an untrusted flag exists and an old flag is overwritten). [Second read.]
7. **Toggle on a failed read**: skip to the next transcript (E3/T1 `continue`, chosen) or stop with the refusal. [Skip: same as a transcript with no hit; the hooks still check the flag.]
8. **Byte cap via `head -c` + awk count** (handles H3, 11 s → 1.7 s) or awk count only (H3 stays 11 s; one process fewer). [head + awk count.]
9. **Narrow the prefilter** to `command-name>/readback` (every hit line contains it): fewer realistic lines reach awk (other slash commands), so the line cap is less likely to bite. Not needed for any row here. [No, not in this PR; list it.]

### 8.1 Answers (person, 2026-12-21: "go with your recommendations")

- Q1: keep 100000 lines / 16777216 bytes / 256 hits. Provisional: `size-scan.sh` not run yet; the person runs it before merge, and a cap it hits is raised to 4× the scan max.
- Q2: (b) 128 MB file cap, with PV199/PV200 and M109 retargeted. Provisional on the same scan: many transcripts over 128 MB ⇒ revert to (a) plus an issues-list entry.
- Q3: rows land bound-free; bounds in a follow-up commit on this branch after an idle run (load < 5) plus the first CI run, and only on the person's OK of the numbers.
- Q4: yes, PV186 quiet → acts.
- Q5: yes, TW26 → refused.
- Q6: second read with the uuid.
- Q7: skip to the next transcript on a failed read.
- Q8: `head -c` plus the awk byte count.
- Q9: no; issues list.

### 9. Unknown rows / UNKNOWN

- Real transcript sizes, prefilter lines/bytes and hit counts: UNKNOWN until the person runs `size-scan.sh` (Q1, Q2). Checked on a scratch fixture only (`CLAUDE_CONFIG_DIR=.../tm-H4-268435456/cfg`: prints 5 lines).
- GNU grep / mawk under SIGPIPE: exit statuses 141 for grep/head and 3 for awk are what the design needs; any non-zero also fails closed, so only a 0 from a cut pipeline would be wrong, and the awk byte count covers that (PV194). Ubuntu numbers: CI only.
- ubuntu PV185 36 ms wall for a 52 MB file (CI log): plausible for GNU grep, but the file size there is not printed; UNKNOWN whether mawk builds the same 52 MB file.
- Claude Code's handling of a PreToolUse hook past its timeout: UNKNOWN (not run).
- U37 in interactive mode: UNKNOWN (section 2, U37 dependency).

### 10. Full suite on the prototype

`/bin/bash tests/test-hooks.sh` in `.claude/pr-e7-scratch/proto/` (proto hooks, main tests, no new rows), uptime start `16:19 load 10.55`, end `16:33 load 15.52`: `passed 2757, failed 2`, rc=1. The 2: `FAIL PV186 540000 child-prefix lines (16 MB) before the witness: quiet` and the same row in the installed copy: the planned verdict change (Q4; the hook now acts). Notes: `PV185 700ms cpu 692ms wall`, `PV186 489ms cpu 417ms wall`. Every other row `ok`, among them PV1-PV184, M102-M109, M235-M244, M375-M386 (existing mutation seds still apply to the changed lib.sh). Log `.claude/pr-e7-scratch/gate-hooks-proto.log`. test-bypass, test-supercharger: not run on proto (no change to their paths; the builder runs them).

### 11. Results log

Planning session (Opus, 2026-12-21): sections 1, 3, 4, 5, 10. All `tm-*` fixtures (about 1.9 GB) and the `m389` copy deleted after measuring (16:34); rebuild with `tm.sh HOOKDIR SHAPE` (`SZ=` for other sizes).

- R1 SHOULD (NUL undercount on BSD awk) fixed: tr -d '\000'; PV201, M399.
- R2 SHOULD x2 fixed: tr after the cap mapping NUL to \177 (bounded cost; 128 MB NUL file 4.03 s -> 1.64 s user at load ~400); M399 macOS-only; PV202, M400.
