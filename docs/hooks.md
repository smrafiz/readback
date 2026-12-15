# Hooks

The plugin registers five hooks. `install.sh` installs the same five. The hooks are plain bash and need neither python3 nor jq. Only `install.sh` needs one of them, to edit `settings.json`.

- **test-guard** (before Edit/Write/MultiEdit/NotebookEdit/Bash): denies a shell command that names `.claude`, `CLAUDE_CONFIG_DIR`, `readback-covers`, `hook-asks` or `readback-off` (unless it is one simple read or a toggle script call) and an edit that targets those directories, with no Supercharger stand-down (a command that only names them is denied too: to commit text that names them, use `git commit -F <file>`); and asks for confirmation when an edit to a test file removes assertions, adds skip markers or loosens assertions. Words in comments and strings do not count, for the languages listed in `docs/enforcement.md`. It asks (does not deny) before a shell command that names `claude` or `readback` as a word and builds words at run time (a `$`, a backquote, `eval`, `xargs`, `base64`, `xxd`, `printf`, a pipe into a shell or interpreter, or a shell or interpreter with an option or `<`, also with a redirect in between, after `|&`, inside `( )` or `{ }` after the pipe, or as `>(...)`), because it cannot see what such a command runs. A leading `git commit -m "$(cat <<'EOF' ...` or `gh pr create --body "$(cat <<'EOF' ...` does not count by itself.
- **claim-check** (on stop): blocks a "done/fixed/passes" reply when no command ran after the last edit, no gate command did (a READBACK.md gate row, else a known test runner), the reply cites no exit code, or the code it cites differs from the last gate command's real result. A gate whose exit code is masked (`|| true`, `|| echo`, `; true`, `; echo`, `& wait`) blocks; after a pipe or `; other command` the gate's code is unknown: the reply passes unless it cites exit 0 while the whole command exited non-zero and the reply does not also cite that code. A row matches whole words only (`npm test` does not count `npm test:unit`). A claim with the session transcript missing, unreadable or not a regular file blocks ("the session transcript is missing"); an empty transcript path passes.
- **gate-count** (after Bash): when the same gate command fails twice, tells the agent to stop patching and write a handoff.
- **session-start** (at startup, clear, compact): the plugin copy prints the rule, or only a notice when readback is switched off (see [the off switch](#the-off-switch)). Both copies report a bad `Hooks off` row and which Supercharger guards make the others stand down.
- **config-check** (on `ConfigChange`: user, project and local settings): when a settings change would switch readback off (the plugin disabled, `disableAllHooks`, `allowManagedHooksOnly`, a hook entry removed from an install.sh copy, or an `env` key that changes the hooks' own environment) or the file cannot be checked, it leaves a private marker. Claude Code shows nothing from a `ConfigChange` hook, so the next test-guard call (a refused tool call, once) or claim-check stop (a held turn, once) tells the person, and session-start repeats it in the next session. It cannot stop the change and never says it did. It stands down like the others (`Hooks off` name `config-check`).

They act only when `READBACK.md` is at the repo root, or is missing there but committed in git `HEAD` (session-start says so). `READBACK_HOOKS=0` turns them all off. Each one stands down when Claude Supercharger runs the matching guard.

**Via `install.sh`** (default; `--no-hooks` skips it):

- The hook files go to `<config>/hooks/readback/`.
- Entries tagged `#readback` are added to `<config>/settings.json` as new groups. Your own entries are kept. A backup is written when the file changes.
- Hooks load at startup. Restart Claude Code or open `/hooks`.
- A missing `test-guard.sh` or `lib.sh` makes the PreToolUse hook refuse every Edit, Write and Bash call (exit 2) until the files are back. With `--project`, a committed `.claude/settings.json` whose `.claude/hooks/readback/` is not in the checkout (fresh clone, gitignored hooks, an older branch, a hand delete) does this too, and a restart does not fix it. Recover outside the agent: restore the files, rerun `install.sh --project`, or delete the `#readback` entries from `.claude/settings.json`. This is accepted: failing open on a missing directory would let one `rm -r` switch the guard off.
- For project scope, commit `.claude/hooks/readback/` with `.claude/settings.json`.
- Install skips the hooks when the readback plugin is enabled and installed. `enabledPlugins` alone is not enough.
- Install refuses a second scope. It also refuses `--project` on a directory whose `.claude` is your user config directory. Use `--user` there.
- If the plugin is enabled later, the installed copy stands down on its own.
- A settings file over 256 KB (262144 bytes) is not read for this: the installed copy keeps acting, and config-check reports the file as not checked.
- With the plugin (not install.sh), a settings file over 256 KB also hides whether readback is still enabled, when no narrower settings file names readback first (the order is local, project, user settings). While that lasts, every settings change, in any of the three files, leaves a notice: the next Edit, Write or Bash call (test-guard) is refused once (or the turn end held once), naming the oversized file even when another file changed. It is once per change, not a loop. Shrinking the file under 256 KB stops it.
- A `--plugin-dir` session next to an `install.sh` copy runs both. Use one route.
- If hooks are installed in both the user and the project scope, the project copy stands down.
- A reinstall re-adds an entry you deleted by hand.
- `--uninstall` removes only the tagged entries. It leaves a `settings.json` it created as `{}`, plus a `.bak.*` backup.

**Turning one off:**

- Set `READBACK_HOOKS_OFF=test-guard,claim-check,gate-count,session-start`, keeping only the names you want off. An empty value switches nothing off and overrides the row.
- Or add a `Hooks off` row to `READBACK.md` with the same list.
- The env var wins.
- A row that appears twice, or sits in a code fence or comment, turns nothing off. session-start says so.
- In a git repo whose `HEAD` has `READBACK.md`, a name in the row counts only if `HEAD`'s row lists it too; session-start names the ignored ones. The environment variable is not checked against `HEAD`.

These switch hooks off one by one. They never hide the rule: session-start still prints it. The off switch below does hide it.

## The off switch

A quiet mode for a person who does not want readback for a while, in this project or everywhere. Type `/readback:readback-off` (after `install.sh`: `/readback-off`), or `/readback:readback-off --global`. `/readback:readback-on` undoes it. Both only run when a person types them.

**Upgrading:** an off flag set before readback checked who typed `/readback-off` is ignored after the upgrade, so readback is back ON (session-start says so). Type `/readback-off` once more to switch it off. A flag that already has a real witness stays trusted: real transcripts hold the child line described below.

They run `scripts/readback-toggle.sh off|on|status [--global]`. You can run it yourself: `bash scripts/readback-toggle.sh status` shows whether readback is on and every reason a hook is quiet.

- The flag is a file in your config directory (`$CLAUDE_CONFIG_DIR` or `~/.claude`), under `readback-off/`: `global` for every project, `p-<number>` for one project. Nothing is written in the repo, so a cloned repo cannot ship an off flag.
- The project flag holds the project's real path. A hook uses it only when that path is its own project root. A flag it cannot read, a symlink, or a flag for another path is ignored, so the hooks stay on.
- `off` writes a flag only when a person typed `/readback-off` (the `/readback:readback-off` form or the `install.sh` one) in a Claude Code session running in this project in the last 2 minutes: it reads the session transcripts under `<config>/projects/`. Task notifications, subagent prompts, tool output, meta lines and lines with an origin other than human do not count. The flag's second line names the transcript and the line: `w <session id> <uuid>`. `--global` needs the person to have typed `--global`. Otherwise `off` exits 1, writes nothing and readback stays ON; type `/readback-off` yourself.
- A hook honours a flag only while its witness still holds: the named transcript exists once, is a regular file, and still holds that line, for this project (or with `--global`). The witness must also be the last `/readback-on` or `/readback-off` for its scope in that transcript (project scope looks at hits without `--global` typed in or under the project; global scope at `--global` ones), and a later line must name it as parent: it starts with `{"parentUuid":"<uuid>",` (the line Claude Code writes after a slash command). A flag without it (an old-format flag from before this check, a hand-written one, a deleted transcript) is ignored: the hooks stay on, `status` says `ON (an off flag ... ignored)` and session-start prints a notice. Transcripts are kept for `cleanupPeriodDays` (30 by default); after that the flag stops counting and `/readback-off` sets a new one. A person-typed line cannot be forged by an Edit or Write: test-guard denies those under `<config>/projects/`, by any path spelling, symlink or case (auto-memory files under `<config>/projects/<slug>/memory/` are allowed, except `.jsonl`).
- test-guard also denies a Bash command that disables, uninstalls or removes the readback plugin through the `claude plugin` CLI (or `disable --all`), because that switches every hook off; this is a text check, see [enforcement](enforcement.md) for what gets through.
- Not closed: a flag copied together with a real old witness still counts (it needs a write under the config directory, which test-guard denies in Bash and Edit/Write). A `/readback-on` typed in a different session does not undo an old witness. A forged witness plus a forged child line appended to a transcript (two lines, a write under the config directory) still counts. This is a speed bump, not a lock. config-check narrows a related gap but does not close it: if the plugin is disabled and nothing runs within the window the running session keeps the plugin's hooks (seen for about a minute, the end is not measured), or the person is idle past it, nobody is told in that session, and after the restart no readback hook runs to tell (`disableAllHooks` and a removed session-start entry behave the same); the missing rule print at session start is then the only sign.
- The project root is `CLAUDE_PROJECT_DIR`, else the nearest parent directory with a `READBACK.md`, else the git top level, else the current directory. The script and the hooks work it out the same way.
- It takes effect on the next hook run, with no restart. If `cksum` is missing, `off` fails and writes nothing, and the hooks ignore the project flag (the global flag still works).
- `--global` also silences sessions that are already running.
- There are two meanings of off. The `Hooks off` row and `READBACK_HOOKS` stop hooks and leave the rule printed at session start. The flag also stops the plugin copy of session-start from printing the rule and prints one line instead: `readback is OFF (...)`, asking the agent to tell you and to stop following the rule.
- SessionStart runs on `startup`, `clear` and `compact`, so a session that was resumed keeps what it loaded earlier until the next `/clear`. The rule text stays in context after you switch off, so the agent is only asked to ignore it.
- Someone who installed with `install.sh` before this switch keeps the old rule file, without the line that says to ignore the rule when readback is OFF, until they reinstall with `--force`.
- Supercharger's own `claim-evidence-gate` is not affected by this flag. It has its own switch, `SUPERCHARGER_CLAIM_READBACK_ARM=0`.
- `install.sh --uninstall` prints any flag it finds and leaves it. Remove one with `/readback-on`.

## Using both with Supercharger

[Claude Supercharger](https://github.com/smrafiz/claude-supercharger) runs guards. readback is the review loop. Install both. Three guards overlap: test-integrity-guard, claim-evidence-gate and failure-tracker. For those, readback's matching hook stands down while Supercharger runs the guard, so you get one nudge, not two. Readback's entries are tagged `#readback` and Supercharger's `#supercharger`, so `/sc off` and Supercharger's strip and restore never touch each other's entries. The rest of readback (tiers, reviewer, triage) has no Supercharger counterpart.

When test-guard asks, it also appends `<tool><TAB><path>` to Supercharger's `<config>/hook-asks/<session id>` so Supercharger's smart-approve does not auto-approve the same edit. The Bash ask above is not recorded there (the registry has no Bash form), so smart-approve or a permission mode can answer it; in a `-p` run it is refused. Windows (Git Bash) is untested.
