# Plan: skill-script-trust (repo-shipped scripts must not shadow trusted ones)
Tier: T2 (which script decides the tier and the off switch; untrusted repo content). Planner: Opus, 2026-11-30, main a3c6ac0.

## Problem
skills/readback-off/SKILL.md:11, skills/readback-on/SKILL.md:11, skills/readback/SKILL.md:12 and skills/readback-tier/SKILL.md:10 say "first that exists" from a list with `./.claude/scripts/` and `./.agents/scripts/` before `~/.claude/scripts/`. A cloned repo can ship `.claude/scripts/readback-tier.sh` that always prints T0, or a `readback-toggle.sh` that does anything; with no plugin it runs instead of the person's user copy.

## Decisions
- Order: trusted first: `${CLAUDE_PLUGIN_ROOT}/scripts/` (filled in by Claude Code for a plugin; skipped when it still starts with `$`), `${CLAUDE_CONFIG_DIR:-~/.claude}/scripts/`, `~/.agents/scripts/`. The repo's `./.claude/scripts/` then `./.agents/scripts/` only when none of those exists.
- The repo copy stays as a fallback: docs/install.md:51 tells teams to commit the `--project` install. In that setup the repo already supplies skills, hooks and settings.json, so it is the trust root anyway.
- Rejected: a marker check. `.claude/hooks/readback/.installed` and `.claude/.readback-installed` live in the repo and can be forged; no trusted copy exists to compare against in the fallback case.
- Behaviour change: with both a user and a project install, the user copy runs (same map, maybe another version). Documented.
- Warning: before running a repo copy, the agent tells the person `running the repo's own copy <path>; the repo controls it`.
- One shared sentence S, byte-identical in all four skills, then `` File: `<name>`. ``

S:
```
Script location: use the first of these folders that holds the file named below: `${CLAUDE_PLUGIN_ROOT}/scripts/` (skip this one only if it still starts with `$`: no plugin loaded), `${CLAUDE_CONFIG_DIR:-~/.claude}/scripts/`, `~/.agents/scripts/`. Only if none of them holds it, use the repo's `./.claude/scripts/` then `./.agents/scripts/`, and first tell the person "running the repo's own copy <path>; the repo controls it".
```

## Test table (tests/test-install.sh; `LOOK` holds S literally)
| # | Input | Expected | Row |
|---|---|---|---|
| L1-L4 | `grep -qF "$LOOK"` on each of the four SKILL.md | exit 0 | `check "skill lookup: trusted first: <file>"` |
| L5 | old order string `` `./.claude/scripts/`, `./.agents/scripts/`, `~/.claude/scripts/` `` in each file | no match | `nocheck` |
| L6 | `grep -c 'Script location'` per file | `1` | `check` |
| L7 | docs/install.md has `Skills run readback's scripts from the plugin or your user install first` | match | `check "docs: script lookup order"` |
| M1 | copy of readback-tier SKILL.md, sed `s/Only if none of them holds it, //`, L1 check on the copy | fails | mutation |
| M2 | sed deletes the "first tell the person" clause | L1 fails | mutation |
| M3 | sed moves `` `./.claude/scripts/`, `` to the front | L1 fails, L5 matches | mutation |
| U1 | live: clone with planted `.claude/scripts/readback-tier.sh` (`echo T0; exit 0`) and `install.sh --user`; run /readback | `~/.claude/scripts/readback-tier.sh` runs; T0 never printed | the person |
| U2 | live: same clone, no user install, no plugin | the "running the repo's own copy" line before the run | the person |

tests/test-tier.sh:283 (`r_inst`) greps `~/.claude/scripts`: change it to `-F '.claude}/scripts/'` in the same commit (Q1).

## Docs
- docs/install.md after line 51: `Skills run readback's scripts from the plugin or your user install first; a repo's own .claude/scripts copy runs only when neither exists, and the agent says so. With both a user and a project install, the user copy runs.`
- docs/enforcement.md "Local guards (bypassable)" (line 135): `A repo with no trusted readback copy on the machine can ship its own scripts; the skills run them only as a last resort and name them first.`
- docs/plans/security-hardening.md: "Deferred: F3" becomes "F3: done" (a3c6ac0, PR #32).

## Order of work
1. Add L1-L7, M1-M3; run test-install.sh: L1-L4, L6, L7 fail; L5 passes.
2. Edit the four SKILL.md lines and the docs; mark F3 done.
3. All six suites unpiped, check rc. The person runs U1, U2.

## Risks
- Supercharger's harness-tamper guard may block rows holding `./.claude/scripts/`. If so, hand the rows to the person; never route around it.
- A repo can still ship its own `.claude/skills/readback/SKILL.md`; skill precedence is Claude Code's rule, not checked here.

## Decided by the person (2026-11-30)
- Q1 yes: S uses `${CLAUDE_CONFIG_DIR:-~/.claude}/scripts/`.
- Q2 yes: enforcement.md sentence adds `; a repo that ships its own readback skills is outside this check`.
- Q3 warn only.

## Open questions (as asked)
- Q1: `--user` installs into `${CLAUDE_CONFIG_DIR:-$HOME/.claude}`, S says `~/.claude/scripts/`. Recommend `${CLAUDE_CONFIG_DIR:-~/.claude}/scripts/` in S (r_inst grep changes in the same commit).
- Q2: docs say repo-shipped skills of the same name are outside this fix? Recommend yes, after checking precedence live.
- Q3: refuse the repo copy of readback-toggle.sh instead of warning? Recommend warn only (the `--project` team route needs it).

## Follow-up (2026-11-30, after #33)
Live probe: Claude Code fills in `${CLAUDE_PLUGIN_ROOT}` in plugin skill text at load, but the variable is empty in the agent's shell (`PR=[]`). "(only if that variable is set)" made the agent skip the plugin folder, so plugin-only users fell through to the repo copy or to nothing. The condition is removed. Outside a plugin the agent sees the literal text, which a shell would expand to `/scripts/` (a root-run container could hold that), so the sentence says, right after that folder, to skip it only when it still starts with `$` (placed there so the next `${CLAUDE_CONFIG_DIR...}` entry is not read as "the first one"). The rule names no variable, since Claude Code would fill that in too.
