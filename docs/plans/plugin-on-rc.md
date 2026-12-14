## Plan: rb_plugin_on returns 2 only for an oversized settings file; document the per-change notice while a settings file is oversized
Tier: T2 (path `hooks/lib.sh`: T2 in the CLAUDE.md tier map; it decides whether an install.sh copy stands down and whether config-check rule (a) speaks). The test and doc edits ride along in the same Opus R1.
Checked 2026-12-14 against main e6fd9dd (branch fix/plugin-on-rc). Line numbers below are main e6fd9dd.
Source: two Opus R2 CONSIDERs on #54 (bash-scan-cap Part C). This plan is self-contained.

### Goal
1. `rb_plugin_on` has three results with one meaning each: 0 = the plugin is enabled (narrowest scope that names it) AND `installed_plugins.json` names it; 1 = not on (false, not named, or no proof it is installed); 2 = only "a settings file is over 262144 bytes, unknown". Today a missing or unreadable `installed_plugins.json` also gives 2 (grep's own exit status leaks through).
2. docs/hooks.md says that while an oversized settings file blocks the plugin check, every settings change leaves a notice.

### Evidence (2026-12-14, scratch copy of lib.sh, macOS /bin/bash 3.2; user settings `{"enabledPlugins":{"readback@readback":true}}`)
| installed_plugins.json | main rc | with D1 rc |
|---|---|---|
| missing | 2 | 1 |
| present, names readback | 0 | 0 |
| present, chmod 000 | 2 | 1 |
| user settings `false` instead | 1 | 1 |
`grep -qs x <missing file>` exits 2 (both platforms). `grep -qs x <directory>` exits 1 on macOS (BSD grep) but 2 on GNU grep, so a directory is not used as a fixture.

### Where the code lives (main e6fd9dd)
- `hooks/lib.sh:9` comment; `:10-20` `rb_plugin_on`; `:14` the 262144 cap (`|| return 2`); `:16` comment `# enabled counts only with proof the plugin is installed`; `:17` the line this plan fixes:
  `    if [ -n "$rb_v" ]; then [ "$rb_v" = true ] && grep -qs '"readback@' "$rb_u/plugins/installed_plugins.json"; return; fi`
  The bare `return` passes on the status of the last command: 1 for `false` (the `[` test), 0/1 from grep when the file exists, **2 from grep when the file is missing or unreadable**.
- Callers:
  - `hooks/config-check.sh:34` (rule (a), `plugin_off`): `rb_plugin_on; rc=$?; [ $rc = 2 ] && return 2; [ $rc = 1 ] || return 1`. Distinguishes 1 from 2.
  - `hooks/config-check.sh:157-158` (ConfigChange): `hit=$(plugin_off); hr=$?; ...` then `[ -n "$hit" ] || [ "$hr" = 2 ] || ... || exit 0`, then the marker. Distinguishes 2 (marker with nothing to print) from 1.
  - `hooks/lib.sh:252` `rb_on`: `if [ -f "$RB_LIBDIR/.installed" ] && { rb_plugin_on || rb_dup_user "${1:-}"; }; then return 1; fi`. Only 0 vs non-zero.
  - `hooks/session-start.sh:11`: `rb_plugin_on && exit 0; rb_dup_user session-start && exit 0`. Only 0 vs non-zero.
  - `scripts/readback-toggle.sh:199-200`: `rb_plugin_on && echo "installed copy stands down..."` / `rb_plugin_on || { rb_dup_user ... }`. Only 0 vs non-zero.
- `install.sh:254` has its own read: `if [ "$pv" = true ] && grep -qs ... ; then ...; return 0; fi`. Already maps grep 2 to "not installed". Not changed.
- tests/test-hooks.sh: `:1641-1661` CF helpers (`cfr`, `wf`, `ccr`, `note`, `mk`, `MO`, `MC`, `cfsilent`, `cfx`, `cfq`, `cft`); `:1792` `ENFH`/`ENTH`/`HTH`; `:1793` `cfpad`; `:1910` `plug`; `:1912-1914` `isnone`, `isask`, `yes_`; `:1959-1966` H58-H60 (run with `HD=$IH`, set at :1954); `:2006` `hmut`; `:2033` `r_notinst` (H33, `:2044`); `:2066` M15; `:2072-2074` `pcset`, `cfh`, `ENF`/`ENT`; `:2080` `r_cf6`; `:2103-2109` CF47, CF87-CF91, CF95; `:2484` `fmut`; `:2552-2556` M308, M310-M312, M314; `:2062-2063` M309, M313.
- Docs: `docs/hooks.md:9` (config-check bullet), `:20-23` (install.sh stand-down bullets; `:23` is the 262144 bullet from #54). `docs/enforcement.md:143`, `:159` and `docs/install.md:24` ("stands down when the plugin is enabled and installed") stay true; README has no statement this touches (checked: `grep -n -i "stand.*down\|enabled and installed\|settings file\|256 KB" README.md docs/install.md docs/enforcement.md`).
- Free ids (grep of tests/*.sh and docs/plans/*.md, 2026-12-14): CF96+, H61+, M315+. Renumber at build if another PR lands first.

### Decisions
- **D1 (T2) hooks/lib.sh:17.** Before:
  `    if [ -n "$rb_v" ]; then [ "$rb_v" = true ] && grep -qs '"readback@' "$rb_u/plugins/installed_plugins.json"; return; fi`
  After:
  `    if [ -n "$rb_v" ]; then [ "$rb_v" = true ] && grep -qs '"readback@' "$rb_u/plugins/installed_plugins.json" && return 0; return 1; fi`
  - Any grep status other than 0 (1: not named; 2: missing or unreadable) is "no proof it is installed" = 1. 2 stays reserved for the cap at :14.
  - The text ` && grep -qs '"readback@' "$rb_u/plugins/installed_plugins.json"` and `[ "$rb_v" = true ]` are kept byte for byte, so M15 (`:2066`) and M2 still apply and still mean the same thing (checked on a scratch copy: M15 gives `[ "$rb_v" = true ] && return 0; return 1; fi`, M2 gives `true && grep ... && return 0; return 1; fi`).
  - Rejected: `[ "$rb_v" = true ] && grep -qs ...; [ $? = 0 ] || return 1; return 0` (longer, same effect). Rejected: map only 2 -> 1 and pass 0/1 through (same result, more text).
- **D2 (T2) hooks/lib.sh:9 comment.** Before:
  `# rb_plugin_on : 0 when the readback plugin is enabled; the narrowest scope that names it wins (local > project > user), false does not count; 2 when a settings file is over 262144 bytes (not read: unknown, the walk stops)`
  After:
  `# rb_plugin_on : 0 when the readback plugin is enabled and installed_plugins.json names it; the narrowest scope that names it wins (local > project > user), false does not count; 1 otherwise (installed_plugins.json missing or unreadable is 1 too); 2 only when a settings file is over 262144 bytes (not read: unknown, the walk stops)`
  `:16` (`# enabled counts only with proof the plugin is installed`) unchanged.
- **D3 config-check rule (a): the "plugin disabled" notice comes back for "enabled but installed_plugins.json missing or unreadable".** No edit to config-check.sh. Effect of D1 on `:34` and `:157`:
  - Main today: rc 2 -> `plugin_off` returns 2 and prints nothing -> ConfigChange writes a marker on every settings change -> `--note` prints nothing (unless another kind fires) -> `cfgnote` (lib.sh:278 `[ -n "$rb_ct" ] || return 0`) consumes the marker and says nothing. Wasted marker, and the state is never told.
  - With D1: rc 1 -> `plugin_off` prints the narrowest project file that names readback, else `$CFG/settings.json` -> marker -> `--note` prints `MO 'plugin disabled' <file>` once per change.
  - Why this is the right result: it is what main did before #54 (`rb_plugin_on && return 1`), and it is what CF6 already pins for the neighbouring case (installed_plugins.json present but without readback: `r_cf6`, `:2080`). "Enabled in settings, not proven installed" means the plugin copy is not provably loaded; `rb_on` already treats it as not on (the install copy acts). The notice text already covers it: "for a disabled plugin run /plugin and enable readback, or reinstall readback". Q1 asks the person to confirm.
  - Rejected: keep it quiet (treat missing proof like unknown). It keeps the empty-marker-per-change cost and hides a state that CF6 tells about.
  - `:34`'s trailing comment (`# 2: a settings file is too big to read, unknown: ...`) becomes exactly true; unchanged.
- **D4 the other callers do not change behaviour.** `rb_on` (lib.sh:252), session-start.sh:11 and readback-toggle.sh:199-200 test only 0 vs non-zero; 1 and 2 take the same branch (install copy acts; no "stands down" status line). Pinned by existing H33 (`r_notinst`, unchanged, still `isask`) and by new H61/H62 (rc exactly 1). No edit to session-start.sh, readback-toggle.sh, install.sh.
- **D5 (T0) docs/hooks.md: the per-change notice while a settings file is oversized.** Insert a new bullet directly after `:23` (`- A settings file over 256 KB (262144 bytes) is not read for this: ...`), before `:24` (`- A \`--plugin-dir\` session ...`). Literal text:
  `- With the plugin (not install.sh), a settings file over 256 KB also hides whether readback is still enabled, when no narrower settings file names readback first (the order is local, project, user settings). While that lasts, every settings change, in any of the three files, leaves a notice: the next tool call is refused once (or the turn end held once), naming the oversized file even when another file changed. It is once per change, not a loop. Shrinking the file under 256 KB stops it.`
  - Facts behind each clause: plugin copy only (`plugin_off`, config-check.sh:29-33, returns 1 for an install copy or a copy outside `<cfg>/plugins/`); "no narrower file names readback first" (the walk in lib.sh:12-18 returns at the first file that names readback, narrowest first, before it can reach a wider oversized file; it returns 2 at the first oversized file it reaches); "every change" (`hr=2` writes the marker whatever `source` changed, config-check.sh:158); "naming the oversized file" (`--note` runs `cks` on all three sources, and `cks` prints `over 262144 bytes` for that file, config-check.sh:57-58; pinned by CF95); "refused once / held once" (`cfgnote` moves the marker away before it prints, lib.sh:275, and returns after one notice); "not a loop" (one marker per ConfigChange, `set -C`, config-check.sh:160).
  - Location reason: `:23` is where the cap is already documented; the bullet opens with "With the plugin (not install.sh)" because `:13-27` is the install.sh list. Alternative (Q2): append the same text as a sentence to the config-check bullet at `:9`.
  - No other doc edit: `docs/enforcement.md:143`, `:159`, `docs/install.md:24`, README stay true after D1 (D1 restores the documented "enabled and installed" meaning). Q3 asks whether `docs/hooks.md:9` should list "not installed" next to "the plugin disabled".

### Test table
Notation as tests/test-hooks.sh. `US=$T/cfg/settings.json`, `LS=$T/p/.claude/settings.local.json`. `IP=$T/cfg/plugins/installed_plugins.json` (written by `plug`, which `pcset` calls; a row deletes or chmods it AFTER `pcset`/`plug`). `ROOTSKIP` = `[ "$(id -u)" = 0 ] && return 0;` as the first statement of the row function (root reads a mode-000 file; precedent `r_s10`, `:1353`).
New helper, defined directly before H61 (after `:1966`):
`pon() { PON=$(env HOME="$T/home" CLAUDE_CONFIG_DIR="$T/cfg" CLAUDE_PROJECT_DIR="$T/p" "$BASH_BIN" -c '. "$1/lib.sh" || exit 9; rb_plugin_on; echo $?' _ "$HD" </dev/null 2>/dev/null); } # pon : PON = rb_plugin_on's exit code from $HD/lib.sh`
(lib.sh has no top-level action besides setting LC_ALL, IN, PROJ, STATE, RB_LIBDIR; checked.)

| # | Input (literal) | Expected (literal) | Main today | Location |
|---|---|---|---|---|
| CF96 | `r_cf96() { reset; pcset; wf "$US" "$ENT"; rm -f "$T/cfg/plugins/installed_plugins.json"; cfh cfx user_settings "$(MO 'plugin disabled' "$US")"; }` | cc mode silent, marker `$T/data/cfgnote-s1`; `--note` OUT exactly `MO 'plugin disabled' "$US"` | FAIL (marker, OUT empty) | new, after `:2109`; `cfr "CF96 plugin enabled, installed_plugins.json missing: plugin disabled notice" r_cf96` after `:2137` |
| CF97 | `r_cf97() { [ "$(id -u)" = 0 ] && return 0; reset; pcset; wf "$US" "$ENT"; chmod 000 "$T/cfg/plugins/installed_plugins.json"; cfh cfx user_settings "$(MO 'plugin disabled' "$US")"; r=$?; chmod 600 "$T/cfg/plugins/installed_plugins.json"; return $r; }` | same as CF96 | FAIL | new, after r_cf96; `cfr "CF97 plugin enabled, installed_plugins.json unreadable: plugin disabled notice" r_cf97` |
| H61 | `r_h61() { reset; wf "$T/cfg/settings.json" "$HTH}"; pon; [ "$PON" = 1 ]; }` (no `plug`) | `PON` = `1` | FAIL (`2`) | new, after `:1966`; `yes_ "H61 enabled, installed_plugins.json missing: rb_plugin_on is 1, not 2" r_h61` |
| H62 | `r_h62() { [ "$(id -u)" = 0 ] && return 0; reset; plug "$T/cfg"; wf "$T/cfg/settings.json" "$HTH}"; chmod 000 "$T/cfg/plugins/installed_plugins.json"; pon; r=$PON; chmod 600 "$T/cfg/plugins/installed_plugins.json"; [ "$r" = 1 ]; }` | `PON` = `1` | FAIL (`2`) | new; `yes_ "H62 enabled, installed_plugins.json unreadable: rb_plugin_on is 1" r_h62` |
| H63 | `r_h63() { reset; plug "$T/cfg"; wf "$T/cfg/settings.json" "$HTH}"; pon; [ "$PON" = 0 ]; }` | `PON` = `0` | pass | new; `yes_ "H63 enabled and installed: rb_plugin_on is 0" r_h63` |
| H64 | `r_h64() { reset; plug "$T/cfg"; cfpad "$T/cfg/settings.json" 262145 "$HTH"; pon; [ "$PON" = 2 ]; }` | `PON` = `2` | pass | new; `yes_ "H64 settings file of 262145 bytes: rb_plugin_on is 2" r_h64` |

`HTH` = `{"enabledPlugins":{"readback@readback":true}` (no closing brace, `:1792`), so `"$HTH}"` is a complete small file. H61-H64 run where H58-H60 run (`HD=$IH`); `pon` reads `$HD/lib.sh`, which is identical in the plugin and install copies, and `hmut` points `HD` at its mutated copy.

Failure path:
- D1 fails CLOSED for the guard: missing/unreadable proof = not on = the install.sh copy acts (unchanged from main: 2 and 1 both acted). For rule (a) it fails LOUD: a "plugin disabled" notice once per settings change while the proof is missing (same as CF6 today).
- Residual (Q1): if a future Claude Code stops writing `installed_plugins.json` or moves it, every settings change in a marketplace session shows a false "plugin disabled" notice, and an install.sh copy next to the plugin no longer stands down (double prompts). Both are true on main for CF6's case already; D1 adds the missing-file case to them.
- No timing change: no new timed rows, no new fixture over a few KB except `cfpad 262145` (existing helper). Do not build fixtures with `yes | ... | head` pipelines (one hung on macOS CI, #54); `cfpad`/`host20` are the bounded builders.

### Mutation rows
`fmut` (config-check rows, `:2484`; lists `cfNN` as row names) and `hmut` (H rows, `:2006`; one row function). Both already fail when the sed changes nothing. Literal seds, checked against a scratch copy of lib.sh with D1 applied (each changes line 17, or line 14 for M320):
| # | Mutation (literal) | Rows that must fail |
|---|---|---|
| M315 | `fmut "M315 mut: grep's exit status passed through again (missing proof = unknown)" "cf96" lib.sh 's#installed_plugins.json" \&\& return 0; return 1; fi#installed_plugins.json"; return; fi#'` | cf96 |
| M316 | `[ "$(id -u)" = 0 ] \|\| fmut "M316 mut: grep's exit status passed through again (unreadable proof)" "cf97" lib.sh 's#installed_plugins.json" \&\& return 0; return 1; fi#installed_plugins.json"; return; fi#'` | cf97 (skipped as root: the row is skipped there) |
| M317 | `hmut "M317 mut: grep's exit status passed through again (rc)" 's#installed_plugins.json" \&\& return 0; return 1; fi#installed_plugins.json"; return; fi#' r_h61` | r_h61 |
| M318 | `[ "$(id -u)" = 0 ] \|\| hmut "M318 mut: grep's exit status passed through again (rc, unreadable)" 's#installed_plugins.json" \&\& return 0; return 1; fi#installed_plugins.json"; return; fi#' r_h62` | r_h62 |
| M319 | `fmut "M319 mut: not on returns 2 (unknown)" "cf96 cf1" lib.sh 's#\&\& return 0; return 1; fi#\&\& return 0; return 2; fi#'` | cf96 cf1 |
| M320 | `hmut "M320 mut: enabled and installed returns 1" 's#\&\& return 0; return 1; fi#; return 1; fi#' r_h63` | r_h63 |
| M321 | `hmut "M321 mut: oversized returns 1, not 2 (rc)" 's/ -le 262144 \] \|\| return 2/ -le 262144 ] \|\| return 1/' r_h64` | r_h64 |
(In the table `\|` is a Markdown escape; the shell text has a bare `|`.) Place fmut rows after M314 (`:2556`), hmut rows after M313 (`:2063`).

Existing rows and mutations (checked by grep for `installed_plugins`, `grep -qs`, `; return; fi` in tests/*.sh):
- **No sed in tests matches the old `; return; fi` text of lib.sh:17**, so nothing needs retargeting. M125 (`:2329`) matches `; return; fi` in test-guard.sh, not lib.sh.
- M15 (`:2066`) and M2 still apply and still kill r_notinst / r_false (scratch check above). No change.
- M308-M314 target `:14` and config-check.sh:34 text, both unchanged. No change.
- test-install.sh X24 targets install.sh. No change.
- No existing row changes its expected value: CF6 (grep 1 path), H33 `r_notinst` (`isask` for 1 and 2 alike), CF1-CF8, CF47, CF87-CF91, CF95, H14-H19, H58-H60 all pass unchanged. If the builder finds any existing row or mutation that must change, stop and ask the person (tests are the contract).

### Must still pass (unchanged rows)
CF1-CF8, CF25, CF35, CF35b, CF47, CF60, CF87-CF91, CF95, H14-H19, H29, H33, H58-H60, M1-M18, M308-M314, the whole suite re-run against the install.sh copy, tests/test-toggle.sh (status lines), tests/test-install.sh.
Gates: `bash -n hooks/lib.sh`; `/bin/bash tests/test-hooks.sh` rc 0 (timeout 600000, unpiped, about 234 s on macOS); `bash tests/test-install.sh`, `bash tests/test-toggle.sh` rc 0; CI macOS /bin/bash, bash, ubuntu.

### Size
lib.sh: 2 lines changed (:9, :17). docs/hooks.md: 1 bullet. tests/test-hooks.sh: helper `pon`, 6 new rows (CF96, CF97, H61-H64), 7 new mutations (M315-M321). No config-check.sh, session-start.sh, readback-toggle.sh or install.sh edit.

### Rounds
T2: gates first (above), then Opus R1 on the full diff (lib.sh, docs/hooks.md, tests), Opus R2 on the fix diff only, cap 3. Reviewer brief: read-only, no builder claims, correctness gaps only, MUST/SHOULD/CONSIDER with a reproduction each. SHOULD fixed in-round only if about 10 additive lines with its own test row. A MUST open at the cap goes to the person.

### Open questions
1. D3: with D1, "enabled but installed_plugins.json missing or unreadable" shows the "plugin disabled" notice on every settings change (as CF6 does for "present but without readback", and as main did before #54). Approve? Residual: if Claude Code ever stops writing that file, marketplace users get a false notice per change. Recommended: approve (fail loud, consistent with CF6 and with `rb_on`).
2. D5 location: new bullet after docs/hooks.md:23 (recommended, next to the cap bullet) or a sentence appended to the config-check bullet at :9?
3. docs/hooks.md:9 says config-check fires for "the plugin disabled". Add "or not installed" there? Recommended: no (the notice text already says "or reinstall readback"); listed so the person decides.

### Issues (for the PR's issues list)
- CONSIDER (pre-existing): the "plugin disabled" notice text does not distinguish "disabled" from "not installed"; one MO kind covers both (CF6, CF96).
- CONSIDER (pre-existing): `plugin_off` and the stand-down both trust the path `<cfg>/plugins/installed_plugins.json`; not verified against current Claude Code releases in this plan (UNKNOWN).
