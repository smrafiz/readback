# Plan: hooks via install.sh, same as the plugin (T2)

Tier: T2 (writes the user's `settings.json`; hooks gate edits and "done" claims). Planner: Claude, 2026-11-27. Not reviewed yet.

## Problem
- `install.sh` installs rule and skills but no hooks. Hooks come with the plugin only, so the shell route is weaker. User wants both routes the same.
- Verified 2026-11-27 (headless `claude -p`, Haiku, scratch project): a hook in a plugin's `hooks.json` and the same command in `settings.json` runs twice per prompt. The docs say the same: dedupe is across settings files only, a plugin copy stays separate. So two routes together double every nudge.
- Hooks from user, project, local settings and plugins all merge and run; a narrower scope does not override a broader one (docs). Override has to be readback's own logic.

## Decisions
- One source of truth: `hooks/hooks.json`. install.sh derives its entries from it (command prefix `${CLAUDE_PLUGIN_ROOT}/hooks/` becomes the installed path). No second hand-written list to drift.
- Files: `hooks/*.sh` copied to `<CFG>/hooks/readback/` (CFG = project `.claude` or user config dir), recorded in the existing manifest, removed by `--uninstall` only if unedited (same rule as the other files).
- Entries go into `<CFG>/settings.json`. Command shape: `bash "<root>/hooks/readback/X.sh" || true #readback`. Project scope uses `$CLAUDE_PROJECT_DIR/.claude/...`; user scope uses `${CLAUDE_CONFIG_DIR:-$HOME/.claude}/...`. Trailing ` #readback` is the tag.
- Merge by a small helper `scripts/settings-merge.sh` using python3, else jq; neither present = write nothing, print the exact JSON to paste, exit non-zero. No hand-rolled JSON editing in bash. Rules: backup `settings.json` to `settings.json.bak.<stamp>` first; refuse and write nothing if the file does not parse; strip every `#readback`-tagged entry, then add (idempotent); write atomically (temp + mv); keep every untagged entry and every other key; uninstall removes tagged entries only.
- Test seam: the target is already `--project DIR` / `CLAUDE_CONFIG_DIR`; tests run in an isolated `HOME` and temp project. No hardcoded `$HOME`.
- Opt-out: `--no-hooks`. Default is on (user wants parity).
- Plugin coexistence, at install time: if `readback@` is enabled in the user or project settings (`enabledPlugins`), skip hooks, say why. At hook time (user may add the plugin later): each hook takes a once-per-event marker (`mkdir` under `$STATE/once/`, key = session_id + event + a checksum of stdin). A second copy that finds a marker younger than 5 s exits 0. Stale markers are replaced. Ceiling, stated in the code: two identical events within 5 s lose one nudge; hooks fail open, so the cost is a missed nudge, never a block.
- Override: `READBACK_HOOKS=0` (all) stays. New `READBACK_HOOKS_OFF=test-guard,claim-check,gate-count,session-start` turns off named hooks. Project `READBACK.md` row `Hooks off` carries the same list. Precedence: env wins over the row; there is no user-level file the hooks can read, so a user-wide default is set through `env` in user settings. Unknown names are ignored but reported by session-start.
- Supercharger: no change to the contract. Stand-down stays at hook time through the covers file (`sc_covers`). readback entries use ` #readback`, never ` #supercharger`, so `/sc off` and Supercharger's strip/restore never touch them and the reverse. Matchers stay in pipe form (comma lists fail on older Claude Code per Supercharger v2.29.2).
- Docs: README Hooks section, `docs/enforcement.md`, install usage text; one short "Using both" section (Supercharger = guards, readback = review; who stands down when).

## Files
| File | Change |
|---|---|
| `install.sh` | copy hooks, call merge, `--no-hooks`, manifest paths `hooks/readback/*`, uninstall removes entries then files |
| `scripts/settings-merge.sh` | new; add / remove tagged entries, python3 or jq |
| `hooks/lib.sh` | `rb_once EVENT` marker; `rb_off NAME` switch (env + READBACK.md row) |
| `hooks/*.sh` | each calls `rb_once` and `rb_off` first |
| `tests/test-install.sh` | hooks install/uninstall/idempotence/backup/bad JSON/foreign entries kept/no python+jq |
| `tests/test-hooks.sh` | `RB_HOOKS_DIR`: run the same cases against the installed copy; double-copy test |
| `tests/test-supercharger.sh` | new; installed Supercharger writer + both hook sets in an isolated HOME, no double nudge |
| `.github/workflows/test.yml` | run the parity and Supercharger tests |
| README, docs/enforcement.md, templates/PROJECT.md | document |

## Test rows (each must fail without its rule)
- Install adds exactly the entries in `hooks/hooks.json`, same matchers/timeouts, tagged.
- Second install: byte-identical settings. Existing user hooks and keys kept, order kept.
- Unparsable `settings.json`: nothing written, exit non-zero. Backup exists after a write.
- Uninstall removes tagged entries and unedited files; edited hook file kept; user hooks kept.
- `--no-hooks` writes no hooks. Plugin enabled in settings: skipped with a message. python3 and jq both missing: exits non-zero, prints JSON, writes nothing.
- Installed hooks produce the same output as the plugin copy for every case in test-hooks.sh.
- Both copies run on one event (same stdin): one nudge, not two. Events 6 s apart: both act.
- `READBACK_HOOKS_OFF` and the `Hooks off` row; env wins.
- With a Supercharger writer-made covers file: covered guards stay quiet, `failure-tracker` covered, empty file means readback acts. CRLF in the `Hooks off` row and in settings.
- Settings path with a space; `--user` with `CLAUDE_CONFIG_DIR`; bash 3.2.

## Not doing
- Editing `settings.local.json`; editing hooks inside Supercharger's files; auto-detecting other plugins; Windows claims (untested from this Mac).

## Risks
- Once-marker suppresses a legit event (ceiling above). Silent hook failure if the installed path is wrong (test runs the command string from settings, not the script directly).
- Merge helper bugs corrupt the user's settings: backup, parse check, atomic write, and tests on foreign content.

## Amendments after plan review R1 (Opus, read-only; its repros not re-run by me except where noted)
2 MUST, many SHOULD. These replace the matching text above.

- M1 replaces the once-marker. The marker lived under `STATE`, which is `CLAUDE_PLUGIN_DATA` for the plugin copy and `~/.cache/readback` for the installed copy, so the copies never saw each other's marker. Marker, 5 s window and its race are dropped. Instead the installed copy stands down deterministically: install.sh ships a sentinel `<CFG>/hooks/readback/.installed`; when it exists and `readback@...` is `true` in `enabledPlugins` (precedence local > project > user, `false` does not count), the installed copy exits 0 before anything else. No dependence on `CLAUDE_PLUGIN_ROOT` being unset (not verified: the check that would show it was blocked by the Supercharger guard). Install time: skip hooks if the plugin is enabled; refuse a second scope when the other scope already has `#readback` entries. Known gap, documented: a `--plugin-dir` session next to an install.sh copy double-fires. `fails-$sid` stays in one `STATE` because only one copy ever acts.
- M2 strip per hook, not per group. A hook is readback's only if its command ends with exactly ` #readback`. A group is dropped only when every hook in it was readback's. Readback hooks are added as their own new groups, never merged into an existing group (Supercharger's `/sc on` puts restored hooks into the first group with an equal matcher). Rows: a Supercharger hook inside a readback group survives reinstall and uninstall.
- Merge helper: probe python3 by running `python3 -c 'import json'` (macOS stub), then jq, then print-and-fail. Write `\n` endings, UTF-8 with BOM accepted on read, `json.dump(indent=2)` like Supercharger. Refuse a symlinked `settings.json`. Preserve the original file mode; backup gets the same mode; backup name uses the existing `.n` suffix loop; back up and rewrite only when content changes; re-read and compare before `mv`, retry once.
- Install/uninstall: src to dst mapping (`hooks/X.sh` to `hooks/readback/X.sh`) in `install_file` and in uninstall's `cmp`; `valid_rel` allows exactly `hooks/readback/{lib,test-guard,claim-check,gate-count,session-start}.sh` plus `.installed`, claude root only. Uninstall strips tagged entries even with no manifest; entries first, and on failure the files and manifest rows stay and exit is non-zero. `--dry-run` writes nothing. `rmdir "$CFG/hooks"` after. Hook set installs or is skipped as a unit.
- `Hooks off` row: parse with the same semantics as `cell()` in `scripts/readback-tier.sh` (strip CR, column 3 only, fence/comment/duplicate = ambiguous = nothing turned off, session-start reports it). Empty `READBACK_HOOKS_OFF` set to empty overrides the row (`${VAR+x}`).
- Parity: session-start's rule print stays outside the off check in both routes. The installed copy prints no rule (its `../rules` path does not exist; `<CFG>/rules` already loads it); written down so nobody fixes it into a double load.
- Docs to fix: README.md lines 9, 179, 185 ("three optional hooks", "no dependencies", "installs no hooks") and `docs/enforcement.md:135`. Say hooks load at startup (restart or `/hooks`); project scope must commit `.claude/hooks/readback/`. Reinstall re-enables a hook the user commented out; `READBACK_HOOKS_OFF` is the supported way to turn one off.
- Added rows: double-copy test runs the two copies in parallel with different STATE env (plugin with `CLAUDE_PLUGIN_DATA`, installed without) and must show one actor; expected entries from a hard-coded fixture, not from the installer's transform; parity runs the command string from `settings.json` via `sh -c` with `CLAUDE_PROJECT_DIR` set and a path with a space; symlinked settings; mode kept; unparsable settings on uninstall keeps files; uninstall without a manifest; dry-run writes nothing; plugin `false` and local override; python3 stub fails then jq; unwritable STATE still acts; session-start off still prints the rule in the plugin route; BOM; user scope plus project scope.
- Not doing (from review, deferred): an `ask` on edits that add a `Hooks off` row (the agent can already delete `READBACK.md`; noted as a known weakness in `docs/enforcement.md`).
- UNKNOWN, not tested: whether plugin and settings hooks get byte-identical stdin (no longer needed: no cksum key); `/usr/bin/jq` on macOS 15+.

## Amendments after code review R2 and R3
- The plugin counts as on only when `enabledPlugins` is true AND `"readback@` is in `<config>/plugins/installed_plugins.json` (`false` still wins). Same check in `install.sh` and `hooks/lib.sh`.
- `--project` (install and uninstall) is refused when the project's `.claude` is the user config dir or links to it; use `--user`. Otherwise project copies would stand down for a user copy that is the same files.
- A project copy stands down for a user copy per hook: only a user-shaped entry for that hook (`${CLAUDE_CONFIG_DIR:-$HOME/.claude}/hooks/readback/<name>.sh ... #readback`) counts, so an entry deleted by hand leaves the project copy acting.
- `settings-merge.sh` parses the new content before `mv`; a 0-byte `settings.json` reads as `{}`; install.sh calls the helper with `${BASH:-bash}` (dash-safe).
- Unchecked: how Claude Code loads a plugin enabled in user settings but installed for another project only.
