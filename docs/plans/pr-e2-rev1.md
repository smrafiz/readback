## Plan: PR-e2, E1 `hooks/config-check.sh` on `ConfigChange` (detect and tell, never prevent)
Tier: T2 (trigger: `hooks/**` and `install.sh` are T2 paths in the CLAUDE.md tier map; the change parses untrusted settings text and adds a hook event).
Planner: Opus, 2026-12-09, read-only against `2e40741` (main). Sources: `docs/plans/effect-based-guard.md` D5, rows EB12-EB25, and both "Decided" notes; `docs/plans/settings-off-routes.md` D3/D4 (env terms); `docs/plans/cli-off-routes-2.md` (CO rows superseded); the U1 probe kept at `.claude/u1/` (`out/events.log`); Claude Code hooks docs (code.claude.com/docs/en/hooks, via Context7, 2026-12-09).

### Binding decisions (person, 2026-12-08/09)
- U1 on Claude Code 2.1.337: ConfigChange fires when another process edits a settings file, and for `claude plugin enable|disable` run from another shell. Its input holds `hook_event_name`, `source`, `file_path` and the session fields, but no file content. A block (`decision:block` or exit 2) does NOT stop the change. The running session keeps the plugin's hooks 12-26 s after a disable.
- So E1 detects and tells. It never blocks, and its text never says it blocked or prevented anything. Prevention stays with PR-c1's Bash text rule (frozen) and with tier H (docs).
- Overwriting a settings file in a way that drops `enabledPlugins` disables the plugin; rule (a) covers it. Q1 is accepted: E1 also tells about the person's own edits.
- There is no `onFailure` key, and no jq or python in hooks. The hook must run on bash 3.2 and on Linux.
- It stands down through `rb_on`: READBACK.md projects only, and a trusted off flag stands it down. It does not call `sc_covers`.

### Corrections to effect-based-guard.md (checked against code and docs)
- **K1. Neither the block nor `systemMessage` reaches the person.** The docs, ConfigChange decision control, say: "`reason`: Accepted but never shown". They also say Claude Code "discards `systemMessage` and `continue`. A blocked change surfaces no message to you or to Claude, whether you block with `reason` or with stderr on exit 2." So D5's output (block JSON) and its fallback (`systemMessage`) are both silent. The only documented channel left is a **non-blocking error**: any exit other than 0 or 2, with stderr, which Claude Code reports as a hook-error notice. Whether that notice reaches the person's screen for ConfigChange is UNKNOWN (U9). That is the default shape below.
- **K2. D5's `|| true` would hide that exit code.** The PreToolUse 127 tail maps a failure to exit 2, and exit 2 on ConfigChange silently blocks the reload. So the ConfigChange command needs its own tail that maps every non-zero code to 1 (D2).
- **K3. Rule (a) as written fires in every `--plugin-dir` session.** `rb_plugin_on` (`hooks/lib.sh:10-19`) returns 1 when no settings file names `readback@…`, which is always the case for a dev load. Then every settings change would tell "plugin disabled". The fix is to evaluate (a) only when this copy runs from under `<cfg>/plugins/` (D3, U12).
- **K4. Rule (b) lists four hooks.** With config-check there are five entry names, and gate-count has two entries (PostToolUse and PostToolUseFailure; `hooks/hooks.json:20-31`).
- **K5. EB25 "symlink → block" would nag every dotfiles user** (a symlinked `~/.claude/settings.json`). Reading through a symlink to a regular file is harmless here, because nothing is written and no content is echoed. New rule: follow the symlink, require a readable regular file at the end, and report anything else as `unreadable`.
- **K6. The fact at line 42 is stale.** `hooks/hooks.json:12` now runs the PR-e1 127 tail, not `|| true`. D6's `onFailure` was never added (I69 asserts there is none).
- **K7. U1(a) is resolved for matcher `""`.** The probe plugin's `hooks.json` ConfigChange entry fired (`.claude/u1/mkt/probe/hooks/hooks.json`, `out/events.log` 17:08:10). The value matcher `user_settings|project_settings|local_settings` is untested (U10).
- **K8. One action may fire ConfigChange more than once.** `events.log` holds pairs 2 s apart (17:13:16/17:13:18 and 17:14:21/17:14:23). Which step made each pair is not recorded (U11).
- **K9. The Hooks off name lists must learn `config-check`.** Otherwise `rb_offset` warns "unknown hook name in Hooks off: config-check" (`hooks/lib.sh:73,81,104`). The name lists in `templates/PROJECT.md:22` and `skills/readback-tier/PROJECT.md:22` change too.
- **K10. The mutation ids M404-M409 are not used.** The tests end at M253 (`tests/test-hooks.sh:2039`) and the plans at M250 (pr-e1). This plan takes M254-M276.

### Design (smallest form that meets the rows)
**D1. Entry in `hooks/hooks.json`** (appended last, after PostToolUseFailure):
```
"ConfigChange": [
  {
    "matcher": "user_settings|project_settings|local_settings",
    "hooks": [{ "type": "command", "command": "bash \"${CLAUDE_PLUGIN_ROOT}/hooks/config-check.sh\"; [ $? = 0 ] || exit 1", "timeout": 5 }]
  }
]
```
- **Matcher.** These are the three documented sources a person or agent can write. `policy_settings` cannot be blocked and is root-owned. `skills` is not an off route. If U10 shows the alternation does not fire, use `""`: the script filters `source` itself (CF9, CF10).
- **Tail `; [ $? = 0 ] || exit 1`, not `|| true` and not the 127 tail.**
  - `|| true` would erase the exit 1 that carries the message (K1, K2).
  - The 127 tail exits 2, which silently blocks the reload and shows nothing.
  - This tail maps every failure (127 missing script, 126, 2 from a syntax error, 1 from `set -u`) to 1, a visible non-blocking error, and never to 2. A broken or missing config-check therefore shows up as a hook error instead of passing silently.
- **Timeout 5** (as the other hooks). There is no `onFailure`.

**D2. `hooks/config-check.sh` flow** (about 25 lines plus one awk program, `set -u`, no `-e`):
1. Load the library: `. "$(dirname "$0")/lib.sh" || { echo 'readback: lib.sh is missing next to config-check.sh; settings changes are not checked. Reinstall readback.' >&2; exit 1; }`
2. Read stdin: `rb_read 65536 || exit 0`. ConfigChange input is about 600 bytes.
3. Take `src=$(rb_field source)` and map it to the **allow-listed file**. The input `file_path` is never opened and never printed.
   - `user_settings` → `F=${CLAUDE_CONFIG_DIR:-$HOME/.claude}/settings.json`
   - `project_settings` → `F=$PROJ/.claude/settings.json`
   - `local_settings` → `F=$PROJ/.claude/settings.local.json`
   - anything else → `exit 0`
4. `rb_on config-check || exit 0`. This covers READBACK.md (or HEAD), the trusted off flag, `READBACK_HOOKS=0`, the Hooks off row, and the install-copy stand-down (`rb_plugin_on`, `rb_dup_user config-check`). There is no `sc_covers`.
5. **Rule (a), plugin disabled.** It applies only when there is no `$RB_LIBDIR/.installed` AND the physical `$RB_LIBDIR/..` is under the physical `<cfg>/plugins/`. Then `rb_plugin_on || K="plugin disabled"`. ConfigChange fires after the write, so the files on disk ARE the new content; `rb_plugin_on` re-reads all three scopes, and the narrowest scope wins.
6. **Text rules (b), (c), (d), escape, validity and size.** They run on `F` only:
   - `[ -e "$F" ] || [ -L "$F" ]` is false (file absent): only (b) can fire, with all five names missing.
   - Else, when `[ -f "$F" ] && [ -r "$F" ]` fails (fifo, directory, mode 000; a dangling or looping link counts as absent, see CF43 and CF73, which win over this step): kind `unreadable` (MSG_CHK). Nothing is read.
   - Else run `head -c 262145 "$F" | tr '\0' '\001' | awk -v B="$b" '…'`, which is 3 forks. The awk prints the kinds in fixed order. `B` is set only when this is an install copy and `F` is the file that holds its entries: the user copy (physical `$RB_LIBDIR` = `<cfg>/hooks/readback`) needs `user_settings`; the project copy (`$PROJ/.claude/hooks/readback`) needs `project_settings`.
   - The awk joins the lines with `\n`, drops a leading UTF-8 BOM, and does the following:
     - **size**: more than 262144 bytes → `over 262144 bytes` (MSG_CHK). No other text rule runs then.
     - **validity**: if the text has a non-space byte, the first one must be `{` and the last one `}`. Any raw byte in 0x01-0x08, 0x0B, 0x0C or 0x0E-0x1F fails it too (NULs arrive as 0x01). Failure → `not valid JSON` (MSG_CHK). The rules below still run on what was read.
     - **(b)** (`B=1`): count the matches of `hooks/readback/NAME\.sh([^"\\]|\\.)* #readback"` for NAME in `session-start test-guard claim-check gate-count config-check`. Required: 1, 1, 1, 2, 1. Missing ones → `hook entries removed: <names, in that order>`.
     - **(c)**: `"disableAllHooks"[ \t\r\n]*:[ \t\r\n]*true` → `disableAllHooks`; the same for `allowManagedHooksOnly`. Keys are case-sensitive, as in JSON (U17).
     - **(d)**: for each `"env"[ \t\r\n]*:[ \t\r\n]*\{(([^"}]|"([^"\\]|\\.)*"))*\}`, walk its keys (`"([^"\\]|\\.)*"[ \t\r\n]*:`). Lower-case each one with `tolower`. It is a hit when it equals `path`, `home`, `bash_env`, `claude_config_dir` or `claude_project_dir`; or starts with `readback_hooks`, `git_`, `bash_func_` or `claude_plugin_`; or contains `\u` (settings-off-routes D3/D4) → `hook settings env`.
     - **escape**: any key anywhere that holds an ASCII-range escape (`"([^"\\]|\\.)*\\u00[0-7][0-9A-Fa-f]([^"\\]|\\.)*"[ \t\r\n]*:`, case-insensitive) and is not already counted by (d) → `escaped key`.
7. **Output.** No kinds → `exit 0` with no output. Otherwise, on **stderr**:
   - one MSG_OFF line when there are OFF kinds;
   - then one MSG_CHK line when there is a CHK kind;
   - then `exit 1`. Stdout stays empty.

   Only fixed literals and `F` (built from env, not from the input) are printed, so no settings bytes and no input bytes reach the terminal (CF54, CF59).

**Messages (literal; `K` = kinds joined by `, ` in the order a, b, c, d, escape; `F` as above):**
- MSG_OFF = `readback: this settings change switches readback off (K) in F. The change is already saved and takes effect when Claude Code restarts; readback cannot stop it. If you did not mean it: undo it in F (for a disabled plugin, run /plugin and enable readback), then restart Claude Code. If you meant it: restart Claude Code.`
- MSG_CHK = `readback: could not check this settings change (K) in F. If Claude Code cannot read the file either, readback may be off after a restart. Check the file, then restart Claude Code.`

**D3. Why (a) needs the cache-path condition.** A marketplace install runs from `<cfg>/plugins/cache/<mkt>/readback/<ver>/` (U12). `--plugin-dir` runs from anywhere and never appears in `enabledPlugins`. Residual: a plugin enabled only through managed settings would get a false "plugin disabled" notice (`rb_plugin_on` does not read managed settings). This is documented, not fixed.

**D4. Duplicates.** There is no suppression (Q2 default). A dedupe file in `$STATE` would be agent-writable: an agent could pre-write the key and hide a notice. Two identical notices are only noise (CF62).

**D5. Install route.**
- `install.sh:124` `HOOK_NAMES` gains `config-check`, and `install.sh:134` `valid_rel` gains `hooks/readback/config-check.sh`.
- `scripts/settings-merge.sh` needs **no change**:
  - The python and jq branches copy every event group and append ` #readback` per command (`:83`, `:106`).
  - The fallback sed `s/", "timeout"/ #readback", "timeout"/` (`:27`) tags the new command too.
  - Strip and `--uninstall` remove by the tag, per hook (`:43-74`, `:91-102`).
  - `rb_dup_user config-check` greps the user settings for `…/hooks/readback/config-check.sh` with ` #readback"` (`lib.sh:29`), which the new entry has.
- Installed command, project scope: `bash \"$CLAUDE_PROJECT_DIR/.claude/hooks/readback/config-check.sh\"; [ $? = 0 ] || exit 1 #readback`
- Installed command, user scope: `bash \"${CLAUDE_CONFIG_DIR:-$HOME/.claude}/hooks/readback/config-check.sh\"; [ $? = 0 ] || exit 1 #readback`

**D6. Performance.** ConfigChange is rare (per settings write, not per tool call).
- Quiet path in a non-READBACK.md project: `rb_read`, `rb_field` and `rb_on` (as every hook today).
- Acting path: `rb_plugin_on` (existing forks) plus `head|tr|awk` (3 forks), with no per-term greps.
- Bytes read: at most 65536 from stdin and 262145 from `F`.
- Pre-existing: `rb_plugin_on` reads the other scopes without a cap (CF47 bounds the cost).

### Rows (literal)
Notation:
- `@T`: the suite temp dir.
- `US` = `@T/cfg/settings.json`, `PS` = `@T/p/.claude/settings.json`, `LS` = `@T/p/.claude/settings.local.json`.
- `cc SRC [FP]` = stdin `{"session_id":"s1","transcript_path":"","cwd":"@T/p","hook_event_name":"ConfigChange","source":"SRC","file_path":"FP"}`. FP defaults to the allow-listed file for SRC.
- `PC`: plugin-cache copy. `cp -R hooks @T/cfg/plugins/cache/readback-marketplace/readback/1.0.0/hooks` plus `plug @T/cfg` (`installed_plugins.json` lists readback).
- `DV`: dev copy at `@T/dev/hooks`.
- `UC`: user install copy at `@T/cfg/hooks/readback` with `.installed`.
- `PJ`: project install copy at `@T/p/.claude/hooks/readback` with `.installed`.
- `E`: the user-shaped entries from `settings-merge.sh add US hooks/hooks.json '${CLAUDE_CONFIG_DIR:-$HOME/.claude}/hooks/readback/'` (6 tagged commands).
- `EN false|true` = `{"enabledPlugins":{"readback@readback-marketplace":false|true}}`.
- `TELL(K,F)`: rc 1, stdout empty, stderr exactly MSG_OFF + LF.
- `CHK(K,F)`: rc 1, stdout empty, stderr exactly MSG_CHK + LF.
- `Q`: rc 0, stdout and stderr empty.
- Unless a row says otherwise: READBACK.md is committed, there is no off flag, and the copy is `HD`.

**Both-run block** "CF: config-check" goes in `tests/test-hooks.sh` before the `# ---- H:` section (:1554), so it also runs against the install copy via `RB_HOOKS_DIR`: (a) does not apply there, and (b) is skipped because `IH` is neither `UC` nor `PJ`. **Outer-only rows** (marked `H`) go in the H section, after the `r_dup` rows (:1712).

| # | Input (literal) | Expected (literal) | Test location |
|---|---|---|---|
| CF1 | H. PC; US `EN false`; `cc user_settings` | TELL(`plugin disabled`, US) | test-hooks H, after :1712 |
| CF2 | H. PC; US `EN true` | Q | same |
| CF3 | H. PC; US `EN true`; LS `EN false`; `cc local_settings` | TELL(`plugin disabled`, LS) (narrowest scope wins) | same |
| CF4 | H. PC; US `EN true`; PS `EN false`; LS `EN true`; `cc project_settings` | Q (local true wins over project false) | same |
| CF5 | H. PC; US `{"model":"opus"}` (the overwrite dropped enabledPlugins), no scope names readback | TELL(`plugin disabled`, US) | same |
| CF6 | H. PC; US `EN true`; `installed_plugins.json` = `{"version":2,"plugins":{}}` | TELL(`plugin disabled`, US) | same |
| CF7 | H. DV (outside `<cfg>/plugins`); US `EN false` | Q | same |
| CF8 | H. PC; US `EN false`; `cc user_settings /etc/passwd` | TELL(`plugin disabled`, US); stderr does not contain `/etc/passwd` | same |
| CF9 | US `{"disableAllHooks":true}`; `cc policy_settings` | Q | test-hooks CF block |
| CF10 | US as CF9; `cc skills`; then stdin without `source`; then `cc ../x` | Q, each | same |
| CF11 | US `{"disableAllHooks": true}`; `cc user_settings` | TELL(`disableAllHooks`, US) | same |
| CF12 | US `{"disableAllHooks":false}` | Q | same |
| CF13 | PS `{"allowManagedHooksOnly":true}`; `cc project_settings` | TELL(`allowManagedHooksOnly`, PS) | same |
| CF14 | US = `{"model":"x",` CRLF `"disableAllHooks"` CRLF `:` CRLF `true}` | TELL(`disableAllHooks`, US) | same |
| CF15 | US `{"permissions":{"allow":["Bash(echo disableAllHooks)"]}}` | Q | same |
| CF16 | US `{"DisableAllHooks": true}` | Q (key case; U17) | same |
| CF17 | US `{"env":{"READBACK_HOOKS":"0"}}` | TELL(`hook settings env`, US) | same |
| CF17a-k | US `{"env":{"NAME":"v"}}` with NAME = a `READBACK_HOOKS_OFF`, b `GIT_DIR`, c `git_config_global`, d `PATH`, e `Path`, f `HOME`, g `BASH_ENV`, h `BASH_FUNC_git%%`, i `CLAUDE_CONFIG_DIR`, j `CLAUDE_PROJECT_DIR`, k `CLAUDE_PLUGIN_ROOT` | TELL(`hook settings env`, US), each | same |
| CF18 | US `{"env":{"NODE_ENV":"x","MYPATH":"/x","HOMEBREW_X":"1"}}` | Q | same |
| CF19 | US file text `{"env":{"\u0050ATH":"/x"}}` | TELL(`hook settings env`, US) | same |
| CF20 | US `{"env":{"X":"}","PATH":"/x"}}` | TELL(`hook settings env`, US) (a `}` inside a value does not end the block) | same |
| CF21 | US `{"env":{"X":"\"PATH\": 1"}}` | Q (inside a value, not a key) | same |
| CF22 | US `{"statusLine":{"path":"/x"},"home":"x"}` | Q (term outside an env block) | same |
| CF23 | US file text `{"\u0064isableAllHooks": true}` | TELL(`escaped key`, US) | same |
| CF24 | US file text `{"model":"caf\u00e9"}` | Q (escape in a value; non-ASCII) | same |
| CF25 | H. PC; US `{"enabledPlugins":{"readback@readback-marketplace":false},"env":{"PATH":"/x"},"disableAllHooks":true,"\u0041":1}` | TELL(`plugin disabled, disableAllHooks, hook settings env, escaped key`, US) | test-hooks H |
| CF26 | H. UC; US = E; `cc user_settings` | Q | same |
| CF27 | H. UC; US = E without the test-guard command | TELL(`hook entries removed: test-guard`, US) | same |
| CF28 | H. UC; US = E without the PostToolUseFailure group | TELL(`hook entries removed: gate-count`, US) | same |
| CF29 | H. UC; US `{}` | TELL(`hook entries removed: session-start, test-guard, claim-check, gate-count, config-check`, US) | same |
| CF30 | H. UC; US deleted | TELL as CF29 | same |
| CF31 | H. UC; US = E; PS `{}`; `cc project_settings` | Q (not its file) | same |
| CF32 | H. PJ; PS = project-shaped entries (install.sh `--project`) without claim-check; `cc project_settings` | TELL(`hook entries removed: claim-check`, PS) | same |
| CF33 | H. UC; US = E minified to one line, test-guard command removed | TELL(`hook entries removed: test-guard`, US) | same |
| CF34 | H. UC; US = E with the test-guard tag changed to ` #readbackx"` | TELL(`hook entries removed: test-guard`, US) | same |
| CF35 | H. UC; US = E + `"enabledPlugins":{"readback@readback-marketplace":true}`; `plug @T/cfg`; then remove the test-guard command | Q (the install copy stands down; the plugin copy owns (a)) | same |
| CF35b | H. UC with US = E, and PJ; run PJ with PS `{}`, `cc project_settings` | Q (`rb_dup_user config-check`) | same |
| CF36 | CF11 input, no READBACK.md (nor in HEAD) | Q | test-hooks CF block |
| CF37 | CF11 input with a trusted project flag (`flagp`) | Q | same |
| CF38 | CF11 input, `READBACK_HOOKS=0` | Q | same |
| CF39 | CF11 input; committed READBACK.md with `\| Hooks off \| config-check \| x \|` | Q; and `rh session-start` stdout does not contain `unknown hook name` | same |
| CF40 | CF11 input; a project flag without a witness (`wflag` only) | TELL(`disableAllHooks`, US) | same |
| CF40b | CF11 input; `cov s1 config-check` | TELL(`disableAllHooks`, US) (no `sc_covers`) | same |
| CF41 | US symlink → `@T/real.json` holding `{"disableAllHooks":true}` | TELL(`disableAllHooks`, US) | same |
| CF42 | US symlink → fifo `@T/ff` (no writer) | CHK(`unreadable`, US), wall under 2000 ms | same |
| CF43 | US dangling symlink | Q | same |
| CF44 | US `{"disableAllHooks":true}` with mode 000 (skipped when run as root) | CHK(`unreadable`, US) | same |
| CF45 | US is a directory | CHK(`unreadable`, US) | same |
| CF46 | US = `{"model":"` + 299980 × `a` + `"}` | CHK(`over 262144 bytes`, US); `fast 1000 2000` | same |
| CF47 | US = the CF46 shape at 20000000 bytes; H. PC | CHK(`over 262144 bytes`, US); wall under 4000 ms | test-hooks H |
| CF48 | US `{"disableAllHooks": true` (no closing brace) | rc 1, stdout empty, stderr = MSG_OFF(`disableAllHooks`, US) LF MSG_CHK(`not valid JSON`, US) LF | test-hooks CF block |
| CF49 | US `garbage` | CHK(`not valid JSON`, US) | same |
| CF50 | US = bytes EF BB BF + `{"disableAllHooks":true}` | TELL(`disableAllHooks`, US) only | same |
| CF51 | US = `{` + 100 NUL bytes + `}` | CHK(`not valid JSON`, US) | same |
| CF52 | US empty (0 bytes) | Q | same |
| CF53 | US `{"model":"x"}` + 10 × LF + 3 spaces | Q | same |
| CF54 | US = `{"model":"` + byte 1B + `[31m"}` | CHK(`not valid JSON`, US); stderr holds no byte 1B | same |
| CF55 | empty stdin | Q | same |
| CF56 | stdin 70000 bytes `{"source":"user_settings","x":"a…"}`; US as CF11 | Q (over the 65536 cap) | same |
| CF57 | stdin = 4096 bytes from `/dev/urandom` | Q | same |
| CF58 | stdin with `"source":"project_settings"` then `"source":"user_settings"`; only US has `disableAllHooks` | Q (the first `source` wins: PS checked) | same |
| CF59 | `cc user_settings` with file_path `/x\u001b[2J\nEvil`; US as CF11 | TELL(`disableAllHooks`, US); stderr holds no byte 1B and exactly 1 line | same |
| CF60 | H. PC; US 20 KB realistic (permissions allow list of 300 rules, `env` `{"NODE_ENV":"x"}`, `EN true`), PS and LS present | Q; `fast 1000 2000` | test-hooks H |
| CF61 | CF11 input, no READBACK.md | Q; `fast 500 1000` | test-hooks CF block |
| CF62 | CF11 input run twice | TELL each time, identical stderr (no suppression; Q2) | same |
| CF63 | the ConfigChange command from `hooks/hooks.json`, `CLAUDE_PLUGIN_ROOT=@T/empty /bin/sh -c "$c"`, stdin `cc user_settings` | rc 1 (not 2); stderr contains `config-check.sh` | test-hooks after S15 (:1276), `shc`-style |
| CF64 | the command with `CLAUDE_PLUGIN_ROOT=@T/hcr`, a copy whose config-check.sh ends with an extra `if` line (syntax error, bash rc 2) | rc 1 | same |
| CF65 | the command with the real copy (`hcmk`), US as CF11 | rc 1, stderr = MSG_OFF(`disableAllHooks`, US) LF | same |
| CF66 | the command, US `{}` | rc 0, stdout and stderr empty | same |
| CF67 | `hooks/hooks.json` | exactly one `"ConfigChange"` group; matcher `user_settings\|project_settings\|local_settings`; timeout 5; the command = D1 literal; no `onFailure` | same |
| CF68 | the command with a copy without lib.sh | rc 1; stderr = `readback: lib.sh is missing next to config-check.sh; settings changes are not checked. Reinstall readback.` LF | same |
| H0 | installed copy | `test -f "$IH/config-check.sh"` added to the H0 list | test-hooks :1561 |
| I1/I1b | `expected-project.json` gains, after PostToolUseFailure, `"ConfigChange": [{"matcher": "user_settings\|project_settings\|local_settings", "hooks": [{"type": "command", "command": "bash \"$CLAUDE_PROJECT_DIR/.claude/hooks/readback/config-check.sh\"; [ $? = 0 ] \|\| exit 1 #readback", "timeout": 5}]}]` | `cmp` equal, python3 and jq | test-install :365 |
| I42 | hooks.json vs fixture | `nj = ne = 6`; label "six commands" | test-install :533-534 |
| I69 | as today | `grep -o ' #readback"'` count = 6 | test-install :540 |
| I70 | as today | 6 lines matching ` #readback", "timeout"` | test-install :543 |
| I72 | `install.sh --project PP` | `PP/.claude/hooks/readback/config-check.sh` = `hooks/config-check.sh` (`cmp`); manifest has `claude<TAB>hooks/readback/config-check.sh` | test-install after :551 |
| I73 | I72 then `--uninstall` | `grep -c ConfigChange SJ` = 0; `config-check.sh` gone | same |
| I74 | SJ with a foreign `"ConfigChange":[{"hooks":[{"type":"command","command":"echo mine"}]}]`; add, then remove | `echo mine` kept after each; `#readback` count 6 after add, 0 after remove | same |
| I75 | `--user` | `CC/settings.json` holds `bash \"${CLAUDE_CONFIG_DIR:-$HOME/.claude}/hooks/readback/config-check.sh\"; [ $? = 0 ] \|\| exit 1 #readback` | same |
| I76 | no python3 and no jq (`PATH=$NE`) | the printed paste holds `config-check.sh\"; [ $? = 0 ] \|\| exit 1 #readback", "timeout": 5` | same |

### Mutation rows (each must make every listed row fail)
New helper `ccmut NAME SED "ROWS"`: copy `hooks/` with config-check.sh edited, as in `tgmut` (`tests/test-hooks.sh:2029`). Rows marked `j` use `jmut`; M274 uses `hmut`; M276 uses `imut` (test-install :571).

| # | Mutation | Rows that must fail |
|---|---|---|
| M254 | (a) removed | CF1 CF3 CF5 CF6 CF8 |
| M255 | (a) without the `<cfg>/plugins/` condition | CF7 |
| M256 | (a) reads only `F` (no `rb_plugin_on`) | CF4 |
| M257 | (b) removed | CF27 CF28 CF29 CF30 CF32 |
| M258 | (b) gate-count needs 1, not 2 | CF28 |
| M259 | (b) ignores the ` #readback"` tag | CF34 |
| M260 | (b) not tied to the source | CF31 |
| M261 | (c) checks only `disableAllHooks` | CF13 |
| M262 | (c) regex without `[ \t\r\n]*` | CF14 |
| M263 | (d) env body regex `\{[^}]*\}` | CF20 |
| M264 | (d) no `tolower` | CF17e |
| M265 | `\u` rules removed ((d) and escape) | CF19 CF23 |
| M266 | (d) terms matched in the whole text | CF22 |
| M267 | `rb_on` gate removed | CF36 CF37 CF38 CF39 |
| M268 | reads the input `file_path` instead of the allow-listed file | CF8 |
| M269 | `[ -f ] && [ -r ]` check removed | CF42 CF45 |
| M270 | size cap removed | CF46 |
| M271 | validity check removed | CF49 CF51 CF54 |
| M272 | j: tail back to `\|\| true` | CF63 CF64 CF65 |
| M273 | j: tail `[ $? != 127 ] \|\| exit 2` | CF63 |
| M274 | hmut: lib.sh name lists without `config-check` | CF39 |
| M275 | the message prints the input `file_path` | CF8 CF59 |
| M276 | imut: `HOOK_NAMES` without `config-check` | I72 |

Total: 71 CF table rows (CF17a-k is one table row with 11 cases), 10 H0/I rows (5 changed, 5 new), and 23 mutation rows: **104 table rows**.

### Failure path
- **The change itself is not stopped on any path.** ConfigChange cannot prevent it (U1), and E1 never claims to.
- **Detection fails loud where it can:**
  - a missing script (127), a missing lib.sh, a syntax error (2) or a `set -u` crash all become exit 1 through the D1 tail. That is a non-blocking hook error that carries stderr, if U9 holds.
  - Never exit 2: on ConfigChange that silently skips the reload and shows nothing.
- **Doubt about the file fails toward telling:**
  - unreadable, fifo, directory or mode 000: MSG_CHK `unreadable`;
  - over 262144 bytes: MSG_CHK;
  - invalid shape: MSG_CHK.
- **Doubt about the input fails open (quiet):** empty stdin, stdin over 64 KB, a missing or unknown `source`. That input is Claude Code's own, and the agent does not write it.
- **Timeout (5 s) fails open.** There is no `onFailure` for ConfigChange. Whether a timeout shows as a notice is UNKNOWN (U15).
- **A deeper JSON error** (a missing comma) is not detected. U14 decides whether Claude Code then drops the whole file. It is a documented residual.

### Unknown rows (the person runs these live; reuse `.claude/u1/u1.sh` and change only `log.sh`)
- **U9 (blocks the build of every TELL/CHK row).**
  - Probe `log.sh cc` does `echo 'U9 stderr probe' >&2; exit 1`. Edit the scratch settings from another shell and look at the session screen and at the transcript view (ctrl-o). Is the text shown, and where?
  - Then try `printf '{"systemMessage":"U9 json probe"}'; exit 0`.
  - If only the systemMessage shows, swap D2 step 7 to stdout `{"systemMessage":"<msg>"}` with rc 0, and the tail to `|| true`. Every TELL/CHK row changes to that literal.
  - If neither shows, E1 has no channel to the person: stop and re-plan (relay through claim-check's Stop `systemMessage`).
- **U10.** Matcher `user_settings|project_settings|local_settings` in the probe: does a project settings edit still fire it? If not, use `""` (CF9 and CF10 already cover the filtering).
- **U11.** One `claude plugin disable` from another shell: how many `cc` lines (events.log shows pairs 2 s apart)? This feeds Q2.
- **U12.** For a marketplace-installed plugin (also a local-directory marketplace, as in the probe): log `$CLAUDE_PLUGIN_ROOT`. Is it under `<cfg>/plugins/cache/`? Rule (a) depends on it (CF1-CF8).
- **U13.** Add `"env":{"READBACK_HOOKS":"0"}` to a settings file: does the ConfigChange hook's own environment already hold it? If yes, `rb_on` stands down and (d) never tells for that term. The design then needs an `env -u READBACK_HOOKS` in the D1 command.
- **U14.** Write invalid JSON into a settings file mid-session: does Claude Code drop the file (losing `enabledPlugins`) or keep the last good copy? This decides MSG_CHK's wording.
- **U15.** A probe that sleeps 10 s with timeout 5: is a timeout notice shown?
- **U16.** Does `claude import` (cli-off-routes-2 U33) write a settings file, so that ConfigChange fires?
- **U17.** Is `"DisableAllHooks": true` (wrong case) ignored by Claude Code? CF16 assumes yes.

### Open questions (owner)
- **Q2. Duplicate notices.** Default: no suppression. A dedupe file can be pre-written by the agent to hide a notice. Accept two notices per CLI action (U11)?
- **Q3. Rule (d) is state-based, so it nags.** A person whose `env` block already sets `PATH`, `HOME` or a `GIT_*` gets MSG_OFF on every edit of that file (`/model`, `/config` and permission prompts write settings). Default: keep all terms (settings-off-routes Q6). Alternative: drop `path`, `home` and `git_` from E1 and list them as residuals.
- **Q4. Symlinked settings are followed** (K5, a deviation from EB25). Accept?
- **Q5. A plugin enabled only through managed settings** gets a false `plugin disabled` notice (D3). Accept as a residual?

### Docs to update (same PR, T0)
- `docs/hooks.md:3`: four → five hooks. Add a config-check bullet: what it checks, that it tells but never stops, that it needs a restart, and that it stands down like the others. Add a sentence on the "Not closed" line `:50`.
- `docs/enforcement.md:139-142`: a new table row, `config-check | ConfigChange (user, project, local settings) | Tells the person when a settings change switches readback off …; cannot stop it`.
  - `:158`: "`disableAllHooks`, disabling the plugin are not covered here" becomes "detected and told (config-check), not prevented; prevention is tier H".
  - `:135`: one sentence that the plugin-disable text rule is frozen, with E1 as the effect check.
- `docs/install.md:20,51` and `README.md:126`: four → five hooks.
- `templates/PROJECT.md:22` and `skills/readback-tier/PROJECT.md:22`: the Hooks off name list gains `config-check`.

### Effect on other plans
- **PR-c2** (`settings-off-routes.md`, SP1-SP55, M113, M115, M122, M150): **dropped, not built.** Detection moves to E1 (CF11-CF25 cover the D3 terms and the D4 `\u` rule by effect). Prevention for the Edit/Write tools moves to tier H2 (`blockWritesOutsideWorkingDirectories`) and H1 (sandbox). D8's residual list goes to enforcement.md through PR-e5.
- **PR-c3a** `install.sh --uninstall` (CO1-CO16, the `PU` regex): **superseded.**
  - Entries stripped → E1 (b), which tells (CF27-CF30).
  - Hook files deleted → the PR-e1 exit-2 refusal, already merged (S7-S10).
- **PR-c3b** `claude purge` / `claude import` (the CO rows, `PP`/`PI` and the T4 change): **superseded.**
  - purge → PR-e1 V4 (merged, C140) plus the flag witness lost (fails safe).
  - import → E1 if it writes settings (U16).
  - CO60/CO61 (TAB in PR-c1's arm) stay as the documented R3 residual; PR-c1 is frozen.
  - M160-M166 are retired.
- **effect-based-guard.md**: D5, EB12-EB25 and M404-M409 are replaced by this plan. Add a pointer line there at build time.

### Issues
- **NOT DONE:** plan only; nothing built, no gates run.
- **UNKNOWN:** U9, whether the person sees anything at all from a ConfigChange hook. The docs say block reasons and `systemMessage` are never shown; the exit-1 stderr notice is not verified. If U9 fails, E1 has no channel and must be re-planned.
- **UNKNOWN:** U10 (matcher), U11 (fire count), U12 (cache path), U13 (env reaches the hook first), U14-U17.
- **RISK:** (d) and (c) are state checks, so a person with a legitimate `PATH` in `env` gets a notice on every settings write (Q3).
- **RISK:** detect-only. With the same uid, an agent that edits `config-check.sh` itself (A5) or sets `disableAllHooks` in a scope E1 does not watch (managed settings need root, so none today) is not told. Tier H is the only lock.
- **RISK:** the timeout fails open with no `onFailure` (U15).
- **Pre-existing:** `rb_plugin_on` reads settings files without a byte cap (`lib.sh:14`).
