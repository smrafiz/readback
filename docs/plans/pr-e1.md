## Plan: PR-e1 (V1 witness last word, V2 witness child line, V4 claim-check on a missing transcript, D6 refuse on a missing hook file)
Tier: T2 (trigger: `hooks/**` and `scripts/settings-merge.sh` are T2 paths in the CLAUDE.md tier map).
Planner: Opus, 2026-12-09, read-only against `e669e6f` (main). Source: `docs/plans/effect-based-guard.md` D2, D3, D4, D6, rows EB1-EB11, EB26-EB28, EB37-EB38, and its two "Decided" notes. Every claim below was checked against the code; where the source plan is wrong, it says so under "Corrections".
Decided by the person: Q1, Q2, Q4, Q5 accepted; Q3 ship V2 (U2 held on Claude Code 2.1.337). **No `onFailure` key anywhere.**

### Corrections to effect-based-guard.md (verified against the code)
- **K1. D2 says V1 "matches the toggle's own rule". It does not.** `scripts/readback-toggle.sh:72` takes the last `rb_hcmd` hit of ANY scope (`tail -n 1`) and only then checks the scope. V1 takes the last hit that fits the scope. That difference is intended. But D2's rule for project scope (`rb_hscope` only, `g` ignored) is wrong. With it, a later `/readback-off --global` or `/readback-on --global` in the same transcript would make an existing project flag untrusted. The toggle keeps that project flag: `on --global` deletes only `global` and prints `readback: still OFF (this project flag is set)` (test-toggle S1b, toggle:141-149). **Fix:** project scope considers only hits with `g` = `-`; global scope considers only `g` hits.
- **K2. D3 says the witness uuid "must appear as `"parentUuid":"<uuid>"` on a later line". As a substring check, that can be forged without any Bash write.** A tool_use input is raw nested JSON in the transcript (memory: transcript-and-path-forgery-traps; fixture `FORGE`, test-hooks:47). So an agent tool call whose input holds `"parentUuid":"u1"` is written by Claude Code itself, after the witness. **Fix:** the child line must START with `{"parentUuid":"<uuid>",` (index 1, with the comma). This depends on U2b below.
- **K3. V2 breaks every existing trusted-flag fixture.** `HL` lines carry `"parentUuid":"x"` and no fixture writes a child line. Under V2, `flagf`, `flagp`, `flagg` (test-hooks:53-55), `arm` and `trx s-a "$HOFF"` (test-toggle:63, :181), `f_i63` (test-install:670) and `r_pv41` (test-hooks:1307) all turn untrusted. Worse, rows that expect "acts" for ONE reason would then act for a second reason (no child). That makes mutation rows M103-M109, M123 and test-toggle X6 vacuous. **Fix:** every fixture that writes a witness line also writes its child line, including the rows that expect "acts" (list in "Fixture edits").
- **K4. D4 inverts two existing rows.** C10a (`transcript missing` gives none, test-hooks:302) and C10c (`transcript is a directory` gives none, :304) become blocks. This is a test-contract change that the person approved through D4. The builder changes the expected value of those two rows (never deletes them) and names them in the PR body.
- **K5. The D6 message names the wrong file for EB27.** When `lib.sh` is missing, test-guard exits 127 and the text says "test-guard.sh is missing". **Fix:** the text names both files (literal below).
- **K6. D6 changes the literals of existing rows.** S6b (test-hooks:1209-1211 expects five `|| true`), H23 (:1510), I32 (test-install:512), I40 (:529), and the fixture `expected-project.json` test-guard line (test-install:386, used byte-for-byte by I1/I1b).
- **K7. The settings-merge fallback sed (`settings-merge.sh:27`) needs a new rule, not just a new suffix.** `s, || true", || true #readback",` does not match the new PreToolUse command, so the pasted entry would carry no tag, and uninstall and `rb_dup_user` would never see it. **Fix:** tag on the layout every hooks.json command shares: `s/", "timeout"/ #readback", "timeout"/`. `rb_dup_user` (`lib.sh:29`) needs no change: the JSON line still contains the path and ` #readback"`.
- **K8. "One loop change, no new fork" (D2) is only true with a memo.** V1 must look at every hit, not stop at the first match. `rb_hscope` forks a subshell (`cd -P`, `lib.sh:166`) for each project hit. **Fix:** cache the result per cwd string, so forks = distinct cwds among the `-` hits (usually 1, the same as today).
- **K9. Some D6 cases are not covered.** bash exits 126, not 127, for an unreadable test-guard.sh or a directory in its place. Those stay fail-open (row S13). A runner PATH with no `bash` gives 127 from `sh` and is now refused; under `|| true` it was open (row S14).
- **K10. EB1-EB5 call `rb_flag_off` rc directly.** test-hooks has no lib-function harness. The rows below assert hook outcomes instead: `quiet` (rc 0, no output) or `actsask` (the ask JSON), plus the session-start notice.

### Design (smallest form that meets the rows)
- **`rb_hcmd FILE [UUID]`** (`lib.sh:125-160`):
  - When UUID is given (already validated `[A-Za-z0-9-]{1,64}` by `rb_flag_scope`), the prefilter grep becomes `grep -aF -e 'command-name>/' -e "{\"parentUuid\":\"$2\","`.
  - In awk, after the `length($0) > 262144` skip and before every other `next`, a line with `index($0, "{\"parentUuid\":\"" U "\",") == 1` prints `+`. A uuid never contains `+`.
  - The line then goes on through the normal hit tests.
  - Called with one argument (the toggle, :72), the output is byte-identical to today.
- **`rb_flag_scope`** (`:206-212`): one forward loop over `rb_hcmd "$rb_tf" "$rb_wu"`.
  - A `+` record sets `rb_hch=1` only while the last fitting hit so far is `<rb_wu> off`.
  - A hit fits when the scope is global and `g`=`g`, or the scope is project and `g`=`-` and `rb_hscope` holds (memo by cwd).
  - A fitting hit sets `rb_hl="<uuid> <kind>"` and clears `rb_hch`.
  - After the loop: `[ "$rb_hl" = "$rb_wu off" ] && [ -n "$rb_hch" ] && return 0`, else `return 2`.
- **`claim-check.sh:13`** becomes:
  `tp=$(rb_field transcript_path); [ -n "$tp" ] || exit 0`
  `[ -f "$tp" ] && [ -r "$tp" ] || { printf '%s\n' '{"decision":"block","reason":"readback cannot check this claim: the session transcript is missing (deleted?). Tell the person."}'; exit 0; }`
  Lines 7 (`stop_hook_active`), 8 (`sc_covers`) and 12 (the claim match) stay before it.
- **`hooks/hooks.json:12`** command (no `onFailure`):
  `bash \"${CLAUDE_PLUGIN_ROOT}/hooks/test-guard.sh\"; [ $? != 127 ] || { echo 'readback: a readback hook file is missing (test-guard.sh or lib.sh); restart Claude Code or reinstall readback' >&2; exit 2; }`
  Call the echoed text MSG below.
- **`hooks/test-guard.sh:6`**: `. "$(dirname "$0")/lib.sh" || exit 127`. claim-check.sh:4, gate-count.sh and session-start.sh keep `|| exit 0` (D6 is PreToolUse only).
- **Install route:**
  - settings-merge python and jq branches already append ` #readback` to every command. Result: `bash "<cr>test-guard.sh"; [ $? != 127 ] || { echo 'MSG' >&2; exit 2; } #readback`. The `#` follows a space after `}`, so it is a shell comment.
  - The fallback sed changes per K7.
  - Nothing to drop, because no `onFailure` exists.
  - install.sh is unchanged: it calls settings-merge with `hooks/hooks.json` (`install.sh:279,290`).

### Timing (cost per hook call)
- No flag file: unchanged. `rb_flag_scope` returns at `lib.sh:186`/`:188` before it reads a transcript.
- Flag present:
  - V2 adds 0 forks: one more `-e` pattern in the existing grep, and one `index()` per line that passes grep.
  - V1 adds 0 forks for global. For project it uses 1 subshell per distinct cwd among `-` hits; today it is 1 at the first match.
  - Main risk: BSD grep with two `-F` patterns on the 52 MB PV41 file. PV41 (5 runs, quiet, under 2.5 s) stays the timing gate. Result is UNKNOWN until it runs on macOS `/bin/bash`.
- V4: 0 forks (test builtins), and it runs only after a claim matched.
- D6: `[` is a builtin of the runner's `sh`, so 0 forks.

### Rows (literal)
Notation:
- `quiet` = rc 0, empty stdout. `acts` = rc 0, stdout has `"permissionDecision":"ask"` (`actsask`, test-hooks:1243).
- Hook input is `TE0` unless noted. Transcript lines use `HL KIND ARGS CWD UUID` (test-hooks:35). `CH U` = the new child line (Fixture edits).
- The project flag is written by `wflag "$PVK" "$PR" s-a <uuid>`; the global one by `wflag global 'all projects' s-a <uuid>`.
- MSG = `readback: a readback hook file is missing (test-guard.sh or lib.sh); restart Claude Code or reinstall readback`.
- Mutation rows run through `hmutall` (lib.sh copy), a new `jmut` (hooks.json copy, the S-row harness reads `$HJ`), a `tgmut` (test-guard.sh copy, same shape as `smut`), or `imut` (test-install:556).

| # | Input (literal) | Expected (literal) | Test location |
|---|---|---|---|
| PV140 | s-a: `HL off '' $PR u-off-1`, `CH u-off-1`, `HL on '' $PR u-on-1`, `CH u-on-1`; flag `w s-a u-off-1` (EB2) | acts | tests/test-hooks.sh, PV block after :1326 |
| PV141 | PV140 setup; session-start (`ss`, plugin copy) | stdout holds `$NOTE14` (:1608) and `# Readback workflow` | same |
| PV142 | PV140 + `HL off '' $PR u-off-2`, `CH u-off-2`; flag `w s-a u-off-2` (EB3) | quiet | same |
| PV143 | PV142 transcript; flag still `w s-a u-off-1` | acts | same |
| PV144 | s-a: `HL off --global $PR u-off-g`, `CH u-off-g`, `HL on '' $PR u-on-1`, `CH u-on-1`; global flag `w s-a u-off-g` (EB4) | quiet | same |
| PV145 | s-a: `HL off --global $PR u-off-g`, `CH u-off-g`, `HL on --global $PR u-on-g`, `CH u-on-g`; global flag (EB5) | acts | same |
| PV146 | s-a: `HL off '' $PR u-off-1`, `CH u-off-1`, `HL on --global $PR u-on-g`, `CH u-on-g`; project flag `w s-a u-off-1` (K1) | quiet | same |
| PV147 | s-a: `HL off '' $PR u-off-1`, `CH u-off-1`, `HL off --global $PR u-off-g`, `CH u-off-g`; project flag `w s-a u-off-1`; no global flag (K1) | quiet | same |
| PV148 | s-a: `HL off '' $PR u-off-1`, `CH u-off-1`, `HL on '' $P2 u-on-1`, `CH u-on-1` (`$P2` = `$T/p2`, :1259); project flag | quiet | same |
| PV149 | as PV148 but the on cwd is `$PR/src` | acts | same |
| PV150 | s-a: `HL off '' $PR u-off-1`, `CH u-off-1`; s-b: `HL on '' $PR u-on-1`, `CH u-on-1`; project flag `w s-a u-off-1` | quiet (documented residual: an `on` in another session does not undo the witness) | same |
| PV151 | s-a: `HL off '' $PR u-off-1` only; project flag (EB6) | acts | same |
| PV152 | s-a: `HL off '' $PR u-off-1`, `CH u-off-1` (EB7) | quiet | same |
| PV153 | s-a: `CH u-off-1`, then `HL off '' $PR u-off-1` (child earlier only) | acts | same |
| PV154 | s-a: `HL off '' $PR u-off-1`, `CH u-off-10` (prefix collision) | acts | same |
| PV155 | s-a: `HL off '' $PR u-off-10`, `CH u-off-1`; flag `w s-a u-off-10` | acts | same |
| PV156 | s-a: `HL off '' $PR u-off-1` with its `"parentUuid":"x"` replaced by `"parentUuid":"u-off-1"` (self-parented), nothing after | acts | same |
| PV157 | s-a: `HL off …u-off-1`, then `{"parentUuid":"x","isSidechain":false,"type":"user","message":{"role":"user","content":"see \"parentUuid\":\"u-off-1\", here"},"uuid":"u-2","cwd":"$PR","sessionId":"s-a"}` | acts | same |
| PV158 | s-a: `HL off …u-off-1`, then `$FORGE` with its input replaced by `{"parentUuid":"u-off-1","command":"true"}` (nested, raw JSON) | acts (K2) | same |
| PV159 | s-a: `HL off …u-off-1`, then the truncated line `{"parentUuid":"u-off-1"` | acts | same |
| PV160 | s-a: `HL off …u-off-1`, then `CH u-off-1` padded inside its text to 262200 bytes | acts (over the per-line cap, ignored) | same |
| PV161 | s-a: `HL off …u-off-1`; s-b: `CH u-off-1`; flag `w s-a u-off-1` | acts | same |
| PV162 | `HL off …u-off-1`, `CH u-off-1`; flag file `$PR\nw s-a\n` (empty uuid) | acts, empty stderr | same |
| PV163 | as PV162, flag uuid = 65 × `a`, transcript uses the same 65-char uuid | acts | same |
| PV164 | s-a: `$HOFFG` only (no child); global flag `w s-a u-off-g` | acts | same |
| TW23 | `fresh; arm; tg off`; then append `HL on "" $P u-on-1` and `CH u-on-1` to s-a (person typed /readback-on, flag left in place); `tg status` | rc 0; stdout holds `readback: ON (an off flag for this project has no person-typed /readback-off record: ignored)` | tests/test-toggle.sh after :202 |
| C10a (changed) | `stop 'Done.' '' "$T/tr/missing.jsonl"` | blocks, reason holds `the session transcript is missing` | tests/test-hooks.sh:302 |
| C10c (changed) | `stop 'Done.' '' "$T/tr"` (a directory) | blocks, same text | :304 |
| C140 | `{"hook_event_name":"Stop","session_id":"s","transcript_path":"$T/tr/gone.jsonl","last_assistant_message":"Done."}` (EB8) | stdout exactly `{"decision":"block","reason":"readback cannot check this claim: the session transcript is missing (deleted?). Tell the person."}`, rc 0, empty stderr | tests/test-hooks.sh C block after :324 |
| C141 | C140 + `"stop_hook_active":true` (EB9) | quiet | same |
| C142 | C140 with message `Looking into it.` (EB10) | quiet | same |
| C143 | C140 with `"transcript_path":""` (EB11) | quiet | same |
| C144 | transcript file exists, `chmod 000` (skip as root) | blocks `the session transcript is missing` | same |
| C145 | `transcript_path` is a dangling symlink | blocks, same text | same |
| C146 | `transcript_path` is a symlink to `trn "$U" "$E"` output | blocks `no command ran after the last edit` (followed, as today) | same |
| C147 | `transcript_path` JSON `$T/tr/a\"b.jsonl`; file `a"b.jsonl` exists with `trn "$U" "$E"` | blocks `the session transcript is missing` (accepted false block: `rb_field` keeps the escape; real paths have no quote) | same |
| C148 | C140 input, READBACK.md moved away | quiet | same |
| C149 | C140 input, `flagp` | quiet | same |
| C150 | C140 input, `cov s1 'claim-evidence-gate'`, `session_id` s1 | quiet | same |
| S6b (changed) | `grep '"command"' hooks/hooks.json` | 5 commands; 4 hold `\|\| true`; the PreToolUse one ends `[ $? != 127 ] \|\| { echo 'MSG' >&2; exit 2; }`; 5 hold `CLAUDE_PLUGIN_ROOT}/hooks/`; `grep -c onFailure` = 0 | tests/test-hooks.sh:1209-1211 |
| S7 | PreToolUse command from hooks.json, `CLAUDE_PLUGIN_ROOT=$T/empty /bin/sh -c "$c"`, stdin TE0 (EB26) | rc 2, stdout empty, stderr exactly MSG | tests/test-hooks.sh after :1212 |
| S8 | `cp -R hooks $T/hc; rm $T/hc/lib.sh`; `bash $T/hc/test-guard.sh` < TE0 | rc 127, stdout empty | same |
| S9 | S8 copy through the command, `CLAUDE_PLUGIN_ROOT=$T/hc` (EB27) | rc 2, stderr MSG | same |
| S10 | `$T/hc` with lib.sh `chmod 000` (skip as root), through the command | rc 2, stderr MSG | same |
| S11 | `$T/hc/lib.sh` with the line `if` appended, test-guard direct | rc 127 (UNKNOWN U9) | same |
| S12 | `$T/hc/test-guard.sh` with `echo "$rb_undefined_x"` inserted after line 7, through the command (EB28) | rc 0, stdout empty | same |
| S13 | `$T/hc/test-guard.sh` `chmod 000`, through the command | rc 0 (bash 126: fail open kept, K9) | same |
| S14 | the command with `PATH=$T/nobash` (no `bash`), `/bin/sh -c` | rc 2, stderr ends with MSG | same |
| S15 | the command, `CLAUDE_PLUGIN_ROOT=$ROOT`, stdin TE0 | rc 0, stdout ask JSON with `removes 1 assertion` | same |
| H23 (changed) | `cmdof test-guard` (install route) | holds `"$CLAUDE_PROJECT_DIR/.claude/hooks/readback/test-guard.sh"; [ $? != 127 ] \|\| { echo 'MSG' >&2; exit 2; } #readback` | tests/test-hooks.sh:1510 |
| H57 | `mv $PD/.claude/hooks/readback/test-guard.sh` away; `shrun test-guard "$PE"`, then move it back | rc 2, stderr MSG | after :1514 |
| I1/I1b (fixture) | `expected-project.json` test-guard command = `bash \"$CLAUDE_PROJECT_DIR/.claude/hooks/readback/test-guard.sh\"; [ $? != 127 ] \|\| { echo 'MSG' >&2; exit 2; } #readback` | `cmp` equal, python3 and jq (EB37) | tests/test-install.sh:386 |
| I32 (changed) | grep in `$CC/settings.json` | `"${CLAUDE_CONFIG_DIR:-$HOME/.claude}/hooks/readback/test-guard.sh\"; [ $? != 127 ]` and ` exit 2; } #readback"` | :512 |
| I40 (changed) | no python3/jq install output | holds `readback/test-guard.sh\"; [ $? != 127 ]` and `exit 2; } #readback", "timeout": 5` | :529 |
| I69 | `settings-merge.sh add $B/s.json hooks/hooks.json 'R/'` (python3), then jq | `grep -c onFailure` = 0; `grep -c ' #readback"'` = 5 (EB37) | tests/test-install.sh after :551 |
| I70 | `PATH=$NE settings-merge.sh add $B/s.json hooks/hooks.json 'R/'` | rc 4; stdout has 5 lines matching ` #readback", "timeout"`; 0 `onFailure` (EB38) | same |
| I71 | I69 add, then `settings-merge.sh remove $B/s.json` | `grep -c '#readback'` = 0; a foreign `#supercharger` hook kept | same |
| M235 | hmutall: V1 loop back to "any matching off returns 0" | PV140 PV143 PV145 PV149 fail | tests/test-hooks.sh mutation block :1664 |
| M236 | hmutall: global scope accepts non-`g` hits | PV144 fails | same |
| M237 | hmutall: project scope accepts `g` hits | PV146 PV147 fail | same |
| M238 | hmutall: `rb_hscope` skipped for `on` hits | PV148 fails | same |
| M239 | hmutall: `+` records ignored (V2 off) | PV151 PV153 PV154 PV155 PV156 PV159 PV161 PV164 fail | same |
| M240 | hmutall: child test `index(...) == 1` becomes `index(...) > 0` | PV158 fails | same |
| M241 | hmutall: child pattern loses the trailing `,` | PV159 fails | same |
| M242 | hmutall: child pattern loses `",` (prefix match) | PV154 fails | same |
| M243 | hmutall: `+` sets `rb_hch` whatever the last hit | PV153 PV156 fail | same |
| M244 | hmutall: child test moved above the 262144 cap | PV160 fails | same |
| M245 | claim-check copy: V4 back to `\|\| exit 0` | C140 C144 C145 C10a C10c fail | same, `cmut` (like `smut`) |
| M246 | claim-check copy: V4 block moved above line 12 | C142 fails | same |
| M247 | claim-check copy: `[ -n "$tp" ] \|\| exit 0` removed | C143 fails | same |
| M248 | jmut: hooks.json command back to `\|\| true` | S7 S9 S14 fail | same |
| M249 | jmut: `!= 127` becomes `= 0` (refuse on any failure) | S12 S13 fail | same |
| M250 | tgmut: test-guard.sh:6 back to `\|\| exit 0` | S8 S9 S10 fail | same |
| X35 | imut: settings-merge.sh:27 sed left as `s, \|\| true", …` | I70 fails | tests/test-install.sh :631 block |

Count: 74 rows. That is 25 PV, 1 TW, 13 C (2 changed), 10 S (1 changed), 2 H (1 changed), 6 I (3 changed), 16 M and 1 X.

### Fixture edits (needed for V2; without them existing rows fail or mutants survive)
- Add `CH() { printf '%s\n' '{"parentUuid":"'"$1"'","isSidechain":false,"type":"user","message":{"role":"user","content":[{"type":"text","text":"skill body"}]},"isMeta":true,"uuid":"c-'"$1"'","timestamp":"2026-12-03T10:00:01.000Z","cwd":"'"$PR"'","sessionId":"s-a"}'; }` to tests/test-hooks.sh and tests/test-toggle.sh (`$P` there).
- tests/test-hooks.sh:
  - `flagf` (:53) and `flagg` (:55) append `CH u-off-1` / `CH u-off-g`.
  - `r_pv5`, `r_pv6`, `r_pv7`, `r_pv10`, `r_pv11`, `r_pv13`, `r_pv41`, `r_pv90` (:1297-1325) get `CH <their uuid>` after the witness line. PV13/PV41 append it after `$HOFF`; PV90 appends `CH u-forged-1`.
  - Other `trx s-a "$HOFF"` and `trxa` rows: `r_h54`, `r_h54b` (:1274-1275), :917 P42.
- tests/test-toggle.sh:
  - `arm` (:63) writes `CH u-off-1` / `CH u-off-g` after each line.
  - Every `trx s-a "$HOFF"` (or `HU14`, `HOFFG`, `FORGE*`) row whose status/hook outcome is a trusted flag, or whose mutation partner tests a single filter.
- tests/test-install.sh `f_i63` (:670) appends the child line.
- Rule for the builder: every fixture that writes a witness also writes its child line. The only exceptions are the rows above whose point is the missing or wrong child (PV151, PV153-PV161, PV164).

### Files touched
- `hooks/lib.sh`: :125-160 (`rb_hcmd`, header comment :125-128), :178-213 (`rb_flag_scope`, header comment :178-181).
- `hooks/claim-check.sh`: :13.
- `hooks/test-guard.sh`: :6.
- `hooks/hooks.json`: :12.
- `scripts/settings-merge.sh`: :27.
- `tests/test-hooks.sh`, `tests/test-toggle.sh`, `tests/test-install.sh`: rows and fixtures above.
- Docs:
  - `docs/hooks.md:47` (the witness also needs to be the last `/readback-on|off` for its scope in that transcript, plus a later line naming it as parent).
  - `docs/hooks.md:49` 'Not closed' becomes: a `/readback-on` typed in a different session does not undo an old witness; a forged witness plus a forged child line appended to a transcript (two lines, a write under the config directory) still counts.
  - `docs/hooks.md:40` upgrade note (real transcripts already hold the child line, so existing flags stay trusted, given U2b).
  - `docs/hooks.md:6` claim-check: a claim with the transcript missing blocks.
  - `docs/enforcement.md:139` test-guard row: a missing test-guard.sh or lib.sh refuses every tool call (exit 2).
  - `docs/enforcement.md:146` claim-check limits: missing transcript blocks; empty path passes.
  - `docs/enforcement.md:158` add V1/V2 and D6.
- No change: `scripts/readback-toggle.sh` (one-argument `rb_hcmd` unchanged), `install.sh`, `.github/**`, session-start.sh, gate-count.sh, `rb_dup_user`.

Gates (unpiped, check rc; macOS `/bin/bash` 3.2 and Linux bash in CI):
- `bash tests/test-hooks.sh` (timeout 600000, about 234 s)
- `RB_HOOKS_DIR=<install copy> bash tests/test-hooks.sh` if CI runs it
- `bash tests/test-toggle.sh`
- `bash tests/test-install.sh`

Failure path:
- **V1/V2: closed toward "readback ON"** (a doubtful witness, malformed line, missing child, oversized line or transcript gives `return 2`, so the guards act). A real child that is late on disk can only delay the off (U10).
- **V4: closed on a claim** (missing, unreadable or non-regular transcript gives a block). Open on an empty or absent path, `stop_hook_active`, no READBACK.md, a trusted flag, or Supercharger covers.
- **D6:** closed for a missing test-guard.sh, lib.sh, unreadable lib.sh, or no `bash` (rc 2 + MSG). Open for script errors and 126 (unreadable test-guard.sh, a directory), as today. A timeout is left to Claude Code (no `onFailure`; the 2.1.329+ default refusal comes from the research note and is unverified here).

Unknown rows:
- **U2b (blocks the build):** does the real child line (the skill expansion after a person-typed `/readback-off`) START with `{"parentUuid":"<witness uuid>",`? Person check on the U2 sample: `grep -c '^{"parentUuid":"<uuid>",' <transcript>` must be ≥ 1. If not, V2 as designed rejects every real flag (the off switch stops working). Depends: PV151-PV164, M239-M244, all CH fixtures.
- **U4:** a plugin update that removes the old `CLAUDE_PLUGIN_ROOT` mid-session turns every tool call into rc 2 until restart. Depends: S7 (the command is proven; the live effect is not), H57 (`install.sh` re-copy window).
- **U6:** under Claude Code's hook runner, does a missing script give `$?` 127 to the tail, and is a PreToolUse exit 2 with stderr shown and the call refused? Depends: S7, S9, S10, S14, H57.
- **U9:** does `.` of a lib.sh with a syntax error return non-zero (so `|| exit 127` runs) on bash 3.2 and 5, or does bash exit 2 itself (then fail open)? Depends: S11.
- **U10:** is the child line on disk before the first hook call after `readback-toggle.sh off`? If late, readback shows ON plus the untrusted-flag notice until it lands. No automated row; live check.
- PV41 timing with the extra grep pattern on BSD grep: run it, do not assume it passes.

Open question for the person (default in brackets): treat bash rc 126 (unreadable test-guard.sh or a directory in its place) like 127? [No: scope decided as 127 only; S13 documents it.]

### Issues
- NOT DONE: plan only; nothing built, no gate run.
- UNKNOWN: U2b decides whether V2's anchor is right; build V2 only after the person runs the one-line grep.
- RISK: D6 makes a missing hook file, a missing `bash`, or a plugin update mid-session (U4) refuse every tool call.
- RISK: V2 is a raised bar only (two forged lines appended by Bash); same-uid threat model.
- RISK: C147 accepted false block for a transcript path holding `"` or `\`.
- RISK: K3 fixture sweep is wide (three suites); a missed fixture shows as a failing row or a surviving mutant, not silently.
