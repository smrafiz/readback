# readback

AI writes code fast. It is not good at checking its own work. readback makes a second AI check each change, one that never saw the first one's reasoning, after your tests have passed.

![License](https://img.shields.io/badge/license-MIT-green) ![Platform](https://img.shields.io/badge/platform-macOS%20%7C%20Linux-lightgrey) [![CI](https://github.com/smrafiz/readback/actions/workflows/test.yml/badge.svg)](https://github.com/smrafiz/readback/actions/workflows/test.yml) [![Tests](https://img.shields.io/endpoint?url=https://gist.githubusercontent.com/smrafiz/53540d156b6779a7c39854b6f971a7ad/raw/readback-tests.json)](https://github.com/smrafiz/readback/actions/workflows/test.yml)

[Install](#quickstart) · [Quickstart](#quickstart) · [How it works](#how-it-works) · [Why not just ask for a review?](docs/how-it-works.md#why-not-just-ask-the-agent-to-review) · [Evidence](#what-it-found-and-its-limits) · [FAQ](#faq)

![readback in one real Claude Code session: a T2 change gets a plan, is built after "go", passes the tests and an Opus review; Claude Supercharger stops a Bash overwrite of a source file, and readback asks before an assert is removed](assets/demo/readback.gif)

<sub>One real Sonnet session, model waits sped up. The status line and the "Supercharger:" guard are [Claude Supercharger](https://github.com/smrafiz/claude-supercharger). How it was recorded: [assets/demo/NOTES.md](assets/demo/NOTES.md).</sub>

## Benefits

- **Most tokens go to the cheaper model.** A mid-tier model (Sonnet) does the building. The stronger model (Opus) handles plans, reviews of risky changes and security work. So you spend fewer Opus tokens than if Opus built everything. Review calls add some cost back. The total saving is not measured yet (see [Evidence and limits](#what-it-found-and-its-limits)).
- Your tests, linter and CI run first. Nothing is reviewed until they pass.
- A fresh reviewer reads only the change. It has to show how to reproduce each bug it reports.
- Risky changes (login, payments, security checks) get more care than a docs fix.
- The review loop has a limit: two or three rounds, then a person decides. Open-ended AI fix loops can make code worse ([evidence](WORKFLOW.md#8-what-the-evidence-does-and-does-not-say)).

readback is plain markdown files and a few small scripts. It installs as a Claude Code plugin. For other agents you paste the rule into your own instructions. Model names here are Claude's. Use the matching tiers in your own tool.

The name comes from aviation. A readback is an instruction repeated back and confirmed before anyone acts. Here, a reviewer who did not write the change reads it back.

## What a run looks like

readback first sets the change's risk level (here T2, the highest, because it adds a loop over input). The review then comes back like this. It is an excerpt from a replay, and the bug is real:

```
MUST: the shared tokens() now drops a real package name after -r in pnpm,
so the credibility check fails open.
Location: hooks/package-credibility.py:42, :52-53
Reproduction: tokens(" -r evilpkg") -> []   expected ['evilpkg'] (HEAD^ returns it)
MUST 1, SHOULD 0, CONSIDER 1, Pre-existing 0
```

MUST means the finding blocks merge. Every finding comes with a reproduction, and readback re-runs it before anyone acts on it.

## How it works

```mermaid
flowchart LR
  A["Your tests run"] --> B["Risk level set"] --> C["Fresh reviewer"] --> D["Limited rounds"] --> E["A person merges"]
```

- **Your tests run first.** readback calls these "gates": your tests, linter and CI.
- **Risk level (tier)** comes from file paths in your `READBACK.md`, not from the AI's opinion.
- **The reviewer is fresh.** It reads only the change, with no claims from the builder.
- **Rounds are limited.** Two or three, then a person decides.

| Change | What happens |
|---|---|
| Docs, tests, copy | Tests only |
| Features, tools, refactors | Tests, then one fresh review |
| Security, payments, migrations, parsing, CI | A plan first, then tests, then a stronger reviewer |

Full flow, findings and cost: [docs/how-it-works.md](docs/how-it-works.md).

## Works with Claude Supercharger

[Claude Supercharger](https://github.com/smrafiz/claude-supercharger) adds safety guards, a status line and token savings to Claude Code. readback adds the review loop. They are built to run together:

- Supercharger blocks or asks before risky actions, like the Bash overwrite in the demo above. readback decides what gets planned, tested and reviewed.
- Where both have a guard for the same thing, readback's hook stands down, so you get one nudge, not two.
- `/sc off` and Supercharger's own install and uninstall leave readback's hooks alone.

Details: [docs/hooks.md](docs/hooks.md#using-both-with-supercharger).

## Quickstart

In Claude Code:

```
/plugin marketplace add smrafiz/readback
/plugin install readback@readback-marketplace
```

1. **Restart Claude Code once** so the commands and hooks load.
2. **Open your project and type `/readback:readback`.** readback reads your repo (`package.json`, CI files, folder names) and drafts a short setup file called `READBACK.md`. It shows you the draft. Say yes to save it. It never runs your commands.
3. **Commit `READBACK.md` to your default branch** as its own commit, and push. If the branch is protected, use its own pull request. readback reads the risk rules from the default branch on origin, so a change cannot lower its own risk level. With no remote, pass your main branch: `bash scripts/readback-tier.sh main`.
4. **Work as usual.** With `READBACK.md` in place, the hooks run on their own and the agent follows the rule. To run the full check on a change, type `/readback:readback`. To switch readback off for a while, type `/readback:readback-off` (`/readback-off` after `install.sh`), and `/readback:readback-on` to bring it back ([off switch](docs/hooks.md#the-off-switch)).

Other routes (`install.sh`, one project only, a team, Codex, Cursor, Gemini CLI): [docs/install.md](docs/install.md). Pick one route. The plugin and `install.sh` together load everything twice.

## What it found, and its limits

We replayed readback blind on real bugs from several projects. It finds about as many bugs as a bare "review the latest commit" prompt, with far fewer wrong findings, so its reports stay worth reading. Some bugs are missed by every prompt. Numbers, sample sizes and limits: [WORKFLOW.md section 8](WORKFLOW.md#8-what-the-evidence-does-and-does-not-say).

readback's rules are advice to a model; nothing forces the model to follow them. If a rule must hold, enforce it outside the model with required checks and protected branches: [docs/enforcement.md](docs/enforcement.md).

## Who it is for

- For: developers and small teams shipping AI-written code to repos with tests and CI, especially when no human reviews every change.
- Not for: repos with no tests or CI (the gates have nothing to run), setups that want speed over review, or work that needs regulated sign-off. readback does not replace that sign-off.

## FAQ

<details>
<summary><b>Does it replace human review?</b></summary>

No. Merge happens on a person's word, and a MUST still open at the cap goes to a person.

</details>

<details>
<summary><b>Does it work with other models or tools?</b></summary>

Yes. The files are plain markdown. Replace Sonnet and Opus with your tool's mid-tier and stronger models. Paste the rule where your tool keeps persistent instructions.

</details>

<details>
<summary><b>How do I check it works on my code?</b></summary>

Replay your own past bugs. [docs/replay.md](docs/replay.md) builds a blind copy of the change that introduced each bug.

</details>

More questions: [docs/faq.md](docs/faq.md).

## Learn more

| Page | What is in it |
|---|---|
| [How it works](docs/how-it-works.md) | Full flow, findings, why not just ask for a review, cost |
| [Hooks](docs/hooks.md) | The five hooks, turning them off, [Claude Supercharger](https://github.com/smrafiz/claude-supercharger) |
| [Install](docs/install.md) | Plugin or `install.sh`, other agents |
| [Reference](docs/reference.md) | File map and the nine skills |
| [Replay](docs/replay.md) | Measure readback on your own bugs |
| [Enforcement](docs/enforcement.md) | Rulesets, CODEOWNERS, deny rules, hardening (tier H), known leaks |
| [FAQ](docs/faq.md) | All questions |
| [WORKFLOW.md](WORKFLOW.md) | The full workflow and evidence |

## Contributing

Issues and pull requests are welcome; see [CONTRIBUTING.md](CONTRIBUTING.md). Run `bash tests/test-install.sh` and `bash tests/test-replay.sh` before sending a change.

## License

MIT, copyright 2026 readback contributors. See [LICENSE](LICENSE).
