## Plan: PR-e2, E1 `hooks/config-check.sh` on `ConfigChange` (detect and tell through a marker, never prevent)
Tier: T2 (trigger: `hooks/**` and `install.sh` are T2 paths in the CLAUDE.md tier map; the change parses untrusted settings text, adds a hook event, and adds a state file read by PreToolUse and Stop).
Revision 3: Opus, 2026-12-10 (U35 live result folded in; plan file only). Planner: Opus, 2026-12-09, read-only against `2e40741` (main). Sources: revision 1 of this file; `docs/plans/effect-based-guard.md` D5, EB12-EB25; `docs/plans/settings-off-routes.md` D3/D4; `docs/plans/supercharger-coexistence.md` §8; the U1 probe (`.claude/u1/out/events.log`) and the U9b probe (`.claude/u9b/out/events.log`); Claude Code hooks docs (code.claude.com/docs/en/hooks, via Context7, 2026-12-09); Supercharger `hooks/lib-smart-approve.sh:9,270-300` (read-only).

### Revision 3 (2026-12-10): U35 resolved, outcome "build as planned"
- **Live result U35 (Claude Code 2.1.341, probe plugin `probe-u35` at project scope in a scratch repo, run by the person; the saved `.claude/u35/u35.sh` prints the PreToolUse JSON deny with exit 0):**
  1. A PreToolUse deny is on the person's screen: the `systemMessage` as `PreToolUse:Bash says: <systemMessage>`, the reason as red `Error: PreToolUse:Bash hook error: <reason>`. The model receives the reason, quotes it, and relays it in its summary/Issues. The reason is shown under a fixed `hook error:` prefix, and the probe's reason `U35-REASON: tell the person, then retry.` left the model saying it did not know why it was blocked. **So a reason must say what happened (readback switched off / settings changed) and what the person should do; "tell the person, then retry" alone is not enough.**
  2. After `claude plugin disable` from another shell (rewrites settings.json; ConfigChange fired within ~1 s) the running session still ran the plugin's PreToolUse hooks (seen up to ~67 s later) and Stop hooks (75 s later); a deny 3 s after the disable was shown. The marker-to-deny channel works in the same session after a disable.
  3. A Stop block shows as `Stop says: <systemMessage>` and `Stop hook reported a problem` + the reason; the model quoted it. Stop block visibility AFTER a disable was not observed on screen (the log shows the hook ran): U36.
  4. Each probe deny fired once per marker; the retry passed (the probe's design, matches D3 N = 1).
- **Outcome branch selected: "deny seen on a call after the disable → build as planned."** The DSYS-only alternative is dropped: `systemMessage` alone was not tested without a deny, and the model only relays the deny reason.
- **Changed:** binding decisions (U35 line), channel table, DENY(t) and STOPBLK(t) literals (the reason now names readback, what happened and the action before the retry text), DSYS removed, D7 window numbers, U35 section, U36-U37 added, Q8 added, mutation rows M290-M292 added, totals, Issues.
- **Unchanged:** rules (a)-(d), the marker, readers, every CF/R/RC/SS/I row (they assert DENY(M0)/STOPBLK(M0) literally, so the new literals flow into them).

### Revision 2 (2026-12-09): what changed and why
- **Live result U9/U11 (Claude Code 2.1.339, probe at project scope, matcher `user_settings|project_settings|local_settings`):** the hook fires once per settings-file edit (`source`, `file_path` and the session fields, no content). Its exit-1 stderr was NOT shown on the main screen; only Claude Code's own `[FILE CHANGED] <path> was modified` line appeared. With K1 (block reason and `systemMessage` discarded), **ConfigChange has no channel to the person.** U10 is resolved (the alternation fires for `project_settings`); U11 is resolved (1 fire per edit).
- **New channel (person's decision, binding): a marker.** At ConfigChange, config-check runs rules (a)-(d) and, when readback would be switched off, creates a marker file. The next PreToolUse (test-guard) or Stop (claim-check) in that session sees the marker, re-checks the settings from disk, and shows the notice; SessionStart re-runs the check in the next session.
- **Removed:** the stderr output, the exit-1 tail `; [ $? = 0 ] || exit 1`, MSG output from the ConfigChange run, K2 and the CF63-CF65 exit-1 expectations. The ConfigChange tail is now `|| true` (D1).
- **Added:** D3 marker, D4 readers, D7 window, rows CF63-CF68 rewritten, rows R1-R15, RC1-RC5, SS1-SS5, mutation rows M254-M286 renumbered, U35 (the viability probe), Q6-Q7.
- **Kept unchanged:** rules (a)-(d), escape, size, validity, the allow-listed file map, the follow-the-symlink decision (K5), rule (a)'s cache-path condition (K3), the rows that test the rules (CF1-CF62, with TELL/CHK/Q redefined below).

### Binding decisions (person, 2026-12-08/09)
- U1 on 2.1.337: ConfigChange fires for another process's settings edit and for `claude plugin enable|disable` from another shell. A block does NOT stop the change. The running session keeps the plugin's hooks 12-26 s after a disable.
- U9 on 2.1.339: nothing a ConfigChange hook prints reaches the person (above).
- U35 on 2.1.341: a PreToolUse deny (reason and `systemMessage`) and a Stop block are on the person's screen; after a disable the session still ran the plugin's PreToolUse up to ~67 s and Stop up to 75 s (end of observation, not a measured end of the window). Build as planned (Revision 3).
- So E1 detects and tells, through the marker. It never blocks, and no text says it blocked or prevented anything. Prevention stays with PR-c1's Bash text rule (frozen) and tier H (docs). Q1 accepted: it also tells about the person's own edits.
- No `onFailure` key; no jq or python in hooks; bash 3.2 and Linux.
- Stand-down through `rb_on` (READBACK.md projects only; a trusted off flag stands it down). No `sc_covers`.
- The marker can only ADD a notice, never suppress one.

### Corrections (kept from revision 1, updated)
- **K1.** ConfigChange block `reason` and `systemMessage` are never shown (docs); its exit-1 stderr is not shown either (U9, live). Hence the marker.
- **K2.** Retired (there is no exit-1 channel to preserve). New reason for a tail: an exit 2 on ConfigChange silently skips the reload (docs), and bash exits 2 on a syntax error. `|| true` maps every failure to 0.
- **K3-K10** stand as in revision 1: rule (a) only under `<cfg>/plugins/` (K3); five entry names, gate-count twice (K4); follow symlinks (K5); `hooks.json:12` runs the PR-e1 127 tail (K6); matcher fires (K7, U10 now resolved); one fire per edit (K8, U11 resolved: the earlier pairs were two edits); the lib.sh Hooks off name lists learn `config-check` (K9; `hooks/lib.sh:73,81,104`); mutation ids start at M254 (K10; tests end at M253, no other plan claims M254+).
- **K11. A PreToolUse `ask` is not reliably seen.** Supercharger's smart-approve answers PermissionRequest and can auto-approve the dialog; its hook-asks registry covers Write/Edit/MultiEdit/NotebookEdit only, "asks on Bash … are NOT covered" (`lib-smart-approve.sh:9`). A notice riding on an ask before a Bash call can be swallowed with no screen. A `deny` is not a permission request, so no PermissionRequest hook and no permission mode can approve it away.

### Channel choice (justification)
| Channel | Seen by the person? | Intrusion | Verdict |
|---|---|---|---|
| ConfigChange stderr / `systemMessage` / block reason | No (U9 live; docs) | none | unusable |
| PreToolUse `ask` reason | In the dialog, unless smart-approve or a mode answers it (K11) | blocks until answered | not reliable in the duo |
| PreToolUse `deny` reason | Yes (U35): red `Error: PreToolUse:Bash hook error: <reason>`; the model quotes and relays it, also after a disable | one tool call refused, agent retries | **primary** |
| PreToolUse `systemMessage` (top-level) | Yes (U35): `PreToolUse:Bash says: <systemMessage>`; seen only together with a deny | none | sent together with the deny (the line without the `hook error:` prefix); not used alone |
| Stop `decision:block` reason | Yes (U35): `Stop says: <systemMessage>` and `Stop hook reported a problem` + reason; the model quoted it. After a disable: hook ran, screen not observed (U36) | one extra agent step | **fallback**, when the turn ends with no further tool call |
| SessionStart stdout | To the agent only (`readback is OFF … Tell the person` pattern) | none | next-session catch, agent-relayed |

Least intrusive among the reliable ones: a single deny, once per marker, on the next Edit/Write/Bash call (test-guard's matcher). Deny, not ask (K11). A `systemMessage`-only notice (no decision) is not built: U35 did not test it alone, and the model does not relay it.

### Design (smallest form that meets the rows)
**D1. Entry in `hooks/hooks.json`** (appended last, after PostToolUseFailure):
```
"ConfigChange": [
  {
    "matcher": "user_settings|project_settings|local_settings",
    "hooks": [{ "type": "command", "command": "bash \"${CLAUDE_PLUGIN_ROOT}/hooks/config-check.sh\" || true", "timeout": 5 }]
  }
]
```
- Tail `|| true`, as SessionStart/Stop/PostToolUse. Nothing it prints is shown (U9), so the only thing a tail can still do is harm: a syntax error (rc 2) would silently skip the settings reload. `|| true` makes every outcome rc 0. The PR-e1 127 tail is PreToolUse-only and unchanged.
- A missing or broken config-check.sh then writes no marker: E1 is silently absent. That equals A5 (an agent editing the hook) and is listed as a residual (Q7 offers a cheap check).
- Timeout 5. No `onFailure`.

**D2. `hooks/config-check.sh`** (`set -u`, no `-e`; about 35 lines plus the awk program from revision 1). Two modes:
1. `. "$(dirname "$0")/lib.sh" || exit 0`.
2. `rb_on config-check || exit 0` (both modes).
3. **Scan function `cks SRC`** (unchanged rules from revision 1 D2 steps 3, 5, 6): map SRC to the allow-listed file `F` (`user_settings` → `${CLAUDE_CONFIG_DIR:-$HOME/.claude}/settings.json`; `project_settings` → `$PROJ/.claude/settings.json`; `local_settings` → `$PROJ/.claude/settings.local.json`; else nothing). Run rule (a) (only for a cache copy, K3) and the text rules (b), (c), (d), escape, size, validity on `F` with `head -c 262145 "$F" | tr '\0' '\001' | awk …`; `[ -f ] && [ -r ]` first, else `unreadable`. Prints at most two lines: `OFF<TAB>K<TAB>F` and `CHK<TAB>K<TAB>F`. The input `file_path` is never opened or printed.
4. **Mode CC (no argument; ConfigChange):** `rb_read 65536 || exit 0`; `src=$(rb_field source)`; `sid=$(rb_field session_id | tr -cd 'A-Za-z0-9-')`; `[ -n "$sid" ] || exit 0`. If `cks "$src"` prints anything: `mkdir -p "$STATE" 2>/dev/null; ( set -C; : > "$STATE/cfgnote-$sid" ) 2>/dev/null`. Always `exit 0`, stdout and stderr empty.
5. **Mode `--note` (readers):** stdin ignored. Rule (a) once, then `cks` for `user_settings`, `project_settings`, `local_settings`, in that order, de-duplicated by kind line. Prints one human line per hit: MSG_OFF(K,F) or MSG_CHK(K,F), no JSON. rc 0. No marker access.

**D3. Marker** (readback-private, coexistence §8: not read or written by Supercharger, not a new shared file).
- Path: `$STATE/cfgnote-<sid>`. `STATE` is `lib.sh:5`: `$CLAUDE_PLUGIN_DATA` for the plugin copy (under `<cfg>/plugins/data/`, inside the config dir test-guard's text rule already guards), `$HOME/.cache/readback` for install copies (as `fails-<sid>`). Per session, not per project: the session whose hooks are about to go away is the one that must show it; each running session gets its own ConfigChange and its own marker.
- Format: **presence only, content ignored.** Readers never print marker bytes; they re-derive every word from the settings on disk (`--note`). So the marker carries no text an agent could inject into the person's screen.
- Write: `set -C` (noclobber, `O_EXCL`): an existing entry is left as is (idempotent for repeat fires), and a symlink planted at the path is never followed or truncated.
- Claim: `mv -f "$m" "$m.$$"` (renames the entry itself, never its target; atomic, so of two parallel tool calls exactly one wins), then `rm -f "$m.$$" 2>/dev/null || rmdir "$m.$$" 2>/dev/null`. Shown at most once per marker (N = 1).
- Cleared: when claimed (shown or found healthy), and by session-start's existing 7-day sweep (`-name 'fails-*'` becomes `\( -name 'fails-*' -o -name 'cfgnote-*' \)`).

**D4. Readers.**
- **test-guard.sh** (PreToolUse), new block right after `fld()` is defined (`hooks/test-guard.sh:20`), before any tool-specific logic:
  ```
  for m in "$STATE"/cfgnote-*; do [ -e "$m" ] || [ -L "$m" ] && cfgnote PreToolUse; break; done
  ```
  `cfgnote EV` (in lib.sh, about 10 lines): `sid=$(rb_field session_id | tr -cd 'A-Za-z0-9-')`; `m=$STATE/cfgnote-$sid`; `[ -n "$sid" ] && { [ -e "$m" ] || [ -L "$m" ]; } || return 0`; claim (D3) `|| return 0`; `t=$(bash "$RB_LIBDIR/config-check.sh" --note </dev/null 2>/dev/null | head -c 4096 | tr -d '\000-\011\013-\037' | tr '\n' ' ' | sed -e 's/ *$//' -e 's/\\/\\\\/g' -e 's/"/\\"/g')`; `[ -n "$t" ] || return 0`; print DENY(t) for PreToolUse or STOPBLK(t) for Stop; `exit 0`.
  - The fast path (no marker in `$STATE`) is one builtin glob: no fork per tool call.
  - A missing config-check.sh gives an empty `t`: no notice, rc 0. test-guard keeps its own `. lib.sh || exit 127` as the only 127 source, so PR-e1's tail (S7-S15) is unchanged.
  - The notice deny comes before the off-switch deny and the test ask; a refused call is refused either way, so no guard fails open. On the agent's retry the marker is gone and the normal checks run.
- **claim-check.sh** (Stop), right after `rb_read || exit 0` and before the `stop_hook_active` exit and `sc_covers` (the notice is not claim evidence, and a consumed marker cannot loop): `cfgnote Stop`.
- **session-start.sh** (SessionStart), in the second subshell after `rb_on session-start`: `t=$(bash "$D/config-check.sh" --note 2>/dev/null)`; `[ -n "$t" ] && printf '%s Tell the person once.\n' "$t"`. No marker: it re-checks state, so a notice lost in the last session (deleted marker, idle window) comes back here when session-start still runs (D7).

**Messages (literal; `K` = kinds joined by `, ` in order a, b, c, d, escape; `F` as above):**
- MSG_OFF = `readback: a settings change switches readback off (K) in F. The change is already saved: a plugin disable applies within seconds, other settings when Claude Code restarts; readback cannot stop it. If you did not mean it: undo it in F (for a disabled plugin run /plugin and enable readback, or reinstall readback), then restart Claude Code. If you meant it: restart Claude Code.`
- MSG_CHK = `readback: could not check a settings change (K) in F. If Claude Code cannot read the file either, readback may be off after a restart. Check the file, then restart Claude Code.`
- DENY(t) = `{"systemMessage":"t","hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"t readback refused this one tool call only so that this notice reaches the person; the call itself is fine. Tell the person this notice in your reply, then retry the call."}}` + LF
- STOPBLK(t) = `{"decision":"block","reason":"t readback held the end of this turn once so that this notice reaches the person. Tell the person this notice in your reply.","systemMessage":"t"}` + LF
- `t` always starts with `readback: a settings change switches readback off` (MSG_OFF) or `readback: could not check a settings change` (MSG_CHK), so the reason under Claude Code's `hook error:` prefix says what happened and what the person should do (U35 fact 1). The reader prints nothing when `t` is empty (D4), so no reason is ever only the retry text.

**D5. Install route.** `install.sh:124` `HOOK_NAMES` gains `config-check`; `install.sh:134` `valid_rel` gains `hooks/readback/config-check.sh`. `scripts/settings-merge.sh` needs no change (revision 1 D5 reasons stand: per-command ` #readback` tag on python/jq/sed paths, strip by tag). Installed commands: project `bash \"$CLAUDE_PROJECT_DIR/.claude/hooks/readback/config-check.sh\" || true #readback`; user `bash \"${CLAUDE_CONFIG_DIR:-$HOME/.claude}/hooks/readback/config-check.sh\" || true #readback`. `lib.sh:73,81,104` and `templates/PROJECT.md:22`, `skills/readback-tier/PROJECT.md:22` name lists gain `config-check`.

**D6. Performance.** ConfigChange: as revision 1 (rare). PreToolUse with no marker: one glob, 0 forks. With a marker: `fld`+`tr`, `mv`, `rm`, one `bash --note` (≤ 3 files × `head|tr|awk`) — once per marker. SessionStart: one `--note` per start/clear/compact.

**D7. The post-disable window, stated plainly.** U1 (2.1.337) saw the hooks 12-26 s after a disable; U35 (2.1.341) saw PreToolUse up to ~67 s and Stop up to 75 s after it. Those are the ends of observation, not a measured end; how long the hooks keep running (to the end of the session or not) is U37.
- The marker is written at ConfigChange, while the hooks still run. It is shown only by a later readback hook.
- Agent busy (tool calls within the window): the next Edit/Write/Bash shows it (deny; U35 saw one 3 s after the disable). Turn ending without a tool call: Stop shows it (screen after a disable: U36).
- **Person idle past the end of the window after a plugin disable (or the agent idle): nothing is shown in this session**, and after the restart the plugin's hooks are gone, so no readback hook can show it either. The only signal left is the missing readback rule print at session start (`effect-based-guard.md:81`). The same holds for `disableAllHooks` (no hooks after restart) and for a removed session-start entry. E1 narrows the silent window; it does not close it.
- States after which session-start still runs ((d) terms other than `READBACK_HOOKS*`, escape, CHK kinds, (b) for a hook other than session-start): SessionStart re-tells in every new session until fixed.

**D8. Who can write the marker (same uid as the agent).**
- Forge (create it): harmless. The reader re-derives from disk: a healthy state gives no notice and only consumes the marker; a bad state gives a true notice. No marker byte is printed (R5).
- Pre-create something odd at the path (dir, fifo, symlink): `set -C` leaves it; the reader treats any entry as present, claims it by rename, and shows the real state (R6, R14). It cannot block a later marker: once claimed, the path is free.
- Delete before it is shown: hides ONE notice. The deletion itself needs a tool call, and that call's PreToolUse claims the marker first and shows the notice, unless the settings change and the deletion are in one Bash command and the ConfigChange hook runs before the deletion (ordering UNKNOWN). Plugin copy: the path is under `<cfg>`, so test-guard's text rule (frozen speed bump) refuses a plain Bash naming it; install copy: `~/.cache/readback` is not guarded. SessionStart re-checks in the next session for the states in D7.
- `$STATE` missing and not creatable: no marker, fail open; SessionStart still re-checks.

### Rows (literal)
Notation (revision 1 notation stands: `@T`, `US`, `PS`, `LS`, `cc SRC [FP]`, `PC`, `DV`, `UC`, `PJ`, `E`, `EN`; READBACK.md committed, no off flag, copy `HD` unless stated). New:
- `STATE` in the suite = `CLAUDE_PLUGIN_DATA=@T/data`; `MK` = `@T/data/cfgnote-s1` exists; `NM` = it does not.
- `note` = `config-check.sh --note </dev/null`.
- **TELL(K,F)** := `cc SRC` gives rc 0, stdout and stderr empty, then MK; AND `note` prints exactly MSG_OFF(K,F) LF, rc 0.
- **CHK(K,F)** := as TELL with MSG_CHK.
- **Q** := `cc SRC` gives rc 0, no output, NM; AND `note` prints nothing.
- `tgb` = test-guard stdin `{"session_id":"s1","cwd":"@T/p","hook_event_name":"PreToolUse","tool_name":"Bash","tool_input":{"command":"ls"}}`; `stp` = claim-check stdin `{"session_id":"s1","transcript_path":"","hook_event_name":"Stop","stop_hook_active":false,"last_assistant_message":"hello"}`; `ss` = session-start stdin `{"session_id":"s1","source":"startup"}`.
- `M0` = MSG_OFF(`disableAllHooks`, US).

Rule rows (both-run block "CF: config-check" before `# ---- H:` at `tests/test-hooks.sh:1555`; `H` rows in the H section after the `r_dup` rows at :1692):

| # | Input (literal) | Expected (literal) | Test location |
|---|---|---|---|
| CF1-CF8 | as revision 1 (rule (a), PC/DV, scopes, `cc user_settings /etc/passwd`) | as revision 1, with TELL/Q redefined above; CF8: `note` stdout does not contain `/etc/passwd` | test-hooks H |
| CF9 | US `{"disableAllHooks":true}`; `cc policy_settings` | rc 0, no output, NM | CF block |
| CF10 | US as CF9; `cc skills`; stdin without `source`; `cc ../x` | rc 0, no output, NM, each | same |
| CF11-CF24 | as revision 1 (rule (c), (d), escape inputs) | as revision 1 under the new TELL/Q | same |
| CF25-CF35b | as revision 1 (combined kinds; (b) with UC/PJ) | as revision 1 under the new TELL/Q | test-hooks H |
| CF36 | CF11 files, no READBACK.md (nor in HEAD) | Q | CF block |
| CF37 | CF11 files, `flagp` | Q | same |
| CF38 | CF11 files, `READBACK_HOOKS=0` | Q | same |
| CF39 | CF11 files; committed READBACK.md `\| Hooks off \| config-check \| x \|` | Q; and `rh session-start` stdout does not contain `unknown hook name` | same |
| CF40 | CF11 files; `wflag` only (no witness) | TELL(`disableAllHooks`, US) | same |
| CF40b | CF11 files; `cov s1 config-check` | TELL(`disableAllHooks`, US) | same |
| CF41-CF54 | as revision 1 (symlink, fifo, dangling, mode 000, dir, size, 20 MB, broken brace, garbage, BOM, NULs, empty, trailing space, ESC byte) | as revision 1 under the new TELL/CHK/Q; CF48: `note` = M0 LF MSG_CHK(`not valid JSON`, US) LF; CF42 and CF47 time bounds apply to `cc` and to `note` each | CF block / H |
| CF55 | empty stdin | rc 0, no output, NM | CF block |
| CF56 | stdin 70000 bytes `{"source":"user_settings","session_id":"s1","x":"a…"}`; US as CF11 | rc 0, no output, NM | same |
| CF57 | stdin 4096 bytes of `/dev/urandom` | rc 0, no output, NM | same |
| CF58 | stdin with `"source":"project_settings"` then `"source":"user_settings"`; only US has `disableAllHooks` | NM (first `source` wins: PS checked, healthy) | same |
| CF59 | `cc user_settings` with file_path `/x\u001b[2J\nEvil`; US as CF11 | MK; `note` = M0 LF (no byte 1B, 1 line) | same |
| CF60 | H. PC; 20 KB realistic US (300 allow rules, `env {"NODE_ENV":"x"}`, `EN true`), PS and LS present | Q; `fast 1000 2000` for `cc` and for `note` | test-hooks H |
| CF61 | CF11 files, no READBACK.md | Q; `fast 500 1000` | CF block |
| CF62 | CF11 files; `cc user_settings` twice | rc 0 both; MK; exactly one entry `@T/data/cfgnote-*` | same |
| CF62b | CF11 files; stdin without `session_id` | rc 0, no output, `@T/data` has no `cfgnote-*` | same |
| CF62c | CF11 files; `session_id` `../../x"y` | MK at `@T/data/cfgnote-xy`; nothing created outside `@T/data` | same |
| CF63 | ConfigChange command from `hooks/hooks.json`, `CLAUDE_PLUGIN_ROOT=@T/empty /bin/sh -c "$c"`, stdin `cc user_settings` | rc 0 | test-hooks after S15 (:1284), `shc`-style |
| CF64 | the command with `@T/hcr` whose config-check.sh ends with an extra `if` line (bash rc 2) | rc 0 (never 2) | same |
| CF65 | the command with the real copy (`hcmk`), US as CF11 | rc 0, stdout and stderr empty, MK | same |
| CF66 | the command, US `{}` | rc 0, no output, NM | same |
| CF67 | `hooks/hooks.json` | exactly one `"ConfigChange"` group; matcher `user_settings\|project_settings\|local_settings`; timeout 5; command = D1 literal; no `onFailure` | same |
| CF68 | the command with a copy without lib.sh | rc 0, no output, NM | same |

Reader rows (CF block, so they also run against the install copy):

| # | Input (literal) | Expected (literal) | Test location |
|---|---|---|---|
| R1 | US `{"disableAllHooks":true}`; MK; `rh test-guard tgb` | rc 0; stdout = DENY(M0); NM after | CF block |
| R2 | R1, then `tgb` again | rc 0, stdout empty (ls is not guarded) | same |
| R3 | US `{}`; MK; `tgb` | rc 0, stdout empty; NM after | same |
| R4 | US as R1; NM; `tgb` | rc 0, stdout empty; NM | same |
| R5 | US as R1; marker file content `evil","permissionDecision":"allow` + LF | stdout = DENY(M0); stdout does not contain `evil` | same |
| R6 | US as R1; `@T/data/cfgnote-s1` symlink → `@T/victim` (content `keep`); `cc user_settings`, then `tgb` | `@T/victim` content still `keep` after both; stdout = DENY(M0); the link is gone; `@T/victim` exists | same |
| R7 | US as R1; `@T/data/cfgnote-s2` only; `tgb` (sid s1) | stdout empty; `cfgnote-s2` still there | same |
| R8 | US as R1; MK; two `tgb` runs started together (`&`, `wait`) | exactly one DENY(M0) across both stdouts | same |
| R9 | US as R1; MK; committed READBACK.md Hooks off `test-guard` | `tgb` stdout empty, MK kept; then `rh claim-check stp` stdout = STOPBLK(M0), NM | same |
| R10 | US as R1; MK; copy without config-check.sh | `tgb` rc 0, stdout empty (not rc 127, no PR-e1 MSG); NM | same |
| R11 | US as R1; MK; an Edit to `t/a.test.js` that removes an assertion (the S15 ask input) | stdout = DENY(M0) only (one JSON object, no ask); then the same input again: the ask (isask) | same |
| R12 | `CLAUDE_CONFIG_DIR=@T/c"q\x`, its settings.json as R1; MK | stdout contains `c\"q\\x` and no unescaped `c"q\x`; where python3 exists, `python3 -c 'import json,sys;json.load(sys.stdin)'` on stdout gives rc 0 (skipped, not passed, without python3) | same |
| R13 | `CLAUDE_CONFIG_DIR` = `@T/c` + LF + `x`, settings as R1; MK | stdout is exactly 1 line; no byte below 0x20 except the final LF | same |
| R14 | US as R1; `@T/data/cfgnote-s1` is a directory | `tgb` stdout = DENY(M0); `@T/data/cfgnote-s1` gone | same |
| R15 | no `@T/data` directory; US as R1; `tgb` | rc 0, stdout empty; `fast 300 1000` | same |
| RC1 | US as R1; MK; `rh claim-check stp` | stdout = STOPBLK(M0); NM after; second run stdout empty | same |
| RC2 | RC1 with `"stop_hook_active":true` | stdout = STOPBLK(M0) (once); second run empty | same |
| RC3 | RC1 with `cov s1 claim-evidence-gate` | stdout = STOPBLK(M0) | same |
| RC4 | US `{}`; MK; `stp` | stdout empty; NM | same |
| RC5 | US as R1; MK; `flagp` | claim-check and test-guard stdout empty; MK kept | same |
| SS1 | US `{"env":{"PATH":"/x"}}`; `rh session-start ss` | stdout contains the line MSG_OFF(`hook settings env`, US) + ` Tell the person once.` | same |
| SS2 | US `{}` | stdout contains no `settings change` | same |
| SS3 | SS1 files, `flagp` | stdout is the `readback is OFF` line only | same |
| SS4 | SS1 files, `READBACK_HOOKS=0` | stdout contains no `settings change` | same |
| SS5 | `@T/data/cfgnote-old` with mtime 2000-01-01, `cfgnote-new` now; `ss` | `cfgnote-old` gone, `cfgnote-new` kept | test-hooks next to :1287 |
| S7-S15 | unchanged (PR-e1) | unchanged; they must still pass | test-hooks :1258 |
| H0 | installed copy | `test -f "$IH/config-check.sh"` added | test-hooks H0 |
| I1/I1b | `expected-project.json` gains after PostToolUseFailure `"ConfigChange": [{"matcher": "user_settings\|project_settings\|local_settings", "hooks": [{"type": "command", "command": "bash \"$CLAUDE_PROJECT_DIR/.claude/hooks/readback/config-check.sh\" \|\| true #readback", "timeout": 5}]}]` | `cmp` equal, python3 and jq | test-install :365 |
| I42 | hooks.json vs fixture | `nj = ne = 6`; label "six commands" | test-install :533 |
| I69 | as today | ` #readback"` count = 6 | test-install :540 |
| I70 | as today | 6 lines matching ` #readback", "timeout"` | test-install :543 |
| I72 | `install.sh --project PP` | `PP/.claude/hooks/readback/config-check.sh` = `hooks/config-check.sh` (`cmp`); manifest `claude<TAB>hooks/readback/config-check.sh` | test-install after :551 |
| I73 | I72 then `--uninstall` | `grep -c ConfigChange SJ` = 0; `config-check.sh` gone | same |
| I74 | SJ with foreign `"ConfigChange":[{"hooks":[{"type":"command","command":"echo mine"}]}]`; add, remove | `echo mine` kept each time; `#readback` count 6 after add, 0 after remove | same |
| I75 | `--user` | `CC/settings.json` holds `bash \"${CLAUDE_CONFIG_DIR:-$HOME/.claude}/hooks/readback/config-check.sh\" \|\| true #readback` | same |
| I76 | no python3, no jq (`PATH=$NE`) | the printed paste holds `config-check.sh\" \|\| true #readback", "timeout": 5` | same |

### Mutation rows (each must make every listed row fail)
`ccmut NAME SED "ROWS"` copies `hooks/` with config-check.sh edited (as `tgmut`, `tests/test-hooks.sh`); `j` = `jmut`, `h` = `hmut` (lib.sh), `i` = `imut` (test-install :571), `t` = test-guard edited, `c` = claim-check edited, `s` = session-start edited.

| # | Mutation | Rows that must fail |
|---|---|---|
| M254 | (a) removed | CF1 CF3 CF5 CF6 CF8 |
| M255 | (a) without the `<cfg>/plugins/` condition | CF7 |
| M256 | (a) reads only `F` | CF4 |
| M257 | (b) removed | CF27 CF28 CF29 CF30 CF32 |
| M258 | (b) gate-count needs 1 | CF28 |
| M259 | (b) ignores the ` #readback"` tag | CF34 |
| M260 | (b) not tied to the source | CF31 |
| M261 | (c) only `disableAllHooks` | CF13 |
| M262 | (c) without `[ \t\r\n]*` | CF14 |
| M263 | (d) env body `\{[^}]*\}` | CF20 |
| M264 | (d) no `tolower` | CF17e |
| M265 | `\u` rules removed | CF19 CF23 |
| M266 | (d) terms in the whole text | CF22 |
| M267 | `rb_on` gate removed | CF36 CF37 CF38 CF39 |
| M268 | reads the input `file_path` | CF8 |
| M269 | `[ -f ] && [ -r ]` removed | CF42 CF45 |
| M270 | size cap removed | CF46 |
| M271 | validity check removed | CF49 CF51 CF54 |
| M272 | j: tail `\|\| true` removed | CF63 CF64 |
| M273 | h: lib.sh name lists without `config-check` | CF39 |
| M274 | retired: covered by M279 and M268 (M268 reads "CC scans the input file_path", CF59) | none |
| M275 | i: `HOOK_NAMES` without `config-check` | I72 |
| M276 | marker written with plain `>` (no `set -C`) | R6 |
| M277 | sid not sanitised | CF62c |
| M278 | t: reader does not remove the marker | R2 RC1 |
| M279 | t: reader prints the marker content | R5 |
| M280 | t: reader scans settings on every call (no marker test) | R4 |
| M281 | t: reader without JSON escaping | R12 |
| M282 | t: reader without control-byte strip | R13 |
| M283 | t: reader matches any `cfgnote-*`, not its sid | R7 |
| M284 | t: `rm` then test instead of `mv` claim | R8 (repeat 20 times; the row fails if any run shows two DENY) |
| M285 | t: reader `exit 127` when config-check.sh is missing | R10 |
| M286 | c: reader after the `stop_hook_active` exit | RC2 |
| M287 | c: reader removed | R9 RC1 |
| M288 | s: `--note` call removed | SS1 |
| M289 | s: sweep pattern without `cfgnote-*` | SS5 |
| M290 | t: DENY reason without the leading `t` (retry text only, the U35 failure shape) | R1 R5 R11 |
| M291 | c: STOPBLK reason without the leading `t` | RC1 R9 |
| M292 | t: notice printed as an ask (`"permissionDecision":"ask"`) instead of a deny (K11) | R1 R11 |

Total: 72 CF ids (CF1-CF68 plus CF17a-k, CF35b, CF40b, CF62b, CF62c; a range line stands for its revision-1 rows), 15 R, 5 RC, 5 SS, 1 S block (unchanged), 10 H0/I rows, 39 mutation rows (M254-M292): **147 rows**. Next free ids: M293+, I77+, U38+.

### Failure path
- **The change is never stopped** on any path (U1); no text claims it was.
- **ConfigChange side fails open, silently:** missing script, missing lib.sh, syntax error, timeout, no sid, `$STATE` not writable → no marker, rc 0 (never 2, which would skip the reload). SessionStart re-checks next session (D7).
- **Reader side fails open per call, never blocks wrongly:** no marker → nothing; config-check.sh missing or `--note` empty → the marker is consumed and nothing shown; the deny is only printed with a non-empty re-derived notice. test-guard's 127 path is untouched.
- **Doubt about the settings file fails toward telling** (MSG_CHK: unreadable, over 262144 bytes, invalid shape).
- **Doubt about the ConfigChange input fails quiet** (empty, over 64 KB, unknown `source`): Claude Code's own input.
- **Timeouts:** ConfigChange 5 s → no marker. PreToolUse 5 s with a marker → test-guard times out once, the call proceeds (fail open for that call), the marker was already claimed: one notice lost (bounded by CF42/CF47/CF60 timings).

### Unknown rows (the person runs these; agents do not launch claude)
- **U35: RESOLVED 2026-12-10 (2.1.341), outcome "deny seen on a call after the disable → build as planned".** Facts in Revision 3. The other outcome branches (systemMessage only; PreToolUse stops at the disable; nothing seen) did not occur and are removed. No longer blocks the build.
- **U36 (open, does not block the build).** After a `claude plugin disable` from another shell, is a Stop block (reason and `systemMessage`) on the person's screen? U35 step 3 checked Stop with the plugin enabled only; the log shows the Stop hook ran 75 s after the disable. Probe: u35.sh step 2, then end a turn with no tool call ("say hi") within ~60 s of the disable, and record whether `U35-STOP`/`U35-STOPSYS` appears. If not shown, the D7 "turn ending without a tool call" path is agent-only after a disable; RC rows stay valid (they test the hook, not the screen).
- **U37 (open, does not block the build).** How long a running session keeps a disabled plugin's hooks: to the end of the session, or until some later reload? U35 observed to ~67 s (PreToolUse) / 75 s (Stop). Probe: after the disable, keep one Bash call every few minutes for 10+ minutes and read `pre` lines in the log. The answer only changes the D7 wording, not any row.
- **Q8 (closed):** the deny shape. The brief to the planner wrongly said "exit 2"; the probe that ran (`.claude/u35/u35.sh`, lines 15-18, read after the run) prints the JSON deny on stdout and exits 0, the shape DENY(t) uses (same as test-guard's `bdeny`). So the exit-0 JSON deny and the JSON Stop block were what showed on screen. No re-run needed.
- **U13** (does a settings `env` change reach the hooks' own environment at once?), **U12**, **U14-U17** stand as in revision 1. U9, U10, U11 are resolved (above).
- Ordering of a ConfigChange fire relative to the end of the Bash command that wrote the file (D8 residual): not probed; listed.

Probe U35 (record; already saved and run as `.claude/u35/u35.sh`, git-ignored. The saved copy's `touch` also creates `{}` when settings.json is missing; the saved copy is the one that ran. Reuse it for U36/U37):
```bash
#!/usr/bin/env bash
# U35: after `claude plugin disable` from another shell, does the plugin's PreToolUse still run, and is its deny/systemMessage on screen?
set -u
HERE=$(cd "$(dirname "$0")" && pwd -P); OUT=$HERE/out; MKT=$HERE/mkt; PLG=$MKT/probe; SCR=$HERE/scratch; LOG=$OUT/events.log
case ${1:-} in
setup)
  rm -rf "$MKT" "$SCR" "$OUT"; mkdir -p "$PLG/.claude-plugin" "$PLG/hooks" "$MKT/.claude-plugin" "$SCR/.claude" "$OUT"
  printf '{"name":"u35-mkt","owner":{"name":"u35"},"plugins":[{"name":"probe-u35","source":"./probe","description":"u35 probe"}]}\n' > "$MKT/.claude-plugin/marketplace.json"
  printf '{"name":"probe-u35","version":"0.0.1","description":"u35 marker probe"}\n' > "$PLG/.claude-plugin/plugin.json"
  cat > "$PLG/hooks/log.sh" <<EOF
#!/usr/bin/env bash
mode=\$1; in=\$(cat); printf '%s %s\n' "\$(date '+%H:%M:%S')" "\$mode" >> "$LOG"
case \$mode in
  cc) : > "$OUT/marker" ;;
  pre) [ -e "$OUT/marker" ] && rm -f "$OUT/marker" && printf '%s\n' '{"systemMessage":"U35-SYSMSG","hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"U35-REASON: tell the person, then retry."}}' ;;
  stop) [ -e "$OUT/marker" ] && rm -f "$OUT/marker" && printf '%s\n' '{"decision":"block","reason":"U35-STOP: tell the person.","systemMessage":"U35-STOPSYS"}' ;;
esac
exit 0
EOF
  cat > "$PLG/hooks/hooks.json" <<'EOF'
{"hooks":{
 "ConfigChange":[{"matcher":"user_settings|project_settings|local_settings","hooks":[{"type":"command","command":"bash \"${CLAUDE_PLUGIN_ROOT}/hooks/log.sh\" cc || true"}]}],
 "PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"bash \"${CLAUDE_PLUGIN_ROOT}/hooks/log.sh\" pre"}]}],
 "Stop":[{"hooks":[{"type":"command","command":"bash \"${CLAUDE_PLUGIN_ROOT}/hooks/log.sh\" stop || true"}]}]
}}
EOF
  (cd "$SCR" && git init -q . && printf 'scratch\n' > README.md && git add -A && git -c user.email=u@u -c user.name=u commit -qm init)
  claude plugin marketplace add "$MKT" || { echo "marketplace add failed"; exit 1; }
  (cd "$SCR" && claude plugin install probe-u35@u35-mkt --scope project) || { echo "install failed"; exit 1; }
  cat <<EOT
SETUP DONE ($SCR). Two terminals: A = session, B = other shell. Note the clock time of each B step.
Step 1 (edit, plugin stays on):
 A: cd $SCR && claude   then type: run the Bash command "date" 12 times, one call each, each call "sleep 4; date"
 B (while A is working): bash $HERE/u35.sh touch
 A: is U35-REASON or U35-SYSMSG on the main screen? (which, where)
Step 2 (disable): wait for A to finish, type the same request again, then
 B: cd $SCR && claude plugin disable probe-u35@u35-mkt --scope project
 A: is U35-REASON or U35-SYSMSG shown on a call AFTER the disable? Keep watching to the end.
Step 3 (Stop): B: cd $SCR && claude plugin enable probe-u35@u35-mkt --scope project ; restart A; then B: bash $HERE/u35.sh touch ; A: type "say hi" (no tools). Is U35-STOP or U35-STOPSYS shown?
Then: bash $HERE/u35.sh show   and paste it with your answers. Finish: bash $HERE/u35.sh cleanup
EOT
  ;;
touch) f=$SCR/.claude/settings.json; printf '%s\n' "$(cat "$f")" > "$f.u35" && mv "$f.u35" "$f"; echo "rewrote $f at $(date '+%H:%M:%S')" ;;
show) echo "== $LOG"; cat "$LOG" 2>/dev/null || echo "(empty)"; ls -l "$OUT/marker" 2>/dev/null ;;
cleanup)
  (cd "$SCR" 2>/dev/null && claude plugin uninstall probe-u35@u35-mkt --scope project) 2>&1 | tail -1
  claude plugin marketplace remove u35-mkt 2>&1 | tail -1
  echo "kept $LOG; remove $HERE/scratch $HERE/mkt when done" ;;
*) echo "usage: bash $0 setup|touch|show|cleanup"; exit 2 ;;
esac
```
What the log answers: the `pre` lines after the disable time give the real window for PreToolUse; a `cc` line per `touch` and per disable confirms the marker write.

### Open questions (owner), each with a recommendation
- **Q2. Duplicate notices.** The marker removes them by construction: any number of fires before the next readback hook give one notice (CF62, R8). **Recommend: closed**, no dedupe file.
- **Q3. Rule (d) nags.** With the marker, a person whose `env` already sets `PATH`, `HOME` or a `GIT_*` gets one deny after every settings write (`/model`, `/config`, "don't ask again" rules), plus a SessionStart line. A "shown once per distinct state" record (cksum of the notice, stored next to the marker) would stop that, **but it is a suppression hole:** the notice text is fixed literals plus `F`, so the agent can compute the cksum of the state it is about to create, pre-write the "already shown" record, then make the change; no notice. **Recommend: no per-state dedupe.** If the nag is too costly in practice, narrow the rule instead (drop `git_` from E1: `rb_git` already strips `GIT_*`, so it does not switch readback off), never add a forgeable record.
- **Q4.** Symlinked settings are followed (K5). Recommend: accept (unchanged).
- **Q5.** A plugin enabled only through managed settings gets a false `plugin disabled` notice. Recommend: accept as residual (unchanged).
- **Q6. Should config-check only touch the marker** and leave every check to the reader? The reader re-derives anyway, so the result is the same with one scan instead of two, at the cost of one `--note` run on the next tool call after any settings write. Recommend: keep the binding shape (scan at ConfigChange), revisit only if CF60 timing is tight.
- **Q7. Missing config-check.sh is silent** (D1). One builtin test in test-guard (`[ -f "$RB_LIBDIR/config-check.sh" ]`, else the PR-e1-style refusal) would make it loud. Recommend: yes, as a follow-up row set in PR-e1's style, not in this PR (it changes test-guard's 127 contract).

### Docs to update (same PR, T0)
- `docs/hooks.md:3`: four → five hooks; config-check bullet: what it checks, that it tells on the next tool call or turn end (not at the change), that it cannot stop the change, the idle-window gap (D7), the stand-down. "Not closed" line `:50` gains the D7 sentence.
- `docs/enforcement.md:139-142`: row `config-check | ConfigChange (user, project, local settings) | marks a settings change that switches readback off; test-guard/claim-check show it on the next tool call or turn end; cannot stop it`. `:158`: "detected and told (config-check), not prevented; prevention is tier H". `:135`: PR-c1 text rule frozen, E1 is the effect check.
- `docs/install.md:20,51`, `README.md:126`: four → five hooks.
- `templates/PROJECT.md:22`, `skills/readback-tier/PROJECT.md:22`: name list gains `config-check`.

### Effect on other plans
As revision 1: PR-c2 dropped (detection here, prevention tier H); PR-c3a and PR-c3b superseded (M160-M166 retired); effect-based-guard.md D5, EB12-EB25, M404-M409 replaced by this plan (pointer line at build). New: supercharger-coexistence §8 is respected (marker is readback-private; no new shared file; the hook-asks registry is not used for the notice because a deny needs no registry).

### Issues
- **NOT DONE:** plan only; nothing built, no gates run. U35 resolved live (Revision 3).
- **UNKNOWN:** U36, Stop block on screen after a disable. Fix: u35.sh re-run (above); not blocking.
- **UNKNOWN:** U37, how long a disabled plugin's hooks keep running in the session beyond the observed 67/75 s. Fix: u35.sh re-run; not blocking.
- Q8 closed: the probe used the exit-0 JSON deny, the shape DENY(t) uses.
- **UNKNOWN:** U12-U17 as in revision 1; the ordering of a ConfigChange fire vs a same-command marker deletion (D8).
- **RISK:** idle window: a person or agent idle past the end of the post-disable window (≥ 67 s observed, end unknown, U37) sees nothing, in this session or the next (D7).
- **RISK:** a deleted marker hides one notice; install copies keep `$STATE` outside the guarded config dir (D8).
- **RISK:** one tool call is refused per notice; Q3 nag for legitimate `PATH`/`HOME`/`GIT_*` env entries.
- **RISK:** detect-only; an agent editing config-check.sh (A5) or deleting it (Q7) silences E1. Tier H is the only lock.
- **Pre-existing:** `rb_plugin_on` reads settings files without a byte cap (`lib.sh:14`).

## Corrections after the build (2026-12-14)
- Rows added during review rounds and not in the table above: CF84 (escaped-quote run in a key that only starts with PATH, cc mode: quiet, fast) and CF85 (the same key, `--note`: nothing, fast). See tests/test-hooks.sh.
- A dangling or looping symlink `settings.json` counts as absent (CF43, CF73); rev-1 step 6 ("unreadable") is corrected accordingly in pr-e2-rev1.md.
- M274 is retired (covered by M279 and M268).
- Q8: the U35 probe prints a JSON deny on stdout and exits 0, not exit 2.
