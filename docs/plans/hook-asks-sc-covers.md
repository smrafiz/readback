## Plan: test-guard records its asks in Supercharger's hook-asks registry; sc_covers treats a missing covers file as "nothing covered"
Tier: T2 (trigger: hooks/test-guard.sh and hooks/lib.sh are guard logic; untrusted payload fields `session_id`, `file_path` and `cwd` become a filesystem path and file content)

Planner: Opus, 2026-12-01, against `c8e0341` (branch fix/hook-asks-sc-covers). Baseline: `bash tests/test-hooks.sh` rc 0, 892/0.
Closes the two NOT DONE items in `.claude/handoff-57e944f9-…md` and docs/plans/research-guards.md "sc_covers fallback". Must merge before PR2.

### Supercharger contract (read from the installed SC 4.5.0, `~/.claude/supercharger/lib/utils.sh:12` `VERSION="4.5.0"`)
- Registry reader: `hooks/lib-smart-approve.sh:270-301`. File `${CLAUDE_CONFIG_DIR:-$HOME/.claude}/hook-asks/${sid//[^A-Za-z0-9_-]/}` (:282). Note `_` is kept here; the covers file's sanitiser drops it (`lib-readback-covers.sh:5,91`).
- Read only when sid and path are non-empty and the file is non-empty (`-s`, :283). Over 65536 bytes: not read, every Write/Edit is declined = normal prompt (:291).
- Line = `<tool><TAB><path>`. It declines when the content, with `\n` added both ends, contains `\n<line>\n` (:296-299) for two spellings: the payload's `file_path // notebook_path` as `jq -r` gives it (verbatim, :273-274) and the normalised absolute one (`~` expanded :44-47 of lib-toolpath.sh, relative joined to payload `cwd // workspace.current_dir`, `.`/`..`/empty segments collapsed, no symlink resolution, :284-290). `keep<TAB>` prefix = declined even under `/sc-autopilot full` (:297). CR is stripped from the file (:295) and from the path (:272).
- Tools covered: Write, Edit, MultiEdit, NotebookEdit only (:9, :270).
- Who creates the dir: nobody in SC (only reads and deletes). Cleanup: `hooks/session-end.sh:71` removes the session's file when sid ≠ `default`. No mode is checked.
- Covers writer: `hooks/lib-readback-covers.sh:91` writes `$HOME/.claude/readback-covers/<sid>` (ignores CLAUDE_CONFIG_DIR), temp + `mv` (:98-100), from `hooks/project-config.sh:463-469` only when READBACK.md exists.

### Design (builder may change the shape, not the rows)
- lib.sh `rb_ask_reg TOOL` (one caller now; PR3's Edit arm will reuse it). test-guard.sh calls it after `[ -n "$w" ] || exit 0`, before the `printf`, as `rb_ask_reg "$tn" >/dev/null 2>&1`, so allow, stand-down and every early exit never reach it.
- sid = `rb_field session_id | tr -cd 'A-Za-z0-9_-'`; empty → return. cfg = `${CLAUDE_CONFIG_DIR:-$HOME/.claude}`; HOME unset and CLAUDE_CONFIG_DIR unset/empty → return; cfg not `/`-absolute or not an existing dir → return (never create the config dir).
- Dir `$cfg/hook-asks`: a symlink → return; missing → `mkdir -m 700` (not `-p`); not a dir afterwards → return. File `$dir/$sid`: a symlink, or exists and not a regular file → return; `wc -c` ≥ 65536 → return.
- Path: decode the still-escaped `rb_field file_path` in one awk pass, left to right: `\\`→`\`, `\"`→`"`, `\/`→`/`, `\t`→TAB, `\n`→LF, `\r`→dropped (SC strips CR on both sides); `\b`, `\f`, `\u` → no line at all. Line 1 = `<tool><TAB><decoded>`. Line 2, only when decoded starts with neither `/` nor `~` and payload `cwd` (decoded the same way) starts with `/`: `<tool><TAB><cwd>/<decoded>` with `.`/`..`/empty segments collapsed as SC does. No symlink resolution.
- Dedup with SC's own test: read the file (≤ 64 KB) and skip a line when `\n<content>\n` already contains `\n<line>\n`.
- Append under `umask 077` with one `printf '%s\n' … >> "$f"` per line set (O_APPEND; lines are well under PIPE_BUF).
- sc_covers: drop the fallback. `[ -n "$rb_sid" ] || return 1; grep -qxF "$1" "$rb_cf" 2>/dev/null`. The `failure-tracker` special case and the env, disabled-marker and settings greps go (the SC writer already applies them, lib-readback-covers.sh:57-82).

### Helpers (tests/test-hooks.sh)
`ep SID PATH [TOOL] [CWD]` = `{"session_id":"SID","cwd":"CWD","tool_name":"TOOL","tool_input":{"file_path":"PATH","old_string":"assert x","new_string":"pass"}}` (TOOL default Edit; SID and CWD keys left out when the argument is `-`). `R` = `$T/cfg/hook-asks/s1`. `<TAB>` and `<LF>` are literal bytes; expected file contents are compared with `cmp` against a `printf` of the literal. `tp` = `$T/p/tests/test_a.py` (holds `assert x == 1\nassert y == 2\n` for Write rows). `—` = rc 0, empty stdout. "ask" = `asks NAME "removes 1"` (or the reason shown). Every K row also checks rc 0 and an empty `$T/err`.

| # | Input (literal) | Expected (literal) | Test location |
|---|---|---|---|
| K1 | `ep s1 "$tp"` | ask `removes 1`; `R` = `Edit<TAB>$T/p/tests/test_a.py<LF>` | tests/test-hooks.sh, new "K: hook-asks" block after A2d |
| K2 | MultiEdit, `session_id` s1, `file_path` `$tp`, edits `assert a`→`pass`, `assert b`→`pass` | ask `removes 2`; `R` = `MultiEdit<TAB>$T/p/tests/test_a.py<LF>` | same |
| K3 | Write, s1, `$tp`, content `pass` (tp holds 2 asserts) | ask `removes 2`; `R` = `Write<TAB>$T/p/tests/test_a.py<LF>` | same |
| K4 | `{"session_id":"s1","tool_name":"NotebookEdit","tool_input":{"notebook_path":"$T/p/tests/a.ipynb","new_source":"pass"}}` | —; `$T/cfg/hook-asks` does not exist | same |
| K5 | `ep s1 "$tp"` with old `assert x`, new `assert x\nassert y` (allow) | —; `$T/cfg/hook-asks` does not exist | same |
| K6 | `ep s1 "$T/p/src/contest.py"` | —; no `$T/cfg/hook-asks` | same |
| K7 | K1 with `cov s1 'test-integrity-guard\n'` (stand-down) | —; no `$T/cfg/hook-asks` | same |
| K8 | K1 with `READBACK_HOOKS=0` | —; no `$T/cfg/hook-asks` | same |
| K9 | `ep - "$tp"` (no `session_id` key) | ask `removes 1`; no `$T/cfg/hook-asks` | same |
| K10 | `ep '' "$tp"` | ask; no `$T/cfg/hook-asks` | same |
| K11 | `ep '../../x' "$tp"` | ask; `$T/cfg/hook-asks/x` = `Edit<TAB>$T/p/tests/test_a.py<LF>`; `$T/x` and `$T/cfg/x` do not exist | same |
| K12 | `ep 'a/b' "$tp"` | ask; file `$T/cfg/hook-asks/ab` exists; no `$T/cfg/hook-asks/a` | same |
| K13 | `ep '..' "$tp"` | ask; no `$T/cfg/hook-asks` | same |
| K14 | `ep 's_1-A' "$tp"` | ask; `$T/cfg/hook-asks/s_1-A` exists (underscore kept, as SC lib-smart-approve.sh:282) | same |
| K15 | `ep 's1\"x' "$tp"` (escaped quote in the JSON) | ask; `$T/cfg/hook-asks/s1x` exists | same |
| K16 | K1 with `CLAUDE_CONFIG_DIR=` (empty), `$T/home/.claude` exists | ask; `$T/home/.claude/hook-asks/s1` = `Edit<TAB>$T/p/tests/test_a.py<LF>`; no `$T/cfg/hook-asks` | same |
| K17 | K1 run with `env -u CLAUDE_CONFIG_DIR` | same as K16 | same |
| K18 | K1 with `CLAUDE_CONFIG_DIR="$T/my cfg"` (exists) | ask; `$T/my cfg/hook-asks/s1` = the K1 line | same |
| K19 | K1 with `CLAUDE_CONFIG_DIR="$T/nocfg"` (missing) | ask; `$T/nocfg` does not exist | same |
| K19b | K1 with `CLAUDE_CONFIG_DIR=cfg` (relative), run from `$T` | ask; `$T/cfg/hook-asks` does not exist | same |
| K20 | K1 with `env -u HOME -u CLAUDE_CONFIG_DIR` | ask; rc 0; `$T/err` empty | same |
| K21 | K1, `$T/cfg/hook-asks` missing | `ls -ld $T/cfg/hook-asks \| cut -c1-10` = `drwx------`; `ls -l R \| cut -c1-10` = `-rw-------` | same |
| K22 | K1, `$T/cfg/hook-asks` pre-made mode 755 with `R` = `Write<TAB>/a<LF>` | ask; mode still `drwxr-xr-x`; `R` = `Write<TAB>/a<LF>Edit<TAB>$T/p/tests/test_a.py<LF>` | same |
| K22b | K1, `R` = `Write<TAB>/a` with no trailing LF | ask; `R` = `Write<TAB>/a<LF>Edit<TAB>$T/p/tests/test_a.py<LF>` | same |
| K23 | K1, `$T/cfg/hook-asks` mode 500 (skip when `id -u` = 0) | stdout equals the K44 literal; `jvalid "$OUT"`; `$T/err` empty; no `R` | same |
| K24 | K1, `$T/cfg/hook-asks` is a regular file containing `x` | ask; `$T/cfg/hook-asks` still = `x` | same |
| K25 | K1, `R` is a symlink to `$T/target` (holds `t<LF>`) | ask; `$T/target` = `t<LF>` | same |
| K26 | K1, `$T/cfg/hook-asks` is a symlink to `$T/else` (empty dir) | ask; `$T/else` empty | same |
| K27 | K1, `R` is a FIFO (`mkfifo`) | ask; rc 0; elapsed under 2000 ms | same |
| K28 | K1, `R` holds 65536 bytes of `x` (no LF) | ask; `wc -c < R` = 65536; under 1000 ms | same |
| K29 | `ep s1 'tests/test_a.py' Edit "$T/p"` | ask; `R` = `Edit<TAB>tests/test_a.py<LF>Edit<TAB>$T/p/tests/test_a.py<LF>` | same |
| K30 | `ep s1 'tests/test_a.py' Edit -` (no `cwd`) | ask; `R` = `Edit<TAB>tests/test_a.py<LF>` | same |
| K30b | `ep s1 '~/tests/test_a.py' Edit "$T/p"` | ask; `R` = `Edit<TAB>~/tests/test_a.py<LF>` | same |
| K30c | `ep s1 './sub/../tests/test_a.py' Edit "$T/p/"` | ask; `R` = `Edit<TAB>./sub/../tests/test_a.py<LF>Edit<TAB>$T/p/tests/test_a.py<LF>` | same |
| K31 | `ep s1 "$T/p/src/../tests/./test_a.py"` | ask; `R` = `Edit<TAB>$T/p/src/../tests/./test_a.py<LF>` (absolute: verbatim only) | same |
| K32 | `ln -s "$T/p" "$T/lnk"`; `ep s1 "$T/lnk/tests/test_a.py"` | ask; `R` = `Edit<TAB>$T/lnk/tests/test_a.py<LF>` (not resolved) | same |
| K33 | `ep s1 'tests/a\"b_test.go'` | ask; `R` = `Edit<TAB>tests/a"b_test.go<LF>` | same |
| K34 | `ep s1 'tests/a\\\\b_test.go'` (JSON `\\`) | ask; `R` = `Edit<TAB>tests/a\b_test.go<LF>` (one backslash) | same |
| K35 | `ep s1 'tests/a\\tb_test.go'` (JSON `\t`) | ask; `R` = `Edit<TAB>tests/a<TAB>b_test.go<LF>` | same |
| K36 | `ep s1 'tests/x\\nWrite\\t/etc/hosts_test.go'` (JSON `\n`, `\t`) | ask; `R` = `Edit<TAB>tests/x<LF>Write<TAB>/etc/hosts_test.go<LF>` (injection adds a decline only) | same |
| K36b | K36 with `R` pre-filled `Write<TAB>/etc/hosts_test.go<LF>` | ask; `R` = `Write<TAB>/etc/hosts_test.go<LF>Edit<TAB>tests/x<LF>Write<TAB>/etc/hosts_test.go<LF>` (dedup uses SC's whole-line match, not `grep -F`) | same |
| K37 | `ep s1 'tests/a\\rb_test.go'` (JSON `\r`) | ask; `R` = `Edit<TAB>tests/ab_test.go<LF>` | same |
| K38 | `ep s1 'tests/a\\u0007_test.go'` | ask; no `R` (accepted fail-open) | same |
| K39 | K1 twice | `R` = one line, `Edit<TAB>$T/p/tests/test_a.py<LF>` | same |
| K40 | K1, then `ep s1 "$T/p/tests/test_b.py"` | `R` = `Edit<TAB>$T/p/tests/test_a.py<LF>Edit<TAB>$T/p/tests/test_b.py<LF>` | same |
| K41 | 20 background runs of `ep s1 "$T/p/tests/test_$i.py"`, i=0..19, then `wait` | `wc -l < R` = 20; `grep -c "^Edit<TAB>$T/p/tests/test_[0-9]*\.py\$" R` = 20 | same |
| K42 | K1 timed | under 1000 ms | same |
| K43 | whole K block under `RB_HOOKS_DIR=<install.sh copy>` (existing installed-copy run) | same results | existing installed-copy pass |
| K44 | K1 stdout | exactly `{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"readback: this edit to test_a.py removes 1 assertion(s). Tests are the contract: confirm only if a person asked for this test change."}}` | same |
| K45 | G21, G21b (9 MB / 3 MB payload, no session_id) | unchanged: —, under 4000 ms; no `$T/cfg/hook-asks` | existing rows |
| K46 | CI matrix | ubuntu (GNU) and macos (BSD awk 20200816) jobs rc 0 | `.github/workflows` CI, no change |
| V1 | `cov s1 'test-integrity-guard\n'`; `ep s1 "$tp"` | — | tests/test-hooks.sh, new "V: covers" block after the K block |
| V2 | `cov s1 'claim-evidence-gate\n'`; `ep s1 "$tp"` | ask `removes 1` (A2d, unchanged) | existing A2d |
| V3 | no covers file; `sc_reg test-integrity-guard`; `ep s1 "$tp"` | ask `removes 1` | new |
| V4 | no covers file; `$T/cfg/settings.json` `{"enabledPlugins":{"supercharger@claude-supercharger": true}}`; `ep s1 "$tp"` | ask `removes 1` | new |
| V5 | `cov s1 'test-integrity-guard\n'`; `ep - "$tp"` (no sid) | ask `removes 1` | new |
| V6 | `cov s1 ''`; `sc_reg test-integrity-guard` | ask (A2a, unchanged) | existing A2a |
| V7 | `cov s1 'test-integrity-guard\n'`, `chmod 000` (skip when root) | ask `removes 1` | new |
| V8 | `mkdir -p $T/home/.claude/readback-covers/s1` (a dir) | ask `removes 1` | new |
| V9 | `cov s1` with each of `test-integrity-guard\r\n`, ` test-integrity-guard\n`, `test-integrity-guard-x\n`, `# test-integrity-guard\n`, 3 bytes `\0\377\n` | ask `removes 1` for each | new |
| V10 | `cov s1 'test-integrity-guard'` (no final LF) | — | new |
| V11 | `cov s1 'test-integrity-guard\n'` only under `$T/cfg/readback-covers/s1`, not `$T/home/.claude/…` | ask `removes 1` (reader path is `$HOME/.claude`, SC lib-readback-covers.sh:91) | new |
| V12 | `cov s1 'test-integrity-guard\n'` and `SUPERCHARGER_TEST_INTEGRITY_GUARD=0` | — (the file wins, as today) | new |
| V13 | `cov s1 'test-integrity-guard\n'` and `.supercharger-disabled` marker | — (the file wins; `/sc off` empties the file) | new |
| V14 | G14: `sc_reg test-integrity-guard`, no covers file, no sid | ask `removes 1` (was —) | G14 row, expectation flips |
| V15 | G15: plugin enabled, no covers file | ask `removes 1` (was —) | G15 row, flips |
| V16 | G16-G19 | ask `removes 1` (unchanged) | existing |
| V17 | C16: `sc_reg claim-evidence-gate`, no covers file, `stop 'Done, tests pass.'` | block `no command ran after the last edit` (was —) | C16 row, flips |
| V18 | `cov s1 'claim-evidence-gate\n'`; C16 payload with `"session_id":"s1"` | — | new |
| V19 | A2b (`sc_reg failure-tracker`, no covers) / N15 (covers lists it) / A2c (`../x` → covers/x) | handoff / — / — (unchanged) | existing |
| V20 | S4: plugin enabled, no covers file, `ss` | stdout byte-equal to `$RT` (rule only; was rule plus note); rename "S4 plugin enabled, no covers file: rule only" | S4 row, flips |
| V21 | S1, S2a, S2b, S3 | unchanged | existing |
| V22 | `readback-toggle.sh status` with `sc_reg test-integrity-guard` (no stdin, no sid) | no `Supercharger covers:` line | tests/test-toggle.sh, new row (see Q1) |
| V23 | SC < 4.5.0 shape: no covers file, `sc_reg test-integrity-guard` + plugin enabled | ask `removes 1` (readback and SC both ask: accepted double prompt) | same as V3/V4, named "V23 SC before 4.5.0" |
| V24 | SC ≥ 4.5.0: real writer, SC1-SC8 | unchanged pass | tests/test-supercharger.sh |
| V25 | SC9 mutation | sed retargeted at the new `grep -qxF` line (e.g. `s/grep -qxF "\$1"/false \&\& grep -qxF "$1"/`); SC1 must fail | tests/test-supercharger.sh SC9 (mutation target moves, row meaning unchanged) |
| M59 | `gmut`: the `rb_ask_reg` call in test-guard.sh replaced by `:` | K1 K2 K3 fail | gmut block |
| M60 | `hmut`: sid `tr -cd 'A-Za-z0-9_-'` removed in rb_ask_reg | K11 K12 fail | hmut block |
| M61 | `hmut`: dedup test removed | K39 fails | hmut block |
| M62 | `hmut`: symlink test on the file removed | K25 fails | hmut block |
| M63 | `hmut`: 65536 size test removed | K28 fails | hmut block |
| M64 | `gmut`: call moved above `[ -n "$w" ] \|\| exit 0` | K5 fails | gmut block |
| M65 | retired after timing-stability D5 (unreachable: a control escape in path or cwd is denied before rb_ask_reg; see the M65 note in tests/test-hooks.sh) | — | — |
| M66 | `hmut`: sc_covers returns 0 when the file is missing | V3 V4 V14 fail | hmut block |
| M67 | `hmut`: sc_covers `-x` dropped from grep | V9 (`test-integrity-guard-x`, `# test-…`) fails | hmut block |
| M68 | `hmut`: the LF written before readback's line removed | K22b fails | hmut block |

Failure path:
- Registry write (K19-K28, K38, any error): fails open for the registry only, because the write is advice to another tool's auto-approve; on any doubt readback writes nothing, never delays (FIFO, size cap) and never changes its own ask JSON or rc. Worst case: smart-approve auto-approves that one asked Edit/Write when SC's test-integrity-guard is off and smart-approve is on, which is today's behaviour.
- Tab/newline/`keep<TAB>` in the path (K35-K36b): fails closed, because written raw they can only add declines (more prompts), and raw is the only form SC's verbatim match accepts.
- Oversize registry (K28): fails closed, because SC declines every Write/Edit above 65536 bytes (lib-smart-approve.sh:291).
- sc_covers, covers file missing / empty / unreadable / a dir / malformed / no sid (V3-V11, V14-V17, V20, V23): fails closed (readback's guard stays on), because the covers file is the only source of truth for what SC runs; the cost is a double prompt when SC also asks (SC < 4.5.0, or an SC install whose writer did not run).
- Guards that stand down after the change: test-guard only with `test-integrity-guard`, claim-check only with `claim-evidence-gate`, gate-count only with `failure-tracker`, each listed in `$HOME/.claude/readback-covers/<sid>` for this payload's sid. With no file: none stands down. session-start notes only what the file lists.

Unknown rows:
- U1 (no row; accepted 2026-12-02: one live check, SC 4.5.0 + readback, headless, done by the person, is a merge condition): live end-to-end, SC 4.5.0 smart-approve on and test-integrity-guard off, readback asks on an Edit, the PermissionRequest is not auto-approved. Also assumed, not checked: PermissionRequest carries the same `session_id` and `file_path` spelling as PreToolUse (a PreToolUse `updatedInput` rewrite would break the verbatim line; line 2 covers only relative paths).
- U2 (V23/V24; accepted 2026-12-02, one doc line added in docs/enforcement.md: plugin-only SC installs may not write the covers file, readback stays on, double prompts): whether SC's covers writer (project-config.sh) runs in a plugin-only SC install. The only plugin copy here is `~/.claude/plugins/cache/claude-supercharger/…/2.16.2` (pre-4.5.0). If it does not, plugin-only SC users get double prompts (fail-closed).
- U3 (K41; accepted 2026-12-02, out of scope): append atomicity on network filesystems; tested on local disk only.
- U4 (accepted 2026-12-02): Windows / Git Bash not tested (no CI job).

Open question for the person:
- Q1 (decided 2026-12-02: delete, done in this PR; V22 checks): `scripts/readback-toggle.sh:159-160` (`status`) calls sc_covers with no payload, so after this change it never prints `Supercharger covers:`. Delete those two lines in this PR (V22 then checks the line is gone), or leave them dead? Planner's default: delete.

Out of scope (noted, not built):
- hook-asks files are left behind when SC is not installed (SC session-end.sh:71 is the only cleanup). One small file per session that hit an ask. A 7-day prune in session-start would be a separate T1 change.
- Bash-arm asks (PR2): SC's registry ignores Bash (lib-smart-approve.sh:9), so PR2 cannot use it.
- Pre-existing: the agent can write `$HOME/.claude/readback-covers/<sid>` through Bash and make readback stand down; symlinked covers files are followed. Belongs with PR3 (off-switch guard).
- Docs to update in this PR (T0 inside it): docs/enforcement.md:148 ("if that file is absent it falls back…" → "no file means nothing is covered; needs Supercharger 4.5.0+"); docs/hooks.md:54 add one line on the hook-asks registry.
