# Install options

The README shows the plugin route. This page has the other routes and the details.

Pick one route. Using the plugin and install.sh together loads the rule and skills twice.

## Plugin or install.sh?

| | Plugin | install.sh |
|---|---|---|
| Setup | Two commands in Claude Code | One script run in your project or home folder |
| Where the files go | Claude Code's plugin folder, outside your repo | Into `.claude/` in the repo, or `~/.claude` |
| Commands | `/readback:readback` | `/readback` (no prefix) |
| Updates | `/plugin marketplace update`, or auto-update | Rerun with `--force`, or `git pull` and rerun |
| Team | Each person installs once | Commit the files and everyone gets them with no step |
| Hooks | Run from the plugin; your `settings.json` is untouched | Files in `.claude/hooks/readback`, plus tagged entries added to `settings.json` (needs python3 or jq) |
| Other agents | No | `--agents` also copies the skills for Codex, Cursor and Gemini CLI |
| Needs | Claude Code (and git access while the repo is private) | bash and a clone of this repo |

If you skip install.sh, nothing is missing. The plugin alone has the rule, the seven skills, the three agents and the five hooks.

Use the plugin for yourself. It is the simplest, updates easily and leaves your repo and `settings.json` alone. Use `install.sh --project` when you want the setup committed so teammates need no step, or when you use other agents. Its costs: you update by hand, it edits `settings.json` (backed up, tagged and removable), and it needs python3 or jq.

If both are installed, the hooks do not double up: the `install.sh` copy stands down when the plugin is enabled and installed. The rule and skills still load twice, so remove one.

## Plugin details: scope, teams, updates, private repository

- Scope: a user-scope install loads the rule in every repository. For one project only, run `claude plugin install readback@readback-marketplace --scope project`.
- Teams: each teammate adds the marketplace and installs the plugin once per clone. A committed `.claude/settings.json` records the setting but does not load the plugin by itself. To share files that load with no per-person step, use install.sh and commit its output.
- Updates: auto-update is off by default for third-party marketplaces. Turn it on under `/plugin`, Marketplaces. To update by hand, run `/plugin marketplace update readback-marketplace`.
- While the repository is private, Claude Code fetches it with your git credentials: an SSH key in your agent, or `gh auth login && gh auth setup-git` for HTTPS. With no SSH key, set `CLAUDE_CODE_PLUGIN_PREFER_HTTPS=1`.

## Copy into a project with install.sh

Run this one line from your project folder. It clones to a temp folder, installs, then removes the clone:

```
bash -c 'TMP=$(mktemp -d) && git clone -q --depth 1 https://github.com/smrafiz/readback.git "$TMP/rb" && "$TMP/rb/install.sh" "$@"; rc=$?; rm -rf "$TMP"; exit $rc' _
```

Add options after the final `_`. For example, `_ --user` installs for every project, and `_ --force` updates.

Or keep a clone:

```
git clone https://github.com/smrafiz/readback
cd your-project
../readback/install.sh
```

- It installs `.claude/rules/readback.md`, `.claude/skills/readback/`, `.claude/skills/readback-*/` and `.claude/scripts/readback-tier.sh`. It also installs three Claude Code agents, `.claude/agents/readback-reviewer.md`, `readback-planner.md` and `readback-builder.md` (they are not copied to `.agents`; a file of that name that you already have is kept, or backed up and replaced with `--force`; if `.claude/agents` is a symlink, they are skipped and the installer exits 1). It also installs `.claude/scripts/readback-toggle.sh` and the `readback-off` and `readback-on` skills (Claude Code only; `--agents` leaves them out).  It also installs the five hooks in `.claude/hooks/readback/` with their `settings.json` entries (see [Hooks](hooks.md); `--no-hooks` skips them). If you have no `READBACK.md`, it adds one from the template. Commit these files to share them.
- Skills run readback's scripts from the plugin or your user install first; a repo's own .claude/scripts copy runs only when neither exists, and the agent says so. With both a user and a project install, the user copy runs.
- `--project DIR` targets another project. `--user` installs into `${CLAUDE_CONFIG_DIR:-$HOME/.claude}` for every project.
- `--dry-run` changes nothing. `--force` replaces a file you edited, after saving it as `<file>.bak.<timestamp>`. Without `--force`, edited files are skipped and reported.
- `--uninstall` removes what it installed, using the list in `.claude/.readback-installed`. It keeps files you edited and `READBACK.md`.
- It never edits `CLAUDE.md` or `AGENTS.md`, uses no network, and runs on bash 3.2+. There is no `curl | bash` route.
- Skills installed this way are named `/readback-plan` and so on, without the plugin prefix.
- To update, rerun the one-liner with `_ --force`. Or run `git pull` in your clone, then `install.sh --force`.
- Windows is untested. It should work under Git Bash.

## Codex, Cursor, Gemini CLI and other agents

Automatic install works for Claude Code only. For agents that read `AGENTS.md`, run `install.sh --agents` to also copy the skills to `.agents/skills`. Then paste `rules/readback.md` into your `AGENTS.md` or the tool's persistent instructions.

## Check the rule loaded

Start a new session and ask:

```
> Quote the first line of the readback rule.
# Readback workflow
```

## Example: readback-init on a small pnpm repo

This is a model's draft on a small fixture repo (`package.json` with `"test": "vitest run"`, `pnpm-lock.yaml`, `.github/workflows/ci.yml` running `pnpm test`, folders `src/auth` and `docs`). It follows [skills/readback-init](../skills/readback-init/SKILL.md). It is not a measured result, and no command from the fixture was run. The Tier map cell holds only the strict form the tier script parses. Its source (the directory listing) goes in a separate Source column, which this excerpt leaves out.

| Item | Your value |
|---|---|
| Tier map | T2: `src/auth/**`, `.github/**`; T0: `docs/**`; else T1 |
| T1 reviewer: | mid-tier (template default; guess: confirm) |
| Targeted test | `pnpm test <file>` (CI runs the whole suite at `.github/workflows/ci.yml:9`; per-file form is a guess: confirm) |
| Full suite | `pnpm test` (`.github/workflows/ci.yml:9`; `package.json:4` maps it to `vitest run`) |
| New dependency check | `npm view <pkg>@<version> version` (non-zero on a miss; `pnpm-lock.yaml:1` shows pnpm, which uses the npm registry) |
| Secret scan | guess: confirm (no scanner found in `package.json` or `.github/workflows/ci.yml`) |
| New warnings | guess: confirm (no linter configured in `package.json`) |
| Plan folder | `docs/plans/` (guess: confirm; `docs/` exists) |
| Rendered check | guess: confirm (no dev server script in `package.json`) |
| Platform CI | guess: confirm (`.github/workflows/ci.yml:5` runs `ubuntu-latest` only) |
| Domain hunt list | guess: confirm (nothing in the repo names the recurring mistakes) |
| Escalation triggers | template defaults: regex, input loop, timeout, exemption, task/spawn/async callback, shared mutable state, state machine (guess: confirm) |
| Test-weakening rule | template default: a diff that deletes, skips or weakens tests is T1 at least, even under T0 paths (guess: confirm) |
| Models | builder: Sonnet; reviewer/planner: Opus (template default; guess: confirm) |

Confirm, or tell me which rows to change.
