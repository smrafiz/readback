# Hooks

The plugin registers four hooks. `install.sh` installs the same four. The hooks are plain bash and need neither python3 nor jq. Only `install.sh` needs one of them, to edit `settings.json`.

- **test-guard** (before Edit/Write/MultiEdit): asks for confirmation when an edit to a test file removes assertions, adds skip markers or loosens assertions.
- **claim-check** (on stop): blocks a "done/fixed/passes" reply that has no command run after the last edit, or that cites no exit code.
- **gate-count** (after Bash): when the same gate command fails twice, tells the agent to stop patching and write a handoff.
- **session-start** (at startup, clear, compact): the plugin copy prints the rule. Both copies report a bad `Hooks off` row and which Supercharger guards make the others stand down.

They act only when `READBACK.md` is at the repo root. `READBACK_HOOKS=0` turns them all off. Each one stands down when Claude Supercharger runs the matching guard.

**Via `install.sh`** (default; `--no-hooks` skips it):

- The hook files go to `<config>/hooks/readback/`.
- Entries tagged `#readback` are added to `<config>/settings.json` as new groups. Your own entries are kept. A backup is written when the file changes.
- Hooks load at startup. Restart Claude Code or open `/hooks`.
- For project scope, commit `.claude/hooks/readback/` with `.claude/settings.json`.
- Install skips the hooks when the readback plugin is enabled and installed. `enabledPlugins` alone is not enough.
- Install refuses a second scope. It also refuses `--project` on a directory whose `.claude` is your user config directory. Use `--user` there.
- If the plugin is enabled later, the installed copy stands down on its own.
- A `--plugin-dir` session next to an `install.sh` copy runs both. Use one route.
- If hooks are installed in both the user and the project scope, the project copy stands down.
- A reinstall re-adds an entry you deleted by hand.
- `--uninstall` removes only the tagged entries. It leaves a `settings.json` it created as `{}`, plus a `.bak.*` backup.

**Turning one off:**

- Set `READBACK_HOOKS_OFF=test-guard,claim-check,gate-count,session-start`, keeping only the names you want off. An empty value switches nothing off and overrides the row.
- Or add a `Hooks off` row to `READBACK.md` with the same list.
- The env var wins.
- A row that appears twice, or sits in a code fence or comment, turns nothing off. session-start says so.

## Using both with Supercharger

[Claude Supercharger](https://github.com/smrafiz/claude-supercharger) runs guards. readback is the review loop. Install both. Three guards overlap: test-integrity-guard, claim-evidence-gate and failure-tracker. For those, readback's matching hook stands down while Supercharger runs the guard, so you get one nudge, not two. Readback's entries are tagged `#readback` and Supercharger's `#supercharger`, so `/sc off` and Supercharger's strip and restore never touch each other's entries. The rest of readback (tiers, reviewer, triage) has no Supercharger counterpart.
