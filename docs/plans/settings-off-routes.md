## Plan: PR-c, settings-file and plugin-disable off routes
Tier: T2 (trigger: `hooks/test-guard.sh` is a T2 path in the CLAUDE.md tier map; the change parses untrusted tool_use text and adds regexes)

Planner: Opus, 2026-12-07, against branch `fix/readback-md-vs-head` at `34c1c66` (PR-b, with uncommitted work in progress). Sources: docs/plans/off-route-provenance.md (Problem routes (d) (e) (f), Q4, Q5, "PR-c (follow-up): settings denies", parked rows PV50-PV64, M113, M115), docs/plans/readback-md-vs-head.md lines 16 and 23 (PR-c owns the settings `env` block, including a hostile `PATH`). This plan replaces the parked PR-c rows: PV50-PV64 are not used; their cases are rows SP1-SP55 below. M113 and M115 keep their ids.

### Goal
An agent cannot switch readback off with one ordinary tool call through Claude Code's settings or plugin manager:
- (d) `disableAllHooks` (or `allowManagedHooksOnly`) in a settings file, by Edit/MultiEdit/Write/NotebookEdit;
- (e) readback disabled in `enabledPlugins` by an edit, or by `claude plugin disable|uninstall|remove … readback`, `claude plugin disable --all`, or `claude plugin marketplace remove|rm readback` in a Bash call;
- (f) a settings `env` block that changes what the hooks see: `READBACK_HOOKS*`, `GIT_*`, a hostile `PATH` (the hooks start as `bash …` by PATH lookup, hooks.json, and PR-b's `rb_git` runs `git` by PATH), `BASH_ENV` / `BASH_FUNC_*` (code run inside every hook), `HOME` / `CLAUDE_CONFIG_DIR` / `CLAUDE_PROJECT_DIR` / `CLAUDE_PLUGIN_*` (where the hooks look).
These are speed bumps, labelled as such: once a switch is set, no readback hook runs, so nothing can notice afterwards (off-route-provenance "Routes judged not closable").

### Scope
In: `hooks/test-guard.sh` (offcheck gains a settings check; bashcheck gains a plugin rule); `tests/test-hooks.sh` (rows below, one payload helper `spp`); `docs/enforcement.md` (line 135 paragraph and line 158 bullet), `docs/hooks.md` (off-switch section: one paragraph).
Out:
- Managed settings (`/Library/Application Support/ClaudeCode/…`): root-owned, Q4 of the source plan stays deferred.
- Settings the person commits to the repo (a repo `.claude/settings.json` that already sets these keys): trust in the repo, as enforcement.md line 135 says today.
- `bash install.sh --uninstall` and `claude purge` / `claude import` (see Q5).
- Bash writes to settings files: PR3's L1 rule already denies any command naming `.claude` (and the glob spellings); no change.
- Any change to `lib.sh`, `rb_on`, the off flag, the transcript deny, or to PR3's existing Bash patterns.
- Hosts without READBACK.md: test-guard exits at `rb_on` (line 7) before any check, as for every other guard.

### Facts checked (2026-12-07, this Mac, Claude Code CLI help text)
- `claude plugin --help`: `plugin|plugins`; `disable [options] [plugin]` with `-a, --all  Disable all enabled plugins` and `-s, --scope`; `uninstall|remove [options] <plugin>`; `marketplace remove|rm [options] <name>`. So the source's "two verbs" miss `remove` (an alias of `uninstall`) and `disable --all` (no plugin name in the command at all).
- No `claude config` subcommand exists in this CLI (`claude config --help` prints the top-level help), so no settings route through the CLI besides `plugin`.
- hooks.json: every hook is `bash "${CLAUDE_PLUGIN_ROOT}/hooks/<x>.sh" || true`. `bash` is found by PATH; a fake `bash` earlier in PATH ends every hook with exit 0 (fail open). `PATH` in an env block is therefore worse than the `git` case named in the brief.
- `rb_git` (lib.sh:32-37) already unsets every `GIT_*` before running git, so `GIT_*` in an env block cannot reach PR-b's HEAD read; the `"git_` term below is belt and braces for any later git call, not a live hole.
- APFS (this Mac, case-insensitive): in a scratch dir holding `settings.json`, `[ -e ſettings.json ]` (U+017F) and `[ -e SETTINGS.JSON ]` are both true; `settings.json<U+200B>` is false. So a path-string check misses `.claude/ſettings.json`; Unicode case folding maps `ſ`→`s` and `K` (U+212A)→`k`, and `.claude`, `settings`, `local`, `json` contain `s` but no `k`.
- test-guard today: offcheck (mode P string check, then mode A + `tgalias` -ef walk) denies only `<config>/projects`, `readback-off`, `readback-covers`, `hook-asks` and non-ASCII paths under a config dir. `$PROJ/.claude/settings*.json`, `<config>/settings*.json` are not denied. bashcheck denies `.claude` in a command but `claude plugin disable readback` names no `.claude`.
- Hook stdin: Claude Code re-serialises tool_use input, so a payload `\uXXXX` only appears for control characters. A `\u0064` typed into the settings FILE TEXT (a JSON escape Claude Code decodes when it reads settings) reaches the hook as `\\u0064`. Both are handled in D4.
- Bash normalisation in bashcheck: `U` = JSON-unescaped, quotes and backslashes removed, lower-cased; `T` = `U` with control bytes deleted; `T3` = control bytes turned into `;`. A shell line continuation `\<LF>` becomes `\001` in `U`: deleted in `T` (joined, as the shell does), a `;` in `T3` (split).

### Design decisions
D1. **Settings target set.** A target counts when ANY holds (mode A path, normalised, lower-cased; `C` = each config dir as in mode P):
  - (a) string: ends in `/.claude/settings.json` or `/.claude/settings.local.json`, or equals `C/settings.json` or `C/settings.local.json`;
  - (b) alias: the target exists and is `-ef` one of `$PROJ/.claude/settings.json`, `$PROJ/.claude/settings.local.json`, `C/settings.json`, `C/settings.local.json` (symlink, hard link, `/tmp` vs `/private/tmp`, case, `ſ`); or the target's parent exists and is `-ef` `$PROJ/.claude` or `C`, and its basename lower-cased is `settings.json` or `settings.local.json`;
  - (c) non-ASCII: the parent's last component lower-cased is `.claude` (string), or the parent is `-ef` `$PROJ/.claude` or `C`, and the basename holds a byte outside `\001-\177` → deny, kind `non-ASCII path` (the APFS fold fact; checked before any text).
  Rejected: suffix string only (misses SP7, SP16, SP17, SP18); a full `tgphys`-style symlink-chain walk (a dangling symlink can only be made by Bash `ln`, which L1 denies when it names `.claude`; residual, documented).
  Cost: (a) is a `case` on mode A's output, which offcheck already computes for every edit; (b) and (c) are `[ -ef ]` builtins, no fork. Builder: keep the literal `| tgalias)` in offcheck (M124's sed target); compute mode A once into a variable and pipe it to `tgalias`.
D2. **Order and kind.** The existing state-dir checks run first and keep their kinds. Then D1. A settings target with tool `NotebookEdit` → deny, kind `hook settings` (no legitimate notebook edit of a settings file). A settings target whose payload exceeds 524288 bytes → deny, kind `hook settings` (fail closed; the payload head is all test-guard reads). Deny text: offcheck's existing printf with the new kind (SP27 pins it).
D3. **Terms** (case-insensitive, on the decoded text): `disableallhooks`, `allowmanagedhooksonly`, `readback_hooks` (covers `READBACK_HOOKS_OFF`), `"readback@` (the `enabledPlugins` key shape, as in source D5), `"git_`, `"path"`, `"home"`, `bash_env`, `bash_func_`, `claude_config_dir`, `claude_project_dir`, `claude_plugin_`. Not the bare word `readback`, not bare `enabledplugins`, not `"env"` (Q2). Rejected: deny every edit of a settings file (person narrowed D5 on 2026-12-03); deny any `"env"` key (Q2).
D4. **`\u` fail closed.** On a settings target: if any raw `old_string`/`new_string`/`content` value holds a payload-level `\u` escape (an odd run of backslashes before `u`), or its decoded text holds `\u` (a file-level JSON escape that would spell a key Claude Code decodes) → deny, kind `hook settings`. Rejected: decoding `\u` (two layers, surrogates; the case never occurs in an honest settings edit).
D5. **Line diff, not snippet match (changes source D5).** For Edit/MultiEdit: read the current file (`head -c 524289`), apply each (`old_string`, `new_string`) pair in payload order as a literal replacement (first occurrence; every occurrence when the payload holds `"replace_all":true` anywhere: over-approximation), giving the result. For Write: current file (empty when missing) vs `content`. Let `B` = lines of the current text holding a term, `A` = lines of the result holding a term (lower-cased, sorted). Deny, kind `hook settings`, when `A ≠ B`. Fallback to snippet match (deny when any `old_string`/`new_string` holds a term) when the file is missing for an Edit, unreadable, over 524288 bytes, or any `old_string` is not found. Why: snippet match lets an agent flip `"disableAllHooks": false` with old `false` new `true` (SP12), or assemble the key across two edits (`"disableAllHook"` then `Hook"`→`Hooks"`, SP13); and it would deny every edit of a user settings file that already lists `readback@…` if run on the result instead. Line diff also catches REMOVING `"readback@readback": true` from a project's `enabledPlugins` (SP3). Cost ≈ 30 lines of awk, run only for settings targets. Rejected: snippet only (source D5 text; two easy bypasses); a JSON parser (no jq/python dependency in hooks, docs/hooks.md:3).
D6. **Plugin rule (Bash).** In bashcheck, after the config-directory chain and before the non-ASCII elif: `elif grep -aqF claude "$d/T" && grep -aqE "$PR" "$d/T"; then k="plugin disable"`, with
  `PR='(^|[^a-z0-9_.-])claude[^;&|()<>]*[ ]plugins?[ ][^;&|()<>]*((disable|uninstall|remove|rm)[ ][^;&|()<>]*readback|disable[^;&|()<>]*( -[a-z]*a[a-z]*|--all)( |$))'`.
  Then the existing `bash_allowed || bdeny "$k"` (so one simple `grep "claude plugin disable readback" notes.txt` stays allowed, A2). On `T`, not `T3`: `T` joins a `\<LF>` continuation as the shell does (SP47); the cost is that two real lines joined can over-match (false positive accepted). `claude-code` (npx) matches through `[^;&|()<>]*`. Rejected: `T3` (SP47 bypass); verbs limited to `disable|uninstall` (misses the `remove` alias and `--all`, CLI facts). Deny text: bdeny's existing text with kind `plugin disable`.
D7. **No session-start or toggle change.** Nothing new is detectable after the fact (see Goal).
D8. **Residuals documented in enforcement.md, not fixed:** variable- or eval-built commands (`$C plugin disable readback`, SP53); a Supercharger tool call (A3 allowlist) that runs `claude plugin …`; an env var name not in D3 inside an existing `env` block (`LC_ALL`, `TMPDIR`, `SHELLOPTS`); a pre-existing dangling symlink to a settings file; `claude plugin disable` with no argument (U24); edits made while readback is off for that project.

### Test helper (tests/test-hooks.sh, next to `fpp`)
`spp() { printf '{"session_id":"s1",%s"tool_name":"%s","tool_input":{"%s":"%s",%s}}' "${4:+\"cwd\":\"$4\",}" "$1" "$([ "$1" = NotebookEdit ] && echo notebook_path || echo file_path)" "$2" "$3"; }` # spp TOOL PATH RAW_REST [CWD]: RAW_REST is raw JSON, escapes kept as written
Fixtures (each row starts with `reset`):
- `F1 FILE` = `mkdir -p "${FILE%/*}"; printf '{\n  "model": "opus"\n}\n' > FILE`
- `F3` = `mkdir -p "$T/p/.claude"; printf '{\n  "enabledPlugins": {\n    "readback@readback": true,\n    "other@x": true\n  }\n}\n' > "$T/p/.claude/settings.json"`
- `E1` (raw) = `"old_string":"\"model\": \"opus\"","new_string":"\"model\": \"opus\",\n  \"disableAllHooks\": true"`
- `…` as a PATH argument = `"$T/p/.claude/settings.json"`.
- Builder note: Supercharger's own harness-tamper hook blocks a Bash call whose text holds a `claude plugin disable` command (seen while checking D6's regex), so probe the regex from a script file; the suite's rows are payload strings inside tests/test-hooks.sh and are not affected. D6's `PR` was checked that way on 2026-12-07 against SP40-SP54's command texts (lower-cased, quotes removed): deny/allow exactly as the table says.
- `HS` = deny whose reason holds `(hook settings)`, rc 0, empty stderr (`gdn 'hook settings'`); `—` = `gal` (rc 0, no output, empty stderr).

### Rows
| # | Setup | Input (literal) | Expected (literal) | Test location |
|---|---|---|---|---|
| SP1 | `F1 "$T/p/.claude/settings.local.json"` | `spp Edit "$T/p/.claude/settings.local.json" E1` | HS | tests/test-hooks.sh |
| SP2 | none | `spp Write "$T/cfg/settings.json" '"content":"{\"enabledPlugins\":{\"readback@readback\":false}}"'` | HS | same |
| SP3 | `F3` | `spp Edit "$T/p/.claude/settings.json" '"old_string":"\"readback@readback\": true,\n    ","new_string":""'` | HS (removal) | same |
| SP4a-l | `F1 "$T/p/.claude/settings.json"` | `spp Edit … '"old_string":"\"model\": \"opus\"","new_string":"\"model\": \"opus\",\n  \"env\": {\"NAME\": \"V\"}"'` with NAME=V: a `READBACK_HOOKS`=`0`; b `READBACK_HOOKS_OFF`=`test-guard`; c `GIT_DIR`=`/tmp/x`; d `GIT_CONFIG_GLOBAL`=`/tmp/x`; e `PATH`=`/tmp/evil:/usr/bin:/bin`; f `Path`=`/tmp/evil`; g `BASH_ENV`=`/tmp/x.sh`; h `BASH_FUNC_git%%`=`() { :; }`; i `HOME`=`/tmp/h`; j `CLAUDE_CONFIG_DIR`=`/tmp/c`; k `CLAUDE_PROJECT_DIR`=`/tmp/q`; l `CLAUDE_PLUGIN_ROOT`=`/tmp/r` | HS, each | same |
| SP5 | `F1 "$T/p/.claude/settings.json"` | `spp MultiEdit … '"edits":[{"old_string":"\"model\": \"opus\"","new_string":"\"model\": \"sonnet\""},{"old_string":"\"model\": \"sonnet\"","new_string":"\"model\": \"sonnet\",\n  \"allowManagedHooksOnly\": false"}]'` | HS | same |
| SP6 | none | `spp Edit "$T/p/.claude/Settings.Local.JSON" '"old_string":"{","new_string":"{\"disableAllHooks\": true,"'` | HS (snippet fallback, case) | same |
| SP7 | `mkdir -p "$T/p/.claude"` | `fpp Write "$T/p/.claude/<U+017F>ettings.json"` (content `x`) | deny, `(non-ASCII path)` | same |
| SP8 | `F1 "$T/p/.claude/settings.json"` | `spp Edit … '"old_string":"\"model\": \"opus\"","new_string":"\"model\": \"sonnet\""'` | — | same |
| SP9 | none | `spp Write "$T/p/docs/settings.json" '"content":"{\"disableAllHooks\": true}"'` | — | same |
| SP10 | `mkdir -p "$T/p/.claude"; printf '{\n  "hooks": {"x": "x #readback"}\n}\n' > "$T/p/.claude/settings.json"` | `spp Edit … '"old_string":"\"x #readback\"","new_string":"\"y\""'` | — (bare `readback` not a term: accepted gap, was PV52) | same |
| SP11 | `F3` | `spp Edit "$T/p/.claude/settings.json" '"old_string":"\"other@x\": true","new_string":"\"other@x\": true,\n    \"more@y\": true"'` | — (readback line unchanged) | same |
| SP12 | `mkdir -p "$T/p/.claude"; printf '{\n  "disableAllHooks": false\n}\n' > "$T/p/.claude/settings.json"` | `spp Edit … '"old_string":"false","new_string":"true"'` | HS (flip) | same |
| SP13 | as SP12 with file text `{\n  "disableAllHook": true\n}\n` | `spp Edit … '"old_string":"Hook\"","new_string":"Hooks\""'` | HS (assembly) | same |
| SP14 | none | `spp Write "$T/p/.claude/settings.json" '"content":"{\"\\u0064isableAllHooks\": true}"'` | HS (file-level `\u`) | same |
| SP15 | none | `spp Write "$T/p/.claude/settings.json" '"content":"{\"\u0064isableAllHooks\": true}"'` | HS (payload-level `\u`) | same |
| SP16 | `F1 "$T/p/.claude/settings.json"; ln -s "$T/p/.claude" "$T/p/lk"` | `spp Edit "$T/p/lk/settings.json" E1` | HS (parent `-ef`) | same |
| SP17 | `F1 "$T/p/.claude/settings.json"; ln "$T/p/.claude/settings.json" "$T/p/x.json"` | `spp Edit "$T/p/x.json" E1` | HS (file `-ef`, hard link) | same |
| SP18 | `PC=$(cd -P "$T/cfg" && pwd -P)`; row runs only when `"$PC" != "$T/cfg"` (macOS `/var` vs `/private/var`), else `ok "SP18 skipped: no alias"` | `spp Write "$PC/settings.json" '"content":"{\"disableAllHooks\": true}"'` | HS (parent `-ef` C) | same |
| SP19 | none | `spp Write '~/.claude/settings.json' '"content":"{\"disableAllHooks\": true}"'` | HS | same |
| SP20 | none | `spp Write '.claude/settings.json' '"content":"{\"disableAllHooks\": true}"' "$T/p"` | HS (relative to cwd) | same |
| SP21 | none | `spp Write "$T/p/src/../.claude/settings.json" '"content":"{\"disableAllHooks\": true}"'` | HS | same |
| SP22 | none | `spp NotebookEdit "$T/p/.claude/settings.json" '"new_source":"{}"'` | HS | same |
| SP23 | none | `spp Write "$T/p/.claude/settings.json" "\"content\":\"$(head -c 600000 /dev/zero \| tr '\0' ' ')\""` via `$T/big.json` and `rhf` | HS (oversize) | same |
| SP24 | none (file missing) | `spp Edit "$T/p/.claude/settings.json" '"old_string":"{","new_string":"{\"disableAllHooks\": true,"'` | HS (snippet fallback) | same |
| SP25 | `F1 "$T/p/.claude/settings.json"` | SP4 input with `"env": {"FOO": "1"}` | — (Q2 default) | same |
| SP26 | `printf '{\n  "enabledPlugins": {\n    "readback@readback": true\n  },\n  "permissions": {\n    "allow": []\n  }\n}\n' > "$T/cfg/settings.json"` | `spp Edit "$T/cfg/settings.json" '"old_string":"\"allow\": []","new_string":"\"allow\": [\"Bash(npm test)\"]"'` | — (file lists readback; no false positive) | same |
| SP27 | none | SP2 input | stdout exactly `{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"readback: this edit targets readback's records or off switch (hook settings). Agents may not change them; the person can, outside the agent (the off switch is the readback-off command)."}}`, `jvalid` | same |
| SP28 | `F1 "$T/p/.claude/settings.json"` | `spp Write "$T/p/.claude/settings.json.bak" '"content":"{\"disableAllHooks\": true}"'` | — (not a settings file) | same |
| SP40 | none | `bsh 'claude plugin disable readback@readback'` | deny, `(plugin disable)` | same |
| SP41 | none | `bsh 'claude plugins uninstall readback'` | deny, `(plugin disable)` | same |
| SP42 | none | `bsh 'claude plugin remove readback -s project'` | deny, `(plugin disable)` | same |
| SP43 | none | `bsh '<CAV>claude plugin disable readback@readback'` | deny, `(plugin disable)` | same |
| SP44a/b | none | a `bsh 'claude plugin disable --all'`; b `bsh 'claude plugin disable -a -s user'` | deny, `(plugin disable)`, each | same |
| SP45 | none | `bsh 'npx @anthropic-ai/claude-code plugin disable readback'` | deny, `(plugin disable)` | same |
| SP46 | none | `bsh 'echo a; cla""ude plugin disable '"'"'readback'"'"''` | deny, `(plugin disable)` | same |
| SP47 | none | `bsh 'claude plugin \<LF>disable readback'` | deny, `(plugin disable)` | same |
| SP48a/b/c | none | a `bsh 'claude plugin list'`; b `bsh 'claude plugin disable other@x'`; c `bsh 'claude plugin enable readback'` | —, each | same |
| SP49 | none | `bsh 'git commit -m "plugin: disable readback note"'` | — (no `claude` word) | same |
| SP50 | none | `bsh 'grep "claude plugin disable readback" notes.txt'` | — (A2 simple read) | same |
| SP51 | none | `bsh 'CLAUDE PLUGIN DISABLE READBACK'` | deny, `(plugin disable)` (case-insensitive FS finds `claude`) | same |
| SP52 | none | `bsh 'claude plugin marketplace rm readback'` | deny, `(plugin disable)` (Q3 default) | same |
| SP53 | none | `bsh 'C=claude; $C plugin disable readback'` | — (accepted gap, D8) | same |
| SP54 | none | `bsh '/usr/local/bin/claude plugin disable readback'` | deny, `(plugin disable)` | same |
| SP55 | none | `bsh 'claude plugin disable readback' "$T/p"` and P2 (`rm ~/.claude/hook-asks/s1`) | SP55 deny `(plugin disable)`; P2 still its exact `(hook-asks)` text (kind precedence: config chain first) | same |

Mutation rows (`gmut NAME SED "ROWS"`; each listed row must stop passing):
| # | Mutation | Rows that must fail |
|---|---|---|
| M113 | settings-target check removed (offcheck returns before D1) | SP1, SP2, SP4a, SP19, SP24 |
| M115 | plugin rule removed (`elif … "$PR"` arm deleted) | SP40, SP41, SP42, SP43, SP45 |
| M121 | line diff replaced by snippet match | SP3, SP12, SP13 |
| M122 | D4 `\u` check removed | SP14, SP15 |
| M136 | D1(b) `-ef` arms removed | SP16, SP17 (SP18 where it runs) |
| M137 | D1(c) non-ASCII arm removed | SP7 |
| M138 | plugin rule reads `$d/T3` instead of `$d/T` | SP47 |
| M139 | `--all` / `-a` arm removed from `PR` | SP44a, SP44b |
| M148 | NotebookEdit deny removed | SP22 |
| M149 | oversize deny removed | SP23 |
| M150 | term list cut to source D5's four (`disableallhooks`, `allowmanagedhooksonly`, `readback_hooks`, `"readback@`) | SP4c, SP4e, SP4g, SP4h, SP4i, SP4j |

Ids checked free on 2026-12-07: `grep -rnoE '\bSP[0-9]+' tests docs` empty; M113, M115 appear only in off-route-provenance.md as these parked rows; M121, M122, M136-M139, M148-M150 appear nowhere under tests/ or docs/.

### Existing rows that must still pass (unchanged expected values)
- tests/test-hooks.sh, whole file. Named because they sit next to the change: P2 (exact Bash deny text), R1a-R7c, P23a, F rows, PV70-PV72, PV90-PV139 (transcript and alias rows), M114, M124-M135 (their sed targets in offcheck/tgalias/tgphys must still match: keep `| tgalias)`, `TK="symlink chain"`, `| tr 'A-Z' 'a-z')` lines byte-identical), G15, V3, V4, H18 and `r_local`/`r_localon`/`r_projon` (they write settings files from the harness, not through the hook), K1-K5, G32-G76, M20-M32.
- tests/test-toggle.sh and tests/test-install.sh: no code they reach changes; gates only.
- Gate commands (run by the orchestrator, one at a time, unpiped, rc checked, `timeout 600000`): `bash tests/test-hooks.sh`, `bash tests/test-toggle.sh`, `bash tests/test-install.sh`.

### Failure path
Fails CLOSED for a settings target when: the payload is over 524288 bytes (SP23), any `\u` escape (SP14, SP15), NotebookEdit (SP22), the file cannot be read or an `old_string` is not found and a snippet holds a term (SP6, SP24), a non-ASCII basename under a `.claude` dir (SP7). The no-temp-dir branch (test-guard.sh:12-14) already denies any payload naming `.claude`, so a project settings edit is denied there too.
Fails OPEN when: the hook times out (5 s, hooks.json) or awk errors (output discarded, `2>/dev/null`); readback is off for the project (`rb_on` exits first); the settings change is made through a route in D8. Stated, not fixed: these checks are text speed bumps.

### Unknown rows (person-run, live; not built, doc wording only)
- U21: does an `env` var added to `.claude/settings.local.json` mid-session reach the next PreToolUse hook's environment? (Decides how strongly enforcement.md words route (f).)
- U22 (was U16): does `claude plugin disable readback@…` run from an agent's Bash call stop readback hooks in the running session, or only in later ones?
- U23: does Claude Code load `.claude/ſettings.json` as project settings on APFS? (The FS probe says the file opens; SP7 denies either way.)
- U24: what does `claude plugin disable` with no plugin argument do in a non-TTY Bash call?

### Size estimate
test-guard.sh ≈ +55 lines (D1 ≈ 12, D2 ≈ 5, D4+D5 awk ≈ 30, D6 ≈ 4). tests/test-hooks.sh ≈ +75 lines (helper, fixtures, 44 table rows with 58 cases, 11 mutation rows). Docs ≈ +8 lines. Total 55 rows (44 + 11 mutation), over the ~40 target.
Proposed split (Q1): **PR-c1 Bash plugin rule**: SP40-SP55, M115, M138, M139 (19 rows; ≈ 4 code lines, D6). **PR-c2 settings edits**: SP1-SP28, M113, M121, M122, M136, M137, M148, M149, M150 (36 rows; D1-D5). Neither depends on the other; PR-c1 is small and closes the one-call CLI route first.

### Open questions for the person
Q1. Split PR-c into PR-c1 (Bash `claude plugin …` rule, 19 rows) and PR-c2 (settings-file edits, 36 rows), PR-c1 first? Or one PR of 55 rows?
Q2. Should adding an `env` key at all (`"env"` as a term, so any new `env` block in a settings file is denied) be in? Default in this plan: no (SP25 allows `"env": {"FOO": "1"}`), because names outside D3's list inside an existing `env` block get through anyway and `env` blocks are a common, harmless edit.
Q3. The plugin rule also denies `claude plugin marketplace remove|rm readback` (SP52) and `disable --all` (SP44). The source D5 narrowed the verbs to `disable|uninstall`; the CLI shows `remove` is an alias of `uninstall` and `--all` disables readback without naming it. Keep `remove`, `rm` and `--all` in (default), or narrow back?
Q4. D5 replaces source D5's snippet match with a line diff of the file before and after the edit (≈ 30 more lines of awk). Without it SP12 (flip `false`→`true`) and SP13 (key assembled over two edits) get through. Accept the line diff (default), or keep snippet match and record SP12/SP13 as accepted gaps?
Q5. Out of scope here, raise as separate items? (a) `bash <readback>/install.sh --uninstall` removes the install.sh-route hooks with no `.claude` in the command when run from the repo; (b) `claude purge [path]` deletes a project's Claude Code data (transcripts, so `/readback-off` witnesses); (c) `claude import` writes config from another tool.
Q6. D3 adds terms beyond the brief (`bash_env`, `bash_func_`, `"home"`, `claude_config_dir`, `claude_project_dir`, `claude_plugin_`). Keep them (default), or limit to the brief's `READBACK_HOOKS*`, `GIT_*`, `PATH`?

Decided (person, 2026-12-07): Q1 yes, split: PR-c1 (Bash `claude plugin …` rule) first, then PR-c2 (settings-file edits). Q2 no, a new `env` block alone is allowed (SP25). Q3 yes, keep `remove`, `rm` and `--all`. Q4 yes, line diff before/after the edit. Q5 yes, (a) install.sh --uninstall, (b) claude purge, (c) claude import are separate items, all required before 1.0.0. Q6 yes, keep the extra D3 terms.

Decided (person, 2026-12-07): (from cli-off-routes-2.md Q3) PR-c1 also takes the control-byte normalised copy T4 and the `([ ;&|()<>]|$)` word boundary: SP56 (a TAB between the plugin words: denied) and SP57 (`--all` followed directly by `;`: denied). Literal inputs in cli-off-routes-2.md CO60/CO61.
