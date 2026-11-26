# Plan: `/readback` entry point and scripted tier (T2)

Tier: T2 (decides how much review a change gets; a wrong T0 skips review). Planner: Claude, 2026-11-26. Not reviewed yet.

## Problem
- Six skills to learn; the user must know which to call and in what order.
- readback-tier tells the agent to re-run ~12 greps and re-derive the tier by hand every time. That is tokens spent on work a script does exactly.

## Decisions
- New `scripts/readback-tier.sh [target]`: deterministic tier. Reads the path map from `READBACK.md`, runs the existing grep triggers from readback-tier steps 2-6, prints the existing "Output format" block. Plain bash + grep/sed, no python/jq, bash 3.2 safe, fail closed on a doubt (cannot read map, cannot find base → print T1 and say why, never T0).
- Script only raises or sets from rules already in readback-tier. No new trigger, no new tier rule. The skill keeps the steps as the spec; script is the executable form. A test pins script output against each documented trigger.
- New skill `readback` (`/readback:readback`): runs the script, then follows the printed process line: T0 gates only; T1 gates then one `readback-review`; T2 `readback-plan` first. It calls the existing skills, it does not copy their text.
- Diff-size is NOT a tier input. Size does not predict risk; path and triggers do. (Changed from the earlier idea.) Size may only pick the reviewer model for T1 (small = mid-tier), already allowed by the rule.
- Report line `Tokens: <n>` is deferred: the harness does not give a hook or script the session token count, so it cannot be exact. Not building an estimate.
- Existing six skills stay callable; `/readback` is the front door, the rest are the steps.

## Files
| File | Change |
|---|---|
| `scripts/readback-tier.sh` | new, ~80 lines |
| `skills/readback/SKILL.md` | new, short; calls script and the other skills |
| `skills/readback-tier/SKILL.md` | step 1 points to the script; grep block stays as spec |
| `tests/test-tier.sh` | new; temp git repo per row; wired into `.github/workflows/test.yml` |
| `README.md`, `install.sh`, manifest | list the new skill |

## Test rows (each must fail without the script's rule)
- docs-only diff → T0; src file → T1; auth path from map → T2.
- each trigger (regex, timeout, exemption, concurrency, shared state) raises T1 → T2.
- deleted test under a T0 path → T1.
- no `READBACK.md` → exit non-zero, message names the template, no tier printed.
- no merge-base → T1 plus reason (fail closed).
- map line with odd spacing, CRLF, and a path containing a space.
- untracked new file counts. Output matches the documented block byte for byte.

## Open (blocks building)
- FOUND: the `Tier map` cell in `templates/PROJECT.md` is free text (`T2: \`auth/**\`, ...; T0: \`docs/**\`; else T1`), inside a markdown table. Parseable only if the format is fixed: `Tn:` followed by backticked globs, `;`-separated, `else Tn`. Decision needed: (a) require exactly that format and have the script fail closed (print T1 + "map unparsable") on anything else, or (b) add a machine-readable block to `READBACK.md`. Recommend (a): no new file format, `readback-init` already writes the cell, so it can write the strict form.
- Glob semantics: `**` any depth, `*` within a segment, trailing `/` = prefix. Document in PROJECT.md; no other dialect.

## Risks
- Script drifts from the skill's grep list. Mitigation: test row per documented trigger; one source list in the script, skill links to it.
- Wrong T0 skips review. Mitigation: fail closed, and only raise.

## Amendments after review R1 (Opus, read-only; its reproductions not yet re-run by the orchestrator)
Doubt never prints a tier lower than the rules give. In doubt: print T2, or exit non-zero with no tier. Never T1/T0 as a fallback (replaces "fail closed to T1" above).
- M1 unparsable map, no merge-base, empty diff, target == HEAD, missing ref, shallow clone, size cap hit → exit non-zero, no tier, reason printed. Default target `@{upstream}`, else `origin/<default>`; never HEAD itself.
- M2 `readback-init` is in scope: it writes the strict cell and moves its `file:line` note to another column; parser reads column 3 only and takes the first `T<n>:` group list. Empty cell = error (never fall back to the Example column).
- M3 triggers scanned in untracked files too (`git diff --no-index /dev/null <f>`).
- M4 `--no-renames` (tier both old and new path); deletions counted.
- M5 `git -c core.quotePath=false`, NUL-separated (`-z`) file lists; rows for spaces and non-ASCII on both file and map glob.
- M6 own glob matcher: glob → anchored ERE (`**`→`.*`, `*`→`[^/]*`, trailing `/` → prefix), `set -f`, split map on `,`/`;` only. Highest tier among all matching globs wins.
- M7 strip `\r`; accept only `T[012]`; anything else = unparsable. Test checks the correct high tier, not just "parses".
- M9 any removed line in an existing test file → T1 at least (covers loosened assertions); skipped-test markers → T1. Script output ends with a fixed line: "Grep cannot see input loops or state machines: read the diff for them." The `/readback` skill must not drop that step.
- M10 per-project `Escalation triggers` row is prose, so the script cannot honour it: if the cell is non-empty, print its text and run the defaults as a floor only; the skill tells the agent to apply the custom triggers by reading.
- S3 decision: a trigger in a T0 file raises it to T2 only if the file is not a test or docs path; in a test path it is reported, tier stays T0/T1. (State this in readback-tier too.)
- S4 `--min T<n>` input: a person's raise survives a re-run; never lowers.
- S5 map in CLAUDE.md/AGENTS.md: read the same table there, or exit non-zero naming where it looked.
- S6 `file:line` via hunk headers; `<test paths>` = the map's T0 globs plus common test filename patterns.
- S7 no size cap on the trigger scan; no sourcing of lib.sh's `rb_read`.
- C1 changed-line filter uses `grep -v '^+++ \|^--- '`, fixing the `++i` / `--` blind spot in the spec too. C2 submodule path = doubt case. C4 `else T0` allowed but printed as a warning.
- Added test rows: all of the reviewer's missing-rows list (skip markers, weakened test, untracked trigger, rename out of T2, deleted T2 file, quoted paths, glob cases, overlap, unparsable map + T2 path, init-format map, empty cell, CRLF, empty diff / target == HEAD / missing ref / shallow, custom triggers row, T0 + trigger, `--min` kept). macOS /bin/bash 3.2 row in CI.

## Not doing
- Auto-spawning reviewers from a hook. The skill does it, so a person still sees each step.
- Size-based tiering, token estimates, new rules.
