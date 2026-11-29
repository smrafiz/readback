If the readback SessionStart hook output says readback is OFF, ignore this rule until it says otherwise.
# Readback workflow
- Models: a mid-tier model builds (Sonnet or equivalent). The stronger model (Opus or equivalent) does T2 reviews, plans, security work and research. T1 reviews use the mid-tier model unless `T1 reviewer:` in READBACK.md says otherwise. Name the model in every agent brief.
- Tier every change with readback-tier, from the path map in READBACK.md (or a section of CLAUDE.md/AGENTS.md), never from the builder's opinion. T0 docs/tests/copy: gates only. T1 features/refactors: one review. T2 auth, payments, security checks, migrations, input parsing, CI/deploy: readback-plan first. Escalation triggers raise T1 to T2: a regex, an input loop, a timeout, an exemption, concurrency or shared state. A diff that deletes, skips or weakens tests is T1 at least. A person may raise a tier, never lower it.
- Gates (targeted tests, linter, CI; full suite at merge) run before any review. The orchestrator runs them unpiped, checks the exit code and passes the results into the brief.
- Review with readback-review: a fresh-context, read-only reviewer, a brief with no builder claims, correctness gaps only, a reproduction per finding. Triage with readback-triage: the orchestrator runs each MUST reproduction and drops one that does not fail. MUST (security hole, data loss, hang, regression, broken behaviour) blocks merge. SHOULD is fixed now only if small and tested. CONSIDER and Pre-existing go to the issues list and never start a round.
- Round caps: T1 max 2, T2 max 3; after round 1, review the fix diff only. At the cap a person splits or re-plans the chunk (the default), waives one narrow round, or accepts the risk in writing. No fix merges unreviewed without that.
- Fixes add code rather than rewrite; each has a test that fails without it.
- Tests are the contract: never delete, skip, loosen or hard-code a test to make it pass. If a test contradicts the task, stop and flag it to a person.
- Every "passes", "fixed" or "done" cites the command and exit code, run after the last edit, and names its environment. UI work needs the rendered page, else "unknown".
- Two failed attempts at the same gate: stop patching, write readback-handoff, and continue in a fresh session.
- Agents never push. Commit named paths (`git commit --only`); a person sees `git show --stat` before any push.
- One step at a time: report evidence, wait for "go". New session per chunk, with readback-handoff.
- End every reply that reports work with an issues list: broken, risky, not done, not checked.
