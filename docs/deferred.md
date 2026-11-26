# Deferred ideas

Ideas considered for readback and deliberately not built yet. Each entry says what the idea is, why it waits, what to do in the meantime, and what evidence would bring it back.

Most entries wait on one thing: the **replay**. That means replaying about 20 past fixes from a real project (Zenith) through readback. For each fix, revert it, run readback on the original change, and record which bugs it catches and why it misses the rest. Until that exists, every item below is a guess about where readback loses bugs.

**Latest (replay, 8 cases).** A targeted probe list in the single reviewer's brief caught 7 of 8 known async and state bugs, against 2 (plus 1 partial) with the plain brief; see WORKFLOW.md section 8. In 4 of the plain-brief misses, the reviewer read the faulty code and judged it correct, so a second reviewer of the same kind (items 5 and 6) looks less useful than a better brief. Items 5 and 6 stay deferred.

**Pilot (30 cases, 6 projects).** The async probe list found more async bugs (5 against 2 of 9) but fewer of the rest (11 against 13 of 21), so probe lists stay targeted by trigger. Each brief missed 3 of 4 error-handling bugs; error-path and wiring probe lists were added in response and await a replay on fresh cases. One missed bug, a select on a field the schema lacks, was not caught by the project's typecheck either.

Evidence labels follow WORKFLOW.md: PUBLISHED (peer-reviewed or preprint), VENDOR (a tool maker's numbers about its own product), PRACTITIONER (blogs, single-team trials), INFERRED (reasoning, not measured).

---

## 1. Automated fail-before/pass-after script

**The idea.** Readback says every fix needs a test that fails without it. Today that is the builder's word. A script would prove it:
1. Check out the base commit in a throwaway `git worktree`.
2. Copy in only the new test.
3. Run it and require a failure.
4. Run it on HEAD and require a pass.

**Why it waits.**
- **False passes.** The script sees only an exit code. "The test failed on the old code" can mean the test caught the bug, or that the old code did not compile, an import or test helper the test needs did not exist yet, or the runner was not set up at that commit. All of these exit non-zero and read as a pass. The prototype written during research produced exactly this false pass in a throwaway repo when the test runner did not exist at the base commit.
- **A wrong "verified" is worse than none.** It turns "the builder says the test catches the bug" into "the tool confirmed it", so nobody looks again.
- **Telling the failures apart needs per-language parsing** (assertion failure vs compile error vs missing symbol). Readback is markdown with no per-language code, which is what lets it work on any stack.
- **Rust tests that live in the source file** (`#[cfg(test)] mod tests` next to the code) cannot be "copied in alone". The test and the fix sit in the same file. Zenith is a Rust project.

**Do instead (manual, in triage).** For each fix with a regression test:
1. `git worktree add ../rb-base <base>`, then copy the new test file in.
2. Run the targeted test there. A person confirms it **failed on an assertion**, not a build or import error.
3. Run it on HEAD and confirm it passes.
4. `git worktree remove ../rb-base`.

Never use `git checkout <base> -- <files>` in your working tree for this: it overwrites those files and discards uncommitted changes.

**Evidence.**
- Mutant detection correlates with real-fault detection (Just et al., FSE 2014, PUBLISHED), so a test that provably fails on the broken code is meaningful.
- Agents produce evidence that looks successful but is not (AnyPoC, arXiv 2604.11950; PoC-Gym, arXiv 2602.04165, PUBLISHED preprints). That is why an unchecked "it failed before" should not be trusted, whether a model or a script says it.

**Bring it back when.**
- A project's test runner reports failure *reasons* in a machine-readable form (JUnit XML, `cargo test --message-format=json`, pytest's `--junitxml`). Then the script can require an assertion failure specifically.
- Build it as a per-project adapter named in `READBACK.md`, not as a readback core rule.

---

## 2. Required deterministic checks per bug class

**The idea.** When a trigger fires (concurrency, shared state, re-entrancy, persistence writes, UI focus), require a matching executable check at T2 rather than relying on a stronger reviewer.

| Bug class | Check that fits |
|---|---|
| Async state, re-entrancy, double-update panics | State-machine property test against a simple model (proptest-state-machine, Hypothesis rule-based); controlled-scheduler runs (Shuttle; loom for small primitives) |
| Failed write treated as saved | Fault-injecting fake for storage (writes that return errors on demand) |
| Swallowed errors | Diff-scoped mutation testing (cargo-mutants, Stryker, PIT, mutmut) with no surviving "ignore the error" mutants |
| UI focus and pointer timing | Model-based event-sequence tests with an injected clock |

**Why it waits as a rule.**
- **The checks are stack-specific.** Shuttle and loom are Rust-only. Hypothesis is Python. A UI event-sequence harness depends on the framework.
- **A universal rule breaks on any stack without that tooling.** A rule such as "T2 async changes require a state-machine property test" either forces teams to build the tooling first or teaches them to waive the rule, and a rule people routinely waive stops meaning anything.
- **Reviewers are not the fallback.** No benchmark measures LLM review recall for concurrency, async or re-entrancy. One preprint found 0% recall on memory bugs (CR-Bench, arXiv 2603.11078). So the checks are still the right direction, just not as a core rule yet.

**Do instead.**
- Add a "Checks per trigger" row to your `READBACK.md` (template: `templates/PROJECT.md`) that names *your* stack's check for each trigger, for example `async/spawn -> shuttle test in tests/sched/`.
- At T2, the plan step (`readback-plan`) lists which named check the change needs.

**Evidence.**
- AWS used lightweight formal methods, including stateless model checking, to stop 16 issues reaching production in S3 ShardStore (SOSP 2021, PUBLISHED).
- Property-based testing pays off most where properties are easy to state (Goldstein et al., ICSE 2024, PUBLISHED).
- Google's mutation findings in code review reached 80% rated useful after pruning (Petrović & Ivanković, ICSE-SEIP 2018, PUBLISHED).
- Models can write such tests: Meta's ACH had 73% of generated tests accepted by engineers (arXiv 2501.12862, PUBLISHED), though an agentic property-testing study found only 56% of bug reports valid (arXiv 2510.09907, PUBLISHED preprint).
- No Rust-specific evidence was found on LLM-written proptest or Shuttle tests.

**Bring it back when.**
- The replay shows escaped bugs cluster in a class one of these checks would catch.
- A project has already filled in the row and used it on several T2 chunks. Then "required, unless the project table says otherwise" becomes reasonable.

---

## 3. Round-counting GitHub Action

**The idea.** Readback's round caps were exceeded in practice, and nothing counts rounds. A GitHub Action would:
- count `<!-- readback-round: N -->` markers in review comments;
- fail a required status check (`readback/rounds`) past the tier's cap, unless a person (not a bot) added a waiver label.

**Why it waits.**
- **Maintenance cost.** It is real code to keep working: the Action, marker conventions, label handling, a required check, and tests for all of it.
- **Wrong layer.** Most readback rounds happen locally, before a PR exists. An Action sees only rounds recorded on the PR, so it misses the rounds it was meant to cap.
- **The cause may already be fixed.** Batch 1 stopped Pre-existing findings counting toward caps, and an unknown share of past overruns may have been exactly that. Measure first.
- **The design is unverified.** No existing action implements it, and the ruleset field names in the design were not checked against GitHub's docs.

**Do instead.**
- The triage output already records `Triage round <n> of <cap>` and a `Waivers:` line.
- Keep those in the handoff note.
- Count overruns by hand for a few weeks.

**Evidence.**
- The cap itself is supported (arXiv 2603.08520: 43.7% of GPT-4o chains worse after 10 rounds; arXiv 2608.13404: iteration 3 the best stopping point, PUBLISHED preprints).
- The same IaC study found regressions carried 2.6x more churn. That suggests repeated cap hits mean the chunk is too big, not that more rounds are needed (INFERRED).

**Bring it back when.**
- Overruns continue after batch 1, and they happen on PRs rather than locally.
- Consider first whether "split the chunk" should be the default response to a cap hit. That is a rule change, not an Action.

---

## 4. Churn and history triggers

**The idea.** Raise a file's tier by one if it is a hotspot: high churn, or many past fix commits, for example `git log --since=6.months --name-only | sort | uniq -c`.

**Why it waits.**
- **Weak at finding defects.** Just-in-time defect prediction catches fewer than 25% of defects even when inspecting the riskiest 20% of changed lines (arXiv 2210.02435, PUBLISHED preprint).
- **Noisy signal.** Bot, formatting and dependency-bump commits inflate churn (arXiv 2602.13170, PUBLISHED preprint), so a raw count would raise tiers on files that are busy, not risky.
- **Wrong target.** The bugs readback misses (async state, focus, re-entrancy) are about what code does, not how often a file changes. A hotspot trigger raises cost on busy files without targeting those bugs.
- **Vendor-tied support.** The strongest support, "Code Red", found about 15x more defects in low-health code across 39 codebases (arXiv 2203.04374). It is peer-reviewed but by authors who work for the vendor CodeScene.

**Do instead.** Nothing. The diff-pattern triggers added earlier (concurrency, shared state, re-entrant handlers) target the observed misses directly.

**Bring it back when.**
- The replay shows escaped bugs concentrate in a few files regardless of what the diff contained.
- If built, use it to *prioritize* (print the reason in the handoff note), not to gate.

---

## 5. Second independent T2 reviewer

**The idea.** Run two independent fresh-context reviews on T2 diffs, for example different diff orderings or different models. Keep only the MUSTs both find.

**Why it waits.**
- **Cost.** It doubles the cost of the most expensive review readback runs.
- **The evidence is split:**
  - SWR-Bench (arXiv 2509.01494, PUBLISHED, FSE 2026): aggregating independent reviews raised F1 by up to 43.67%.
  - CRBugBench (arXiv 2610.13668, PUBLISHED preprint): a comprehensive single prompt was more cost-effective than multi-agent setups.
  - Cursor's first Bugbot ran eight passes over differently ordered diffs and kept majority findings (VENDOR).
  - A four-tool parallel trial found false positives don't overlap while true positives mostly do (PRACTITIONER). That supports *intersecting* passes but says nothing about cost.

**Do instead.** Keep one T2 review with the stronger model. Batch 1's executed reproductions already remove many false MUSTs, which is the main benefit intersection would add.

**Bring it back when.**
- The replay shows a single reviewer missing bugs that a second pass of the same reviewer would find.
- Or false MUSTs remain a problem after reproductions are executed.
- If built, make it opt-in per project, and intersect the passes rather than take their union.

---

## 6. Parallel domain-split reviewers

**The idea.** Replace the single T2 review with two or three subagents, each limited to one area: security and trust boundaries; concurrency, state and error handling; blast radius and contract compatibility.

**Why it waits.**
- **Highest cost.** It is the most expensive option: two to three reviews per T2 round, multiplied by up to three rounds.
- **The supporting citations didn't check out.** The suggestion cited "Martian Code Review Bench" (no source found) and "ContextCRBench" (real, but it measures the effect of context, not of splitting reviewers by domain).
- **The published gain is for a different setup.** It comes from combining *independent full* reviews (SWR-Bench), not from splitting the search space.
- **Gaps between domains.** A domain-limited reviewer can miss bugs that cross domains. The Zenith misses (a failed settings write treated as saved, focus handled during an update) are exactly that kind (INFERRED).

**Do instead.** When a concurrency or state trigger fires, add a short probe list for that area to the single reviewer's brief (`Look especially for:` already exists). That gets the focus without the extra reviewers.

**Bring it back when.**
- A published benchmark shows domain-split review beating one full review at equal cost.
- Or the replay shows one bug class consistently missed even with a targeted probe list.

---

## Revisit checklist

After the replay, for each escaped bug record: its class, whether a gate could have caught it, whether a targeted probe list would have, and whether a second review pass would have. Then:

| If most escapes... | Revisit |
|---|---|
| needed a timing, scheduler or fault-injection test | 2 (checks per bug class), then 1 (fail-before/pass-after) |
| were found by a second pass but not the first | 5 (second T2 reviewer) |
| were in one area despite a probe list | 6 (domain-split reviewers) |
| clustered in a few files regardless of the diff | 4 (churn triggers) |
| came from rounds past the cap on PRs | 3 (round-counting Action) |

Sources: the research report `reports/Readback workflow improvements.md` (not in the repository) and the papers cited inline.
