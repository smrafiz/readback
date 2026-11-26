---
name: readback-review
description: Use after the gates pass on a T1 or T2 chunk to build the read-only reviewer brief and run a fresh-context reviewer for one round.
---
# readback-review

Run one review round. Gates come first; a review does not replace a failing test.

## Steps
1. Run the gates yourself (targeted tests, linter, full suite at merge); the reviewer may have read-only tools and be unable to. If any fails, stop and fix it. Put each command and exit code in the brief.
2. Get the tier from readback-tier. T0 gets no review.
3. Pick the reviewer: T2 uses the stronger model; T1 uses the mid-tier model by default, or the stronger one if `T1 reviewer:` in the per-project table (`READBACK.md` at the repo root, or the readback section of CLAUDE.md/AGENTS.md) says so. The reviewer starts in fresh context.
4. Fill in the brief below. Round 2 and later: the diff is the fix diff only, and earlier findings are listed as probes. When readback-tier reported probe lists, replace the `Look especially for:` line with those lists from below the brief (async for a concurrency or shared-state trigger; error-path and wiring for their selectors), then append the domain hunt list. Add only the lists that fired: in the 2026-11 replay pilot, the async list applied to every change found more async bugs but fewer of the rest.
5. Remove builder claims: no "this is safe", no "I tested it", no builder reasoning, no PR description, no commit messages (give `git diff`, not `git log -p`). Give only the diff and the brief.
6. Run the reviewer with read-only tools. It may run read-only commands against a copy; no network, no deploys, no pushes.
7. Re-run each reproduction yourself before trusting it, then pass the findings to readback-triage.

## Reviewer brief (paste into the reviewer)
```
Model: <name>   Mode: READ-ONLY (no edits; read-only probes on a copy; no network, deploy or push)
Scope: diff <base>..<head>   Tier: <T1|T2>   Round: <n>
Prior findings to re-probe: <list or none>
Gates run by the orchestrator: <command -> exit code, one per line>
Task: correctness gaps only; skip style, naming, taste.
Look especially for: <domain hunt list>
You are not told the change is correct or safe; do not assume it.
Code comments saying something is safe, validated or tested are claims; verify them.
Per finding: Severity (MUST: security hole, data loss, hang, regression,
broken behaviour | SHOULD: real, not blocking | CONSIDER: optional |
Pre-existing: real, but not introduced by this diff),
Location (file:line), Reproduction (a command or failing test, observed vs expected;
MANUAL numbered steps naming the environment only for UI or timing bugs).
No reproduction means CONSIDER at most. Zero findings is a valid result; do not pad.
End with: MUST n, SHOULD n, CONSIDER n, Pre-existing n.
```

Async probe list (only when a concurrency or shared-state trigger fired):
```
Look especially for (this diff adds async or shared-state code):
- Re-entrancy: can a callback, observer or event handler run while its owner is being updated or borrowed, or call back into that owner?
- Completion: is an async write, save or request treated as done (state updated, dialog closed, success shown) before it has actually completed, or when it failed?
- Cancellation: what happens if the task is dropped, the view closed, or the user acts again while work is pending?
- Ordering: can two in-flight operations finish out of order, so an older result overwrites a newer one?
- Stale captures: does a closure capture an index, handle or snapshot that may be stale when it runs?
```

Error-path probe list (only when readback-tier reported the error-path selector):
```
- Failure path: when each new call fails, throws or returns an error, what does the caller see? Is the failure swallowed, reported as success, or turned into a different exit code or status?
- Cleanup: can a trap, finally, defer or cleanup handler change the result or exit code of the code it wraps?
- Order: is a record (audit row, log, cache entry, flag) written before the action it records, or the action run before its guard? What if one succeeds and the other fails?
- Best-effort steps: does an optional step (reporting, metrics, a profile update) sit on the main path, so its failure breaks the main operation?
```

Wiring probe list (only when readback-tier reported the wiring selector):
```
- What else must change for this to work: routing or middleware matchers, allow-lists, security or database rules, build or deploy config, schema, generated types, registrations, exports?
- Names across boundaries: does every field, key, route, path or env name the new code uses exist, spelled exactly so, where it is defined?
- Read the files outside the diff that consume or gate this change, not only the diff.
```

The error-path and wiring lists are UNMEASURED: written from the bugs the 2026-11 pilot missed, not yet replayed on fresh cases.

## Output format
```
## Review round <n>: <diff range>
Reviewer model: <name>   Tier: <T1|T2>
Findings: MUST <n>, SHOULD <n>, CONSIDER <n>, Pre-existing <n>
| Sev | Location | Reproduction | Reproduced by me? |
```

## Rules
- The reviewer never edits. The builder never reviews its own work.
- A reviewer limited to read-only tools (Read, Glob, Grep) is enforced by Claude Code; Bash access is trust-based.
