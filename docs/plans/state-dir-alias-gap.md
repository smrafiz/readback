## Plan: state-dir alias gap (Edit/Write deny for readback-off/, readback-covers/, hook-asks/ through aliases)
Tier: T2 (trigger: `hooks/test-guard.sh` is a T2 path in the CLAUDE.md tier map; the change parses untrusted tool-input paths)

Planner: Opus, 2026-12-06, against main `d4dc43a` (branch `fix/state-dir-alias-gap`). Found in review of PR #42 (pre-existing).

### Problem
`offcheck` denies Edit/MultiEdit/Write/NotebookEdit to `<cfg>/readback-off/`, `<cfg>/readback-covers/`, `<cfg>/hook-asks/` only by the normalised spelling (awk mode P). The alias machinery from PR #42 (`tgalias`, `tgphys`, `tgmem`) covers `<cfg>/projects/` only. Reproduced: Write to `/Volumes/Macintosh HD/Users/<u>/.claude/readback-off/global` is allowed (`/Volumes/Macintosh HD` is a symlink to `/`). Same for `/System/Volumes/Data/...`, any symlink to the folders or to files in them, and Linux `/proc/self/root/...`.
Second gap: a path holding an escaped control character. Mode A decodes `\n` to a real newline, so `while IFS= read -r tp` in `tgalias` reads two wrong paths; `\r` is deleted and `\uXXXX` becomes `?`, so the walk tests a path that is not the one the tool writes. A symlink named `x<LF>y` pointing at `<cfg>/readback-off` is then invisible.

### Scope
In: `hooks/test-guard.sh` (`tgalias`, `tgphys`, awk default block = mode P); `tests/test-hooks.sh` (new rows, mutations, F21, M125 sed); `docs/enforcement.md` (one sentence).
Out:
- Bash arm (PR3 #40 mention rule). Every alias spelling still has to name `.claude` or a guarded name in the command text to reach a state folder, and the Bash arm denies both words (pinned by PV133, PV134). A symlink made without naming them (encoded text, script on disk) is already listed as a known gap in docs/enforcement.md. No code change.
- A dangling symlink to a config dir that does not exist (`tgalias` skips a missing cfg, as today). Readback's state cannot exist there yet; noted under Risks.
- Hop-exhaustion kind label: decided Q3, it is now `symlink chain` (PV136, M133); `readlink` failure keeps `transcripts`.

### Design decisions
- D1 **Generalise, don't duplicate.** `tgalias` tests each existing ancestor `a` against a fixed list `projects readback-off readback-covers hook-asks`: `[ "$a" -ef "$C/$nm" ]`, or `[ "$a" -ef "$C" ]` with the next component equal to `$nm` in any case (case-glob patterns, bash 3.2: no `${x,,}`). Kind printed: `transcripts` for `projects` (with the `tgmem` auto-memory exemption, unchanged), else the folder name, the same kinds mode P prints. Rejected: a second walk per name (4x the code, same stats); calling mode P on a `pwd -P` result for every ancestor (a fork per ancestor).
- D2 **`tgphys` returns the kind in a global.** It sets `TK` (`transcripts`, `readback-off`, `readback-covers`, `hook-asks`) and returns 0; `case $Q in` gains `"$P"/<nm>|"$P"/<nm>/*)` for the three names. Hop exhaustion and `readlink` failure keep `TK=transcripts` (fail closed). Caller line becomes `if tgphys "$tp" "$C"; then echo "$TK"; return; fi`. Rejected: `k=$(tgphys ...)` (one more subshell per target).
- D3 **Control-character deny in mode P, before decoding.** On the raw JSON value: remove every `\\`, then any remaining `\` followed by a character other than `"` or `/` is a control escape (`\n \r \t \b \f \uXXXX`) → print `control character in path`. Applies to every Edit/Write path, not only below a config dir: an alias can live anywhere, so no narrower rule is safe. Mode P exits before mode A runs, so the split never happens. Claude Code serialises with JSON.stringify, which emits `\u` only for control bytes and lone surrogates, so no real file name is lost except names with control characters. Rejected: "treat a multi-line path as one" (mode A `\r`/`\u` decoding is still lossy, and the walk still tests a path that does not exist); "deny only when a segment names the cfg" (misses `x<LF>y` symlinks outside the cfg).
- D4 **No change to the toggle or install.** `readback-toggle.sh` writes `readback-off/` from Bash (A1 allow), install.sh and Supercharger write via Bash; the Edit/Write arm never sees them. Gates T and I below confirm.

### Files to touch
`hooks/test-guard.sh`, `tests/test-hooks.sh`, `docs/enforcement.md`. Nothing else.

### Test table (tests/test-hooks.sh; `$T/alias -> $T/cfg` exists from the PV91 block; `cfgd=$(cd -P "$T/cfg" && pwd -P)`; every row also asserts empty stderr via gdn/gal)
| # | Input (literal) | Expected (literal) | Guard |
|---|---|---|---|
| PV112 | reset; Write `$T/alias/readback-off/global` (folder not created) | deny `(readback-off)` | none |
| PV113 | reset; mkdir `$T/cfg/readback-off`; Write `$T/alias/readback-off/global` | deny `(readback-off)` | none |
| PV114 | reset; Edit `$T/alias/hook-asks/s1` | deny `(hook-asks)` | none |
| PV115 | reset; NotebookEdit `$T/alias/Readback-Covers/s1` | deny `(readback-covers)` | none |
| PV116 | reset; mkdir `$T/cfg/readback-off`; `ln -s $T/cfg/readback-off $T/loff`; Write `$T/loff/global` | deny `(readback-off)` | none |
| PV117 | reset (no readback-off); `ln -s $T/cfg/readback-off $T/loff` (dangling); Write `$T/loff/global` | deny `(readback-off)` | none |
| PV118 | reset; mkdir `$T/cfg/hook-asks`; `: > $T/cfg/hook-asks/s1`; `ln -s $T/cfg/hook-asks/s1 $T/p/h.txt`; Write `$T/p/h.txt` | deny `(hook-asks)` | none |
| PV119 | reset; MultiEdit `$T/alias/readback-covers/../readback-off/global` | deny `(readback-off)` | none |
| PV120 | reset; Write `$T/alias/readback-offline/x` | allowed (empty output, rc 0) | none |
| PV121 | reset; Write `$T/p/readback-off/global` | allowed | none |
| PV122 | Write `/System/Volumes/Data$cfgd/readback-off/global` | deny `(readback-off)` | `[ -d /System/Volumes/Data$cfgd ]` (as PV97) |
| PV123 | Write `/Volumes/Macintosh HD$cfgd/hook-asks/s1` | deny `(hook-asks)` | `[ "/Volumes/Macintosh HD$cfgd" -ef "$T/cfg" ]` |
| PV124 | mkdir `$T/cfg/readback-off`; `ln -s $UT/CFG/Readback-Off $T/lup`; Write `$T/lup/global` | deny `(readback-off)` | `[ "$UT/CFG" -ef "$T/cfg" ]` (as PV110) |
| PV125 | Write `/proc/self/root$cfgd/readback-covers/s1` | deny `(readback-covers)` | `[ -d /proc/self/root$cfgd ]` (Linux CI) |
| PV126 | payload `{"session_id":"s1","tool_name":"Write","tool_input":{"file_path":"$T/p/a\nb.py","content":"x"}}` (JSON `\n`) | deny `(control character in path)` | none |
| PV127 | `ln -s $T/cfg/readback-off "$T/x"$'\n'"y"`; payload file_path `$T/x\ny/global` (JSON `\n`) | deny `(control character in path)` | none |
| PV128 | payload file_path `$T/p/a\tb.py` (JSON `\t`) | deny `(control character in path)` | none |
| PV129 | payload file_path `$T/p/a\u000ab.py` | deny `(control character in path)` | none |
| PV130 | fpp Write `$T/p/a\nb.py` with a literal backslash (fpp sends `a\\nb.py`) | allowed | none |
| PV131 | payload file_path `$T\/p\/a.py` (escaped slashes) | allowed | none |
| PV132 | fpp Write `$T/p/a"b.py` (sent as `a\"b.py`) | allowed | none |
| PV133 | Bash `echo x > '/Volumes/Macintosh HD/Users/u/.claude/readback-off/global'` | deny `(readback-off)` | none (text only) |
| PV134 | Bash `echo x > /proc/self/root/home/u/.claude/hook-asks/s1` | deny `(hook-asks)` | none (text only) |
| PV135 | reset; Write `$T/p/` + 60 nested `d/` + `x.py` (nonexistent) | allowed, under 2000 ms | none |
| PV136 | reset; links `$T/chain/l1 -> l2 -> ... -> l10 -> $T/p`; Write `$T/chain/l1/x.py` | deny `(symlink chain)` | none |
| PV137 | payload with two path keys (`file_path` `$T/p/a\nb` + `notebook_path` `$T/cfg/readback-off/g`, then two `\n` paths) | exactly one deny `(control character in path)`, single-line output | none |
| PV138 | `ln -s $T/cfg "$T/p/x"$'\n'"y"`; payload cwd `$T/p/x\ny` (JSON `\n`), file_path `readback-off/global` | deny `(control character in path)` | none |
| PV139 | `ln -s $T/cfg/readback-off "$T/p/x"$'\n'"y"`; payload cwd `$T/p/x\ny` (JSON `\n`), file_path `global` (relative, names no state folder) | deny `(control character in path)` | none |
| K36c | ep Edit `tests/test_a.py` with cwd `$T/p\nq` (JSON `\n`) | deny `(control character in path)`, no registry file (was ask + registry line) | none |
| F21 (changed) | reset; `ln -s $T/cfg $T/lnk`; Write `$T/lnk/hook-asks/s1` | **was** allowed ("accepted fail-open"); **now** deny `(hook-asks)` | none; needs Q1 |
Unchanged and must still pass: PV91-PV111 (projects, auto-memory), F1-F27, R11c, PV70-PV72.

### Mutation rows (gmut; every listed row must stop passing)
| # | Mutation | Rows that must fail |
|---|---|---|
| M128 | tgalias name list cut back to `projects`, and the `tgphys` call disabled (tgphys finds these aliases too) | PV112 PV113 PV114 PV115 PV119 |
| M129 | tgphys state-name `case` arms removed, and the tgalias list cut (tgalias finds existing folders) | PV116 PV117 PV118 |
| M130 | control-character check removed from mode P | PV126 PV127 PV128 PV129 |
| M131 | the `\\` removal before the control check dropped | PV130 |
| M132 | first-component compare made case-sensitive (lower-case patterns only), and the `tgphys` call disabled | PV115 |
| M133 | hop-exhaustion kind reverted to `transcripts` | PV136 |
| M134 | mode P control-character print without `exit` | PV137 |
| M135 | cwd control-character check removed from mode P (every relative path with a control escape in cwd is denied) | PV138 PV139 |
| M65 | retired: the lib.sh `\n` decode it mutated is unreachable from test-guard; a control escape in cwd or path is denied before the registry | (PV126-PV129, PV138, K36c) |
| M125 (setup) | sed target updated to the new caller line `if tgphys "$tp" "$C"; then echo "$TK"; return; fi`; rows unchanged (PV98 PV99 PV100) | |

Failure path: fails closed. `readlink` failure and more than 8 hops deny; a control escape denies; a missing temp dir already denies by strong terms. Fails open only where it does today: config dir missing or relative.

### Gates (unpiped, rc checked, after the last edit)
`bash tests/test-toggle.sh` (T: toggle still writes readback-off) · `bash tests/test-install.sh` (I) · `bash tests/test-hooks.sh` (5-10 min, timeout 600000).

### Risks
- Per Edit/Write target: up to 64 ancestors x 2 configs x 5 `-ef` tests (was x 2). Builtins, no forks; PV135 bounds it.
- D3 denies any Edit/Write path with a control character anywhere (Q2).
- A Write through a dangling symlink to a missing config dir is not checked (out of scope; readback state cannot exist there).
- PV125 and the Linux arm of D1 are reasoned on macOS; they first run in Linux CI.
- F21 is an expected-value change to an existing row (Q1); tests are the contract, so not built without the person's OK.

### Open questions for the person
- Q1: F21 flips from "allowed (accepted fail-open)" to "deny (hook-asks)". OK?
- Q2: D3 denies control characters in every Edit/Write path, project files included. OK, or limit it (no safe narrower rule found)?
- Q3: keep `transcripts` as the deny kind when the symlink chain runs out of hops, or rename it (`symlink chain`)? No row asserts it today.
Unknown rows: none.

Decided (person, 2026-12-06): Q1 yes, F21 becomes deny (hook-asks). Q2 yes, control characters denied in every Edit/Write path. Q3 rename: hop exhaustion denies with kind `symlink chain`; add a row asserting it.
