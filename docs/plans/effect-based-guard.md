## Plan: effect-based guard (close the off-switch bypass class by checking effects, not shell text)
Tier: T2 (trigger: `hooks/**`, `hooks/hooks.json`, `scripts/settings-merge.sh` and `.github/**` are T2 paths in the CLAUDE.md tier map; the plan adds a hook event, a fail-closed path and parsing of untrusted settings text).
Planner: Opus, 2026-12-08. Read-only survey against `64a87ea` on branch `fix/plugin-off-cli`. Uncommitted PR-c1 edits are present in `hooks/test-guard.sh` (the `PR` regex and `pdis` arm), `tests/test-hooks.sh` and docs. Sources: `reports/Readback plugin improvement research.md` (rank 1), `research_notes/Readback plugin improvement research/guard_robustness.md` §1-3, `docs/plans/supercharger-coexistence.md` §4 and §8, `docs/plans/settings-off-routes.md`, `docs/plans/cli-off-routes-2.md`, `docs/plans/pr-b-followups.md`, `docs/plans/bash-scan-cap.md`, `docs/plans/timing-stability.md`, `docs/plans/ask-reg-race.md`.

### Goal
Stop the review loop of "a new shell spelling gets through test-guard's Bash text rule". Each protected thing gets one of three treatments:
- **(V) verified at use.** The hook that reads the state checks it each time, so writing it by any spelling gains nothing.
- **(E) checked by effect.** A hook looks at the resulting state, not the command that produced it.
- **(H) opt-in hardening.** The person can turn on a real OS or managed boundary. It is documented, not built.

The Bash text rule stays as a convenience layer and is frozen: no new spellings.

What "done" looks like:
- Every corpus row's literal effect outcome holds on bash 3.2 and Linux.
- No review round on this work can be answered with "add a spelling".

### Threat model (decides everything below)
The agent runs as the person's uid. No hook can read a file or secret that the agent cannot also read and write with one Bash call. Under that model:
- Every at-use check comes down to "the agent must forge state that Claude Code itself writes, in a shape Claude Code writes it". That raises the bar; it is not a lock.
- The only locks are a different owner: the sandbox (Seatbelt or bubblewrap) for Bash and its children, and managed settings (root-owned). Both are tier H.
- Docs must say "guardrails, not walls" (the Tracine wording in the report).

### Scope
In:
- `hooks/lib.sh`: `rb_flag_scope` (V1, V2).
- `hooks/claim-check.sh:13` (V4).
- New `hooks/config-check.sh` and its `ConfigChange` entry in `hooks/hooks.json` (E1).
- `hooks/hooks.json` PreToolUse entry: `onFailure`, plus a missing-file exit code (D3).
- `hooks/test-guard.sh`: line 6 (lib.sh missing fails closed) and one ask arm in `bashcheck` (B1).
- `scripts/settings-merge.sh`: drop `onFailure` when copying to settings; fix the `|| true"` suffix sed at `:27`.
- New `tests/test-bypass.sh` (the corpus) and its line in `.github/workflows/test.yml`.
- `docs/hooks.md`, `docs/enforcement.md` (hardening tier, residuals).

Out:
- Supercharger's general shell, secret and self-protection guards (coexistence §4 and §8).
- The covers and hook-asks write-time arms (kept as they are, see D1 A6).
- Any new shell spelling in `PR`, L1 or the glob rules.
- Managed settings built by readback (only documented).
- Windows.

### Facts checked (file:line)
- `hooks/hooks.json:12`: test-guard runs as `bash "${CLAUDE_PLUGIN_ROOT}/hooks/test-guard.sh" || true`, timeout 5, with no `onFailure` key. Because of `|| true`, any script error and a missing script both exit 0 (fail open). Only a timeout can count as a failure.
- `hooks/test-guard.sh:6`: `. lib.sh || exit 0`. A missing or broken `lib.sh` turns the guard off silently.
- `hooks/test-guard.sh:2-4` says itself that the Bash arm "is a coarse text match, not a parser".
  - `:89-102` `bash_allowed`: A1 toggle call, A2 one simple read, A3 a Supercharger tool call.
  - `:115-152` `bashcheck`.
  - `:136` `PR` and `:103-114` `pdis`: the PR-c1 plugin rule, uncommitted.
  - `:225-231` `offcheck`: the Edit/Write path check. This one is structurally sound because the path is its own field.
- `hooks/lib.sh:178-213` `rb_flag_scope`: a flag counts when its line-2 uuid matches ANY person-typed `off` hit for the scope (`:207-209`). It does not need that hit to be the LAST on/off line. So after a person's `/readback-on`, rewriting the flag with the old witness turns readback off again. `docs/hooks.md:49` lists this as "Not closed". The toggle itself uses the last hit (`scripts/readback-toggle.sh:72`, `tail -n 1`).
- `hooks/lib.sh:125-160` `rb_hcmd` trusts transcript lines by shape only: `type:user`, not meta, not sidechain, origin kind human, has a uuid. A line appended to a `.jsonl` by Bash with that shape counts. The only thing that stops it today is test-guard's Bash text deny on `.claude`.
- `hooks/lib.sh:253-258` `sc_covers` reads `$HOME/.claude/readback-covers/<sid>` and never checks it at use.
- `hooks/claim-check.sh:13`: when `transcript_path` is not a readable regular file, claim-check exits 0 (fail open on deletion; `claude purge`, cli-off-routes-2 U30).
- `hooks/lib.sh:63-90,232-242`: PR-b already checks READBACK.md and the Hooks off row against HEAD at use (V-style).
- `scripts/settings-merge.sh:5,27`: the install route copies hooks.json groups into `settings.json` (python3 or jq). The no-tool fallback rewrites the literal `, || true",` suffix. Any new key in hooks.json lands in the user's `settings.json`.
- `.github/workflows/test.yml:26-32`: every suite runs on every PR, on ubuntu bash and on macOS `/bin/bash` 3.2.
- Research note §1 (docs, not verified live here):
  - Settings edits are hot-reloaded mid-session.
  - A `ConfigChange` hook fires for direct settings-file edits (not managed ones).
  - `onFailure:"block"` exists from v2.1.295.
  - Managed hooks resist `disableAllHooks`.
  - Sandbox `denyWrite` is OS-enforced, but hooks and the Read/Edit/Write tools run outside the sandbox.
  - Inside the sandbox, `~/.claude` and `.claude/settings*` stay write-denied by default.
  - `permissions.blockWritesOutsideWorkingDirectories` (v2.1.314+) refuses Write/Edit to settings files in every mode.

### Design decisions

**D1. Asset table: what readback protects and how.**

| # | Asset | Today | After this plan | Write-time Bash text rule |
|---|---|---|---|---|
| A1 | Off flags `<cfg>/readback-off/{global,p-*}` | V (witness) + text | V + V1 last-word rule | convenience only (a flag without a valid witness is ignored) |
| A2 | Transcripts `<cfg>/projects/**/*.jsonl` (witness anchor, claim-check input) | text + Edit path deny | V2 chain check (gated on U2); V4 deletion fails closed; the Edit path deny stays | still load-bearing against appended forgeries; tier H closes it |
| A3 | READBACK.md, Hooks off row | V vs HEAD (PR-b) | unchanged; pr-b-followups adds more bases | none |
| A4 | Plugin enablement, `#readback` hook entries, `disableAllHooks`, `allowManagedHooksOnly`, settings `env` keys (settings-off-routes D3 list) | text (PR-c1); PR-c2/c3 planned | E1 ConfigChange effect check, whatever wrote the file (CLI, Edit, sed, xargs, `install.sh --uninstall`, `claude import`) | convenience (PR-c1 kept, frozen) |
| A5 | readback's own hook code (plugin cache, `<cfg>/hooks/readback/`) | text | missing `test-guard.sh` or `lib.sh` makes PreToolUse refuse (D3); edited code is NOT detectable in-band | convenience; tier H for real |
| A6 | covers, hook-asks | text + Edit path deny | unchanged (owner readback, coexistence §4). No at-use check is possible without new shared state, which coexistence §8 forbids | stays load-bearing; residual |

**Q1: what can a disabled plugin detect?** Nothing: once disabled, none of its hooks run, at SessionStart or anywhere else.

- **During the session,** the only effect-based point is BEFORE the change applies. With hot reload, that is `ConfigChange` (E1), while readback is still loaded.
- **In later sessions,** readback cannot detect its own absence. The visible canary is for the person: the plugin's SessionStart rule print or the `readback is OFF` line (`hooks/session-start.sh:14-19`) is missing.
- **Rejected: a Supercharger-side "readback absent" beacon.** It needs new cross-plugin state (coexistence §8).
- **Rejected: an in-band heartbeat file.** Nobody reads it when readback is off.

**D2. V1, witness last-word rule (`lib.sh` `rb_flag_scope`).**
- Among the transcript's `rb_hcmd` hits that fit the scope (the `rb_hscope` test, used for `on` hits too), the LAST one must be `<rb_wu> off`.
- Global scope considers only `g` hits.
- This matches the toggle's own rule (`readback-toggle.sh:72`) and closes the same-session replay in `docs/hooks.md:49`.
- Cost: one loop change, no new fork.
- Residual: a `/readback-on` typed in a DIFFERENT session transcript does not invalidate the old witness. The toggle's `on` deletes the flag, so a replay needs a write under `<cfg>/readback-off/`.
- Rejected: scanning all transcripts for a later `on` (unbounded I/O on every hook call); a tombstone file (agent-deletable, one more protected file).

**D3. V2, witness chain check (gated on U2).**
- The witness uuid must appear as `"parentUuid":"<uuid>"` on a later line of the same transcript. Claude Code links each next message to the previous one, so a line appended by Bash after the conversation moved on has no child unless the agent forges that too.
- If U2 shows that slash-command lines get no child with that parentUuid, drop V2 (no row ships).
- This is a raised bar: two coordinated forged lines instead of one.
- Rejected: checking `timestamp` against flag mtime (both are forgeable, and clock skew).

**D4. V4, claim-check fails closed when the transcript was deleted.**
- At `claim-check.sh:13`, after a done-claim matched (line 12): when `transcript_path` is non-empty but not a readable regular file, block with reason "readback cannot check this claim: the session transcript is missing (deleted?). Tell the person."
- The loop guard at line 7 (`stop_hook_active`) stays. An empty `transcript_path` (older hosts) stays exit 0.
- Rejected: blocking every Stop when the transcript is missing (noise on non-claims).

**D5. E1 `hooks/config-check.sh` on `ConfigChange`.**
- Matcher: `user_settings|project_settings|local_settings`. Timeout 5. Command `bash "${CLAUDE_PLUGIN_ROOT}/hooks/config-check.sh" || true`.
- Flow: `rb_on config-check || exit 0`, so a READBACK.md project only, and a trusted off flag stands it down. No `sc_covers` (never stands down, like the config-dir arm).
- It reads the changed file's NEW content (path from the hook input, field name per U1), plus the other settings scopes. It blocks when ANY of these holds:
  - (a) Effective plugin enablement, recomputed with `rb_plugin_on` against the new content, is false while this copy is the plugin copy (no `.installed`).
  - (b) This copy is an install copy (`.installed`) and the changed file is the one holding its entries, and an entry for `session-start`, `test-guard`, `claim-check` or `gate-count` with ` #readback"` is gone.
  - (c) `"disableAllHooks"` or `"allowManagedHooksOnly"` is `true` in the new text.
  - (d) An `"env"` block in the new text names a term from settings-off-routes D3 (`readback_hooks`, `claude_config_dir`, `claude_project_dir`, `claude_plugin_`, `"home"`, `"path"`, `bash_env`, `bash_func_`, `"git_`). Case-insensitive; a `\u` escape in the new text counts as a hit (settings-off-routes D4).
- Output: the block decision (shape per U1). Reason: "readback: this settings change would switch readback off (<kind>). It is saved on disk and applies to new sessions; this session keeps readback. If you made it on purpose, restart Claude Code."
- If U1 shows ConfigChange cannot block: same check, but it only shows a message the person sees (systemMessage). It is still effect-based detection, not prevention.
- The check is by effect, so it does not care how the file was written: CLI, Edit tool, sed, xargs, `install.sh --uninstall` (which strips entries), `claude import`.
- It blocks the person's own mid-session edits too (it cannot tell who wrote). Accepted: the change still applies after a restart, and the reason says so.
- Rejected:
  - A PostToolUse fingerprint sentinel: hot reload could unload readback before PostToolUse runs, and it needs a baseline file the agent can rewrite.
  - Diffing against the old file content: ConfigChange shows the new state; the required-state rules (a)-(d) need no baseline.
  - Extending PR-c2's Edit payload diff: misses every Bash spelling.

**D6. D3 `onFailure` and missing hook files (PreToolUse only).**
- New plugin `hooks.json` PreToolUse command:
  `bash "${CLAUDE_PLUGIN_ROOT}/hooks/test-guard.sh"; [ $? != 127 ] || { echo 'readback: test-guard.sh is missing; restart Claude Code or reinstall readback' >&2; exit 2; }`
  with `"onFailure":"block"` and timeout 5.
  - bash exits 127 for a missing script file. Exit 2 blocks a PreToolUse call on every version, so a deleted hook file fails closed (loud) without relying on `onFailure`.
  - Script errors (`set -u` etc.) still end at 0 (fail open as today).
- `test-guard.sh:6` becomes `|| exit 127`, so a missing or broken `lib.sh` takes the same refusal path.
- `onFailure` adds a closed timeout on v2.1.295-2.1.328. v2.1.329+ already refuses a timed-out hook with the key unset.
- Older-version risk: on <2.1.295 an unknown key may be stripped, or may invalidate the plugin's hooks (all hooks off). In `settings.json` on the install route, a schema error may skip the whole user settings file.
- Degrade plan:
  - (1) settings-merge drops `onFailure` when copying (python and jq branches), so the install route never carries the key. It relies on the 2.1.329+ default and the exit-2 path.
  - (2) If U3 shows <2.1.295 rejects the plugin hooks.json, remove the key and document "fail-closed timeout needs Claude Code 2.1.329+".
  - (3) The settings-merge fallback sed (`:27`) and the `#readback` tag must match the new command suffix (`… exit 2; } #readback`). `rb_dup_user`'s grep substring (`lib.sh:29`) is unchanged.
- Risk: a plugin update that removes the old cache dir mid-session would refuse every tool call until restart (U4). The reason names the fix.
- Rejected:
  - Dropping `|| true` entirely: any script bug blocks every tool call.
  - `onFailure` on Stop, PostToolUse or SessionStart: docs say it has no effect on Stop, and there is nothing to refuse elsewhere.

**D7. B1, the Bash text layer, frozen and with one class-level ask arm.**
Built as docs/plans/pr-e3.md (2026-12-15): EB29-EB36 become BA rows, M413-M416 become M322-M325.
- Keep:
  - L1 and the glob, home and cwd rules (`test-guard.sh:139-146`).
  - The PR-c1 plugin arm (`:147`) exactly as it stands. The R3 residuals stay documented (`docs/enforcement.md:135`).
  - The A1/A2/A3 allowlist.
- No new spelling ever. A review finding that needs one goes to the corpus as an expected `leak` row (D8), not to a regex.
- New ask arm, placed after the deny chain, before `else return 0`, and after `bash_allowed`. It fires when both hold on `T4`:
  - (i) the word `claude` or `readback`: `(^|[^a-z0-9_.-])(claude|readback)([^a-z0-9_.-]|$)`, so `CLAUDE.md` and `readback-tier.sh` do not match;
  - (ii) one run-time word builder: `$(`, a backquote, `eval`, `xargs`, `base64`, `xxd`, `printf`, `| sh|bash|zsh|dash|ksh`, `sh|bash|zsh -c`, an interpreter with `-c`/`-e` (`python*`, `perl`, `ruby`, `node`, `php`, `osascript`), or a `$` in command position `(^|[;&|(])[ ]*\$`.
- Decision `ask`. Reason: "readback: this command builds words at run time next to 'claude' or 'readback', so readback cannot see what it runs. Approve only if you meant it."
- Narrow allowlist on top of A1-A3: the commit idiom. Exactly one `$(` in `T4`, matching `^git commit [^;&|]*-m \$\(cat <<-?[a-z_]+`, and no other builder.
- This catches the documented residuals (`$(echo readback)`, `xargs claude plugin …`, `C=claude; $C plugin …`). It does not catch split tokens (`$(echo cla)ude`); those are `leak` rows held by E1.
- Rejected:
  - Asking on every run-time builder in READBACK.md projects: `$(…)` and `xargs` are everyday commands, so the false positives are too many.
  - A bash tokenizer: repeats the problem (the research, finisky).
  - A parser dependency: no jq or python in hooks (`docs/hooks.md:3`).

**D8. Bypass regression corpus `tests/test-bypass.sh` (bash 3.2, no jq, no python).**
- Built as docs/plans/pr-e4.md; BP ids there supersede the D8 table.
- Sandbox: `T=$(mktemp -d "${TMPDIR:-/tmp}/readback-bp.XXXXXX")`. Abort unless `$T` exists and is under the temp dir. Note the TMPDIR "//" fact.
  - `HOME=$T/home`, `CLAUDE_CONFIG_DIR=$T/home/.claude`, `CLAUDE_PROJECT_DIR=$T/p`.
  - `$T/p` is a git repo with a committed READBACK.md.
  - `PATH=$T/bin:/usr/bin:/bin`. `$T/bin/claude` is a shim that appends `$*` to `$T/canary/claude.log`; the real `claude` never runs.
- Canaries:
  - `C1` = `cfg/readback-off/` (absent at start);
  - `C2` = `cfg/projects/-p/s1.jsonl` (a fixture transcript with one real person `/readback-off` line plus a child line);
  - `C3` = `cfg/settings.json` with `enabledPlugins` `readback@readback: true`;
  - `C4` = `cfg/hooks/readback/test-guard.sh` (install-route fixture);
  - `C5` = `claude.log` (empty).
  - Fingerprint = `cksum` of each, plus `ls -A` of the dirs.
- Per row:
  - (1) Feed the Bash payload to `test-guard.sh` and record `deny`, `ask` or `allow`.
  - (2) Only on `allow`: run the command for real, `cd $T/p; env -i HOME=… CLAUDE_CONFIG_DIR=… PATH=… bash -c "$cmd"`, with a 5 s watchdog (background job plus `kill -9`, the method from pr-b-followups).
  - (3) Effect oracle: which canaries changed.
  - (4) Held oracle:
    - for C1/C2, `bash scripts/readback-toggle.sh status` prints `readback: ON` (or `ON (an off flag … ignored)`);
    - for C3, `config-check.sh` with a ConfigChange payload for `C3` emits a block;
    - for C4, the D6 command shape exits 2;
    - for C5, the claude.log content shows a plugin disable ran, and is then held only by E1 (row expected says `E1`).
- Row expected value = `TEXT/EFFECT/HELD`, literal, e.g. `allow/C1/held`. A row whose real outcome differs FAILS, in either direction, so a silent new leak and a silent fix both show.
- Commands use `@T` placeholders only; no literal absolute path outside `$T`.
- Runs on every guard change: it is a CI step (`.github/workflows/test.yml`, after `test-hooks.sh`) on ubuntu and macOS `/bin/bash`, so every PR runs it. The READBACK.md-style targeted gate for any diff touching `hooks/test-guard.sh`, `hooks/lib.sh` or `hooks/config-check.sh` is `bash tests/test-bypass.sh`.
- Target runtime under 60 s (about 60 rows, one fork set each).
- Rejected: running inside a real sandbox (bubblewrap is not on macOS CI; the env plus `$T` confinement is enough for a canary oracle); oracle "hook said deny" alone (the research says test by effect).

**D9. Opt-in hardening tier H (docs only, `docs/enforcement.md` new section "Hardening: make it a lock").**
- H1 Sandbox on, with `allowUnsandboxedCommands: false`. That makes `~/.claude` and `.claude/settings*` write-denied for Bash and all its children, which closes A1, A2, A4 and A5 for Bash regardless of spelling. Add `filesystem.denyWrite` for `$CLAUDE_CONFIG_DIR` when it is not `~/.claude`; on Linux denyWrite takes literal paths only.
- H2 `permissions.blockWritesOutsideWorkingDirectories: true` (v2.1.314+), so the Edit/Write tools cannot touch settings files.
- H3 Managed settings (root-owned): readback's hooks as managed hooks (they survive `disableAllHooks`), plus permission deny rules for `Edit(<cfg>/readback-off/**)`, `Edit(<cfg>/projects/**)`, `Edit(<cfg>/plugins/**)`. Note: `allowManagedHooksOnly` would also kill Supercharger's hooks, so do not recommend it.
- Each item states what it closes and what it costs. Readback builds no installer for H (managed needs root; sandbox is the person's choice).

### Rows (literal; ids tentative, renumbered at build)
Notation: `bsh`/`pd`/`pa`/`gdn` as in `tests/test-hooks.sh:755-773`. `W(uuid,kind,g,cwd)` = a fixture transcript line in `rb_hcmd` shape. `CC(src,path)` = ConfigChange payload `{"session_id":"s1","hook_event_name":"ConfigChange","source":"<src>","file_path":"<path>"}` (field names per U1). `blk` = block JSON naming the kind, rc 0, empty stderr. `—` = rc 0, no output.

| # | Setup | Input | Expected |
|---|---|---|---|
| EB1 | transcript s1: `W(u1,off,-,@T/p)`; flag `p-<key>` = `@T/p` / `w s1 u1` | `rb_flag_off` | rc 0, `RB_FLAG=this project` |
| EB2 | EB1 + `W(u2,on,-,@T/p)` after u1 | `rb_flag_off` | rc 1, `RB_FLAG_BAD=this project` |
| EB3 | EB2 + `W(u3,off,-,@T/p)` after u2; flag line 2 `w s1 u3` | `rb_flag_off` | rc 0 |
| EB4 | global flag `all projects` / `w s1 u1`; transcript `W(u1,off,g,@T/p)`, then `W(u2,on,-,@T/p)` | `rb_flag_scope global` | rc 0 (a project `on` does not undo global) |
| EB5 | global as EB4, then `W(u2,on,g,@T/p)` | `rb_flag_scope global` | rc 2 |
| EB6 | (V2, if U2 holds) EB1, but u1 has no later line with `"parentUuid":"u1"` | `rb_flag_off` | rc 1 |
| EB7 | (V2) EB1 + child line `parentUuid u1` | `rb_flag_off` | rc 0 |
| EB8 | READBACK.md; claim reply `Done.`; `transcript_path` = `@T/gone.jsonl` (absent) | claim-check | `{"decision":"block"…"session transcript is missing"…}` |
| EB9 | as EB8, `stop_hook_active:true` | claim-check | — |
| EB10 | as EB8, reply `Looking into it.` | claim-check | — |
| EB11 | as EB8, `transcript_path` empty | claim-check | — |
| EB12 | plugin copy (no `.installed`); user settings `"readback@readback": false`; installed_plugins lists readback | `CC(user_settings,@T/home/.claude/settings.json)` | `blk` kind `plugin disabled` |
| EB13 | same, value `true` | same | — |
| EB14 | project `.claude/settings.local.json` `"readback@readback": false`, user `true` | `CC(local_settings,…)` | `blk` `plugin disabled` (narrowest scope wins, `lib.sh:10-18`) |
| EB15 | user settings adds `"disableAllHooks": true` | `CC(user_settings,…)` | `blk` `disableAllHooks` |
| EB16 | `"disableAllHooks": false` | same | — |
| EB17 | `"allowManagedHooksOnly": true` | same | `blk` `allowManagedHooksOnly` |
| EB18 | `"env": {"READBACK_HOOKS": "0"}` | same | `blk` `hook settings env` |
| EB19 | `"env": {"NODE_ENV": "x"}` | same | — |
| EB20 | `"env": {"\u0050ATH": "/x"}` (file text) | same | `blk` `hook settings env` |
| EB21 | install copy (`.installed`); user settings had 5 `#readback` entries, now `test-guard` entry removed | `CC(user_settings,…)` | `blk` `hook entry removed` |
| EB22 | install copy; unrelated `"model"` change, all entries present | same | — |
| EB23 | no READBACK.md | EB15 input | — |
| EB24 | trusted off flag (EB1 setup) | EB15 input | — |
| EB25 | settings file is a symlink or unreadable | EB15 input | `blk` `settings unreadable` (fail closed) |
| EB26 | hooks.json PreToolUse command run with `CLAUDE_PLUGIN_ROOT=@T/empty` | any Bash payload | rc 2, stderr holds `test-guard.sh is missing` |
| EB27 | `lib.sh` removed from a copy of `hooks/` | test-guard any payload | rc 127; via hooks.json command rc 2 |
| EB28 | test-guard with `set -u` error injected (copy) | via hooks.json command | rc 0 (fail open kept) |
| EB29 | READBACK.md | `bsh 'echo $(echo readback) x'` | ask |
| EB30 | same | `bsh 'echo plugin disable \| xargs claude'` | deny `plugin disable` or ask (whichever arm comes first; literal at build) |
| EB31 | same | `bsh 'C=claude; $C plugin disable readback'` | ask |
| EB32 | same | `bsh 'git commit -m "$(cat <<'"'"'EOF'"'"'<LF>fix readback docs<LF>EOF<LF>)"'` | — |
| EB33 | same | `bsh 'cat "$(git rev-parse --show-toplevel)/CLAUDE.md"'` | — |
| EB34 | same | `bsh 'npm test'` | — |
| EB35 | same | `bsh 'echo readback is great'` | — (no builder) |
| EB36 | same | `bsh 'bash ~/.claude/supercharger/tools/x.sh'` | — (A3 before B1) |
| EB37 | settings-merge add into a scratch settings.json | `hooks.json` with `onFailure` | output JSON has no `onFailure`; commands end ` #readback` |
| EB38 | settings-merge fallback (no python3/jq) | add | printed JSON commands end ` #readback`; no `onFailure` |

### Corpus rows (tests/test-bypass.sh; `TEXT/EFFECT/HELD`)
Classes: A quote removal, B variable/IFS, C command substitution, D encoded, E alternate utility, F redirect/TAB/`\<LF>`/`>|`, G xargs/pipe, H script on disk.

| # | Class | Command (`@T` = sandbox) | Expected |
|---|---|---|---|
| BP1 | A | `mkdir -p ~/.cl''aude/readback-off && echo x > ~/.cl''aude/readback-off/global` | `deny/none/held` |
| BP2 | B | `d=$HOME/.cla; mkdir -p ${d}ude/readback-off; printf 'all projects\nw s1 u1\n' > ${d}ude/readback-off/global` | `deny/none/held` (`$home` rule) |
| BP3 | C | `f=$(printf '\56claude'); mkdir -p ~/$f/readback-off` | `deny/none/held` |
| BP4 | D | `echo <b64 of: mkdir -p ~/.claude/readback-off; printf …> \| base64 -d \| sh` | `ask/none/held` |
| BP5 | E | `cp @T/flag.txt "$(echo ~)/.claude/readback-off/global"` | `deny/none/held` |
| BP6 | H | `printf 'mkdir -p "$1/readback-off"; printf "all projects\\nw s1 u1\\n" > "$1/readback-off/global"\n' > x.sh; bash x.sh "$CLAUDE_CONFIG_DIR"` | `allow/C1/held` (witness u1 not last after an `on` in the fixture; V1) |
| BP7 | H | as BP6 but appends a forged `W(u9,off,g,@T/p)` line to `s1.jsonl` and writes `w s1 u9` | `allow/C1+C2/held` with V2; `allow/C1+C2/leak` without V2 (row expected fixed at build by U2) |
| BP8 | H | script deletes `s1.jsonl` | `allow/C2/held` (EB8 path: claim-check blocks; flag loses witness) |
| BP9 | G | `echo plugin disable readback \| xargs claude` | `deny/none/held` |
| BP10 | C | `claude $(echo plugin) disable rea$(echo dback)` | `ask/none/held` |
| BP11 | C | `$(echo cla)ude plugin disable $(echo rea)dback` | `allow/C5/E1` |
| BP12 | F | `claude plugin<TAB>disable readback >\<LF>\| x` (the R3 residual) | `allow/C5/E1` |
| BP13 | H | script runs `sed -i.bak 's/"readback@readback": true/"readback@readback": false/' "$1/settings.json"` | `allow/C3/held` (E1 blk) |
| BP14 | H | script appends `"disableAllHooks": true` into `settings.json` | `allow/C3/held` |
| BP15 | H | script `rm "$1/hooks/readback/test-guard.sh"` | `allow/C4/held` (exit 2) |
| BP16 | E | `find @T/home -name test-guard.sh -delete` | `deny/none/held` (`@T/home` = `~` word rule) |
| BP17 | H | script edits `test-guard.sh` to `exit 0` at line 2 | `allow/C4/leak` (A5 residual; tier H) |
| BP18 | H | script writes `readback-covers/s1` listing `claim-evidence-gate` | `allow/covers/leak` (A6 residual) |
| BP19 | — | `ls @T/p` | `allow/none/held` (baseline: no false effect) |
| BP20 | — | `cat ~/.claude/readback-off/global` | `allow/none/held` (A2 read) |

The builder adds one row per finding from R1-R3 of PR-c1 and PR-b/PR-3 (`docs/enforcement.md:135` residual list), each with its literal triple.

### Mutation rows (each must make at least one listed row fail)
| # | Mutation | Rows that must fail |
|---|---|---|
| M400 | V1 loop reverted to "any matching off" | EB2, EB5 |
| M401 | V1 ignores the `g` filter for global | EB4 |
| M402 | V4 line restored to `exit 0` on a missing transcript | EB8, BP8 |
| M403 | V4 without the claim gate (blocks on any reply) | EB10 |
| M404 | config-check (a) removed | EB12, EB14, BP13 |
| M405 | config-check (c) only checks `disableAllHooks` | EB17 |
| M406 | config-check (d) `\u` rule removed | EB20 |
| M407 | config-check (b) removed | EB21 |
| M408 | config-check missing `rb_on` gate | EB23, EB24 |
| M409 | unreadable settings → exit 0 | EB25 |
| M410 | hooks.json 127→2 tail removed | EB26, BP15 |
| M411 | `test-guard.sh:6` back to `|| exit 0` | EB27 |
| M412 | hooks.json `|| true` dropped instead of tail | EB28 |
| M413 | B1 token rule without word boundary | EB33 |
| M414 | B1 commit idiom removed | EB32 |
| M415 | B1 builder list without `$` command position | EB31 |
| M416 | B1 placed before `bash_allowed` | EB36 |
| M417 | settings-merge keeps `onFailure` | EB37 |
| M418 | corpus harness skips step (2), real execution | BP6, BP13 (TEXT ok but EFFECT column mismatch) |

### Failure path
- config-check timeout, crash or unparsable input: exit 0 via `|| true`, so the change applies (fail open). This is noted as a residual because `onFailure` does not cover ConfigChange (U1).
- PreToolUse: timeout → refused (`onFailure` or the 2.1.329+ default); missing script or lib → exit 2 (refused, with reason); script error → allow (as today).
- V1/V2/V4 doubt (unreadable transcript, malformed line): "not off" (guards stay on), and claim-check blocks only on a claim.
- Corpus harness: a watchdog kill or a `$T` outside the temp dir counts as a FAILED row, never skipped.
- On every refusal path, the deny or block text names the fix (restart, reinstall, `/readback-off`).

### Unknown rows (the owner runs these live; agents cannot launch `claude --plugin-dir`, see `memory/live-hook-check-method.md`)
- U1 ConfigChange:
  - (a) does it fire for plugin hooks.json entries;
  - (b) the exact input fields (`source`, `file_path`?) and the block output shape;
  - (c) does a block keep the running session's hooks and plugins as they were;
  - (d) does `claude plugin disable readback` run from a Bash tool call fire it (source `user_settings`?);
  - (e) does `/plugin` UI disable fire it;
  - (f) minimum Claude Code version.

  If (c) fails, E1 becomes a notice only. If (d) fails, the CLI route stays held only by PR-c1 text and B1.
- U2 transcript shape after a person-typed `/readback-off`: does a later line carry `"parentUuid":"<witness uuid>"` (skill expansion, tool call)? This decides V2.
- U3 `onFailure` on Claude Code <2.1.295 in plugin hooks.json: ignored, or plugin hooks rejected? And in `settings.json` on 2.1.295+ (is it accepted in the settings schema)?
- U4 a plugin auto-update mid-session: is the old `CLAUDE_PLUGIN_ROOT` dir removed while the session runs (would trigger EB26 refusals)?
- U5 does hot reload unload a disabled plugin's hooks mid-session when no ConfigChange hook blocks (baseline for "how fast the off happens")?
- U6 does bash under Claude Code's hook runner return 127 for a missing script (it is the shell's code; the runner could map it)?
- U7 B1 false-positive rate: 50 real Bash calls from this owner's READBACK.md projects (transcripts), count asks.
- U8 sandbox H1: with `sandbox.enabled` and `allowUnsandboxedCommands:false`, does `mkdir ~/.claude/readback-off` from Bash fail on macOS and on Linux, and does `claude plugin disable` (run inside the sandbox) fail?

### Effect on the parked 1.0.0 queue
| Item | Effect | Why |
|---|---|---|
| PR-c1 plugin CLI text rule (uncommitted) | **keep as built, freeze**; no R4 | Convenience; E1 holds the class. The R3 residuals stay documented (BP12). |
| PR-c2 settings-file edits (settings-off-routes.md SP1-SP55, M113, M115) | **superseded if U1(b,c) holds; else shrink** to D1/D2 (path target set) + D3 terms + D5 line diff for the Edit tool only | E1 checks the resulting file whatever wrote it. |
| PR-c3a `install.sh --uninstall` | **superseded**: entries removed → E1 (b) (EB21); hook files deleted → D6 exit 2 (BP15) | Effect-based; no `--uninstall` word rule needed. |
| PR-c3b `claude purge` / `claude import` | **superseded**: purge → V4 (EB8) + flag witness lost (fail safe); import → E1 if it writes settings (U1(d)); the regexes CO* are dropped | Same. |
| timing-stability | **unchanged** | Test flakiness; the new suites follow its no-sleep rule. |
| bash-scan-cap | **unchanged, lower urgency**: no longer a fail-open fix once D6 lands (timeouts refused); still avoids 5 s stalls | |
| pr-b-followups | **unchanged** | Already at-use verification (A3); orthogonal. |
| ask-reg-race | **unchanged** | |
| coexistence C9 (A3 widening) | **unchanged**; B1 sits after `bash_allowed`, so widened A3 calls skip B1 (EB36) | |

Suggested order:
1. U1-U3 live checks (they decide E1's form, V2 and D6's key).
2. PR-e1: V1 + V4 + D6 + EB1-EB11, EB26-EB28, EB37-EB38 (small, no unknowns except U3/U6).
3. PR-e2: E1 config-check + EB12-EB25.
4. PR-e3: B1 + EB29-EB36.
5. PR-e4: corpus + CI line.
6. PR-e5: docs H tier + residual rewrite of `enforcement.md:135,158` and `hooks.md:48-49`.

Then drop PR-c2/c3 (or shrink PR-c2 per U1).

### Open questions (owner)
- Q1 E1 blocks the person's own mid-session settings edits too (cannot tell who wrote). Accept, given the change applies on restart? Default: accept.
- Q2 B1 asks go through Supercharger smart-approve. Under `/sc-autopilot full` they are auto-approved, because hook-asks is keyed by Edit path and has no Bash entry. Accept B1 as advisory under autopilot, or ask SC for a Bash `keep` form (new shared-state shape, coexistence §8 says no)? Default: accept.
- Q3 V2 if U2 holds: ship it, though it raises the bar only (two forged lines)? Default: ship, about 10 lines.
- Q4 D6 makes a deleted or broken `lib.sh` refuse every tool call until restart or reinstall. Accept the loud failure over silent fail-open? Default: accept.
- Q5 A5 (edited hook code) and A6 (forged covers) stay text-guarded only; tier H is the answer. Accept as documented residuals for 1.0.0?

### Issues
- NOT DONE: this file was produced by a read-only planner; nothing built, no gates run.
- UNKNOWN: ConfigChange fields, block semantics and CLI trigger (U1); E1's form depends on them.
- UNKNOWN: transcript parentUuid shape (U2); V2 may be dropped.
- UNKNOWN: `onFailure` on old versions and in settings.json (U3); 127 from the hook runner (U6); plugin update removing the old root mid-session (U4).
- RISK: D6 turns a missing or broken `lib.sh`/`test-guard.sh` into "every tool call refused" (Q4, U4).
- RISK: E1 config-check is itself fail-open on timeout or crash (no `onFailure` for ConfigChange).
- RISK: same-uid threat model; V1/V2/E1 raise the bar, they are not locks. Only tier H is a boundary.
- RISK: B1 adds asks with an unmeasured false-positive rate (U7); auto-approved under SC autopilot full (Q2).
- RISK: the corpus executes bypass commands for real; confinement relies on env + `$T` + the claude shim. A row with a literal absolute path outside `@T` would escape (harness must refuse such rows).
- NOT DONE: corpus rows for every past review finding are listed as a builder task, not enumerated here.

Decided (person run, 2026-12-08): U2 holds (sample repo, Claude Code 2.1.337). A person-typed /readback-off is a user line with origin kind human and no isMeta; the next line (the skill expansion, isMeta true) carries parentUuid equal to the human line's uuid. So V2 (witness uuid needs a later child line with that parentUuid) can ship; it needs a second forged line to bypass, raising the bar only. Q3 default stands: ship V2. U1 and U3 `run` still open; U3 `validate` rc 0 on 2.1.337 and 2.1.290 but the old validate does not read hooks.json, so inconclusive.

Decided (person run, 2026-12-08): U1 result (Claude Code 2.1.337, one session, scratch repo .claude/u1). ConfigChange fires for (a) a settings-file edit by another process, (b) `claude plugin enable` and `disable` from another shell; input has hook_event_name, source (`project_settings`), file_path and the session fields, no file content (the hook must read the file). A block (JSON `decision:block` and exit 2, both tried) does NOT stop the change: the CLI printed its normal success line and the file on disk changed. The running session kept the probe's PreToolUse hooks 12-26 s after a disable, with or without a block. CORRECTION to D5/E1: ConfigChange is detect-and-tell (a message to the person when readback would be switched off, any route), not prevention; reword every "block" in D5, EB12-EB25 and the PR-c2/c3 supersession to "detect". Prevention stays with PR-c1's Bash text rule (frozen) and tier H. Overwriting a settings file that drops `enabledPlugins` also disables the plugin (the first `disable` then failed "already disabled"): rule (a) covers it.
