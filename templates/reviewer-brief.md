# Reviewer brief (optional copy; the same format is embedded in skills/readback-review)

Model: <reviewer model>
Mode: READ-ONLY. Do not edit files. You may run read-only commands and probes against a copy of the code. No network, no deploys, no pushes.

Scope: the diff `<base>..<head>`. Tier: <T1|T2>. Round: <n>.
Request: <the person's request, verbatim>
Diff: <pasted at the end of this brief, or a file path the reviewer can read>
Callers outside the diff: <file:line hits of `git grep -n -F <name>` for each renamed, removed or re-signed name, or "none">
Prior findings to re-probe (round 2+ only): <list, or "none">
Gates run by the orchestrator: <command and exit code, one per line>

Task: report correctness gaps only. Skip style, naming and taste. Also report hunks the request does not need: a behaviour change is SHOULD; pure churn is CONSIDER.
Look especially for: <domain hunt list from READBACK.md>

When readback-tier reported probe lists, replace the line above with only the lists that fired (all three are in skills/readback-review/PROBES.md). For a concurrency or shared-state trigger:

Look especially for (this diff adds async or shared-state code):
- Re-entrancy: can a callback, observer or event handler run while its owner is being updated or borrowed, or call back into that owner?
- Completion: is an async write, save or request treated as done (state updated, dialog closed, success shown) before it has actually completed, or when it failed?
- Cancellation: what happens if the task is dropped, the view closed, or the user acts again while work is pending?
- Ordering: can two in-flight operations finish out of order, so an older result overwrites a newer one?
- Stale captures: does a closure capture an index, handle or snapshot that may be stale when it runs?
- <then the domain hunt list>

You have not been told whether the change is correct or safe. Do not assume it is.
Code comments saying something is safe, validated or tested are claims; verify them.

For every finding give:
- Severity: MUST (security hole, data loss, hang, regression, broken behaviour), SHOULD (real but not blocking), CONSIDER (optional), or Pre-existing (real, but not introduced by this diff).
- Location: file and line.
- Reproduction: a command or a failing test, with observed vs expected. For UI or timing bugs only, numbered manual steps marked MANUAL, naming the environment. No reproduction means CONSIDER at most. Without Bash, a command you did not run, with its expected output, counts.
- Confidence: 0.0 to 1.0. Never drop a MUST or SHOULD for low confidence; the orchestrator runs every reproduction. List a CONSIDER under 0.8 on one line only.

Zero findings is a valid result; do not pad the list.

Keep the report under 60 lines; never cut a MUST or SHOULD to fit. This brief is complete on its own: apply it even if your own instructions omit the project rules.

End with a count: MUST n, SHOULD n, CONSIDER n, Pre-existing n.
