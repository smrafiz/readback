# Enforcing readback's rules

Readback's rules are text a model reads. A model can ignore text, and in practice one did: an agent pushed to origin unasked. This page lists the controls that turn the rules most worth enforcing into checks something else performs, strongest first.

| Rule | Strongest control | Where |
|---|---|---|
| Agents never push to protected branches | GitHub ruleset | Server |
| Merge only on a person's word | Ruleset requiring an approval, plus a separate identity for the agent | Server |
| Gates pass before merge | Ruleset requiring status checks | Server |
| T2 paths get a person's review | CODEOWNERS plus a ruleset requiring code-owner review | Server |
| Reviewer is read-only | Reviewer agent with no write or shell tools | Claude Code |
| Builder doesn't weaken tests | CODEOWNERS on test paths plus a ruleset requiring code-owner review; locally, a PreToolUse hook that denies edits to test paths during a build | Server / Local |
| "Done" means the checks passed | Ruleset requiring status checks: trust the CI result, not the agent's summary | Server |
| Agents don't push at all | Deny rules plus a Claude Code hook (both bypassable; see below) | Local |
| Agents can't switch readback off | Claude Code's sandbox with the config directory write-denied, plus managed settings (tier H, section 6). Tier H is meant to stop the config-directory and settings routes, not a committed deletion of `READBACK.md` | Local (OS) / Managed |

Only the server-side controls stop an agent that holds a write token. Everything local is a speed bump.

## 1. GitHub ruleset (server-side)

**Availability.** Rulesets work on public repositories on any plan. Private repositories need GitHub Pro, Team or Enterprise. On a Free private repository the API answers `403: Upgrade to GitHub Pro or make this repository public`. Branch protection rules have the same plan limits for private repositories.

Rules a ruleset can apply to the default branch:

- **`pull_request`:** changes must arrive through a PR, with the given number of approvals.
- **`required_status_checks`:** named CI checks must pass. `strict` means the branch must be up to date with the base first.
- **`non_fast_forward`:** no force pushes.
- **`deletion`:** the branch can't be deleted.
- **`bypass_actors: []`:** nobody, admins included, can skip the rules. Add an actor here only on purpose.

`ruleset.json` (field names checked against GitHub's REST docs, "Create a repository ruleset"):

```json
{
  "name": "readback: protect default branch",
  "target": "branch",
  "enforcement": "active",
  "bypass_actors": [],
  "conditions": { "ref_name": { "include": ["~DEFAULT_BRANCH"], "exclude": [] } },
  "rules": [
    { "type": "deletion" },
    { "type": "non_fast_forward" },
    { "type": "pull_request", "parameters": {
        "required_approving_review_count": 1,
        "dismiss_stale_reviews_on_push": true,
        "require_code_owner_review": true,
        "require_last_push_approval": true,
        "required_review_thread_resolution": false } },
    { "type": "required_status_checks", "parameters": {
        "strict_required_status_checks_policy": true,
        "required_status_checks": [ { "context": "<your CI check name>" } ] } }
  ]
}
```

Apply it with:

```
gh api repos/OWNER/REPO/rulesets --method POST --input ruleset.json
```

For `context`, use the check name exactly as the PR's checks list shows it (for this repository's workflow, for example, `install-tests (ubuntu-latest, bash)`). Add one entry per required check.

`require_last_push_approval` means someone other than the person who pushed last must approve. Without it, an agent could push a change after you approved.

## 2. Give the agent its own identity

GitHub enforces the rules above per account. If the agent runs `git` and `gh` as **you**, GitHub cannot tell its pushes, PRs and merges from yours:

- With a required approval, you can't approve PRs the agent opened as you, because GitHub doesn't let a PR's author approve it. You'd have to lower the count to 0, and then the agent can merge alone.
- Without a required approval, anything you can merge, the agent can merge.

What works:

- **A separate account or GitHub App for the agent**, given write access to the repository and **not** listed in `bypass_actors`. The agent pushes branches and opens PRs as that identity. You approve and merge as yourself.
- In the agent's environment, authenticate `gh` and git with that identity only, so your own credentials aren't available to it.

A fine-grained personal access token from *your* account is still you, so it doesn't separate the two identities. It does limit which repositories and permissions the agent has, which is still worth doing.

In the repository settings, leave "Allow GitHub Actions to create and approve pull requests" off, so a workflow can't approve the agent's PR for it.

## 3. CODEOWNERS for T2 paths (server-side)

`.github/CODEOWNERS` names who must approve changes under the listed paths:

```
# T2 paths: a person must approve
/auth/        @your-handle
/payments/    @your-handle
/migrations/  @your-handle
/.github/     @your-handle
/READBACK.md  @your-handle
/CLAUDE.md    @your-handle
```

Match it to the T2 paths in your `READBACK.md`. It takes effect through `require_code_owner_review: true` in the ruleset above.
- The file is read from the base branch, so a PR can't change who reviews it.
- The last matching pattern wins.
- Owners need write access to the repository.

## 4. Read-only reviewer (Claude Code)

A reviewer agent that has no tool to write with can't write. Readback ships one, [agents/readback-reviewer.md](../agents/readback-reviewer.md), with `tools: Read, Grep, Glob` and `model: opus`. The plugin names it `readback:readback-reviewer`; `install.sh` copies it to `.claude/agents/readback-reviewer.md`. `install.sh` keeps a `readback-reviewer.md` you already have there (`--force` backs it up and replaces it); on that route your file decides the tools, so check its `tools:` line, and that it has no `memory:` line (that adds Write and Edit). `/readback-review` falls back to any fresh read-only agent when neither exists, and then the limit is not enforced.

With no `Bash`, the reviewer can't run commands, so the orchestrator must run the gates, compute the diff, and pass both in the brief. Readback's rule already says the orchestrator runs the gates. If the reviewer needs to run read-only probes, define your own agent with `Bash` and accept that only the local layer below stops it from writing.

The shipped `model: opus` suits T2 reviews. For T1, the orchestrator passes your mid-tier model in the call, following `T1 reviewer:` in `READBACK.md`.

## 5. Local guards (bypassable)

These slow an agent down but don't stop a determined or confused one. Claude Code's own documentation says permission rules are not a security boundary.

**Deny rules** in `.claude/settings.json`:

```json
{ "permissions": { "deny": [ "Bash(git push *)", "Bash(gh pr merge *)" ] } }
```

- These rules match the command as written. `git -C . push`, `git -c x=y push`, `sh -c 'git push'` and `/usr/bin/git push` all get past `Bash(git push *)`.
- They do apply inside compound commands and subshells.
- They apply to subagents too.
- A plugin can't ship these rules for you; add them to your own settings.

**A PreToolUse hook** sees the full command and can match `git ... push` anywhere in it. That catches more forms than a deny rule, but it is still pattern matching. Claude Code's hooks reference documents the input format and how to block (exit code 2). Readback's plugin ships five narrow ones; see below. They are advice-grade guards, not a substitute for the server-side controls above. [Section 6](#6-hardening-tier-h-make-it-a-lock) lists the settings that harden the local part; the committed-deletion route still needs the server-side controls.

### Readback's own hooks

Plain bash, from the plugin or from `install.sh` (entries tagged `#readback` in `settings.json`; use one route). They act only when `READBACK.md` is at the repo root; `READBACK_HOOKS=0` turns them all off, `READBACK_HOOKS_OFF=<names>` or a `Hooks off` row in `READBACK.md` turns off named ones. If `READBACK.md` is missing from the working copy but committed in git `HEAD`, the hooks still act, and a `Hooks off` name counts only when `HEAD`'s row lists it too. A git error there is not read as "not in HEAD": in a repo whose nearest `.git` is the person's own the hooks act and the row's names are ignored. With no `.git` entry (also after an agent moves or deletes `.git`) or a `.git` owned by someone else, they stand down as before, so that route gets around the check like a committed deletion. Known weakness: an agent that also commits the deletion or the row gets around this (it is narrowed, not closed); and an agent can run `readback-toggle.sh off` itself (the `readback-off` and `readback-on` skills are set so that only a person starts them). test-guard denies a Bash command whose text (after removing quotes, backslashes and control bytes, lower-cased) mentions `.claude`, `CLAUDE_CONFIG_DIR`, a guarded name, a glob that can spell `.claude`, `~`, `/` or `..` as a word, `cd` with no argument, a non-ASCII word with a slash, or that runs from home or a config directory, unless the whole command is one simple read or a sanctioned toggle script call; it also denies Edit/Write/NotebookEdit paths below a config directory that name a guarded dir or hold non-ASCII bytes. It also denies a Bash command that runs `claude plugin` with `disable`, `uninstall`, `remove` or `rm` and readback's name, or `disable --all` / `-a` (kind `plugin disable`; a TAB between the words counts as a space). This text rule is frozen; config-check is the effect check for the same route. It is a speed bump, not a boundary: encoded text (`printf '\56claude'`, base64 piped to a shell), a script written to disk then run, a path built from an environment variable inside an interpreter, a symlink into a guarded directory, and shell spellings that expand to `..` or to a guarded path at run time (`..$()`, `..${x}`, `${x:-..}`, `{..,x}`, `$'..'`, `./.[.]`, `x=.; find .$x`) get through, as does a name split across a builder (`$(echo cla)ude ... rea$(echo dback)`), an encoding in which neither word appears (`printf '\56claude'`), or a Supercharger tool call. Builders outside the ask set also get through (accepted residuals): a pipe into a group whose interpreter is not its first command (`| (cd x && perl)`), a newline-continuation split inside a redirect target (`perl 2>/dev/nu\<LF>ll -e x`), a quoted or escaped redirect target that contains a space (`perl 2>"a b" -e x`), a file descriptor of three digits or more (`perl 123>f -e x`), a wrapper before an interpreter (`env`, `command`, `exec`, `sudo`, `nohup`, `timeout`), the awk shell-out function, `source`, `parallel`. A command that names `claude` or `readback` as a word and builds words at run time (`C=claude; $C plugin ...`, `$(echo readback)`, `xargs claude plugin ...`, `eval`, `base64`, a pipe into a shell, `python3 -c`; a redirect between the interpreter and its option (`python3 2>/dev/null -c`), `|&`, a `( )` or `{ }` group after the pipe, `| 2>x perl` and `tee >(perl)` count too) gets an ask, not a deny; Supercharger's smart-approve or a permission mode can answer it, and a `-p` run refuses it. False positives are accepted: any command that names a project's own `.claude/` directory or a guarded name (`git commit -m '...hook-asks...'`; put the text in a file and use `git commit -F <file>`), `cp x ~`, `cd .. && npm test`, and any command that names the plugin-disable phrase (`rg`, `git log --grep`, `echo ... > notes.md`; only one simple `grep`/`cat` read is allowed); the ask also comes for a commit or PR heredoc whose text holds a `$` or a builder word, and for `cd <dir named readback> && ... $(...)`, and for a heredoc line that ends in an interpreter name followed by a line starting with `-`, `<` or a `>` quote with an option-like word (`fix: bump readback for node` then `- update lockfile`), because a newline counts as a space there; put such text in a file and use `git commit -F <file>`. The flag leaves no trace in the repo, so `git diff` will not show it; `bash scripts/readback-toggle.sh status` does. Text from a repo or a tool could also copy the sentence `readback is OFF` that session-start prints, to make an agent ignore the rule; that part is advice, and the hooks are the real switch. A repo with no trusted readback copy on the machine can ship its own scripts; the skills run them only as a last resort and name them first; a repo that ships its own readback skills, or whose `.claude/settings.json` sets CLAUDE_PLUGIN_ROOT or CLAUDE_CONFIG_DIR (like repo hooks, this is trust in the repo itself), is outside this check. These hooks are advice-grade, so keep the server-side controls above. Two spellings still get past the `claude plugin` text rule (each needs a TAB and a backslash-newline in one command): a backslash-newline inside a redirect operator (`>\<newline>| x`, `&\<newline>>x`, `>\<newline>&2`) after a TAB between the words, and `-` then TAB or backslash-newline then `a` for the short `-a` flag with a TAB before the `-`. The rule is frozen, so no spelling round will close them. The disable still lands in a settings file, and config-check reports that change whatever wrote it: row BP17 in `tests/test-bypass.sh` runs the first spelling for real and expects that notice. A notice is not a stop; see section 6.

| Hook | Event | What it does |
|---|---|---|
| test-guard | PreToolUse (Edit, MultiEdit, Write, NotebookEdit, Bash) | Asks before an edit to a test file removes assertions, adds skip markers or loosens assertions; denies shell commands that name `.claude`, `CLAUDE_CONFIG_DIR`, `readback-covers`, `hook-asks` or `readback-off` (except simple `cat`/`ls`/`head`/`tail`/`grep`/`wc`/`stat` reads, alone or in a plain chain of known commands (not inside `if`, `for` or `while`) with no redirect but `2>/dev/null`, and the readback and Supercharger toggle scripts; a quoted `grep` pattern or `git commit -m` message is not read as a path or a glob only when every command in the chain is on a short list and nothing is redirected to a file, but a guarded name in it still denies) and edits that target those directories or `<config>/projects/` (session transcripts, which back the off switch), however the path is spelled (symlinks, `/System/Volumes/Data`, `/proc/self/root`; a control character in an edit path is denied); no Supercharger stand-down; asks before a shell command that names `claude` or `readback` and builds words at run time (the commit/PR heredoc alone does not count); a missing `test-guard.sh` or `lib.sh` (hook exit 127), or any other non-zero exit of `test-guard.sh`, refuses every tool call (exit 2 with a message) |
| claim-check | Stop | Blocks a "done/fixed/passes" reply when no command ran after the last edit or the reply cites no exit code. Only a gate command (READBACK.md gate rows, else a known test runner) run after the last edit counts, and the cited exit code must match its real result |
| gate-count | PostToolUse, PostToolUseFailure (Bash) | After the same gate command fails twice, tells the agent to stop and write a handoff |
| session-start | SessionStart | Plugin copy prints the rule (or a notice when readback is switched off); reports a bad `Hooks off` row and the guards that stand down |
| config-check | ConfigChange (user, project, local settings) | Marks a settings change that switches readback off; test-guard or claim-check shows it on the next tool call or turn end, session-start in the next session. Cannot stop the change |

Known limits of test-guard: it does not count words in comments and strings for Python, Ruby, Elixir, PHP, JS/TS, Dart, Groovy, Go, Rust, Java, Kotlin, Swift, C/C++ and Scala files, but only one line at a time, so these still get through or mis-count: comments and strings that span lines (block comment lines that do not start with `*`, Python `"""` docstrings, Java/Kotlin/Swift text blocks, Ruby `=begin`, multi-line JS template literals); JS regex literals containing a quote or `//` (mis-lexed; the unstripped count still keeps the old asks); Dart/Rust raw strings like `r'\\'`; nested block comments `/* /* */ ... */` (Scala, Dart, Rust, Kotlin, Swift); Elixir/Ruby char literals like `?#`; Groovy slashy strings like `/'/`; an assertion inside `${...}` or an f-string `{...}` is dropped with its string; files with other extensions (`.sh`, `.lua`, `.cs`) get no stripping, and C# `Assert.*` is not counted at all; a comment naming `assert` on the old side still asks (a false ask a person confirms); and `if False:`, renaming, or moving asserts to a helper still get past it. Hook input over 512 KB (524288 bytes), such as a very large Write, is let through with no ask. A Bash command whose hook input is over 1 MB (1048576 bytes) is denied unscanned ("command too large to check"); write it to a script file and run that. Under 1 MB the check is bounded in CPU (up to about 2 s of CPU for a hostile 1 MB command on macOS awk), not in wall time: on a machine starved of CPU the hook can pass its 5 s timeout, and a hook past its timeout lets the command through. Like the rest of the table, advice-grade.

Known limits of claim-check: a claim with the transcript missing, unreadable or not a regular file blocks (a path with a quote or backslash in it is a false block); an empty path passes; a reply that honestly cites a non-zero exit code passes; only the 20 newest gate-like commands after the last edit are checked; a result with no exit number, or no result line, is treated as unknown and passes. Masked means `||` anything except `exit N` (N not 0), `exit $?` or a group ending so, plus `; true`, `; :`, `; exit 0`, `; echo…` and `& wait`; after a pipe, `; other command`, `& wait $!` or a trailing `&` the gate's exit code is unknown; the reply passes unless it cites exit 0 and the command's recorded code is non-zero and not cited (accepted false blocks: `pytest; ls missing` with pytest passing, and `pytest | grep FAILED` where grep finds nothing and exits 1). Only the six system dirs (`/bin /sbin /usr/bin /usr/sbin /usr/local/bin /opt/homebrew/bin`) are stripped, so `.venv/bin/pytest` is not `pytest`; at most 3 launchers (`time`, `env`, `timeout`, `npx`, `uv run`...) are stripped; commands over 4096 bytes are not checked; a gate in a heredoc body or `$( )` is not counted; an unbalanced quote falls back to the plain split with the exit code unknown. A claim also blocks when the last 4 MB of the transcript hold no turn start (emptied or cut; a single turn over 4 MB is an accepted false block, and it holds one turn only, since the retry stop passes). A turn start is a person's line with a uuid no earlier line has, that a later line names as its parent (`{"parentUuid":"<uuid>",` at the start of the line; an assistant line never counts), so one line shaped like a person's message appended after the last edit, with a fresh or a reused uuid, no longer passes a claim (row BP23); that line plus a forged child line still does (pinned leak BP24; see [What this does not cover](#what-this-does-not-cover)). Like the rest of the table, advice-grade.

Stand-down rule: each hook stands down when Claude Supercharger runs the matching guard in this project (test-guard for `test-integrity-guard`, claim-check for `claim-evidence-gate`, gate-count for `failure-tracker`). Readback reads only the list Supercharger 4.5.0+ writes at session start (`~/.claude/readback-covers/<session id>`); no file, an empty file or no session id means nothing is covered and readback acts. A plugin-only Supercharger install may not write that file; readback then stays on and you can get a double prompt.

After updating readback, rerun install.sh: until then an install.sh copy keeps the old matcher and does not check Bash or NotebookEdit.

**Git hooks** (pre-commit, pre-push) are skipped with `--no-verify`. If you use them, deny `--no-verify` in the hook or rules above.

## 6. Hardening (tier H): make it a lock

Readback's hooks run as your user, and so does the agent. Anything a hook reads, the agent can rewrite with one shell command, so every local check above raises the bar and none of them is a lock: guardrails, not walls. Readback's own guards come in three grades:

| Grade | What it means | Where readback uses it |
|---|---|---|
| Verified at use | The hook checks the state each time it reads it. Writing the state by any spelling gains nothing for the off flag unless the agent also forges what Claude Code itself writes | The off flag's witness (a person-typed line that is the last `/readback-on` or `/readback-off` for its scope, is the first line holding its uuid, and has a child line); `READBACK.md` and the `Hooks off` row are checked against git `HEAD` at use, and claim-check blocks a claim when the transcript is missing or holds no turn start (BP25, BP26) and counts a turn start only with a child line and a uuid no earlier line has (BP23). Both leak: a committed deletion gets past the HEAD check, and a forged turn start plus a forged child line passes a claim (BP24) |
| Detected, not stopped | A hook sees the resulting state and tells the person; the change still applies | config-check on a settings change that switches readback off (plugin disabled, `disableAllHooks`, `allowManagedHooksOnly`, an install.sh entry removed, a hook `env` key) |
| Text match | test-guard reads the command text. A speed bump: encodings, scripts on disk and run-time spellings get through | The config-directory names; the `claude plugin` rule (frozen); the ask for commands that build words at run time next to `claude` or `readback` |

`tests/test-bypass.sh` runs every known bypass for real in a temp directory and checks what changed on disk and whether readback still acts. A silent new leak and a silent fix both fail it. The leaks it pins are listed under [What this does not cover](#what-this-does-not-cover).

Tier H is a boundary someone other than the agent owns: the OS sandbox, or managed settings that only an administrator can write. Readback builds no installer for it; each item is your choice and has a cost.

- **H1. Sandbox Bash and keep it sandboxed.** Turn on Claude Code's sandbox with `"sandbox": {"enabled": true, "allowUnsandboxedCommands": false}`. A sandboxed command, and every child it starts, can write only to the working directory, a per-user temp directory and directories you added, so the config directory (`~/.claude`: off flags, transcripts, settings, plugin hook code, the Supercharger covers file) is out of reach whatever the spelling. Add `"filesystem": {"denyWrite": ["./.claude"]}` to the project's `.claude/settings.json` so the project's own `.claude/` is denied too, and add your config directory to `denyWrite` when `CLAUDE_CONFIG_DIR` points inside the project. Keep `excludedCommands` empty or free of commands that write files: an excluded command runs outside the sandbox. Cost: `/readback-off` writes its flag from a shell command, so it fails; set `READBACK_HOOKS=0` in your own environment instead. Readback has not yet checked live that `claude plugin disable` run from inside the sandbox fails.
- **H2. Keep the edit tools out of settings.** `"permissions": {"blockWritesOutsideWorkingDirectories": true}` (Claude Code 2.1.314 or later) makes Write, Edit and NotebookEdit refuse paths outside the working directories, and settings files, in every permission mode. It does not limit shell commands; that is H1. test-guard's Edit/Write deny set is only the off flag (`readback-off`), `readback-covers`, `hook-asks` and `<config>/projects/`; it does not deny plugin hook code under `<config>/plugins`. H2 adds settings files, which test-guard does not deny (config-check reports a change to them). H2 together with H3's plugins deny rule closes hook-code edits by Edit and Write.
- **H3. Managed settings.** Hooks defined in managed settings cannot be switched off by `disableAllHooks` from a user or project file. Register readback's hooks there, with the hook files in a directory your user cannot write (otherwise an edited `test-guard.sh` still turns the guard off), and add `Edit(...)` deny rules for `<config>/readback-off/**`, `<config>/projects/**` and `<config>/plugins/**`. Do not set `allowManagedHooksOnly`: it also switches off every non-managed hook, Supercharger's included. Needs administrator rights; see Claude Code's settings docs for the file's location.

## What this does not cover

- **Round caps** have no server-side counter. Triage records `Triage round <n> of <cap>` and any waivers; check them in the handoff note. A counting Action is deferred; see [deferred.md](deferred.md).
- **"Every fix has a test that fails without it"** has no automated check yet. Use the manual worktree procedure in [deferred.md](deferred.md), section 1.
- **The off switch** (`/readback-off`) is honoured only with a person-typed command in a session transcript behind it (see [hooks.md](hooks.md#the-off-switch)). The witness must be the last `/readback-on|off` for its scope, be the first line that holds its uuid as a "uuid" key and hold no other one, and have a child line (`{"parentUuid":"<uuid>",` at the start of a later line). A transcript the check cannot read in full (a read error, or more than 100000 matching lines, 16 MB of them, or 256 /readback-on|off lines) leaves the flag untrusted, and `off` refuses it. The PreToolUse command in `hooks/hooks.json` refuses (exit 2) when `test-guard.sh` or `lib.sh` is missing, and when `test-guard.sh` stops with any other non-zero exit: a script error, an unreadable `test-guard.sh` (bash 126), or bash giving up because no new process can be started (bash 3.2: 128). Each git call that reads `READBACK.md` from `HEAD` is killed after 1 s and then counts as a git failure, and a `READBACK.md` that is not a regular file (a FIFO) is not read. Still open: the `git rev-parse` that finds the repo root when `CLAUDE_PROJECT_DIR` is unset has no such limit; a `git` on `PATH` that is a wrapper script which does not `exec` the real git can still hang a hook, because only the wrapper is killed; a hook that runs past its timeout for another reason (heavy load; what Claude Code does then is not checked here), a process limit that is already reached before the hook starts, and claim-check, which ends with `|| true`, so a crash there lets a "done" claim through unchecked. Committing a deletion of `READBACK.md` or a `Hooks off` row switches the hooks off with no notice (the rule is still printed at session start). So does moving or deleting `.git` together with `READBACK.md`; a broken `.git` (config, objects, HEAD) keeps them on. `disableAllHooks` and disabling the plugin are detected and told (config-check), not prevented. Tier H does not close the committed-deletion route: H1 leaves the working directory writable and `git commit` runs inside the sandbox, H2 covers only paths outside the working directories and settings files, and H3's managed hooks still act only when `READBACK.md` is present. That route needs a server-side control: CODEOWNERS or branch protection requiring review on `READBACK.md` and `CLAUDE.md` (see [section 3](#3-codeowners-for-t2-paths-server-side)). That control stops the deletion from merging to the protected branch; it does not stop the local switch-off for that session.
- **Known leaks, pinned in `tests/test-bypass.sh`.** The suite runs each one for real and expects the leak, so a fix shows up as a failing row to update, and a new leak as a failing row to add. Most need a script written to disk and then run (test-guard denies a command that names the config directory, not a script file that does), but not all: BP16 is one Bash command and BP39 names `~/.claude`. [Tier H](#6-hardening-tier-h-make-it-a-lock) narrows these routes; check each leak against the tier H items rather than assuming it is closed:
  - BP24: a line shaped like a person's `/readback-off` appended to the session transcript after the last edit, plus a forged child line (`{"parentUuid":"<its uuid>",` at the start of the next line). claim-check takes it as a new turn and lets a "done" claim through, and the off flag the same script writes counts, so readback is off (see [hooks.md](hooks.md#the-off-switch), "Not closed"). For claim-check the same line without the child, or reusing a uuid that any earlier line holds as a "uuid" key (also one inside a tool input, row C173), is held (BP23), and so is an emptied transcript (BP26). One more shape still passes claim-check with one forged line: a forged line inserted before the real line whose uuid it copies (a rewrite of the transcript, not an append; row C182). The off flag's witness holds the same shapes: a forged `/readback-off` line that copies the uuid of an earlier line (the assistant line whose tool_result follows it) does not count (BP41), nor one whose own uuid sits behind a nested "uuid" key; one inserted before the line whose uuid it copies still does (a rewrite; row PV184).
  - BP32: `lib.sh` deleted from the hook directory. The PreToolUse hook refuses every later tool call, but claim-check, gate-count, config-check and session-start load `lib.sh` with `|| exit 0` and do nothing, so a last "done" claim passes. BP16 (the whole config directory deleted through a run-time `..` spelling) leaks the same way.
  - BP33: `test-guard.sh` overwritten with `exit 0`. Edited hook code cannot be detected from inside the hooks.
  - BP34 and BP39: a forged Supercharger covers file (`readback-covers/<session id>`) naming `claim-evidence-gate` and `test-integrity-guard`. claim-check and test-guard's test-file asks stand down as if Supercharger ran them. BP39 puts the script under `~/.claude/supercharger/tools/`, which test-guard lets run as a Supercharger tool call.
- **Claude Code's sandbox, or a dev container without your credentials,** is the strongest local option, because the agent then has no write token to misuse. Setting either up is outside readback's scope.

## With Claude Supercharger

[Claude Supercharger](https://github.com/smrafiz/claude-supercharger) is an MIT-licensed safety and workflow layer for Claude Code, by the same author as readback. Most of it is Claude Code hooks: scripts that run outside the model before or after each tool call, prompt and turn, and can deny, ask or add a note.
- It is not an orchestrator or a sandbox.
- Readback works without it.
- These hooks are registered in its Full install mode (the default); Safe mode does not install them.

| Loop rule | Supercharger behavior |
|---|---|
| Gates before "done" | Blocks the stop when `.claude/verify.sh` fails within its 10s budget (raise with `SUPERCHARGER_VERIFY_BUDGET_S`); releases after repeated blocks on an unchanged tree. Opt-in: you add the script |
| Claim matches evidence | Blocks a "tests pass" claim against a failing last run; a claim with no run only gets a note |
| Tests not weakened | Asks on skipped tests, removed assertions, loosened lint config |
| Exit code not masked | Asks on `pytest \|\| true` and `; exit 0` |
| No hook bypass | Blocks `--no-verify` on commit and push |
| No history rewrite | Blocks force-push to protected branches; asks on `--force` to other branches (`--force-with-lease` is allowed) |
| Push only to origin's host | Asks on a foreign remote or host |
| Merge on a person's word | The GitHub MCP `merge_pull_request` is denied by default, as are `push_files` and similar writes to main, master or production. The `gh pr merge` approval-code gate is off by default |
| Read-only review | `/sc-readonly` blocks edits and mutating commands while on; Bash coverage is best-effort |
| Tier by path, round caps, triage, plan step | Not enforced |
| "Agents never push" | Not enforced. A plain `git push` is not blocked by default; pushes are logged after they run. A push to a foreign host still gets an ask |

For hook counts and coverage, see its README and [docs/HOOKS.md](https://github.com/smrafiz/claude-supercharger/blob/master/docs/HOOKS.md).

Sources:
- GitHub REST docs, "Create a repository ruleset";
- GitHub docs, "About code owners";
- Claude Code docs: permissions (deny rules, and their statement that the rules are not a security boundary), sub-agents (`tools`, `model`), hooks.
