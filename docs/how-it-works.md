# How it works

The short version is in the [README](../README.md). This page has the full flow.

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

## Findings

Findings are MUST, SHOULD, CONSIDER or Pre-existing. A MUST blocks merge: a security hole, data loss, a hang, a regression or broken behaviour. Pre-existing means a real problem that this change did not introduce.

## Why not just ask the agent to review?

You can. In the replay, a bare prompt found about as many bugs. readback adds these:

- Fewer wrong findings, so people do not tune findings out.
- A reproduction per finding. The orchestrator re-runs it before anyone acts on a MUST.
- Effort that follows risk. Docs get no review. Auth and parsing get a plan and a stronger model.
- A stopping rule. Open-ended AI fix loops can add vulnerabilities (see [WORKFLOW.md section 8](../WORKFLOW.md#8-what-the-evidence-does-and-does-not-say)). readback caps the rounds and hands the rest to a person.
- A clean reviewer, with no builder reasoning or claims in its context.

## Cost shape

Not measured yet. The idea: a mid-tier model (Sonnet) does the building, and the stronger model (Opus) handles plans, reviews of risky changes and security work. So fewer Opus tokens go to building than if Opus built everything. Review calls add some cost back. The total saving is unknown. For measured per-review cost, see [WORKFLOW.md sections 7 and 8](../WORKFLOW.md).
