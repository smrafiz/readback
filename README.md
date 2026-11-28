# readback

A review loop for AI-written code: gates first, then a fresh reviewer that never saw the builder's reasoning.

[Install](#install) · [Quickstart](#quickstart) · [How it works](#how-it-works) · [Why not just ask for a review?](#why-not-just-ask-the-agent-to-review) · [Evidence](#evidence-and-limits) · [FAQ](#faq)

In aviation, a readback is an instruction repeated back and confirmed before anyone acts. Here, a reviewer who did not write the change reads it back. Review depth follows risk, and rounds are capped.

readback is plain markdown: one rule file, seven skills, templates, a Claude Code plugin manifest, an install script and four optional hooks. The hooks are plain bash. `install.sh` adds their `settings.json` entries with python3 or jq. Model names here are Claude's. Use the matching tiers in your own tool.

## What it found

We replayed readback blind on real bugs from several projects and compared it with a bare "review the latest commit for bugs" prompt:

- readback's brief does not find more bugs than a bare prompt. It finds about as many, with far fewer wrong findings, so its reports stay worth reading.
- The async probe list finds more async bugs and fewer of the rest. readback adds it only when a concurrency or shared-state trigger fires.
- Different prompts catch partly different bugs. Some bugs are missed by all of them.

For current figures, sample size and limits, see [WORKFLOW.md section 8](WORKFLOW.md#8-what-the-evidence-does-and-does-not-say). To replay your own history, see [docs/replay.md](docs/replay.md).

## Install

Claude Code plugin (recommended):

```
/plugin marketplace add smrafiz/readback
/plugin install readback@readback-marketplace
```

This loads the rule at every session start (startup, clear, compact). It adds seven skills and the [hooks](#hooks). The skills are `/readback:readback` (the front door: it tiers the change, then calls the others), `/readback:readback-tier`, `/readback:readback-plan`, `/readback:readback-review`, `/readback:readback-triage`, `/readback:readback-handoff` and `/readback:readback-init`.

Pick one route. Using the plugin and install.sh together loads the rule and skills twice.

<details>
<summary><b>Plugin details: scope, teams, updates, private repository</b></summary>

- Scope: a user-scope install loads the rule in every repository. For one project only, run `claude plugin install readback@readback-marketplace --scope project`.
- Teams: each teammate adds the marketplace and installs the plugin once per clone. A committed `.claude/settings.json` records the setting but does not load the plugin by itself. To share files that load with no per-person step, use install.sh and commit its output.
- Updates: auto-update is off by default for third-party marketplaces. Turn it on under `/plugin`, Marketplaces. To update by hand, run `/plugin marketplace update readback-marketplace`.
- While the repository is private, Claude Code fetches it with your git credentials: an SSH key in your agent, or `gh auth login && gh auth setup-git` for HTTPS. With no SSH key, set `CLAUDE_CODE_PLUGIN_PREFER_HTTPS=1`.

</details>

<details>
<summary><b>Copy into a project with install.sh</b></summary>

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

- It installs `.claude/rules/readback.md`, `.claude/skills/readback/`, `.claude/skills/readback-*/` and `.claude/scripts/readback-tier.sh`. It also installs the four hooks in `.claude/hooks/readback/` with their `settings.json` entries (see [Hooks](#hooks); `--no-hooks` skips them). If you have no `READBACK.md`, it adds one from the template. Commit these files to share them.
- `--project DIR` targets another project. `--user` installs into `${CLAUDE_CONFIG_DIR:-$HOME/.claude}` for every project.
- `--dry-run` changes nothing. `--force` replaces a file you edited, after saving it as `<file>.bak.<timestamp>`. Without `--force`, edited files are skipped and reported.
- `--uninstall` removes what it installed, using the list in `.claude/.readback-installed`. It keeps files you edited and `READBACK.md`.
- It never edits `CLAUDE.md` or `AGENTS.md`, uses no network, and runs on bash 3.2+. There is no `curl | bash` route.
- Skills installed this way are named `/readback-plan` and so on, without the plugin prefix.
- To update, rerun the one-liner with `_ --force`. Or run `git pull` in your clone, then `install.sh --force`.
- Windows is untested. It should work under Git Bash.

</details>

<details>
<summary><b>Codex, Cursor, Gemini CLI and other agents</b></summary>

Automatic install works for Claude Code only. For agents that read `AGENTS.md`, run `install.sh --agents` to also copy the skills to `.agents/skills`. Then paste `rules/readback.md` into your `AGENTS.md` or the tool's persistent instructions.

</details>

## Quickstart

1. Install (above).
2. Create `READBACK.md` at the repo root. Run `/readback:readback-init` (plugin) or `readback-init` (install.sh) to draft it from your repo. Or fill it in by hand with three things: which paths are T0/T1/T2, your test and lint commands, and the mistakes your codebase makes most. Template: [templates/PROJECT.md](templates/PROJECT.md).
3. Start a new session and check that the rule loaded:
   ```
   > Quote the first line of the readback rule.
   # Readback workflow
   ```

On your next change, ask for each step in plain words or with a slash command. The tier output below is an example:

```
> /readback:readback-tier
## Tier: T2
Escalations: new loop over input in hooks/package-credibility.py:52
Probe lists: none
Process: readback-plan, gates, reviews as capped in readback-triage

> run the gates, then /readback:readback-review
```

A review comes back like this. It is an excerpt from the replay, and the bug is real:

```
MUST: the shared tokens() now drops a real package name after -r in pnpm,
so the credibility check fails open.
Location: hooks/package-credibility.py:42, :52-53
Reproduction: tokens(" -r evilpkg") -> []   expected ['evilpkg'] (HEAD^ returns it)
MUST 1, SHOULD 0, CONSIDER 1, Pre-existing 0
```

Next, `/readback:readback-triage` re-runs each MUST reproduction, applies the round caps and writes the issues list. For a T2 change, start with `/readback:readback-plan`.

## How it works

```mermaid
flowchart LR
  T["Tier by path and triggers"] --> P{"T2?"}
  P -- yes --> PL["Plan: literal test table"] --> B
  P -- no --> B["Build (mid-tier model)"]
  B --> G["Gates: tests, lint, CI"]
  G -- fail --> B
  G -- "same gate fails twice" --> HO
  G -- "pass, T0" --> M
  G -- pass --> R["Fresh-context review (read-only)"]
  R --> TR{"Triage"}
  TR -- "MUST, under cap" --> F["Fix + test"] --> G
  TR -- "MUST at cap" --> H["Person decides"]
  TR -- none --> M["Merge on a person's word"] --> HO["Handoff, new session"]
```

1. **Tier by path.** Your `READBACK.md` maps paths to tiers. A new regex, input loop, timeout, exemption, concurrency or shared state raises T1 to T2. A person may raise a tier, never lower it.
2. **Gates before review, and honest tests.** Tests, linters, CI, a secret scan and a check that new packages exist run first. A review never replaces a failing test. The builder never deletes, skips or loosens a test to go green. It stops and asks. Every "done" cites a command and exit code. If the same gate fails twice, the session ends with a handoff instead of more patching.
3. **A fresh, read-only reviewer.** It gets the diff and a brief with no builder claims, so no "this is safe" and no PR description. Every MUST or SHOULD needs a reproduction.
4. **Probe lists only where they fit.** When the diff adds async code, error handling, new wiring or test changes, the brief adds a short list of questions for that area. Every brief also carries the person's request, so unrequested changes stand out. It also lists the callers of any renamed or changed name that sit outside the diff. Used on every change, the async list cost catches elsewhere.
5. **Capped rounds.** After round 1, only the fix diff is reviewed. At the cap, a person decides. Splitting the chunk is the default. Triage ends with a PR summary a person can paste.

| Tier | Typical paths | Review | Max rounds |
|---|---|---|---|
| T0 | docs, tests, copy | gates only | 0 |
| T1 | features, tools, refactors | one fresh review, mid-tier model | 2 |
| T2 | auth, payments, security checks, migrations, input parsing, CI/deploy | plan first, stronger model | 3 |

Findings are MUST, SHOULD, CONSIDER or Pre-existing. A MUST blocks merge: a security hole, data loss, a hang, a regression or broken behaviour. Pre-existing means a real problem that this change did not introduce.

## Why not just ask the agent to review?

You can. In the replay, a bare prompt found about as many bugs. readback adds these:

- Fewer wrong findings, so people do not tune findings out.
- A reproduction per finding. The orchestrator re-runs it before anyone acts on a MUST.
- Effort that follows risk. Docs get no review. Auth and parsing get a plan and a stronger model.
- A stopping rule. Open-ended AI fix loops can add vulnerabilities (see [Evidence](#evidence-and-limits)). readback caps the rounds and hands the rest to a person.
- A clean reviewer, with no builder reasoning or claims in its context.

## What's in the box

| File | What it does |
|---|---|
| [rules/readback.md](rules/readback.md) | The always-loaded rule |
| [skills/readback](skills/readback/SKILL.md) | Front door: run the tier script, then the steps that tier needs |
| [scripts/readback-tier.sh](scripts/readback-tier.sh) | Deterministic tier from the `READBACK.md` path map and the grep triggers; no tier on any doubt |
| [skills/readback-tier](skills/readback-tier/SKILL.md) | The tier rules the script implements, grep triggers and probe selectors |
| [skills/readback-plan](skills/readback-plan/SKILL.md) | Write the literal test table before a T2 build |
| [skills/readback-review](skills/readback-review/SKILL.md) | Build the read-only brief and run one fresh review round; probe lists in [PROBES.md](skills/readback-review/PROBES.md) |
| [skills/readback-triage](skills/readback-triage/SKILL.md) | Re-run MUST reproductions, sort findings, apply caps |
| [skills/readback-handoff](skills/readback-handoff/SKILL.md) | Write the note that starts the next session clean |
| [skills/readback-init](skills/readback-init/SKILL.md) | Draft `READBACK.md` from the repo's own files; never overwrites, never runs a command it finds |
| [hooks/](hooks/hooks.json) | Four plain-bash hooks (plugin, or `install.sh`): test integrity, evidence before "done", repeated gate failures, and the session-start rule load. See [Hooks](#hooks) |
| [templates/](templates/) | `READBACK.md` template, reviewer brief, issues list, replay log |
| [docs/replay.md](docs/replay.md), [scripts/](scripts/) | Measure readback on your own bug history |
| [docs/enforcement.md](docs/enforcement.md) | Rulesets, CODEOWNERS, a read-only reviewer agent and deny rules |
| [docs/deferred.md](docs/deferred.md) | Ideas not built yet, and the evidence that would bring each back |
| [WORKFLOW.md](WORKFLOW.md) | The full workflow, cost shape and evidence |

## Hooks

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

<details><summary>Example: readback-init on a small pnpm repo</summary>

This is a model's draft on a small fixture repo (`package.json` with `"test": "vitest run"`, `pnpm-lock.yaml`, `.github/workflows/ci.yml` running `pnpm test`, folders `src/auth` and `docs`). It follows [skills/readback-init](skills/readback-init/SKILL.md). It is not a measured result, and no command from the fixture was run. The Tier map cell holds only the strict form the tier script parses. Its source (the directory listing) goes in a separate Source column, which this excerpt leaves out.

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

</details>

### Using both with Supercharger

[Claude Supercharger](https://github.com/smrafiz/claude-supercharger) runs guards. readback is the review loop. Install both. Three guards overlap: test-integrity-guard, claim-evidence-gate and failure-tracker. For those, readback's matching hook stands down while Supercharger runs the guard, so you get one nudge, not two. Readback's entries are tagged `#readback` and Supercharger's `#supercharger`, so `/sc off` and Supercharger's strip and restore never touch each other's entries. The rest of readback (tiers, reviewer, triage) has no Supercharger counterpart.

## Who it is for

- For: developers and small teams shipping AI-written code to repos with tests and CI, especially when no human reviews every change.
- Not for: repos with no tests or CI (the gates have nothing to run), setups that want speed over review, or work that needs regulated sign-off. readback does not replace that sign-off.

## Evidence and limits

- **MEASURED:** replays of past bugs, and figures from three repositories of one team. For numbers, sample sizes and dates, see [WORKFLOW.md section 8](WORKFLOW.md#8-what-the-evidence-does-and-does-not-say).
- **PUBLISHED (preprints), supporting the round caps:**
  - [arXiv 2603.08520](https://arxiv.org/abs/2603.08520): 43.7% of GPT-4o refinement chains had more vulnerabilities than the starting code after ten rounds.
  - [arXiv 2608.13404](https://arxiv.org/abs/2608.13404): iteration 3 was the best stopping point for infrastructure-as-code repair.
  - [arXiv 2506.11022](https://arxiv.org/abs/2506.11022): a 37.6% rise in critical vulnerabilities after five iterations (one model, 10 seed programs, no tests between rounds).
- **PUBLISHED (preprint), supporting claim-free briefs:** [arXiv 2603.18740](https://arxiv.org/abs/2603.18740): calling a change safe sharply lowered vulnerability detection, and redacting that framing restored it.
- **Not known:** whether a stronger reviewer beats a mid-tier one on ordinary code, the value of the plan step, and the total savings against working without readback. The error-path and wiring probe lists are not yet measured.
- **Not enforcement:** everything here is advice to a model. If a rule must hold, enforce it outside the model with required checks, required reviews and protected branches. See [docs/enforcement.md](docs/enforcement.md). [Claude Supercharger](https://github.com/smrafiz/claude-supercharger), an optional hooks layer by the same author, enforces parts of this loop.

## FAQ

<details>
<summary><b>What does it cost?</b></summary>

It adds review calls on T1 and T2 changes. Cost is the number of calls times the context each one carries, so short sessions and a handoff per chunk save the most. For measured per-review cost, see [WORKFLOW.md sections 7 and 8](WORKFLOW.md).

</details>

<details>
<summary><b>Does it work with other models or tools?</b></summary>

Yes. The files are plain markdown. Replace Sonnet and Opus with your tool's mid-tier and stronger models. Paste the rule where your tool keeps persistent instructions.

</details>

<details>
<summary><b>Why capped rounds?</b></summary>

Open-ended AI-only fix loops can add vulnerabilities, and the studies above found that stopping early works best. The loop ends at zero MUSTs, or the cap hands the open MUST to a person.

</details>

<details>
<summary><b>Why not run two or three reviewers?</b></summary>

Different prompts catch partly different bugs, so more reviewers would find more. They would also multiply cost and wrong findings. readback keeps one reviewer and targets its brief. A second reviewer is a deferred option, and [docs/deferred.md](docs/deferred.md) says what would bring it back.

</details>

<details>
<summary><b>Does it replace human review?</b></summary>

No. Merge happens on a person's word, and a MUST still open at the cap goes to a person.

</details>

<details>
<summary><b>How do I check it works on my code?</b></summary>

Replay your own past bugs. [docs/replay.md](docs/replay.md) and `scripts/replay-case.sh` build a blind copy of the change that introduced each bug. `scripts/replay-summary.sh` totals the results per bug class.

</details>

## Contributing

Issues and pull requests are welcome; see [CONTRIBUTING.md](CONTRIBUTING.md). Run `bash tests/test-install.sh` and `bash tests/test-replay.sh` before sending a change.

## License

MIT, copyright 2026 readback contributors. See [LICENSE](LICENSE).
