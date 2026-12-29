# Reference

## What's in the box

| File | What it does |
|---|---|
| [rules/readback.md](../rules/readback.md) | The always-loaded rule |
| [skills/readback](../skills/readback/SKILL.md) | Front door: run the tier script, then the steps that tier needs |
| [scripts/readback-tier.sh](../scripts/readback-tier.sh) | Deterministic tier from the `READBACK.md` path map and the grep triggers; no tier on any doubt |
| [skills/readback-tier](../skills/readback-tier/SKILL.md) | The tier rules the script implements, grep triggers and probe selectors |
| [skills/readback-plan](../skills/readback-plan/SKILL.md) | Write the literal test table before a T2 build |
| [skills/readback-review](../skills/readback-review/SKILL.md) | Build the read-only brief and run one fresh review round; probe lists in [PROBES.md](../skills/readback-review/PROBES.md) |
| [skills/readback-triage](../skills/readback-triage/SKILL.md) | Re-run MUST reproductions, sort findings, apply caps |
| [skills/readback-handoff](../skills/readback-handoff/SKILL.md) | Write the note that starts the next session clean |
| [skills/readback-init](../skills/readback-init/SKILL.md) | Draft `READBACK.md` from the repo's own files; never overwrites, never runs a command it finds |
| [agents/](../agents/) | Three Claude Code agents: a reviewer with no tool to write with, a planner and a builder (plugin, or `install.sh`; not `--agents`) |
| [hooks/](../hooks/hooks.json) | Four plain-bash hooks (plugin, or `install.sh`): test integrity, evidence before "done", repeated gate failures, and the session-start rule load. See [hooks.md](hooks.md) |
| [templates/](../templates/) | `READBACK.md` template, reviewer brief, issues list, replay log |
| [replay.md](replay.md), [scripts/](../scripts/) | Measure readback on your own bug history |
| [enforcement.md](enforcement.md) | Rulesets, CODEOWNERS, a read-only reviewer agent and deny rules |
| [deferred.md](deferred.md) | Ideas not built yet, and the evidence that would bring each back |
| [WORKFLOW.md](../WORKFLOW.md) | The full workflow, cost shape and evidence |

## Skills

The plugin adds nine skills: `/readback:readback` (the front door: it sets a risk level for the change, then calls the others), `/readback:readback-tier`, `/readback:readback-plan`, `/readback:readback-review`, `/readback:readback-triage`, `/readback:readback-handoff`, `/readback:readback-init`, and the off and on switch (`/readback:readback-off`, `/readback:readback-on`). With `install.sh` the names have no prefix, for example `/readback-plan`.

After a review round, `/readback:readback-triage` re-runs each MUST reproduction, applies the round caps and writes the issues list. For a T2 change, start with `/readback:readback-plan`.
