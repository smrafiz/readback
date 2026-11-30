# Readback: a build-and-review workflow for AI-assisted development

Works for any stack. Stack-specific parts live in one per-project table (section 6, `templates/PROJECT.md`, kept as `READBACK.md` at the repo root).

Model names: this document says Sonnet (mid-tier, builds) and Opus (stronger, reviews and plans). Substitute the equivalent tiers of whatever tool you use.

## 1. Principles
1. A fresh-context reviewer, ideally stronger for T2. A reviewer who has not seen the author's reasoning is the point. PUBLISHED: Anthropic's Claude Code best-practices page recommends a fresh-context reviewer; arXiv 2603.18740 found that framing a change as bug-free lowers vulnerability detection (full text checked: under strong bug-free framing, most models dropped 16 to 60 percentage points and GPT-4o-mini about 94; Claude Opus 4.5 dropped 6.9 points).
2. Machines check first. Tests, linters and CI come before any AI review. A review spent on something a linter would catch is wasted.
3. Review effort follows risk, not diff size, and is decided by file path, not by the author.
4. Rounds are capped. PUBLISHED (preprint): in arXiv 2603.08520, 43.7% of GPT-4o refinement chains had more vulnerabilities than the baseline after ten rounds; arXiv 2608.13404 (infrastructure-as-code repair) found iteration 3 the best stopping point. PUBLISHED, smaller: arXiv 2506.11022 (one model, 10 seed programs, no tests between rounds) reports a 37.6% increase in critical vulnerabilities after five iterations; the figure is stated in its abstract. Stop at zero blockers or at the cap, then ask a human.
5. "Done" means verified on the surface the user sees, in a named environment.

## 2. Roles
| Role | Does | Model class |
|---|---|---|
| Builder | writes code and tests | Sonnet |
| T2 reviewer / security / audit | read-only review, fresh context | Opus |
| T1 reviewer | one read-only review, fresh context | Sonnet by default, Opus if the team chooses |
| Planner / researcher | design, test table, research | Opus |

T2 reviews, security work, audits, plans and research use the stronger model; T1 gets one fresh-context review by the mid-tier model by default, or the stronger model if the team chooses (`T1 reviewer:` in READBACK.md).

Name the model in every agent brief. A wrong default (for example the stronger model as builder) costs more; this team measured one such case, and the multiplier is not claimed here.

## 3. Risk tiers (path map, set once per project)
- **T0** docs, tests, copy: automated gates only. A diff that deletes, skips or weakens tests is T1 at least.
- **T1** features, tools, refactors: one fresh review per chunk of work.
- **T2** auth, payments, security checks, data migrations, input parsing, CI/deploy: plan first, gates, reviews.
- A T1 change that adds a regex, an input loop, a timeout, an exemption, or concurrency or shared state (a task, thread, spawn or async callback; shared mutable state; a state machine or re-entrant handler) is treated as T2 (defaults; a filled-in `Escalation triggers` row in READBACK.md replaces them). A person may raise a tier, never lower it.

Round caps: T0 none. T1: one review; if it finds a MUST, fix, then one re-review of the fix diff only (max 2). T2: R1 full diff, R2 fix diff only, R3 only if R2's MUST is in code the last fix wrote; hard cap 3. A MUST open at the cap goes to a person, who picks one: split or re-plan the chunk (the default to recommend), waive the cap for one more round on the fix diff only (a narrow fix with a test that fails without it), or accept the risk in writing. Record each waiver in the issues list. No fix merges unreviewed unless a person waived its review in writing.

## 4. The loop
| Step | What | Skill |
|---|---|---|
| 0 | Classify the diff by path | readback-tier |
| 1 | Plan (T2): literal test table before building | readback-plan |
| 2 | Build against the table | |
| 3 | Gates: tests, linter, CI | |
| 4 | Review with a read-only brief | readback-review |
| 5 | Triage, caps, issues list | readback-triage |
| 6 | Re-review the fix diff only; repeat 5 | readback-review |
| 7 | Merge on a person's word | |
| 8 | Handoff, new session | readback-handoff |

1. **Plan (T2 only):** a table of literal inputs and the expected result, written before building and saved to a file (`docs/plans/` by default) so it survives compaction and new sessions.
2. **Build** against the table. Fixes add code rather than rewrite it (INFERRED: rewrites give new defects room). Each fix gets a test that fails without it. The builder never deletes, skips, loosens or hard-codes a test to make it pass; a test that contradicts the task is flagged to a person (MEASURED, arXiv 2510.20270, ImpossibleBench: an explicit "flag it" option cut GPT-5's test cheating from 54% to 9%, but "the effect is much less pronounced for Claude Opus 4.1". Claude models cheat mostly (>79%) by modifying test cases, and read-only test access worked best against them. So for Claude the hooks matter more than the instruction). After two failed attempts at the same gate, stop and continue from a readback-handoff in a fresh session.
3. **Gates:** targeted tests every step; full suite at merge or milestone, run unpiped with the exit code checked; linter; CI on every platform you ship to (INFERRED: pull-request CI often skips some, so trigger it by hand). The orchestrating session runs the gates, not the reviewer: a read-only reviewer may be unable to run the build. Pass each command and its exit code into the brief. Optional gate rows in READBACK.md: a new-dependency existence check, a secret scan, and no new linter warnings against the base. Any "passes", "fixed" or "done" cites a command and exit code run after the last edit.
4. **Review** with a read-only brief: "correctness gaps only, skip style", no author claims (no PR description, commit messages or builder reasoning; code comments that say something is safe or tested are claims to verify, per arXiv 2603.18740), a reproduction for every finding. Zero findings is a valid result. The reviewer may run read-only commands against a copy; no network, no deploys, no pushes.
5. **Triage:**
   - MUST (security hole, data loss, hang, regression, broken behaviour) blocks merge.
   - SHOULD is fixed now only if tiny (INFERRED threshold: about 10 added lines) and tested; otherwise it goes on the issues list.
   - CONSIDER never triggers another round.
   - Pre-existing (a bug this diff did not introduce) goes on the issues list; it never starts a round or counts toward a cap.
   - The orchestrator runs each MUST reproduction against HEAD and records the command and exit code (a person runs MANUAL steps). One that does not fail is dropped.
6. **Re-review** only the fix diff, with the earlier findings as probes, within the caps above.
   - Triage ends with the review cost per round and a PR summary a person can paste: request, tier, gates, fixes with their tests, files to read first, open risks.
7. **Merge** on a person's say-so. Before a release, one batch review of the risky changes merged since the last one.

## 5. Working rules
- One step at a time: report evidence, wait for "go".
- Every claim of "fixed" names its environment (local, staging, prod). Check pending migrations or missing tokens before claiming a staging fix.
- UI work needs a look at the real rendered page (browser or screenshot); otherwise the claim is "unknown".
- Commit named paths (`git commit --only <paths>`), and check `git show --stat` before pushing: shared checkouts have swept other people's work into commits. A person runs the check, or the agent reports the `git show --stat` output and waits.
- Agents never push. This is a team convention, not enforced by the workflow files themselves. Branch protection limits where pushes land; to stop agent pushes, deny them in the tool (for example a Bash(git push:*) deny rule in Claude Code settings) or withhold push credentials.
- Start a new session per PR or chunk and leave a handoff note. Long sessions (dozens of compactions) are where most of the cost goes.
- Every reply that reports work ends with an issues list: what is broken, risky, not done or not checked (`templates/issues-list.md`).
- Optional local model policy: see the commented example in `templates/PROJECT.md`.

## 6. Per-project table
Copy `templates/PROJECT.md` to `READBACK.md` at the repo root (or a section of CLAUDE.md/AGENTS.md): tier map, `T1 reviewer:`, targeted test, full suite, rendered check, platform CI, domain hunt list, and optional rows for a new-dependency check, secret scan, new warnings and the plan folder.

## 7. Cost shape (one team's measurements; yours will differ)
- MEASURED: in one long main-thread session, cache-read tokens outweighed output tokens about 600 to 1 (a token ratio, not a spend share). Separately, the longest sessions measured had 25 to 48 compactions each.
- MEASURED: for one builder agent, the split was cache read 50%, cache write 27%, output 23%.
- MEASURED, one security-fix loop, before this workflow existed: build 34% of spend, review 32% (38 model calls), audit 20%, fix 15%.
- INFERRED: cost is driven by calls times carried context, not by output. Levers: short sessions, few subagents (reviewer subagents are the deliberate exception), no screenshots left in context, deterministic checks before AI review.

Readback adds review calls, so it does not minimize total tokens per change. It spends them where a defect is expensive and saves them where it is not. "Reduces" is relative to reviewing every change the same way.

| Lever | What it reduces | Evidence |
|---|---|---|
| Cheaper model builds | cost per token on build work | INFERRED. In one security-fix loop, before this workflow existed, build was 34% of spend and review 32%. One case of a stronger model used as builder cost more (no multiplier claimed) |
| Tiers by path | review calls on docs, tests and copy (T0 none, T1 one, max 2) | By construction; savings NOT KNOWN |
| Gates before review | review calls spent on failures a test or linter finds | INFERRED |
| Fresh-context reviewer with a read-only brief | context carried into each review call, because it reads the diff and brief, not the conversation. Trade-off: it has to re-gather context from the repo | INFERRED for cost |
| Re-review of the fix diff only | context in repeat rounds | INFERRED. The reviewer has read tools, so its context is not bounded by the diff |
| Round caps | review rounds, and so worst-case spend per change | By construction for the cap itself; calls inside a round are not capped (one review round was 38 calls) |
| Handoff and a new session per chunk | carried context | MEASURED ratio above; effect of handoffs INFERRED |
| Short findings format | reviewer output | INFERRED. Output was only 23% of spend for one measured builder, so trimming output moves the total little |
| Async probe list in the brief | missed async and state bugs per review | MEASURED in the replay (section 8): no extra tokens per review observed (about 104k to 134k either way) |

## 8. What the evidence does and does not say
MEASURED items come from three repositories of one team; they show correlation, not cause.
- MEASURED: 27 of 140 security-sensitive PRs (19%) had a later fix commit rewriting their lines within 7 days, against 10 of 42 feature PRs (24%). Hand-triaged defect rates were 7 of 140 (5%) for security-sensitive and 6 of 42 (14%) for features. These figures do not show security code failing more. Pure additions are invisible to this method, so it undercounts.
- MEASURED: a fresh-agent review of about 12 merged security-sensitive PRs led to fix commits on 11 of them, mostly incomplete-coverage gaps plus 3 true defects. INFERRED: defects in that kind of code are silent, so organic defect rates mostly measure detection effort.
- MEASURED: about 10 of 44 PRs with fix follow-ups were platform-specific breakages, on a platform job that did not run on pull requests. A deterministic gate existed and was not in the PR path.
- MEASURED: 0 fix follow-ups in 50 docs PRs, so reviewing docs has no measured target.
- NOT KNOWN: whether a top-tier reviewer beats a mid-tier one on ordinary (non-security) code. There was no mid-tier reviewer comparison. Start mid-tier for T1 and measure what slips through.
- NOT KNOWN: the value of the plan step.
- MEASURED (replay, one project, 8 changes that fired the concurrency or state triggers; blind Opus reviews, scored against the real fix): with the async probe list in the brief, the reviewer found 7 of the 8 known bugs; with the plain brief, 2, plus 1 partial. Neither run produced a finding shown to be wrong. In 4 of the plain-brief misses the reviewer read the faulty code and judged it correct. Limits: the probe list was written after seeing a one-line description of each bug, so the gain is likely overstated; no reproduction was run; one project. Method: docs/replay.md.
- MEASURED, 2026-11-26 (replay pilot, 6 projects of one developer, 30 bugs of any class, 5 per project; blind Opus reviews, one scorer per case against the real fix): the plain brief found 16 (1 partial), the async probe list 16; either found 19, not counting the partial. On the 9 async or shared-state changes the probe list found 5 against 2 plus 1 partial; on the other 21 it found 11 against 13. Wrong findings: 0.10 and 0.13 per case. Each brief missed 3 of 4 error-handling bugs; 2 were missed by both. Limits: no reproduction or gate run; 4 cases were same-day fixes, likely review catches at the time; overlap with the 8-case replay is not known. The error-path and wiring probe lists were written from this pilot's misses and are not yet measured.
- MEASURED, 2026-11-26 (baseline, same 30 cases): a bare "review the latest commit for bugs" prompt found 17 of 30, against 16 for readback's plain brief, with 0.60 wrong findings per review against 0.10. An independent re-score of the plain reviews gave the same severity on all 30. All three prompts together found 22. Limit: every reviewer also loaded the author's global agent rules, so the bare prompt was not a clean default.
