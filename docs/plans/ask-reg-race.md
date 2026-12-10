## Plan: ask-reg-race (parallel asks for the same path, and other concurrent writers of readback's files)
Tier: T2 (trigger: `hooks/lib.sh` and `hooks/test-guard.sh` are T2 paths in the CLAUDE.md tier map; concurrency/shared state is an escalation trigger anyway).

Planner: Opus, 2026-12-07, against branch `fix/readback-md-vs-head` at `0221f96` plus its uncommitted edits. Build on its own branch AFTER the timing-stability PR merges: this plan assumes its D1 (`tail -c1 "$rb_af" 2>/dev/null | head -c1`, hooks/lib.sh:~314), its D5 (`HD=$IN`), K47 and the fakebin pattern. Measurements: this Mac, /bin/bash 3.2.57, load average 110-180 (other suites running). Scratch harnesses: `/private/tmp/claude-501/s/492554063644/scratchpad/ar/` (`base/` = repo hooks + timing D1/D5, `fix/` = base + D2 of this plan, `det.sh`, `par.sh`, `torn.sh`, `torncat.sh`, `catw.sh`, `mkw.sh`, `m190/`, `mut193/`).

### Goal
Settle timing-stability Q5 (decided 2026-12-07: "its own small item before 1.0.0"): two parallel asks for the same path can both pass rb_ask_reg's dedupe read and append the same line twice. Either make the write idempotent under concurrency or prove the duplicate harmless, and pin the chosen behaviour with deterministic rows (no sleeps). Survey every concurrent writer of readback's shared files while doing so.

### Scope
In: `hooks/lib.sh` rb_ask_reg (append and its comment), `hooks/test-guard.sh:306` (one argument), `tests/test-hooks.sh` K block and mutation block.
Out: the K41 `tail -c1` race (timing-stability D1), gate-count's lost count (see survey), anything in Supercharger.

### Survey: who writes what, concurrently
| File | Writers | Concurrent case | Effect | Action |
|---|---|---|---|---|
| `<config>/hook-asks/<sid>` | only readback rb_ask_reg (lib.sh:262-316), one per parallel PreToolUse. Supercharger only reads it (lib-smart-approve.sh:282-301) and deletes it at session end (session-end.sh:71); grep of `~/.claude/supercharger/hooks` finds no writer | (a) same path, both pass the dedupe read (lib.sh:306-312) | duplicate line. Reproduced: `par.sh base 20 same` → `fails=3/20 maxlines=3` (20 parallel asks, same path); `det.sh base 'Edit\t%s\n'` → 3 lines every run | D1: accepted, pinned (K48) |
| same | same | (b) different paths, a line over 1023 bytes | bash 3.2 builtin printf writes through line-buffered stdio in 1024-byte chunks; two hooks' chunks interleave = a torn line that matches neither path. Primitive: `torn.sh 1023 30` → `bad=0/30`, `torn.sh 1024 30` → `bad=8/30`, `9000` → `18/30`, `70000` → `29/30`. Same with `cat FILE >>`: `torncat.sh` 1024/9000/70000/300000 → `bad=0/30` each. Real hook, 1296-byte lines: `par.sh base 10 long 1100` → `fails=0/10` (the hooks' timing spreads the appends; rare, not impossible) | D2: one write() per append |
| same | same | (c) unterminated last line left by a racer | handled by timing-stability D1 | pinned again (K50) |
| same | same | (d) two hooks both find no `hook-asks/` dir; the second `mkdir` fails with "File exists" | lib.sh:269 ignores mkdir's status and re-checks `[ -d ]`; stderr goes to /dev/null (test-guard.sh:306) | no change, pinned (K52) |
| same | same | (e) both see 65000 bytes (< 65536 cap, lib.sh:276) and append | file ends a little over 65536; Supercharger then declines every Write/Edit of the session (`-gt 65536`, lib-smart-approve.sh:295): fails closed | no change |
| `$STATE/fails-<sid>` | gate-count.sh:17-26, read-modify-write via `$f.tmp.$$` + `mv -f` | two Bash gates finish together | one count lost (documented shortcut at gate-count.sh:20); the handoff advice comes one failure late; temp names never clash (`$$`) | no change (existing shortcut, advice only) |
| `$STATE/fails-*` | session-start.sh:24 `find -mtime +7 -exec rm` | rm of a >7-day-old file while gate-count renames over it | count restarts at 1 | no change |
| `$d/*` in test-guard | one mktemp dir per process (test-guard.sh:12) | none | none | none |
| `$HOME/.claude/readback-covers/<sid>` | Supercharger only (temp + mv); readback reads | none for readback | none | none |
| off flags | scripts/readback-toggle.sh:54 (temp + mv), person-run | not parallel hooks | none | none |
| logs | readback hooks write no log file (grep `>>` in hooks/: only lib.sh:316 and test-guard's own temp files) | — | — | — |

### Design decisions
- **D1 (T2) duplicates are accepted, not locked.** No lock, no change to the dedupe read. Add one comment line above `case "$rb_nl$rb_ct$rb_nl"` (lib.sh:~309): `# two parallel asks for one path can both miss here and both append: harmless, Supercharger matches lines (any copy declines), it never counts them`.
  Proof that the duplicate is harmless:
  1. The only writer is rb_ask_reg; the only reader is Supercharger's smart-approve, which tests membership: `case $'\n'"$_ha_c"$'\n' in *$'\n'"$_ha_l"$'\n'*) return 1` (lib-smart-approve.sh:299-301). One copy or n copies give the same decline. Readback never reads the file back except its own dedupe read, which is also membership.
  2. Bounded: a duplicate needs k asks for one spelling whose dedupe reads all run before the first append; that burst adds at most k-1 copies, and every later ask finds the line and adds none. k is bounded by the number of parallel tool calls in one turn.
  3. Size: extra copies only move the file toward the 65536-byte cap, where Supercharger declines every Write/Edit (fails closed) and readback stops writing.
  4. Fail direction: today's read-then-append never skips our own line because another hook "will" write it, so there is no window where an asked edit has no line. Any scheme that removes duplicates by skipping has that window.
  Rejected:
  - `mkdir` lock around read+append (lock dir in `$STATE`, not in Supercharger's `hook-asks/`): with a bounded wait (e.g. 20 x 50 ms) a timeout must still append (else a lost line = fail open), so duplicates remain possible; it adds latency to every ask (one mkdir+rmdir pair measured 16 ms at load 180, `100 mkdir+rmdir: 1617 ms`); a holder killed at the 5 s hook timeout leaves a stale dir, and stale detection is minute-grained on BSD `find -mmin`, so every ask waits the full bound for a minute or more; two waiters that both remove a stale dir give two holders. Cost and new failure modes for a duplicate that changes no decision.
  - `flock`: not on macOS by default (new dependency).
  - O_EXCL marker per line (`set -C; : > $STATE/ask/<sid>/<cksum>`): the second ask skips while the first has not appended yet, so its PermissionRequest can find no line (fail open); cksum (CRC-32) collisions skip a different path (fail open); markers need cleanup.
  - Rewrite with dedupe (read, merge, temp + `mv`): a line appended by another hook between the read and the `mv` is lost (fail open). K49 and M190 pin that the write is an append.
  - Re-read after append and trim a duplicate: trimming is a rewrite (same lost-line race).
- **D2 (T2) one write() per append.** rb_ask_reg takes the caller's temp dir as `$2`; the buffer goes to a file and `cat` appends it, so the kernel sees one `write(2)` with O_APPEND for the whole buffer. lib.sh:316 becomes:
  ```
  # one write() for the whole buffer: bash's printf writes through stdio in chunks (1024 bytes on macOS bash 3.2), which interleave with another hook's append
  [ -d "${2:-}" ] && printf '%s' "$rb_new" > "$2/reg" 2>/dev/null || return 0
  ( umask 077; cat "$2/reg" >> "$rb_af" )
  ```
  The header comment becomes `# rb_ask_reg TOOL DIR : ... (DIR: the caller's private temp dir, for the one-write append)`. test-guard.sh:306 becomes `rb_ask_reg "$tn" "$d" >/dev/null 2>&1` (`$d/reg` is not used by test-guard: its files are D D.s N N.s N.u O O.u T T3 U W in raw wl). No DIR: write nothing (registry fails open, as on any write error today); test-guard is the only caller and always has `$d`.
  Why a single `cat` is one write: macOS cat appended 300000-byte lines whole in 30/30 parallel rounds (`torncat.sh`); GNU cat reads a regular file in one read of up to its 128-256 KiB buffer. A buffer larger than that is only possible when the file then exceeds 65536 bytes, where Supercharger declines everything without parsing lines, so a tear there changes nothing.
  Rejected: keeping builtin printf and splitting nothing (torn lines above 1023 bytes, both asks lose their decline = fail open); `printf | cat >>` (cat reads a pipe in short reads, the tear comes back); a here-doc (bash 5.1+ may use a pipe for small here-docs: same short-read problem); refusing lines over 1023 bytes (loses the decline for long paths = fail open); `mktemp` in `hook-asks/` (Supercharger's dir; leftovers on a timeout kill).
- **D3 (tests) deterministic interleaving through fake tools on PATH, no sleeps.** The racer is a fake `tr` (rb_ask_reg's dedupe read is `tr -d '\r' < "$rb_af"`, lib.sh:306): it copies stdin to a file, runs the real tr on it, and only when that copy equals the registry's current bytes (the dedupe read, not lib.sh:14 or :45) and its once-marker is absent, appends `RACE_L` to the registry. That is exactly "another hook passed the same read and appended before us". The mkdir race uses a fake `mkdir` that creates `hook-asks` and then fails like a loser of the race. D2's wiring uses a fake `cat` that copies any argument ending in `/reg`. (`[ /dev/stdin -ef FILE ]` was tried as the trigger and does not work on macOS: fdesc gives /dev/stdin another device number.)
  Helper for tests/test-hooks.sh, next to `kq`:
  ```
  # krace FMT : $T/fb/tr is a tr that, on rb_ask_reg's dedupe read of $R, appends printf FMT "$tp" to $R once (a second hook that passed the same read)
  krace() {
    mkdir -p "$T/fb"; rm -f "$T/race.x"; rt=$(command -v tr)
    printf '#!/bin/sh\ncat > "%s/race.in"\n"%s" "$@" < "%s/race.in"\nif [ ! -e "%s/race.x" ] && cmp -s "%s/race.in" "%s"; then : > "%s/race.x"; printf "%%s" "$RACE_L" >> "%s"; fi\n' "$T" "$rt" "$T" "$T" "$T" "$R" "$T" "$R" > "$T/fb/tr"; chmod +x "$T/fb/tr"
    RL=$(printf "$1" "$tp")
  }
  ```
  (Write the generated script with printf, not a here-doc whose text holds a backslash-n before `cat`: Supercharger's netcat pattern matches `\ncat ... -e` in a command line.)
- **D4 no change** to gate-count, session-start, test-guard temp files, covers, off flags (table above).

### Test table
Notation as in tests/test-hooks.sh: `ep SID PATH`, `R=$T/cfg/hook-asks/s1`, `tp=$T/p/tests/test_a.py`, `kq FILE FMT ARGS`, `gchk`. IDs are tentative: renumber at build (K48+ assume timing-stability took K46/K47; M190+ as asked). In table cells `\|` is a literal `|` (markdown escaping); the seds are written out unescaped in the M192 row note below. The krace helper, the D2 lines and the M190-M193 seds were run as written against `base/` + D2 (`<scratch>/ar/verify.sh`): K48-K50 registries as expected with `race.x` present, K51 `regcopy OK`, M190 changes 1 line, M191 restores the pre-D2 lib.sh byte for byte, M192 and M193 change the intended line.

| # | Input (literal) | Expected (literal) | Test location |
|---|---|---|---|
| K48 | `reset; mkdir -p "$KA"; printf 'Write\t/a\n' > "$R"; krace 'Edit\t%s\n'; rh test-guard "$(ep s1 "$tp")" PATH="$T/fb:$PATH" RACE_L="$RL"` | `gchk "removes 1"`; `[ -e "$T/race.x" ]` (racer ran); `kq "$R" 'Write\t/a\nEdit\t%s\nEdit\t%s\n' "$tp" "$tp"` (the accepted duplicate: readback still appends its own line); `$T/err` empty | K block after K47, `gr_K48` + `kyes` |
| K49 | as K48 with `krace 'Edit\t/other\n'` | `gchk "removes 1"`; `[ -e "$T/race.x" ]`; `kq "$R" 'Write\t/a\nEdit\t/other\nEdit\t%s\n' "$tp"` (the racer's line survives: append, not rewrite); `$T/err` empty | `gr_K49` + `kyes` |
| K50 | as K48 with `krace 'Edit\t/glued'` (racer leaves no LF) | `gchk "removes 1"`; `kq "$R" 'Write\t/a\nEdit\t/glued\nEdit\t%s\n' "$tp"` | `gr_K50` + `kyes` |
| K51 | `reset; mkdir -p "$T/fb"`; `$T/fb/cat` = `#!/bin/sh` / `for a; do case $a in */reg) "<real cat>" "$a" > "$T/regcopy" ;; esac; done` / `exec "<real cat>" "$@"` (real cat from `command -v cat` at test time); `rm -f "$T/regcopy"; rh test-guard "$(ep s1 "$tp")" PATH="$T/fb:$PATH"` | `gchk "removes 1"`; `kq "$T/regcopy" 'Edit\t%s\n' "$tp"` (the whole buffer went through one cat of `$d/reg`); `kq "$R" 'Edit\t%s\n' "$tp"`; `ls -l "$R" \| cut -c1-10` = `-rw-------` | `gr_K51` + `kyes` |
| K52 | `reset; mkdir -p "$T/fb"`; `$T/fb/mkdir` = `#!/bin/sh` / `case "$*" in */hook-asks) "<real mkdir>" "$@"; echo "mkdir: $3: File exists" >&2; exit 1 ;; esac` / `exec "<real mkdir>" "$@"`; `rh test-guard "$(ep s1 "$tp")" PATH="$T/fb:$PATH"` | `gchk "removes 1"`; `kq "$R" 'Edit\t%s\n' "$tp"`; `$T/err` empty | `gr_K52` + `kyes` |
| M190 | `hmut`: `s/cat "\$2\/reg" >> "\$rb_af"/cat "$2\/reg" > "$rb_af"/` (append becomes overwrite) | K49 fails (registry = `\nEdit\t<tp>\n`, measured `det.sh m190`) | lib.sh mutation block after M68; `r_m190() { gr_K49; }` |
| M191 | `hmut`: replace the two D2 lines with the old `  ( umask 077; printf '%s' "$rb_new" >> "$rb_af" )` (sed: `/^  \[ -d "\${2:-}" \] && printf/d; s/^  ( umask 077; cat "\$2\/reg" >> "\$rb_af" )$/  ( umask 077; printf '"'"'%s'"'"' "$rb_new" >> "$rb_af" )/`) | K51 fails (`$T/regcopy` missing; measured `catw.sh base` → `regcopy MISSING/DIFF`) | same; `r_m191() { gr_K51; }` |
| M192 | `hmut`, sed exactly: `s/^  \[ -d "\$rb_ad" \] ` + two pipes + ` mkdir -m 700 "\$rb_ad"$/& ` + two pipes + ` return 0/` (mkdir's failure ends the write) | K52 fails (no registry; measured `mkw.sh mut193`) | same; `r_m192() { gr_K52; }` |
| M193 | `gmut` on test-guard.sh: `s/^rb_ask_reg "\$tn" "\$d"/rb_ask_reg "$tn"/` | K1 fails (no DIR: no registry line) | gmut block |
| K1, K2, K3 | unchanged | unchanged (one line each, via the new append) | unchanged |
| K21 | unchanged | unchanged: dir `drwx------`, file `-rw-------` (the file is created by `cat >>` inside `umask 077`) | unchanged |
| K22b | unchanged | unchanged: `Write\t/a\nEdit\t<tp>\n` | unchanged |
| K23 | unchanged (unwritable dir) | unchanged: same ask JSON, no stderr, no registry | unchanged |
| K25, K26, K27, K28 | unchanged | unchanged (symlink, symlinked dir, FIFO, 65536 cap all return before the append) | unchanged |
| K29, K30c | unchanged | unchanged two-spelling registries (the buffer with two lines goes through one cat) | unchanged |
| K39, K40 | unchanged | unchanged: same ask twice = one line; two paths = two lines | unchanged |
| K41 | unchanged (20 parallel asks, 20 paths) | unchanged: 20 whole lines | unchanged |
| K47 | unchanged (timing-stability, fake tail) | unchanged | unchanged |
| M61, M63, M68 | unchanged seds (no dedupe; no cap; no LF prefix) | K39, K28, K22b still fail under them | unchanged |
| M148 (timing-stability, renumbered there) | unchanged | K47 still fails | unchanged |

Failure path:
- D1: no new failure path. The registry stays advice that fails open on any write error, as today; duplicates fail neither way (membership).
- D2: no DIR, `printf > $2/reg` fails (disk full) or `cat` fails: no line, registry fails open for that ask (today's behaviour on any write error); the ask JSON and rc never change (stdout/stderr of rb_ask_reg go to /dev/null). A `cat` that is slower than builtin printf costs one fork (a few ms), well inside the 5 s hook timeout; no wait, no lock, so no new hang.
- Tests: the fakes pass every other call through to the real tool, so a fake that misfires shows as a K48-K52 failure, not a silent pass (`race.x` is checked).

Unknown rows: none in the table. Platform note, not a row: the printf chunk size of bash 5 on Linux was not measured here (no bash 5 on this Mac); D2 does not depend on it.

### Stress method (evidence for the review brief)
1. Deterministic: K48-K52 green on macOS /bin/bash 3.2 and in CI (macos-latest bash 3.2 and 5, ubuntu-latest bash 5).
2. Duplicates still occur and stay bounded: `/bin/bash <scratch>/ar/par.sh <repo>/hooks 20 same` → record `fails=N/20 maxlines=M`; expected M <= 20 (k-1 copies + 1). Not a gate: duplicates are the accepted behaviour.
3. Tear primitive, before/after: `torn.sh 1024 30` (bad > 0) vs `torncat.sh 1024 30`, `torncat.sh 70000 30` (bad=0/30). On Linux CI or a Linux box, the same two commands with bash 5 (record the numbers; expected torncat 0/30).
4. K41 50 times against the PR head: `/bin/bash <scratch>/ts/k41.sh <repo>/hooks 50` → `fails=0/50`.

### Gates for the builder
`bash -n hooks/lib.sh hooks/test-guard.sh`; `/bin/bash tests/test-hooks.sh` rc 0 (timeout 600000, unpiped); `/bin/bash tests/test-install.sh` and `tests/test-toggle.sh` rc 0 (they copy lib.sh); `bash tests/test-supercharger.sh` rc 0 where Supercharger is installed.

### Size
hooks/lib.sh: +3 / -1 (two D2 lines, D1 comment, header comment edit). hooks/test-guard.sh: 1 line. tests/test-hooks.sh: about +30 (krace, three fake scripts, 5 K rows, 3 hmut + 1 gmut rows). No new dependency.

### Open questions
1. D1: accept duplicate lines from parallel same-path asks as harmless (Supercharger matches lines, never counts them; bounded by the parallel burst; no fail-open window), instead of a mkdir lock? Recommended: yes.
2. D2 is a second, separate finding: two parallel asks whose registry line is over 1023 bytes (macOS bash 3.2) can tear each other's lines, and then neither ask declines Supercharger's auto-approve (fail open). Seen only in the append primitive (8/30 at 1024 bytes), not in the real hook (0/10 at 1296 bytes). Fix it in this PR (3 lines, rows K51 and M191), or put it on the issues list? Recommended: this PR.
3. Add a row to tests/test-supercharger.sh that runs Supercharger's real smart_approve_verdict on a registry with a duplicate line? It is skipped in CI (Supercharger not installed there), and the environment that reaches the hook-asks branch with a control that auto-approves is not worked out (would be UNKNOWN until built). Recommended: no; the reader lines are cited in D1, and U1 (the live check) covers the reader end to end.

Decided (person, 2026-12-07): Q1 yes, duplicates accepted, no lock. Q2 yes, D2 torn-line fix in this PR. Q3 no Supercharger-reader row.
