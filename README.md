# readback

A fresh-context review loop for AI-written code: a cheaper model builds, a fresh-context reviewer reads it back, deterministic gates run first, and review effort follows risk by file path.

In aviation, a readback is the instruction repeated back and confirmed before anyone acts. Here, the change is read back by a reviewer who did not write it.

*Build cheap. Read it back. Ship.*

Model names here are Claude's; substitute your tool's tiers. It is plain markdown: a rule file, five skills and three templates, plus a plugin manifest and an install script. No runtime, no dependencies.

Lines in bold that start with "Show:" expand when clicked. The FAQ questions expand too.

## Install

Pick one route. Using both loads the rule and the skills twice.

### Claude Code plugin (recommended)

```
/plugin marketplace add smrafiz/readback
/plugin install readback@readback-marketplace
```

- The plugin loads the rule at the start of every session (startup, clear, compact) and adds the five skills. Skill names carry the plugin name: `/readback:readback-plan`, `/readback:readback-review`, `/readback:readback-tier`, `/readback:readback-triage`, `/readback:readback-handoff`.
<details>
<summary><b>Show: plugin details (scope, teams, updates, private repository)</b></summary>

- Scope: a user-scope install loads the rule in every repository. To limit it to one project, install with `claude plugin install readback@readback-marketplace --scope project`.
- Teams: each teammate adds the marketplace and installs the plugin themselves, once per clone. A committed `.claude/settings.json` records the project-scope setting but does not load the plugin on its own. To share files that load without a per-person step, use install.sh and commit its output.
- Updates: auto-update is off by default for third-party marketplaces; turn it on under `/plugin`, Marketplaces. To update by hand, run `/plugin marketplace update readback-marketplace`, or `claude plugin update readback@readback-marketplace`.
- While the repository is private, Claude Code fetches it with your own git credentials: an SSH key in your agent, or `gh auth login && gh auth setup-git` for HTTPS. If you have no SSH key, set `CLAUDE_CODE_PLUGIN_PREFER_HTTPS=1`.

</details>

Then create `READBACK.md` at the repo root from [templates/PROJECT.md](templates/PROJECT.md) and fill in the tier map.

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
- Updating: run `git pull` in the clone, then run `install.sh --force` again. It saves any file you edited as `<file>.bak.<timestamp>` before replacing it. Or run `install.sh --uninstall` and then install again. Without `--force`, an installed file from an older version that you did not edit is reported as "differs, skipped".
- Windows: untested. `install.sh` is expected to work under Git Bash. The plugin's session-start hook uses `cat` and is untested without Git Bash.

</details>

### Other agents

<details>
<summary><b>Show: Codex, Cursor, Gemini CLI and others</b></summary>

Automatic install is Claude Code only. For Codex, Cursor, Gemini CLI and other agents that read `AGENTS.md`: run `install.sh --agents` to copy the skills to `.agents/skills` as well, then paste the text of `rules/readback.md` into your `AGENTS.md` or the tool's persistent instructions.

</details>

### Check that it loaded

Start a new session and ask the model to quote the first line of the readback rule: it should say `# Readback workflow`. Then ask it to list the skills whose names start with `readback`; you should see five. Or ask "what round caps does the readback rule set for T2?" The answer should match the table under [Tiers and caps](#tiers-and-caps).

## The problem

- The author reviews its own reasoning, so it shares its own blind spots. Anthropic's [best-practices page](https://code.claude.com/docs/en/best-practices) describes `/code-review` as reviewing the diff in a fresh subagent that never saw your conversation.
- AI-only "improve" loops can get worse. In [arXiv 2603.08520](https://arxiv.org/abs/2603.08520), 43.7% of GPT-4o refinement chains had more vulnerabilities than the starting code after ten rounds. An infrastructure-as-code repair study ([arXiv 2608.13404](https://arxiv.org/abs/2608.13404)) found iteration 3 the best stopping point. An earlier, smaller study ([arXiv 2506.11022](https://arxiv.org/abs/2506.11022): one model, 10 seed programs, no tests between rounds) reports a 37.6% increase in critical vulnerabilities after five iterations.
- Review time gets spent on what a linter or a test would catch.

## Why use it

- **A second look from a reviewer who did not write the code.** The reviewer gets a read-only brief with no author claims, so it checks the change instead of the author's story.
- **Review effort goes where the risk is.** Docs and tests pass on gates alone. Auth, payments, migrations and input parsing get a plan and a stronger reviewer.
- **Machines check first.** Tests, linters and CI run before any model reviews, so a review is not spent on what a linter would catch.
- **No endless fix-and-review spiral.** Rounds are capped. A blocker still open at the cap goes to a person instead of another model pass.
- **Every MUST and SHOULD comes with a reproduction and a severity; a finding without one is CONSIDER at most.** MUST blocks the merge. SHOULD is fixed now only if it is small and tested. CONSIDER never starts another round.
- **Small and portable.** The rule file is short. With a READBACK.md path map it is enough to start; until you write the map, the rule's tier list applies. Add the skills and templates when you want them. Plain markdown, any stack, any editor or agent; Supercharger is optional.
- **Limits are labeled.** Claims carry MEASURED, INFERRED, NOT KNOWN, PUBLISHED or By construction labels. One team's history is not a controlled study, and savings against working without it have not been measured. See [Evidence and limits](#evidence-and-limits).

## What it optimizes (tokens, cost, output)

Readback adds review calls, so it does not minimize total tokens per change. It spends tokens where a defect is expensive and saves them where it is not. Each row says how it works and how well that is known. "Reduces" is relative to reviewing every change the same way.

<details>
<summary><b>Show: the table of levers, what each reduces and how well that is known</b></summary>

| Lever (what it maximizes) | What it reduces | Evidence |
|---|---|---|
| Cheaper model builds | cost per token on build work | INFERRED. In one security-fix loop, before this workflow existed, build was 34% of spend and review 32%. One case of a stronger model used as builder cost more (no multiplier claimed) |
| Tiers by path (review depth on risky paths) | review calls on docs, tests and copy (T0 none, T1 one, max 2) | By construction; savings NOT KNOWN |
| Gates before review | review calls spent on failures a test or linter finds | INFERRED |
| Fresh-context reviewer with a read-only brief (defects found per review) | context carried into each review call, because it reads the diff and brief, not the conversation. Trade-off: it has to re-gather context from the repo, and a resumed reviewer is cheaper per call | INFERRED for cost; fresh context is recommended by Anthropic's best-practices page ([source](https://code.claude.com/docs/en/best-practices)) |
| Re-review of the fix diff only | context in repeat rounds | INFERRED. The reviewer has read tools, so its context is not bounded by the diff, and no second review was measured |
| Round caps | review rounds, and so worst-case spend per change; a blocker at the cap goes to a person | By construction for the round cap itself; calls inside a round are not capped (one review round was 38 calls) |
| Handoff and a new session per chunk | carried context | MEASURED: in one long main-thread session, cache-read tokens outweighed output tokens about 600 to 1. That is a token ratio, not spend. The spend evidence is one builder: cache read 50%, cache write 27%, output 23%. Effect of handoffs is INFERRED |
| Short findings format (severity, reproduction, "skip style") (signal per output token) | reviewer output | INFERRED. Output was only 23% of spend for one measured builder, so trimming output moves the total little |

</details>

The aim is defects caught before merge per unit of review spend. That ratio has not been measured. See [Evidence and limits](#evidence-and-limits).

## The loop

```mermaid
flowchart LR
  T["Tier by path (T0/T1/T2)"] --> P{"T2?"}
  P -- yes --> PL["Plan: literal test table"] --> B
  P -- no --> B["Build (mid-tier model)"]
  B --> G["Gates: tests, lint, CI"]
  G -- fail --> B
  G -- "pass, T0" --> M
  G -- pass --> R["Fresh-context review (read-only)"]
  R --> TR{"Triage"}
  TR -- "MUST, under cap" --> F["Fix + test"] --> G
  TR -- "MUST at cap" --> H["Human"]
  TR -- none --> M["Merge on a person's word"] --> HO["Handoff, new session"]
```

## Tiers and caps

| Tier | Paths | Review |
|---|---|---|
| T0 | docs, tests, copy | gates only. A diff that deletes, skips or weakens tests is T1 at least |
| T1 | features, tools, refactors | one fresh-context review |
| T2 | auth, payments, security checks, data migrations, input parsing, CI/deploy | plan first, gates, reviews |

A T1 diff that adds a regex, an input loop, a timeout, an exemption, or concurrency or shared state (a task, thread, spawn or async callback; shared mutable state; a state machine or re-entrant handler) becomes T2 (defaults; a filled-in `Escalation triggers` row in READBACK.md replaces them). A person may raise a tier, never lower it. Tiers come from the path map in your `READBACK.md`, not from the builder.

T2 reviews, security work, audits, plans and research use the stronger model; T1 gets one fresh-context review by the mid-tier model by default, or the stronger model if the team chooses (`T1 reviewer:` in READBACK.md).

Round caps: T0 none. T1: one review; if it finds a MUST, fix, then one re-review of the fix diff only (max 2). T2: R1 full diff, R2 fix diff only, R3 only if R2's MUST is in code the last fix wrote; hard cap 3. A MUST open at the cap goes to a person, who picks one: waive the cap for one more round on the fix diff only (a narrow fix with a test that fails without it), split or re-plan the chunk, or accept the risk in writing. Record each waiver in the issues list. No fix merges unreviewed unless a person waived its review in writing.

## Quickstart

1. Install by one of the routes in [Install](#install).
2. Fill in `READBACK.md` at the repo root (from `templates/PROJECT.md`, or a section of CLAUDE.md/AGENTS.md): the tier map and commands. `install.sh` creates the file if it is missing.
3. Check that the rule loaded, as described under Install.

First run: on your next diff, ask for `readback-tier`. Then run the gates, ask for `readback-review` on the diff, and finish with `readback-triage`. For a T2 change, start with `readback-plan`.

## What is in the box

<details>
<summary><b>Show: Files in the repository</b></summary>

- `rules/readback.md`: the always-loaded rule.
- `skills/readback-tier`: classify a diff T0, T1 or T2 by path and escalation triggers.
- `skills/readback-plan`: write the literal test table before building a T2 change.
- `skills/readback-review`: build the read-only reviewer brief and run one fresh-context round.
- `skills/readback-triage`: run each MUST reproduction, sort findings into MUST, SHOULD, CONSIDER and Pre-existing; apply the caps; write the issues list.
- `skills/readback-handoff`: write the note that starts the next session clean.
- `templates/PROJECT.md`: the per-project table, kept as `READBACK.md`. `skills/readback-tier/PROJECT.md` is a copy that ships with the skill, so the plugin works from its cache alone.
- `.claude-plugin/plugin.json`, `.claude-plugin/marketplace.json`: the Claude Code plugin and its marketplace.
- `hooks/hooks.json`: the plugin's session-start hook that loads the rule.
- `install.sh`, `tests/test-install.sh`: the copy installer and its tests.
- `templates/reviewer-brief.md`: the read-only reviewer brief.
- `templates/issues-list.md`: the issues list that ends every report.
- [WORKFLOW.md](WORKFLOW.md): the full workflow, cost shape and evidence.

</details>

## Who it is for

For: teams that use two model tiers on repos with tests and CI, and want review effort to follow risk.

Not for: repos with no tests or CI (the gates have nothing to run), single-model setups that want speed over review, or work that needs regulated sign-off. It does not replace that.

## Without Supercharger

Everything here is advice to a model. Nothing forces compliance. If a rule must hold, put the gate in CI and branch protection: required checks, required reviews, no direct pushes to protected branches. [docs/enforcement.md](docs/enforcement.md) gives a ruleset, CODEOWNERS, a read-only reviewer agent and local deny rules, and says what each can and cannot stop.

## With Claude Supercharger

[Claude Supercharger](https://github.com/smrafiz/claude-supercharger) is an MIT-licensed safety and workflow layer for Claude Code. Most of it is Claude Code hooks: scripts that run outside the model before or after each tool call, prompt and turn, and can deny, ask or add a note. It is not an orchestrator or a sandbox. Readback works without it. Both projects are by the same author. These hooks are registered in Supercharger's Full install mode (the default); Safe mode does not install them.

<details>
<summary><b>Show: the table of what Supercharger does for this loop</b></summary>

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
| Fresh-context stronger reviewer | A reviewer agent definition (stronger model, read-only tools); advice by prompt. A reviewer restricted to Read, Glob and Grep is enforced by Claude Code; Bash access is trust-based |
| Read-only review | `/sc-readonly` blocks edits and mutating commands while on; Bash coverage is best-effort |
| Handoff | `/sc-handoff` brief; advisory |
| Tier by path, round caps, triage, plan step | Not enforced |
| "Agents never push" | Not enforced. A plain `git push` is not blocked by default; pushes are logged after they run. A push to a foreign host still gets an ask |

</details>

For hook counts and coverage, see its README and [docs/HOOKS.md](https://github.com/smrafiz/claude-supercharger/blob/master/docs/HOOKS.md). Releases: [github.com/smrafiz/claude-supercharger/releases](https://github.com/smrafiz/claude-supercharger/releases).

## Evidence and limits

- MEASURED: figures in WORKFLOW.md come from three repositories of one team. They show correlation, not cause.
- INFERRED: that a fresh-context reviewer helps, and that capped rounds beat open-ended ones, rests on the published work above plus this team's reasoning.
- NOT KNOWN: whether a stronger reviewer beats a mid-tier one on ordinary (non-security) code.
- NOT KNOWN: the value of the plan step.

Details and numbers: [WORKFLOW.md, section 8](WORKFLOW.md#8-what-the-evidence-does-and-does-not-say). Related: [arXiv 2603.18740](https://arxiv.org/abs/2603.18740) studies how framing a change as safe affects LLM vulnerability detection.

## FAQ

<details>
<summary><b>Does it work with other models or tools?</b></summary>

The files are plain markdown. Replace Sonnet and Opus with your tool's mid-tier and stronger models; paste the rule where your tool keeps persistent instructions.

</details>

<details>
<summary><b>What does it cost?</b></summary>

Extra review calls on T1 and T2 changes. INFERRED: cost follows calls times carried context, not output. MEASURED: in one long main-thread session, cache-read tokens outweighed output tokens about 600 to 1 (a token ratio, not a spend share); for one builder, spend was cache read 50%, cache write 27%, output 23%. Short sessions and a handoff per chunk are the levers (WORKFLOW.md section 7). Yours will differ.

</details>

<details>
<summary><b>Why capped rounds?</b></summary>

Open-ended AI-only fix loops can add vulnerabilities, and the studies above put the best stopping point around round 3. The cap ends the loop at zero MUSTs or hands the open one to a human.

</details>

<details>
<summary><b>Can T1 use the stronger reviewer?</b></summary>

Yes. Set `T1 reviewer:` in `READBACK.md`. Mid-tier is the default; this team has not measured whether stronger is worth it on ordinary code.

</details>

<details>
<summary><b>Does it replace human review?</b></summary>

No. Merge happens on a person's word. A MUST open at the cap goes to a person, who allows one more narrow round, splits or re-plans the chunk, or accepts the risk in writing; each waiver is recorded in the issues list.

</details>

<details>
<summary><b>What is a tier?</b></summary>

A risk class set by file path: T0 docs and tests, T1 features, T2 security-sensitive code. The tier decides the review depth and the round cap.

</details>

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). Repository: [github.com/smrafiz/readback](https://github.com/smrafiz/readback).

## License

MIT. See [LICENSE](LICENSE).
