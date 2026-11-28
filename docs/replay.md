# Replay: measuring what readback catches

Readback has never measured its main claim: that it catches bugs before merge that the gates alone would let through, at a cost worth paying. A replay measures that on your own history. Take bugs you already know about, rebuild the change that introduced each one, run readback on it blind, and record what it finds.

About 20 cases is enough to see where readback catches bugs and where it doesn't. It is not enough to compute precise rates. The results decide which item in [deferred.md](deferred.md) to build next (see its revisit checklist).

Kit:

| File | Purpose |
|---|---|
| `scripts/replay-case.sh` | Builds a blinded two-commit repo for one case |
| `templates/replay-log.tsv` | The log: one row per case |
| `scripts/replay-summary.sh` | Totals the log per bug class |

## 1. Pick the cases

Pick around 20 bug fixes from your project's history. For each one, you need:

- **the fix commit** (`fix_sha`), and
- **the commit that introduced the bug** (`introducing_sha`). Run `git blame` on the lines the fix changed, at the fix's parent: `git blame <fix>^ -- <file>`. Then confirm by reading that the blamed commit really introduced the bug. Tools that do this automatically (SZZ) are often wrong: studies report 24–63% of their matches correct. So a person confirms every case.

Choose mostly **escapes**: bugs that were merged and fixed later. They are what readback is meant to prevent. Add a few bugs that a review already caught at the time, labelled as such in `notes`. Without them you can't tell whether readback misses things the old process caught.

Spread the cases across the bug classes you care about, and give each a short `bug_class` label: `async`, `focus`, `persistence`, `parse`, `auth` and so on. Drop any case where the "bug" was really a requirements change.

## 2. Build each case blind

```
scripts/replay-case.sh <your-repo> <introducing_sha> ../replay/<case>
```

This makes a fresh repository with two commits: `base` (the tree just before the change) and `change` (the change alone). None of the later history is copied, so the fix can't leak to a reviewer that can run `git log`. It refuses to overwrite an existing directory.

Do not tell the reviewer, the builder or the brief what the bug is. The person running the replay knows; the models must not.

## 3. Run readback on the change

In the case directory, run the loop exactly as you would on a real change, with base `HEAD^`:

1. `readback-tier`: record the tier and which triggers fired.
2. Gates: run the project's tests and linters **as they existed at that commit**. Record whether any gate caught the bug. If the old gates can't run, note it and treat the gates as not catching it.
3. `readback-review` with a fresh reviewer, then `readback-triage`, within the caps. Run each MUST reproduction.

Record the review cost for the case: Claude Code's `/cost` before and after, or the provider's usage page.

Keep everything else constant across cases: same models, same `READBACK.md`, same brief template. If you change readback halfway through, note the case where the change happened.

## 4. Record one row per case

Copy `templates/replay-log.tsv` and add one tab-separated row per case:

| Column | Value |
|---|---|
| `case` | Your label |
| `bug_class` | The class label from step 1 |
| `introducing_sha`, `fix_sha` | From step 1 |
| `tier`, `triggers` | What `readback-tier` decided |
| `gate_caught` | `yes` if a gate failed because of the bug, else `no` |
| `review_result` | How the reviewer reported **the known bug**: `MUST`, `SHOULD`, `CONSIDER`, `PRE` (Pre-existing) or `none` |
| `partial` | `yes` if that report named the bug with the wrong mechanism or only part of it, else `no`. Optional: a log without this column counts every report as full |
| `repro_held` | `yes` if its reproduction failed as claimed, `no` if not, `na` if there was none |
| `rounds` | Review rounds used |
| `true_other` | Other findings that were real bugs (check each one) |
| `false_other` | Other findings that were wrong |
| `cost_usd` | Review cost for the case |
| `notes` | Anything odd: gates that didn't run, a case review caught at the time, a cap hit |

Count every false finding in `false_other`. A reviewer that finds the bug but also raises five false MUSTs costs more than the table's catch rate suggests.

## 5. Total it

```
scripts/replay-summary.sh replay-log.tsv
```

Output, per bug class:
- **`gate`:** a gate caught the bug.
- **`review`:** no gate caught it; the reviewer reported it as MUST or SHOULD, with a reproduction that held.
- **`unrepro`:** reported as MUST or SHOULD, but no reproduction was run (`repro_held` = `na`). Treat it as a likely catch, not a proven one.
- **`weak`:** reported only as CONSIDER or Pre-existing, or matched only in part (`partial` = `yes`).
- **`missed`:** nothing reported it, or its reproduction did not hold.

The summary also prints false findings per case and review cost per bug caught only by review.

## 6. Read the result

- **`review` is the value readback adds over the gates.** A replay that ran no reproductions puts its catches in `unrepro`; report them as unreproduced. Few review catches at a high cost per catch means the reviewer isn't earning its place for those bug classes.
- **`missed` and `weak` by class say where to invest.** Use the revisit checklist in [deferred.md](deferred.md): for each missed bug, ask whether a gate, a deterministic check, a targeted probe list or a second review pass would have caught it.
- **Results are one project, about 20 cases, mostly escapes.** Report them as that. Don't present a rate from 20 cases as precise, and don't compare against a process you didn't replay.

If you publish the results in readback's README or WORKFLOW.md, label them MEASURED with the case count and project, as the rest of the evidence is labelled.
