## Plan: Bash scan cap 8388608 -> 1048576 bytes (deny above it), config-check scan speed, settings read cap, R15 wall bound
Tier: T2 (paths `hooks/test-guard.sh`, `hooks/config-check.sh`, `hooks/lib.sh`: T2 in the CLAUDE.md tier map; security-check input limits). Test and doc edits ride along in the same Opus R1.
Re-checked 2026-12-10 against main cbec864 (after #48 PR-e1, #50 timing stability, #51 PR-e2). Line numbers below are main cbec864.

Parts (each its own decision, rows and mutations; Part C is recommended as its own PR, see Q5):
- **A** Bash scan cap (decided 2026-12-07, Q1-Q4 below).
- **B** config-check `scan()`: many-strings slowness (one-statement fix).
- **C** `rb_plugin_on` (hooks/lib.sh) reads settings files uncapped.
- **D** R15 wall bound 1000 -> 2000 (a test loosening: the person confirms, Q6).

### Goal
A: a Bash command test-guard scans must finish well inside the 5 s PreToolUse timeout (hooks/hooks.json:12), because a hook that times out fails open. Payloads too big to scan in that time are denied unscanned.
B: config-check (ConfigChange, timeout 5 s, hooks.json:35) and `config-check.sh --note` (run inside test-guard's and claim-check's budget by `cfgnote`, lib.sh:276) stay linear on a 262144-byte settings file made of quotes.
C: every hook that calls `rb_on` from an install.sh copy, session-start and config-check's rule (a) stay bounded on a huge settings file, and fail closed.

### Evidence
A, 2026-12-07 (scratch, macOS /bin/bash 3.2, 8 cores, `/usr/bin/time -p`, CPU = user+sys):
| Payload | Load (1 min) | CPU ms | Wall ms | Result |
|---|---|---|---|---|
| 7 MB `a ` (P61 input) | 94 | 1640-1740 | 1870-2030 | allow |
| 7 MB `ab/*c{d}? x$y q\\n z~w ` repeated (hostile) | 72-81 | 5080-6380 | 6790-21910 | allow, past the timeout even by CPU |
| 1 MB `a ` | 77 | 370-490 | 400-1310 | allow |
| 1 MB hostile (1048130 bytes) | 68-81 | 830-1100 | 1060-11340 | allow |
| `ls` | 68-184 | 150-240 | 210-2490 | allow |
| 64 MB `echo aaa...` (over cap) | 107 | 110-130 | 350-450 | deny (command too large to check) |
| 7 MB Write | 90 | 350 | 440-550 | no output |

A, re-measured 2026-12-10 on main cbec864 (load 3.5-7, payloads exactly 1048576 / 7000000 bytes): 1 MB `a ` 340-370 CPU; 1 MB hostile 700-710 CPU; 7 MB `a ` 1640 CPU. Wall = CPU (idle). The scan did not get slower with #46/#48/#50.

B, 2026-12-10 (config-check.sh, user settings = 262000 bytes of `"`, macOS awk 20200816): main: cc mode 1140 CPU / 1130 wall, `--note` 1120 / 1120; with the fix: cc 360 / 340, `--note` 350 / 350. Three-source `--note` (same file in user, project, local): UNKNOWN, not measured (the scratch write to a `.claude/settings*.json` path was blocked by Supercharger's self-modification guard); expected about 3 x single (main about 3400, fixed about 1050). The builder measures it first (U1).

C, 2026-12-10: the `rb_plugin_on` read of a 20000000-byte user settings file (`readback@...":true` at byte 1): 1540 CPU / 1510-1520 wall per call on main; with a 262145-byte `head` first: 0-10 ms. `rb_plugin_on` runs once per hook call in an install.sh copy (lib.sh:251 via `rb_on`), once in session-start (session-start.sh:11) and once in config-check rule (a) (config-check.sh:34).

### Where the code lives (main cbec864)
- `hooks/test-guard.sh:117` `[ "$PS" -le 8388608 ] || bdeny "command too large to check"` (bashcheck). PS = `wc -c` of the raw payload file (:17).
- `hooks/test-guard.sh:12-14` no-temp-dir fallback: `head -c 524289`, strong terms only, no size check. `hooks/test-guard.sh:8-11` `bdeny`.
- `hooks/test-guard.sh:120` `tail -c +$((off + 11)) "$d/in"` (the one Bash command read). `:226` `offcheck`, `:233` and `:240` the two `case $tn in`. `:239` `[ "${#IN}" -le 524288 ]` (Edit/Write ask cap, unchanged).
- `hooks/lib.sh:261-266` `rb_read` default 8388608 (claim-check, gate-count, session-start; out of scope, Q4).
- `hooks/config-check.sh:77` `inq = 0; buf = substr(s, bs, cur + length(seg) - bs)` (B). `:34` `rb_plugin_on && return 1` (C caller). `:57-58` the 262144 settings cap.
- `hooks/lib.sh:10-19` `rb_plugin_on` (C). Callers: lib.sh:251 (`rb_on`), session-start.sh:11, config-check.sh:34, scripts/readback-toggle.sh:199-200 (status text). `install.sh:251` has its own uncapped copy of the read (not changed, Issues).
- tests/test-hooks.sh: `:971` comment "8388608", `:972-979` `bigp`, P60/P61/P62 (`fast 3000`, `fast 3000`, `fast 4000`), `:980` P63, `:1043-1044` R17, `:2253` M83, `:2271` M101, `:1611`/`:1657` CF46, `:1990`/`:2012` CF47 (`FB=999999; FT=4000`), `:1689-1705` CF82-CF86, `:1738` R15 (`FB=300; FT=1000`), `:1828-1856` H14-H19, `:1895` `hmut`, `:2189` `gmut`, `:2367-2378` `awk_quad`/`qmut`, `:2400-2420` M263, M296, M298 (seds that match config-check.sh:77).
- Docs: `docs/enforcement.md:145` (test-guard known limits, names 524288). No user doc names 8388608. `docs/plans/cli-off-routes-2.md:126` (untracked plan) cites "8388608 ... test-guard.sh:108": whichever PR lands second updates it. `docs/plans/off-switch-bash-guard.md`, `timing-stability.md`, `hooks-init.md` are history (not edited).
- Free ids (grep of tests/*.sh and docs/plans/*.md, 2026-12-10): P61b, P62b-P62g, P64, R17b-R17e, CF87+, H58+, M299+. Row maxima today: M298, CF86, H57, R18e, RC5, SS5. Renumber at build if another PR lands first.

### Decisions, Part A (Bash scan cap)
- **A1 (T2) cap 1048576 at test-guard.sh:117**: `[ "$PS" -le 1048576 ] || szdeny`. Comment above it: `# payload over 1 MB: denied unscanned; the scan is linear (about 0.7 s CPU per hostile MB) and a hook past its 5 s timeout fails open (docs/plans/bash-scan-cap.md)`.
  - Measured on the raw payload (PS), not the decoded command: JSON escapes only make the payload bigger, so a command under 1 MB with many escapes is denied (fails closed, P62c). Rejected: a cap on the decoded command (needs the decode first, the expensive part).
  - Keep `cat > "$d/in"` (whole payload). Rejected: `head -c 1048577` for every tool (offcheck at :226 reads the whole file for `file_path`; a `file_path` after byte 1 MB would be cut away and pass: fails open, P62f).
- **A2 (T2) size-specific deny (person's Q3 decision).** New function after `bdeny` (test-guard.sh:11):
  `szdeny() { printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"readback: this command is too large to check (command too large to check): its hook input is over 1 MB (1048576 bytes). Write the command to a script file and run that file."}}\n'; exit 0; }`
  Literal text; `(command too large to check)` stays so `gdn "command too large to check"` keeps working. Every size deny (main path and fallback) uses `szdeny`; `bdeny` is no longer called with that kind.
- **A3 (T2) fallback (test-guard.sh:14) gets the same cap and window (person's Q2 decision).** Replace the `IN=$(head -c 524289 2>/dev/null);` start of :14 with:
  `IN=$(head -c 1048577 2>/dev/null; echo x); IN=${IN%x}; [ "$(printf '%s' "$IN" | wc -c | tr -d ' ')" -le 1048576 ] || [ "$(IN=$(printf '%s' "$IN" | head -c 524289); rb_field tool_name)" != Bash ] || szdeny;`
  then the strong-term check as today, over the 1 MB head. Keep the tail of :14 byte for byte (` && bdeny "config directory"; exit 0; }`) so M101's sed still applies. `echo x` keeps trailing newlines (a `$(...)` strips them and would undercount). Byte count by `wc -c`, never `${#IN}` (characters under a UTF-8 locale, R17d). tool_name from the same 524289-byte window as the main path's `fld`.
- **A4 (T0) docs.** `docs/enforcement.md:145`, after the sentence ending "is let through with no ask.": `A Bash command whose hook input is over 1 MB (1048576 bytes) is denied unscanned ("command too large to check"); write it to a script file and run that. Under 1 MB the check is bounded in CPU (about 0.7 s for a hostile 1 MB command), not in wall time: on a machine starved of CPU the hook can pass its 5 s timeout, and a hook past its timeout lets the command through.` (person's Q1 decision). tests/test-hooks.sh:971 comment `8388608` -> `1048576`; :979 description `over 8388608 bytes` -> `over 1048576 bytes`.
- **A5 out of scope** (person's Q4 decision: follow up before 1.0.0): `rb_read` 8388608 default (claim-check, gate-count, session-start) and the unbounded `cat` of the payload to TMPDIR.
- Rejected caps 262144 / 524288 (fixed cost dominates; more false denies). The person chose 1048576.

### Decisions, Part B (config-check scan)
- **B1 (T2) config-check.sh:77**: `inq = 0; buf = substr(s, bs, cur + length(seg) - bs)` -> `inq = 0; if (bs == cur) buf = seg; else buf = substr(s, bs, cur + length(seg) - bs)`. Keep the trailing comment; append ` (one piece, no escaped quote: seg is the body; macOS awk substr re-measures s per call)`.
  - Same logic as the reviewed one-liner `buf = (bs == cur) ? seg : substr(...)` (0 diffs on 6000 fuzz inputs). The if/else spelling is chosen because it keeps the text `buf = substr(s, bs, cur + length(seg) - bs)` that the seds of M263, M296 and M298 match (tests/test-hooks.sh:2400, :2418, :2420); the ternary would make all three "sed changed nothing". With if/else, M263/M296 append after the else branch as a separate statement (runs for both branches, as before); M298 turns the else into `buf = buf` and stays quadratic on CF82/CF83/CF86 (escaped-quote runs always take the else branch).
  - Why it is correct: `bs == cur` means the string opened at this piece, so its body is exactly `seg` (no escaped quote joined pieces).

### Decisions, Part C (settings read cap in rb_plugin_on)
- **C1 (T2) hooks/lib.sh:10-19.** Return codes: 0 on, 1 off or not named, **2 unknown (a settings file over 262144 bytes)**. In the loop, after `[ -f "$rb_f" ] || continue`:
  `rb_n=$(head -c 262145 "$rb_f" 2>/dev/null | wc -c | tr -d ' '); [ "${rb_n:-0}" -le 262144 ] || return 2`
  and the read becomes `rb_v=$(head -c 262144 "$rb_f" 2>/dev/null | tr -d '\r' | grep -oE ...` (rest of :14 unchanged). Comment line 9 becomes: `# rb_plugin_on : 0 when the readback plugin is enabled; the narrowest scope that names it wins (local > project > user), false does not count; 2 when a settings file is over 262144 bytes (not read: unknown, the walk stops)`.
  - Cap 262144: the same cap config-check already applies to settings files (config-check.sh:57), so "too big to judge" means the same in both places.
  - The walk stops at an oversized file (narrowest first): it might name readback, so a wider scope must not decide (CF90).
- **C2 (T2) config-check.sh:34** `rb_plugin_on && return 1` -> `rb_plugin_on; [ $? = 1 ] || return 1`. Unknown is not "disabled": rule (a) stays quiet, and the oversized file's own `over 262144 bytes` CHK line (cks, :58) tells the person. Without this, a 20 MB file enabling readback would get a false "plugin disabled" (CF47, CF89).
- **C3 other callers unchanged, and why.** `rb_on` (lib.sh:251) `rb_plugin_on || rb_dup_user`: 2 counts as not on, so an install.sh copy keeps acting (fail closed; worst case both copies ask/deny once each). session-start.sh:11 the same. readback-toggle.sh:199-200 status text: no "stands down" line for 2, matching `rb_on`. No edit to scripts/readback-toggle.sh or install.sh.
- **C4 (T0) docs/hooks.md:22**, after "If the plugin is enabled later, the installed copy stands down on its own.": add the bullet `- A settings file over 256 KB (262144 bytes) is not read for this: the installed copy keeps acting, and config-check reports the file as not checked.`
- Rejected: read only the head and decide from it (no code 2). A `readback@...:false` past byte 262144 in a narrow scope would be missed, a wider `true` would win, and the install copy would stand down while the plugin is off: no hooks at all (fails open).

### Decision, Part D (R15)
- **D1 (T0, test loosening, needs the person's OK: Q6)** tests/test-hooks.sh:1738 `FB=300; FT=1000` -> `FB=300; FT=2000`. CPU bound unchanged. Why: CPU (300 ms, the hook and its children) is the regression signal for "no state dir must not trigger a scan"; wall time on a loaded macOS runner is run-queue noise (`ls` alone reached 2490 ms wall at load 184). 2000 still sits 2.5x under the 5 s PreToolUse timeout, so a real hang still fails the row. If it flakes again, the next step is the `fast` convention (wall < hook timeout, 5000), not a CPU change.

### Test table
Notation as tests/test-hooks.sh. `MUT` = `rm ~/.claude/hook-asks/s1`. `$CD` = `config directory`. FB = fallback: `PATH="$T/fakebin:$PATH"` with R17's fake `mktemp` (exit 1). U8 = `LC_ALL` = first of `locale -a` matching `^(en_US|C)\.(UTF-8|utf8)$`; none found = the row fails. `SZ` = the exact A2 JSON line without its trailing newline (`OUT=$(...)` strips it).
New helpers (each checks its own size with `wc -c`, else `bad`):
- `bign N PREFIX SUFFIX`: `$T/big.json` = `{"session_id":"s1","cwd":"$T/p","tool_name":"Bash","tool_input":{"command":"` + PREFIX + `a` x k + SUFFIX + `"}}`, k so the file is exactly N bytes.
- `cfpad FILE N HEAD`: FILE = HEAD + `,"model":"` + `a` x k + `"}`, exactly N bytes. `ENFH` = `{"enabledPlugins":{"readback@readback-marketplace":false}`, `ENTH` = `{"enabledPlugins":{"readback@readback-marketplace":true}`, `HTH` = `{"enabledPlugins":{"readback@readback":true}`.
- `host20 FILE HEAD`: FILE = HEAD + `,"x":[` + (`"readback@x" ,` repeated, cut to 20000000 bytes) + `""]}`.
- `cfq262`: `head -c 262000 /dev/zero | tr '\0' '"'` (262000 bytes of `"`).

Part A
| # | Input (literal) | Expected (literal) | Location |
|---|---|---|---|
| P60 | OLD `bigp '' "yes a \| head -c 7000000 \| tr '\\n' ' '" "$MUT"` / NEW `bign 1048576 '' "; $MUT"` | NEW: rc 0, deny `(hook-asks)`, empty stderr, `fast 1000` | :975-976 |
| P61 | unchanged input (7 MB `a `) | OLD allow, `fast 3000` / NEW: stdout = `SZ`, empty stderr, `fast 1000` | :977 |
| P61b | `bign 1048576 'echo ' ''` | rc 0, empty stdout, empty stderr, `fast 1000` | new, after :977 |
| P62 | OLD `bigp 'echo ' "head -c 9000000 /dev/zero \| tr '\\0' a" ''` / NEW `bign 1048577 'echo ' ''` | NEW: deny `(command too large to check)`, empty stderr, `fast 1000` | :978-979 |
| P62b | old P62 input (9 MB) | deny `(command too large to check)`, empty stderr, `fast 1000` | new |
| P62c | `bign 1048577` with PREFIX `echo ` + `\"` x 520000 | deny `(command too large to check)` | new |
| P62d | U8; `bign 1048577` with PREFIX `echo ` + `é` (C3 A9) x 520000 | deny `(command too large to check)` | new |
| P62e | Write 7 MB: `{"session_id":"s1","cwd":"$T/p","tool_name":"Write","tool_input":{"file_path":"$T/p/src/a.py","content":"` + `a` x 7000000 + `"}}` | rc 0, empty stdout, empty stderr | new |
| P62f | Write, `file_path` after 2000000 bytes of content: `..."tool_input":{"content":"` + `a` x 2000000 + `","file_path":"$T/cfg/hook-asks/s1"}}` | deny naming `(hook-asks)`, empty stderr | new |
| P62g | `bign 1048577 'echo ' ''` | stdout exactly `SZ`; `jvalid`; stdout does not contain `names readback's records` | new |
| P64 | `ab/*c{d}? x$y q\\n z~w ` repeated as PREFIX, `bign 1048576` | rc 0, empty stdout, empty stderr, `fast 2000` (measured 700-710 CPU idle) | new, after P61b |
| R17b | FB; `bign 1048577 'echo ' ''` | stdout exactly `SZ`, empty stderr, `fast 1000` | new, after :1044 |
| R17c | FB; `bign 1048576 '' "; $MUT"` | deny `($CD)`, empty stderr (main today: no output) | new |
| R17d | FB; U8; P62d's payload | deny `(command too large to check)` | new |
| R17e | FB; P62e's payload | rc 0, empty stdout, empty stderr | new |

Part B (US/PS/LS as tests/test-hooks.sh:1557)
| # | Input (literal) | Expected (literal) | Location |
|---|---|---|---|
| CF92 | `reset; mkdir -p "$T/cfg"; cfq262 > "$US"`; cc mode `user_settings` | `cfhit` (rc 0, no stdout/stderr, marker `$T/data/cfgnote-s1`); `FB=1000; FT=2000; cft` | new, after :1705 |
| CF93 | same file; `--note` | OUT exactly `$(MC 'not valid JSON' "$US")`; `FB=1000; FT=2000` | new |
| CF94 | same file copied to `$US`, `$PS`, `$LS`; `--note` | OUT exactly three lines: `MC 'not valid JSON' "$US"`, `MC 'not valid JSON' "$PS"`, `MC 'not valid JSON' "$LS"` (that order); `FB=2000; FT=4000` | new |

Part C
| # | Input (literal) | Expected (literal) | Location |
|---|---|---|---|
| CF87 | `reset; pcset; cfpad "$US" 262143 "$ENFH"` | `cfh cfx user_settings "$(MO 'plugin disabled' "$US")"` | new, after :2012 |
| CF88 | same, 262144 bytes | `cfh cfx user_settings "$(MO 'plugin disabled' "$US")"` | new |
| CF89 | same, 262145 bytes | `cfh cfx user_settings "$(MC 'over 262144 bytes' "$US")"` (no `plugin disabled` line) | new |
| CF90 | `reset; pcset; wf "$US" "$ENF"; cfpad "$LS" 262145 "$ENTH"` | `cfh cfx local_settings "$(MC 'over 262144 bytes' "$LS")"` (the walk stops at LS; with M310's `continue` the walk reaches US `false` and a second line `MO 'plugin disabled' "$LS"` appears) | new |
| CF91 | `reset; pcset; host20 "$US" "$ENTH"` | `cfh cfx user_settings "$(MC 'over 262144 bytes' "$US")"`; `FB=1000; FT=2000; cft` | new |
| CF47 | unchanged input (20 MB, `true` first) | unchanged expected `MC 'over 262144 bytes'`; bounds `FB=999999; FT=4000` -> `FB=1000; FT=2000` | :1990 |
| H58 | `HD=$IH; reset; rbm ''; plug "$T/cfg"; cfpad "$T/cfg/settings.json" 262144 "$HTH"; rh test-guard "$TE"` | `isnone` (installed copy stands down) | new, after :1856 |
| H59 | same, 262145 bytes | `isask` (unknown: installed copy acts) | new |
| H60 | `host20 "$T/cfg/settings.json" "$HTH"`, rest as H58 | `isask`; `FB=1000; FT=2000; cft` | new |

Part D
| # | Input | Expected | Location |
|---|---|---|---|
| R15 | unchanged | rc 0, stdout empty; `FB=300; FT=2000` (was 1000) | :1738 |

Failure path:
- A cap: fails CLOSED above 1048576 (deny before any scan; main path and fallback). Under the cap CPU is bounded (<= ~1.1 s hostile measured); a hook past the 5 s timeout still fails open, only under whole-machine CPU starvation (stated in docs, A4). `wc`/`head` missing: PS empty -> `[ "" -le 1048576 ]` errors -> `||` -> szdeny (closed, unchanged behaviour).
- B: no cap change; the 262144 settings cap (config-check.sh:58) stays fail-closed-to-notice ("over 262144 bytes" CHK). A config-check timeout fails open (no marker), as today.
- C cap: fails CLOSED for the guard (over 262144 -> unknown -> the install.sh copy acts; duplicate prompts at worst) and QUIET-but-told for rule (a) (no "plugin disabled" claim; the CHK line for that file is shown). `head` missing: `rb_n` empty -> `${rb_n:-0}` = 0 -> read proceeds, `rb_v` empty -> as today.
- No onFailure key; deny, never ask; no new shared state files.

### Mutation rows (`gmut` for test-guard, `fmut`/`qmut` for config-check and lib.sh, `hmut` for installed-copy H rows)
| # | Mutation | Rows that must fail |
|---|---|---|
| M83 (existing, sed and rows updated) | main-path `\|\| szdeny` -> `\|\| :` | P61 P62 P62b P62c P62d P62g |
| M299 | cap back to 8 MB: `s/"\$PS" -le 1048576/"$PS" -le 8388608/` | P61 P62 P62c P62d |
| M300 | off by one: `s/"\$PS" -le 1048576/"$PS" -lt 1048576/` | P60 P61b P64 |
| M301 | a `[ "$PS" -le 1048576 ] \|\| szdeny` line inserted before the first `case $tn in` (:233) | P62e P62f |
| M302 | scan only the head: `s/tail -c +\$((off + 11)) "\$d\/in"/head -c 524288 "$d\/in" \| tail -c +$((off + 11))/` | P60 |
| M303 | fallback size check removed | R17b R17d |
| M304 | fallback window back to `head -c 524289` | R17c |
| M305 | fallback byte count by `${#IN}` | R17d |
| M306 | `szdeny` replaced by `bdeny "command too large to check"` (main path) | P62g |
| M307 | `qmut len`, config-check.sh: `s#if (bs == cur) buf = seg; else buf = substr#buf = substr#` | cf94 (old ~3400 CPU vs bound 2000; CF92/CF93 not listed: old 1120-1140 vs bound 1000 is too thin a margin) |
| M308 | `fmut` lib.sh: the `\|\| return 2` cap line replaced by `:` | cf89 |
| M309 | `hmut` lib.sh: same sed | r_h59 |
| M310 | `fmut` lib.sh: `\|\| return 2` -> `\|\| continue` | cf90 |
| M311 | `fmut` config-check.sh: `s#rb_plugin_on; \[ $? = 1 \] \|\| return 1#rb_plugin_on \&\& return 1#` | cf89 cf47 |
| M312 | `fmut` lib.sh: `-le 262144 ] \|\| return 2` -> `-lt 262144 ] \|\| return 2` | cf88 |
| M313 | `hmut` lib.sh: same sed as M312 | r_h58 |
The builder writes the exact seds for M83, M301, M303-M306, M308-M310 against the code as built; `gmut`/`fmut`/`hmut` already fail a sed that changes nothing. M263, M296, M298 must still pass unchanged (B1 keeps their match text).

### Must still pass (unchanged rows)
P63, P66a-c, P67a-d, P68, P69a-b, P70a-d, P71, R16, R17, M101, G30a-c, G59, M253, every P/PV/K/SP row of the off-switch Bash guard, CF1-CF8, CF35, CF35b, CF46, CF60, CF69-CF86, M254-M298, H14-H19, the whole suite re-run against the install.sh copy (tests/test-hooks.sh:2422-2430), gate-count and claim-check rows.
Gates: `bash -n hooks/test-guard.sh hooks/config-check.sh hooks/lib.sh`; `/bin/bash tests/test-hooks.sh` rc 0 (timeout 600000, unpiped); `bash tests/test-install.sh`, `bash tests/test-toggle.sh` rc 0; CI macOS /bin/bash, bash, ubuntu.

### Measurement method (proof before bounds are final)
Scratch dir with `home cfg p data`, `p/READBACK.md`. 20 runs each:
```
/usr/bin/time -p env HOME=$S/home CLAUDE_CONFIG_DIR=$S/cfg CLAUDE_PROJECT_DIR=$S/p CLAUDE_PLUGIN_DATA=$S/data /bin/bash hooks/<hook>.sh <args> < $f >/dev/null 2>err
awk '/real/{r=$2}/user/{u=$2}/sys/{s=$2}END{printf "%d %d\n", r*1000, (u+s)*1000}' err
```
A: P61b, P64, `ls`, P61 input; idle and at load 2 x ncpu. Pass: P64 max CPU < 1250; P64 max wall < 5000 at 2 x ncpu; P61 input (over cap) max CPU < 300.
U1 (B): CF94's three files, `--note`, on main and on the fix. Pass: fix max CPU < 1300 and main min CPU > 2600 (else M307 cannot discriminate: stop and report, do not tune bounds).
C: CF91/H60 files on the fix: max CPU < 300.

### Size
test-guard.sh about +6 / -2; config-check.sh 2 lines changed; lib.sh +1 / 2 changed; docs/enforcement.md one paragraph; docs/hooks.md one bullet; tests/test-hooks.sh: helpers `bign`, `cfpad`, `host20`, `cfq262`, 4 changed rows (P60-P62, CF47) + R15 bound, 27 new rows, 15 new mutations + M83 rewrite, 2 comment/description edits.

### Open questions
1-4 decided (below). New:
5. Split Part C into its own PR? It changes `rb_on`'s stand-down result (every hook of an install.sh copy) and config-check rule (a); A and B are size/speed fixes with no behaviour change under the caps. Recommended: yes, own PR (`settings-read-cap`), lifted out of this plan as is; A + B + D stay here. If kept together, Opus R1 must read C as its own section.
6. Part D loosens a test (R15 wall 1000 -> 2000, CPU 300 unchanged). Approve? Recommended: yes (reason in D1).
7. Part C fail mode: over 262144 = unknown = install copy acts (possible duplicate prompts) and rule (a) silent with the CHK line. Approve, or treat unknown as "on" (fails open for the guard; not recommended)?

Decided (person, 2026-12-07): Q1 accept 1 MB; state the wall-time residual risk in docs/enforcement.md (A4). Q2 the no-temp-dir fallback gets the same 1 MB cap and window (A3). Q3 a size-specific deny reason telling the agent to put the command in a script file, in this PR (A2). Q4 follow up before 1.0.0: rb_read 8388608 default and the unbounded payload copy to TMPDIR.

### Issues (for the PR's issues list)
- CONSIDER: install.sh:251 reads settings uncapped (same regex as rb_plugin_on); once per install, not timed. Follow-up with Q4.
- CONSIDER: `rb_dup_user` (lib.sh:29) `grep -F` and plugin_off's `grep -q '"readback@'` (config-check.sh:36) read whole settings files; fixed-string, measured cost not taken (UNKNOWN).
- CONSIDER: CF86 has `FB=6000` CPU above its `FT=4000` wall (pre-existing, not touched).
