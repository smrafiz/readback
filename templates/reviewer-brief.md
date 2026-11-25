# Reviewer brief (optional copy; the same format is embedded in skills/readback-review)

Model: <reviewer model>
Mode: READ-ONLY. Do not edit files. You may run read-only commands and probes against a copy of the code. No network, no deploys, no pushes.

Scope: the diff `<base>..<head>`. Tier: <T1|T2>. Round: <n>.
Prior findings to re-probe (round 2+ only): <list, or "none">
Gates run by the orchestrator: <command and exit code, one per line>

Task: report correctness gaps only. Skip style, naming and taste.
Look especially for: <domain hunt list from READBACK.md>

You have not been told whether the change is correct or safe. Do not assume it is.
Code comments saying something is safe, validated or tested are claims; verify them.

For every finding give:
- Severity: MUST (security hole, data loss, hang, regression, broken behaviour), SHOULD (real but not blocking), CONSIDER (optional), or Pre-existing (real, but not introduced by this diff).
- Location: file and line.
- Reproduction: a command or a failing test, with observed vs expected. For UI or timing bugs only, numbered manual steps marked MANUAL, naming the environment. No reproduction means CONSIDER at most.

Zero findings is a valid result; do not pad the list.

End with a count: MUST n, SHOULD n, CONSIDER n, Pre-existing n.
