# readback

AI writes code fast. It is not good at checking its own work. readback makes a second AI check each change, one that never saw the first one's reasoning, after your tests have passed.

[Install](#install) · [Quickstart](#quickstart) · [How it works](#how-it-works) · [Why not just ask for a review?](#why-not-just-ask-the-agent-to-review) · [Evidence](#evidence-and-limits) · [FAQ](#faq)

## Benefits

- **Most tokens go to the cheaper model.** A mid-tier model (Sonnet) does the building. The stronger model (Opus) handles plans, reviews of risky changes and security work. So you spend fewer Opus tokens than if Opus built everything. Review calls add some cost back. The total saving is not measured yet (see [Evidence and limits](#evidence-and-limits)).
- Your tests, linter and CI run first. Nothing is reviewed until they pass.
- A fresh reviewer reads only the change. It has to show how to reproduce each bug it reports.
- Risky changes (login, payments, security checks) get more care than a docs fix.
- The review loop has a limit: two or three rounds, then a person decides.

readback is plain markdown files and a few small scripts. It installs as a Claude Code plugin. For other agents you paste the rule into your own instructions. Model names here are Claude's. Use the matching tiers in your own tool.

The name comes from aviation. A readback is an instruction repeated back and confirmed before anyone acts. Here, a reviewer who did not write the change reads it back.

## What it found

We replayed readback blind on real bugs from several projects and compared it with a bare "review the latest commit for bugs" prompt:

- readback's brief does not find more bugs than a bare prompt. It finds about as many, with far fewer wrong findings, so its reports stay worth reading.
- The async probe list finds more async bugs and fewer of the rest. readback adds it only when a concurrency or shared-state trigger fires.
- Different prompts catch partly different bugs. Some bugs are missed by all of them.

For current figures, sample size and limits, see [WORKFLOW.md section 8](WORKFLOW.md#8-what-the-evidence-does-and-does-not-say). To replay your own history, see [docs/replay.md](docs/replay.md).

## Install

In Claude Code:

```
/plugin marketplace add smrafiz/readback
/plugin install readback@readback-marketplace
```

This loads the rule at every session start. It adds nine skills and four small hooks. The skills are `/readback:readback` (the front door: it sets a risk level for the change, then calls the others), `/readback:readback-tier`, `/readback:readback-plan`, `/readback:readback-review`, `/readback:readback-triage`, `/readback:readback-handoff`, `/readback:readback-init`, and the off and on switch (`/readback:readback-off`, `/readback:readback-on`).

Plugin or `install.sh`? [docs/install.md](docs/install.md) has a side-by-side comparison, and covers other ways to install: copy the files into a project with `install.sh`, install for one project only, share it with a team, or use Codex, Cursor or Gemini CLI. Pick one route. Using the plugin and `install.sh` together loads the rule and skills twice.

## Quickstart

1. **Install** the plugin (see above), then restart Claude Code once so the commands and hooks load.
2. **Open your project and type `/readback:readback`.** (With `install.sh` the command is `/readback`.) The first time, readback reads your repo, such as `package.json`, CI files and folder names, and drafts a short setup file called `READBACK.md`. It shows you the draft. Say yes to save it. It never runs your commands.
3. **Put `READBACK.md` on your default branch.** Commit it as its own commit and push it. If the branch is protected, merge it through its own pull request. If you are working on a branch, rebase or merge the default branch into it. readback reads your risk rules from the default branch on origin, so a change cannot lower its own tier. With no remote, pass your main branch as the target: `bash scripts/readback-tier.sh main`.
4. **Work as usual.** With `READBACK.md` in place, the hooks run on their own and the agent follows the readback rule. To run the full check on a change for certain (risk level, tests, fresh review), type `/readback:readback`.

`READBACK.md` tells readback which folders are risky and which commands run your tests and linter. Only you know those, so readback drafts them and you confirm. Prefer to write it yourself? Copy [templates/PROJECT.md](templates/PROJECT.md) to the repo root.

To check the rule loaded, start a new session and ask:

```
> Quote the first line of the readback rule.
# Readback workflow
```

Here is what you see on a risky change, starting with the risk level:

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

1. **Tier by path.** A tier is how risky a change is. Your `READBACK.md` maps paths to tiers. A new regex, input loop, timeout, exemption, concurrency or shared state raises T1 to T2. A person may raise a tier, never lower it.
2. **Gates before review, and honest tests.** Tests, linters, CI, a secret scan and a check that new packages exist run first. A review never replaces a failing test. The builder never deletes, skips or loosens a test to go green. It stops and asks. Every "done" cites a command and exit code. If the same gate fails twice, the session ends with a handoff instead of more patching.
3. **A fresh, read-only reviewer.** It gets the diff and a brief with no builder claims, so no "this is safe" and no PR description. Every MUST or SHOULD needs a reproduction.
4. **Probe lists only where they fit.** When the diff adds async code, error handling, new wiring or test changes, the brief adds a short list of questions for that area. Every brief also carries the person's request, so unrequested changes stand out, and it lists the callers of any renamed or changed name that sit outside the diff. Used on every change, the async list found fewer of the other bugs.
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

## Hooks

Four small bash hooks add checks while the agent works. They act only when `READBACK.md` is at the repo root.

- **test-guard** (before Edit/Write/MultiEdit): asks for confirmation when an edit to a test file removes assertions, adds skip markers or loosens assertions.
- **claim-check** (on stop): blocks a "done/fixed/passes" reply that has no command run after the last edit, or that cites no exit code.
- **gate-count** (after Bash): when the same gate command fails twice, tells the agent to stop patching and write a handoff.
- **session-start** (at startup, clear, compact): the plugin copy prints the rule, or a one-line notice instead when readback is switched off. Both copies report a bad `Hooks off` row and which Supercharger guards make the others stand down.

`READBACK_HOOKS=0` turns them all off. Each hook steps aside when [Claude Supercharger](https://github.com/smrafiz/claude-supercharger) already runs the matching guard, so you get one warning, not two. Everything else about the hooks is in [docs/hooks.md](docs/hooks.md): how `install.sh` adds them, how to turn one off, and how they work next to Supercharger.

To switch readback off for a while, type `/readback:readback-off` (`/readback-off` after `install.sh`) and `/readback:readback-on` to bring it back. See the [off switch](docs/hooks.md#the-off-switch).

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
