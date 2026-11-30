## Plan: security-hardening (findings of .claude/security-review-2026-11-29.md)
Tier: T2 (trigger: install/uninstall scripts writing the user config, untrusted repo files read by scripts/ and hooks/; finding 5 changes a guard's input loop)
Planner: Opus, 2026-11-30, against main b6cde1c. No READBACK.md at the repo root, so the plan folder is the default `docs/plans/`.

Line numbers re-checked on b6cde1c: all five unchanged from 1554c99 (settings-merge.sh:20 and :162-164, install.sh:209-211, readback-toggle.sh:136-147, test-guard.sh:6 and :84-89).

## Reproduced by the planner (macOS, awk version 20200816, /bin/bash run as `bash`)
- F1: `json.py` in the cwd, `settings-merge.sh check s.json` from there: the marker file was created.
- F2: three dangling `s.json.bak.<stamp>` links for now..now+2 s, `settings-merge.sh add`: the link target `pwn0` was created outside the dir.
- F3: NOT run. Supercharger's harness-tamper guard blocks a shell command that writes a `.claude/hooks/...` path, even in the scratchpad. Code reading only (same as the review).
- F5: `rj` alone on one line of backslashes: 300 KB 5.53 s, 500 KB 18.38 s. Whole hook, Edit removing `assert x == 1`, new_string is N JSON `\\` pairs: 300 KB payload 4.84 s, 500 KB 15.08 s (the hook timeout is 5 s). With the chunked fix below: 0.62 s and 0.90 s, still asks "removes 1 assertion(s)".
- F5, the fix the review suggested (`match($0, /\\+$/)`) is REJECTED: on 300 000 backslashes followed by `a` it ran for more than 300 s before I stopped it (BSD awk restarts the match at every position). On a pure run it took 0.05 s, so a test of the pure run alone would not have caught this.
- F5, claim that rj causes the G59 flake: REFUTED. The slowest G59 row (`a.test.js|128000|a\\n`) has one-char backslash runs. It took 1.19 / 1.46 / 1.62 s with the old rj and 1.47 / 1.18 / 1.18 s with the fixed one, against a 2000 ms limit. The flake is the whole pipeline running close to the limit. Out of scope here (see open questions).

## Fixes (each is the smallest additive change; error handling unchanged)
| F | File:line | Change |
|---|---|---|
| 1 | scripts/settings-merge.sh:20 | `python3 -c 'import json'` → `python3 -I -c 'import json'` (line 115 already uses -I) |
| 2a | scripts/settings-merge.sh:163 | `while [ -e "$bak" ]; do` → `while [ -e "$bak" ] \|\| [ -L "$bak" ]; do` |
| 2b | install.sh:210 | same: `while [ -e "$bak" ] \|\| [ -L "$bak" ]; do` |
| 3 | scripts/readback-toggle.sh:138 | drop the last candidate: line ends `"$CFG/hooks/readback/lib.sh"; do` (the `./.claude/hooks/readback/lib.sh` entry is removed) |
| 4 | docs/enforcement.md:144 | append to "Known limits of test-guard": `Hook input over 512 KB (524288 bytes), such as a very large Write, is let through with no ask.` |
| 5 | hooks/test-guard.sh:84-85 | rj counts the trailing run in 4096-char chunks, so each substr runs on a short string; fix the "linear" comment. Keep it on one line ending `"$1"; }` so the M29 mutation sed still matches |

F5 exact line (tested in a copy; the whole suite was run against that copy):
```
rj() { awk '{ i = length($0); n = 0; while (i > 0) { k = (i > 4096) ? 4096 : i; t = substr($0, i - k + 1, k); j = k; while (j > 0 && substr(t, j, 1) == "\\") j--; n += k - j; i -= k; if (j > 0) break } if (n % 2) printf "%s\\n", $0; else print }' "$1"; }
```
Comment for line 84: `# rj : undo the JSON "\\n" split (a line ending in an odd backslash run was cut at a source \n escape); BSD awk substr is O(length), so the run is read in 4096-char chunks`

## Test table
Helpers are the ones each suite already has (`fresh`, `runi`, `$MS`, `imut` in test-install.sh; `tg`, `yr`, `tmut` in test-toggle.sh; `bigline`-style payload, `gchk`, `under`, `gmut`, `rep` in test-hooks.sh). New helper for test-install.sh, portable across BSD and GNU date: `stamp_at() { date -r "$1" +%Y%m%d%H%M%S 2>/dev/null || date -d "@$1" +%Y%m%d%H%M%S; }`.

| # | Input (literal) | Expected (literal) | Test location |
|---|---|---|---|
| 1 | `$B/cwd/json.py` = `open("$B/MARK","w")`; `$B/s.json` = `{}`; `(cd "$B/cwd" && "$BASH_BIN" "$MS" check "$B/s.json")` | rc 0, stdout `checked`, `$B/MARK` does not exist | test-install.sh `f_pyiso`, row `I66 settings-merge probe does not import json.py from the cwd` |
| 1m | sed `s/python3 -I -c/python3 -c/` on settings-merge.sh | I66 fails | test-install.sh `imut "X32 mut: probe without -I" scripts/settings-merge.sh ... f_pyiso` |
| 2 | `$B/s.json` = `{"model":"x"}`; `t=$(date +%s)`; for k in 0 1 2: `ln -s "$B/out/pwn$k" "$B/s.json.bak.$(stamp_at $((t+k)))"`; `"$BASH_BIN" "$MS" add "$B/s.json" "$ROOT/hooks/hooks.json" 'R/'` | rc 0, stdout `changed`; `ls "$B/out"` is empty; exactly one `$B/s.json.bak.*` that is `-f` and not `-L`, and its content is `{"model":"x"}` | test-install.sh `f_mbakln`, row `I67 settings-merge backup skips dangling .bak links` |
| 2m | sed `s/while \[ -e "$bak" \] \|\| \[ -L "$bak" \]; do/while [ -e "$bak" ]; do/` on settings-merge.sh | I67 fails | `imut "X33 mut: settings backup writes through a dangling link" ...` |
| 3 | `fresh; runi --project "$PP"`; `echo edit >> "$PP/.claude/rules/readback.md"`; three dangling links `"$PP/.claude/rules/readback.md.bak.$(stamp_at $((t+k)))"` → `$B/out/pwn$k`; `runi --project "$PP" --force` | `ls "$B/out"` is empty; `$PP/.claude/rules/readback.md` equals `$ROOT/rules/readback.md` (cmp); one `readback.md.bak.*` that is `-f`, not `-L`, and holds the line `edit` | test-install.sh `f_ibakln`, row `I68 --force backup skips dangling .bak links` |
| 3m | same sed as 2m on install.sh | I68 fails | `imut "X34 mut: --force backup writes through a dangling link" install.sh ... f_ibakln` |
| 4 | regression guard: existing I3/I4 (`f_backup`, `f_mode`) and the `--force` rows at test-install.sh:103-110 | unchanged, still pass (a backup is still written and keeps the mode) | existing rows, no edit |
| 5 | `fresh`; `mkdir -p "$CF/scripts"`; `cp "$TG" "$CF/scripts/readback-toggle.sh"` (no hooks dir: the --no-hooks / plugin layout); project `$T/p25` with `READBACK.md` and `.claude/hooks/readback/lib.sh` = `: > "$T/mark25"`; from `CWD=$T/p25`, run the copied script with `status` | RC 0; `$T/mark25` does not exist; OUT has `hooks: not found` | test-toggle.sh `r_t25`, row `T25 status does not source lib.sh from the cwd` (the row runs the copy of `$TG`, so `tmut` reaches it) |
| 5m | sed on toggle: `s\|"$CFG/hooks/readback/lib.sh"; do\|"$CFG/hooks/readback/lib.sh" ./.claude/hooks/readback/lib.sh; do\|` | T25 fails | test-toggle.sh `tmut "X14 mut: cwd lib.sh candidate back" ... r_t25` |
| 6 | regression guard: project-scope layout, toggle at `$P/.claude/scripts/readback-toggle.sh`, hooks at `$P/.claude/hooks/readback/lib.sh` | status still finds them through `$(dirname "$0")/../hooks/readback/lib.sh`; OUT has `hooks: $P/.claude/scripts/../hooks/readback/lib.sh` | test-toggle.sh `r_t26`, row `T26 project install: status still finds its hooks` |
| 7 | `grep -qF 'Hook input over 512 KB (524288 bytes), such as a very large Write, is let through with no ask.' docs/enforcement.md` | match | test-install.sh top doc checks: `check "docs: test-guard input cap in known limits" ...` |
| 8 | behaviour stays as documented: existing G58 (600 KB payload) and G24h (1.1 MB) | `gchk ''`: rc 0, no output (fails open, unchanged) | existing rows, no edit |
| 9 | Edit, `file_path` `$T/p/tests/test_a.py`, `old_string` `assert x == 1`, `new_string` = 150000 JSON `\\` pairs (`yes '\\' \| head -n 150000 \| tr -d '\n'`); payload 300228 bytes | asks with `removes 1 assertion(s)`, and `under "$el" 2000` | test-hooks.sh `gr_G77`, row `G77 300 KB trailing backslash run asks in under 2 s` |
| 9m | gmut sed `s/k = (i > 4096) ? 4096 : i/k = i/` (one chunk = the old quadratic loop) | G77 fails (planner: 4.84 s before the fix) | test-hooks.sh `gmut "M33 mut: rj reads the run in one chunk" ... "G77"`; macOS only (see U2) |
| 10 | rj parity at the chunk edges: a file holding one line of N backslashes, run through `rj` taken from `$HD/test-guard.sh` with `eval "$(grep '^rj()' "$HD/test-guard.sh")"`, N = 4095, 4096, 4097, 8192, 8193 | `rj FILE \| wc -c`: N+2 when N is odd (literal `\n` appended, no newline: the join), N+1 when even: 4097, 4097, 4099, 8193, 8195 (planner: identical for old and new rj) | test-hooks.sh row `G78 rj parity at 4096-char chunk edges` (passes before and after: it guards the rewrite) |
| 11 | regression guard: G63-G68 (backslash and `\n` rows), M29 (`rj is cat`), the whole G59 table | unchanged, pass | existing rows; M29's sed `^rj() { awk .* "\$1"; }$` must still match the new line |

Gates after the build, run unpiped with rc checked on both `/bin/bash` and `bash`: `bash tests/test-install.sh`, `bash tests/test-toggle.sh`, `bash tests/test-hooks.sh` (also `/bin/bash`), then the full CI matrix (ubuntu bash, macOS bash, macOS /bin/bash).

Failure path:
- F1/F2/F3 fail closed. With -I, a broken python3 makes the probe fail, so the script falls back to jq, or with neither exits 4 and writes nothing (unchanged). A backup name is never one that exists as a link. The toggle prints `hooks: not found` rather than sourcing cwd code.
- F4/F5: test-guard stays fail-open by design (docs/plans/hooks-init.md): over the cap, or on any error, it exits 0 with no ask. F5 only moves large inputs back inside the 5 s budget. What Claude Code does when a PreToolUse hook times out is UNKNOWN (U1).

Portability:
- `[ -L ]` is POSIX and works in bash 3.2.
- `python3 -I` needs Python 3.4 or later. The macOS stub fails either way and falls back to jq (I1b keeps covering that).
- The awk line uses only `length`, `substr` and the ternary operator. It works in BSD awk (tested). mawk and gawk are not installed here.
- The test helper `date -r` is BSD only, so stamp_at falls back to GNU `date -d @`.
- The test row writes `.claude/hooks/readback/lib.sh` inside `$T`. Running the suite is fine. A builder typing that path in a raw Bash command trips Supercharger's harness-tamper guard: write it from the test file, never from an ad-hoc shell command.

Unknown rows (resolve with the person before building):
- U1: Whether Claude Code goes on without the ask when a PreToolUse hook times out (fail-open on timeout). It decides how serious F5 is before the fix, not the fix itself.
- U2: Linux timings. rj under mawk and gawk was not measured (neither is installed here). If substr is O(1) there, M33 passes on ubuntu ("row still passes") → run M33 only when `uname` is Darwin, or drop it if CI shows the old loop is fast on Linux too. G77's 2000 ms on ubuntu CI is also unmeasured.
- U3: F3 was not reproduced (blocked by the guard). Rows 5 and 5m are the reproduction; the builder runs them before the fix to see T25 fail.

## Deferred: F3

F3 (readback-toggle.sh `status` sources ./.claude/hooks/readback/lib.sh from cwd) is NOT in this chunk. Supercharger's harness-tamper guard blocked the builder from writing rows T25/T26/X14, which contain that path; the block was not routed around. Next chunk: the person adds T25, T26 and X14 from the test table above, T25 is seen failing, then line 138 drops the cwd candidate (decided 2026-11-30).

## Out of scope (issues list, not this chunk)
- The G59 `a\\n` row runs at 1.2-1.7 s against 2000 ms on this Mac, so it flakes on a loaded runner. The cause is not rj. Needs its own profiling.
- tests/test-hooks.sh `jvalid` runs `python3 -m json.tool` without -I (test-only, cwd = wherever the suite runs).
- F2 residual: check-then-cp still has a race window against a process running at the same moment (a static hostile repo cannot race). `mktemp "$f.bak.XXXXXX"` would close it but changes the backup names users see (the timestamp is gone).
- The review's optional doc gaps (sc_covers marker trust and the others) are not planned here.
