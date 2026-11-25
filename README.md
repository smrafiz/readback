# readback

Build cheap. Read it back. Ship.

A stack-agnostic workflow for AI-assisted coding: a cheaper model builds, a fresh-context reviewer (ideally stronger for T2) reads it back, deterministic gates run before any AI review, and review effort follows risk by file path.
In aviation, a readback is the instruction repeated back and confirmed before anyone acts. Here, the change is read back by a reviewer who did not write it.
It is plain markdown: a rule file, five skills and three templates. No runtime, no dependencies.

## The loop

| Step | What happens |
|---|---|
| Tier | Classify the diff by path map (T0 docs/tests, T1 features, T2 security-sensitive). A diff that deletes, skips or weakens tests is T1 at least |
| Plan | T2 only: literal test table before building |
| Build | Cheaper model, against the table |
| Gates | Tests, linter, CI. Before any AI review |
| Review | Fresh-context, read-only, correctness gaps only |
| Triage | MUST blocks, SHOULD if tiny, CONSIDER never loops |
| Issues | Every report ends with an issues list |

T2 reviews, security work, audits, plans and research use the stronger model; T1 gets one fresh-context review by the mid-tier model by default, or the stronger model if the team chooses (`T1 reviewer:` in READBACK.md).

Round caps: T0 none. T1: one review; if it finds a MUST, fix, then one re-review of the fix diff only (max 2). T2: R1 full diff, R2 fix diff only, R3 only if R2's MUST is in code the last fix wrote; hard cap 3. A MUST open at the cap goes to a human.

Details: [WORKFLOW.md](WORKFLOW.md).

## Install

1. Copy `rules/readback.md` into your always-loaded rules. Project scope: `.claude/rules/`. User scope: `~/.claude/rules/`. Other tools: paste the text wherever persistent instructions go.
2. Copy each `skills/<name>/` folder into `.claude/skills/` (project scope) or `~/.claude/skills/` (user scope).
3. Copy `templates/PROJECT.md` to `READBACK.md` at the repo root (or a section of CLAUDE.md/AGENTS.md) and fill in the tier map and commands.

## With Claude Supercharger (optional)

Readback works without it. If you use Claude Supercharger, its hooks enforce parts of the loop that a rule can only request:
- block a force-push to a protected branch, and ask before a force-push to any other branch
- block `--no-verify`
- police pushes to foreign hosts
- a claim-gate blocks a "tests pass" claim that contradicts the last recorded test run

A plain `git push` is not blocked by default. An optional human-approval gate exists but is off by default.

## Limits

- The evidence is from three repositories of one team. It is correlation, not proof. See section 8 of WORKFLOW.md.
- Not known: whether a stronger reviewer beats a mid-tier one on ordinary (non-security) code.
- Not known: the value of the plan step.
- The rule is advice to a model. Without hooks or CI, nothing forces it to comply.

## License

MIT. See [LICENSE](LICENSE). Contributions: [CONTRIBUTING.md](CONTRIBUTING.md).
