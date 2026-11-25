# Reviewer brief (optional copy; the same format is embedded in skills/readback-review)

Model: <reviewer model>
Mode: READ-ONLY. Do not edit files. You may run read-only commands and probes against a copy of the code. No network, no deploys, no pushes.

Scope: the diff `<base>..<head>`. Tier: <T1|T2>. Round: <n>.
Prior findings to re-probe (round 2+ only): <list, or "none">
Gates run by the orchestrator: <command and exit code, one per line>

Task: report correctness gaps only. Skip style, naming and taste.
Look especially for: <domain hunt list from READBACK.md>

You have not been told whether the change is correct or safe. Do not assume it is.

For every finding give:
- Severity: MUST (security hole, data loss, hang, regression, broken behaviour), SHOULD (real but not blocking), or CONSIDER (optional).
- Location: file and line.
- Reproduction: the exact input or command and the observed vs expected result. No reproduction means CONSIDER at most.

End with a count: MUST n, SHOULD n, CONSIDER n.
