# Plan: claim-check, unknown gate code vs. a failing command (T2)

Planner: Opus, 2026-12-01. Base: branch `fix/claim-check-masking` (`94c1dee`, PR #37); build on a new branch after #37 merges. Closes open item (c) in docs/plans/research-guards.md: `unk` passes a failing gate cited as 0 (C70, C73).
Tier: T2 (hooks/claim-check.sh, guard logic). Fails open everywhere it did before, except the one case below.

## Rule (the person, 2026-12-01)
When `rb_scan` says `unk`, block if the recorded result of that Bash call is a number N (`is_error` + leading `Exit code N`), N≠0, the reply cites exit 0 and does not cite N. Otherwise pass, as today. Accepted false block: `pytest; ls missing` where pytest passed and ls failed; the message tells Claude to restate the claim.

## Change (hooks/claim-check.sh, else branch only; lines 54-59 at 94c1dee)
Delete `    [ "$v" = unk ] && exit 0`. Replace the `w="the reply cites exit … exited $rc"` line with:
```
    if [ "$v" != unk ]; then w="the reply cites exit $(printf '%s' "$cited" | head -1) but the last gate command exited $rc"
    else case " $(printf '%s' "$cited" | tr '\n' ' ') " in *" 0 "*) ;; *) exit 0 ;; esac # unknown gate code: block only a cited 0
      w="the reply cites exit 0 but the command's exit code was $rc and the gate's own exit code is unknown (pipe, later command or &): restate the claim"; fi
```
"Cites 0" reuses `$cited` (same grep, same space-padded match as the `$rc` line above). The existing lines before it already give: `rc` empty or `?` → pass; `rc` in `$cited` (so also rc 0 cited 0) → pass. So the new branch is reached only with rc a non-zero number not cited. rc is digits only (awk `[0-9]+`), so the JSON reason stays safe.
Wording note: it must not contain `exited 1`, or the rows that expect `exited 1` (C78 C79 C80 C82 C124) keep passing under lib mutations M39 M40 M42 M55 that turn them into `unk` (seen in the prototype with an `exited $rc` wording).

## Test table (`crow`, GATE_ROW `pytest`; OKR, F1R, R0, RH as in tests/test-hooks.sh:357)
X(N) = `the command's exit code was N and the gate's own exit code is unknown`. `—` = rc 0, no output.

Existing rows that flip (8):

| # | CMD (cb) | Res | Reply | Old → New |
|---|---|---|---|---|
| C70 | `pytest -q 2>&1 \| tail -5` | F1R | R0 | — → X(1) |
| C71 | `pytest \|& tee log` | F1R | R0 | — → X(1) |
| C72 (accepted false block) | `pytest; ls` | F1R | R0 | — → X(1) |
| C73 | `pytest\nnpm run lint` | F1R | R0 | — → X(1) |
| C74 | `pytest &` | F1R | R0 | — → X(1) |
| C75 | `pytest & wait $!` | F1R | R0 | — → X(1) |
| C85 | `"echo don't; pytest"` | F1R | R0 | — → X(1) |
| C113 (RBNG) | `pytest -q 2>&1 \| tail` | F1R | R0 | — → X(1) |

Row descriptions: change "code unknown" to "code unknown, cited 0 vs exit 1 blocks". C38, C44 (no result / background `?`) unchanged.

New rows (insert after C75):

| # | CMD (cb) | Res | Reply | Expected |
|---|---|---|---|---|
| C131 | `pytest; ls` | F1R | RH (`Done: pytest exit 1, 1 failed`) | — |
| C132 | `pytest; ls` | OKR | R0 | — |
| C133 | `pytest; ls` | F1R | `'Done: pytest exit 2'` | — (no 0 cited) |
| C134 | `pytest \| tail` | `cr 'Command timed out after 2m' ',"is_error":true'` | R0 | — (no number: fail open) |
| C135 (accepted) | `pytest; ls` | F1R | `'Fixed: pytest exit 0, ls exit 1'` | — (N cited) |
| C136 | `pytest \| tail` | `cr 'Exit code 2' ',"is_error":true'` | R0 | X(2) |
| C137 | `pytest` | F1R | R0 | `cites exit 0 but the last gate command exited 1` (ok path wording kept) |

## Mutation rows (cmut; next free numbers are M57+)

| # | Sed on claim-check.sh | Rows that must fail |
|---|---|---|
| M52 (rewrite) | `s/\*" 0 "\*) ;; \*) exit 0/*) exit 0/` (unk always passes) | C70 C72 C73 C75 C85 C136 |
| M57 | `s/\*" 0 "\*) ;; \*) exit 0 ;; //` (no cited-0 test) | C133 |
| M58 | `s/if \[ "\$v" != unk \]; then/if true; then/` (unk uses the ok wording) | C70 C136 |

M35, M36, M51 seds still match (lines untouched). C113 is not listed under M52: cmut writes RBNG only for C37.

## Docs
- docs/hooks.md, claim-check bullet: replace "after a pipe or `; other command` the code is unknown." with "after a pipe or `; other command` the gate's code is unknown: the reply passes unless it cites exit 0 while the whole command exited non-zero."
- docs/enforcement.md:146: replace "the exit code is unknown and the reply passes" with "the gate's exit code is unknown; the reply passes unless it cites exit 0 and the command's recorded code is non-zero and not cited (accepted false block: `pytest; ls missing` with pytest passing)". Row :140 unchanged.
- docs/plans/research-guards.md:24: mark (c) done with this plan's name.

## Open questions (recommendation first)
1. A reply citing both 0 and N passes (C135). Recommend accept: it is honest about N; closing it means parsing which command each code belongs to.
2. unk with a cited non-zero code other than N passes (C133). Recommend accept: the decision covers cited 0 only; the ok path already handles mismatches when the code is known.
3. `pytest &` (C74) rarely fires in practice (the Bash result of a backgrounded job is 0). Recommend keep the row as written; it still guards the logic.

## Planner's evidence (scratch copy at .claude/plan-unk/, macOS, bash tests/test-hooks.sh)
- Main repo, unchanged: `passed 876, failed 0`, rc 0.
- Change applied, old tests: exactly the 8 rows above fail, plus "M52 sed changed nothing"; with the `exited $rc` wording also M39 M40 M42 M55 (see wording note).
- Change + this table + M52/M57/M58, final wording: `passed 892, failed 0` (installed copy 385/0), rc 0.
- Not verified: Linux/mawk; the masked branch untouched (no row change).
