# readback

A review loop for AI-written code. A cheaper model builds. Tests, linters and CI run first. Then a fresh reviewer that never saw the builder's reasoning reads the change back. Review depth follows risk, and rounds are capped.

In aviation, a readback is the instruction repeated back and confirmed before anyone acts. Here, the change is read back by a reviewer who did not write it.

*Build cheap. Read it back. Ship.*

It is plain markdown: a rule file, five skills and templates, plus a Claude Code plugin manifest and an install script. No runtime, no dependencies. Model names here are Claude's; substitute your tool's tiers.

## What it found

A replay pilot on 6 projects by one developer: 30 past bugs of any kind, 5 per project. Each was rebuilt as the original change and reviewed blind by a fresh Opus reviewer, twice: once with a plain brief, once with readback's async probe list. A separate scorer compared each review with the real fix.

| Brief | Found (MUST or SHOULD) | Weak (CONSIDER only) | Missed | Async/shared-state bugs found (of 9) | Other bugs found (of 21) |
|---|---|---|---|---|---|
| Plain | 16 (1 partial) | 3 | 11 | 2, plus 1 partial | 13 |
| With the async probe list | 16 | 2 | 12 | 5 | 11 |

- Either brief found 19 of the 30. Wrong findings: 0.10 per case (plain), 0.13 (probe list).
- The probe list helps on async code and costs catches elsewhere, so readback adds it only when a concurrency or shared-state trigger fires.
- Error handling was the weakest class: each brief missed 3 of 4, and 2 were missed by both.

**Limits:**
- 30 cases, one developer's projects. Not a precise rate.
- No reproduction was run, so every catch is unreproduced; one scorer per case judged the match.
- The old gates were not re-run, so no catch is credited to a gate.
- 5 cases come from the project the earlier 8-case replay used; overlap with those 8 is not known.

An earlier replay of 8 async bugs on one project found 7 with the probe list against 2 without, but that list was written after seeing the bugs, so it overstated the gain.

Method: [docs/replay.md](docs/replay.md). Labelled figures: [WORKFLOW.md, section 8](WORKFLOW.md#8-what-the-evidence-does-and-does-not-say).

## Install

Pick one route. Using both loads the rule and the skills twice.

### Claude Code plugin (recommended)

```
/plugin marketplace add smrafiz/readback
/plugin install readback@readback-marketplace
```

The plugin loads the rule at the start of every session (startup, clear, compact) and adds five skills: `/readback:readback-tier`, `/readback:readback-plan`, `/readback:readback-review`, `/readback:readback-triage` and `/readback:readback-handoff`.

<details>
<summary><b>Show: plugin details (scope, teams, updates, private repository)</b></summary>

- Scope: a user-scope install loads the rule in every repository. To limit it to one project, install with `claude plugin install readback@readback-marketplace --scope project`.
- Teams: each teammate adds the marketplace and installs the plugin themselves, once per clone. A committed `.claude/settings.json` records the project-scope setting but does not load the plugin on its own. To share files that load without a per-person step, use install.sh and commit its output.
- Updates: auto-update is off by default for third-party marketplaces; turn it on under `/plugin`, Marketplaces. To update by hand, run `/plugin marketplace update readback-marketplace`, or `claude plugin update readback@readback-marketplace`.
- While the repository is private, Claude Code fetches it with your own git credentials: an SSH key in your agent, or `gh auth login && gh auth setup-git` for HTTPS. If you have no SSH key, set `CLAUDE_CODE_PLUGIN_PREFER_HTTPS=1`.

</details>

### Copy into a project with install.sh

```
git clone https://github.com/smrafiz/readback
cd your-project
../readback/install.sh
```

<details>
<summary><b>Show: install.sh options, updating, Windows</b></summary>

- Default: installs into the current project: `.claude/rules/readback.md`, `.claude/skills/readback-*/`, and a `READBACK.md` from the template if you have none. Commit these files to share them.
- `--project DIR` targets another project. `--user` installs into `${CLAUDE_CONFIG_DIR:-$HOME/.claude}` for every project.
- `--dry-run` prints what would happen and changes nothing. `--force` replaces a file that differs, after saving it as `<file>.bak.<timestamp>`. Without `--force`, a file you edited is skipped and reported.
- `--uninstall` removes the files it installed, using the list in `.claude/.readback-installed`. A file you edited since is kept. `READBACK.md` is never removed.
- It never edits `CLAUDE.md` or `AGENTS.md`, uses no network, and refuses to install into the readback clone itself. It runs on bash 3.2 and newer. There is no `curl | bash` route.
- Skills installed this way are named `/readback-plan` and so on, without the plugin prefix.
- Updating: run `git pull` in the clone, then run `install.sh --force` again. It saves any file you edited as `<file>.bak.<timestamp>` before replacing it. Or run `install.sh --uninstall` and then install again.
- Windows: untested. `install.sh` is expected to work under Git Bash. The plugin's session-start hook uses `cat` and is untested without Git Bash.

</details>

<details>
<summary><b>Show: Codex, Cursor, Gemini CLI and other agents</b></summary>

Automatic install is Claude Code only. For agents that read `AGENTS.md`, run `install.sh --agents` to copy the skills to `.agents/skills` as well. Then paste the text of `rules/readback.md` into your `AGENTS.md` or the tool's persistent instructions.

</details>

## Quickstart

1. Install by one of the routes above.
2. Fill in `READBACK.md` at the repo root: the tier map, your test and lint commands, and a short list of the mistakes your codebase makes most. `install.sh` creates the file from [templates/PROJECT.md](templates/PROJECT.md).
3. Start a new session and ask the model to quote the first line of the readback rule. It should say `# Readback workflow`.

On your next change: run `readback-tier`, then the gates, then `readback-review`, and finish with `readback-triage`. For a T2 change, start with `readback-plan`.

## The loop

```mermaid
flowchart LR
  T["Tier by path and triggers"] --> P{"T2?"}
  P -- yes --> PL["Plan: literal test table"] --> B
  P -- no --> B["Build (mid-tier model)"]
  B --> G["Gates: tests, lint, CI"]
  G -- fail --> B
  G -- "pass, T0" --> M
  G -- pass --> R["Fresh-context review (read-only)"]
  R --> TR{"Triage"}
  TR -- "MUST, under cap" --> F["Fix + test"] --> G
  TR -- "MUST at cap" --> H["Person decides"]
  TR -- none --> M["Merge on a person's word"] --> HO["Handoff, new session"]
```

## Tiers and caps

| Tier | Paths | Review |
|---|---|---|
| T0 | docs, tests, copy | gates only |
| T1 | features, tools, refactors | one fresh-context review, mid-tier model by default |
| T2 | auth, payments, security checks, data migrations, input parsing, CI/deploy | plan first, gates, reviews by the stronger model |

**Tiers:**
- Tiers come from the path map in your `READBACK.md`, not from the builder. A person may raise a tier, never lower it.
- These changes raise T1 to T2: a new regex, input loop, timeout or exemption, or new concurrency or shared state. `readback-tier` greps the diff for them.
- A diff that deletes, skips or weakens tests is T1 at least.

**Rounds:**
- T1 gets at most 2 rounds, T2 at most 3. After the first round, only the fix diff is reviewed.
- At the cap, a person decides: one more narrow round, split or re-plan the chunk, or accept the risk in writing.

**Findings:**
- MUST, SHOULD and CONSIDER, plus Pre-existing for bugs the change did not introduce.
- MUST and SHOULD need a reproduction, and the orchestrator runs each MUST one before acting on it.
- When the concurrency or state triggers fire, the brief adds the async probe list measured above. Error-path and wiring probe lists are added the same way when their selectors fire; those two are not yet measured.

## What is in the box

<details>
<summary><b>Show: files in the repository</b></summary>

- `rules/readback.md`: the always-loaded rule.
- `skills/readback-tier`: classify a diff T0, T1 or T2 by path and escalation triggers, with copy-paste grep commands.
- `skills/readback-plan`: write the literal test table before building a T2 change.
- `skills/readback-review`: build the read-only reviewer brief, including the probe lists, and run one fresh-context round.
- `skills/readback-triage`: run each MUST reproduction, sort findings, apply the caps, write the issues list.
- `skills/readback-handoff`: write the note that starts the next session clean.
- `templates/PROJECT.md`: the per-project table, kept as `READBACK.md`. `skills/readback-tier/PROJECT.md` is a copy that ships with the skill, so the plugin works from its cache alone.
- `templates/reviewer-brief.md`, `templates/issues-list.md`: the brief and the issues list.
- `docs/enforcement.md`: GitHub rulesets, CODEOWNERS, a read-only reviewer agent and local deny rules, with what each can and cannot stop.
- `docs/replay.md`, `scripts/replay-case.sh`, `scripts/replay-summary.sh`, `templates/replay-log.tsv`: measure readback on your own history.
- `docs/deferred.md`: ideas considered and not built yet, with the evidence that would bring each back.
- `.claude-plugin/`, `hooks/hooks.json`: the Claude Code plugin and its session-start hook.
- `install.sh`, `tests/`: the copy installer and the tests CI runs.
- [WORKFLOW.md](WORKFLOW.md): the full workflow, cost shape and evidence.

</details>

## Who it is for

For: teams that use two model tiers on repos with tests and CI, and want review effort to follow risk.

Not for: repos with no tests or CI (the gates have nothing to run), single-model setups that want speed over review, or work that needs regulated sign-off. It does not replace that.

## Enforcement

Everything here is advice to a model; nothing forces compliance. If a rule must hold, enforce it outside the model: required checks, required reviews, and no direct pushes to protected branches. [docs/enforcement.md](docs/enforcement.md) gives a ruleset, CODEOWNERS, a read-only reviewer agent and local deny rules. It also covers what [Claude Supercharger](https://github.com/smrafiz/claude-supercharger), an optional hooks layer by the same author, enforces for this loop.

## Evidence and limits

- **MEASURED:** the replay above (one project, 8 cases), plus figures from three repositories of one team in WORKFLOW.md. They show correlation, not cause.
- **PUBLISHED (preprints):** three studies support the round caps.
  - In [arXiv 2603.08520](https://arxiv.org/abs/2603.08520), 43.7% of GPT-4o refinement chains had more vulnerabilities than the starting code after ten rounds.
  - An infrastructure-as-code repair study ([arXiv 2608.13404](https://arxiv.org/abs/2608.13404)) found iteration 3 the best stopping point.
  - An earlier, smaller study ([arXiv 2506.11022](https://arxiv.org/abs/2506.11022): one model, 10 seed programs, no tests between rounds) reports a 37.6% increase in critical vulnerabilities after five iterations.
- **PUBLISHED (preprint):** stripping builder claims from the brief is supported by [arXiv 2603.18740](https://arxiv.org/abs/2603.18740). There, framing a change as safe sharply lowered vulnerability detection, and redacting the framing restored it.
- **NOT KNOWN:** whether a stronger reviewer beats a mid-tier one on ordinary code; the value of the plan step; total savings against working without readback.

Details, numbers and the cost table: [WORKFLOW.md](WORKFLOW.md), sections 7 and 8.

## FAQ

<details>
<summary><b>Does it work with other models or tools?</b></summary>

The files are plain markdown. Replace Sonnet and Opus with your tool's mid-tier and stronger models, and paste the rule where your tool keeps persistent instructions.

</details>

<details>
<summary><b>What does it cost?</b></summary>

Extra review calls on T1 and T2 changes. In the replay, one blind Opus review of a diff of 150 to 1,400 changed lines used about 104k–134k tokens. Cost follows calls times carried context, so short sessions and a handoff per chunk matter most (WORKFLOW.md section 7). Yours will differ.

</details>

<details>
<summary><b>Why capped rounds?</b></summary>

Open-ended AI-only fix loops can add vulnerabilities, and the studies above put the best stopping point around round 3. The cap ends the loop at zero MUSTs or hands the open one to a person.

</details>

<details>
<summary><b>Why not just add a second reviewer?</b></summary>

In the replay, the plain reviewer often read the faulty code and judged it correct. A second reviewer of the same kind would likely do the same; a targeted brief did better. See [docs/deferred.md](docs/deferred.md).

</details>

<details>
<summary><b>Does it replace human review?</b></summary>

No. Merge happens on a person's word, and a MUST open at the cap goes to a person.

</details>

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). Repository: [github.com/smrafiz/readback](https://github.com/smrafiz/readback).

## License

MIT. See [LICENSE](LICENSE).
