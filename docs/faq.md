# FAQ

## What does it cost?

It adds review calls on T1 and T2 changes. Cost is the number of calls times the context each one carries, so short sessions and a handoff per chunk save the most. For measured per-review cost, see [WORKFLOW.md sections 7 and 8](../WORKFLOW.md). The idea behind the cost is in [how-it-works.md](how-it-works.md#cost-shape).

## Does it work with other models or tools?

Yes. The files are plain markdown. Replace Sonnet and Opus with your tool's mid-tier and stronger models. Paste the rule where your tool keeps persistent instructions. [install.md](install.md) covers Codex, Cursor and Gemini CLI.

## Why capped rounds?

Open-ended AI-only fix loops can add vulnerabilities, and the studies found that stopping early works best. The loop ends at zero MUSTs, or the cap hands the open MUST to a person. The papers are listed in [WORKFLOW.md section 8](../WORKFLOW.md#8-what-the-evidence-does-and-does-not-say).

## Why not run two or three reviewers?

Different prompts catch partly different bugs, so more reviewers would find more. They would also multiply cost and wrong findings. readback keeps one reviewer and targets its brief. A second reviewer is a deferred option, and [deferred.md](deferred.md) says what would bring it back.

## Does it replace human review?

No. Merge happens on a person's word, and a MUST still open at the cap goes to a person.

## How do I check it works on my code?

Replay your own past bugs. [replay.md](replay.md) and `scripts/replay-case.sh` build a blind copy of the change that introduced each bug. `scripts/replay-summary.sh` totals the results per bug class.
