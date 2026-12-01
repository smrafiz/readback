# Plan: claim-check gates, test-guard Bash arm, off-switch guard (T2)

Source: `.claude/research-2026-11-30.md` items 1, 3 and 5. Planner: Opus, 2026-12-01, against main `2889842`. Ships as 3 PRs, in this order: PR1 claim-check, PR2 test-guard Bash arm, PR3 off-switch guard.

## Decisions (the person, 2026-12-01)
- Q1: the off check shares test-guard.sh and the `test-guard` name (no install.sh / HOOK_NAMES / rb_offset change). `Hooks off: test-guard` also silences it; documented.
- Q2: the off check asks (PreToolUse) before the call, with an exemption when the person typed `/readback-off` themselves.
- Q3: no Supercharger stand-down for the new Bash arms. Ask Supercharger for exact guard names later.
- Q3 follow-up (Supercharger session, master `18e575cc`, 2026-12-01): no Supercharger guard covers (a) Bash test-file writes or (b) readback's off switch. harness-tamper-guard protects only Supercharger's own files, so PR3 does NOT stand down on the hook-file kind either (row O44 changes: O10 still asks). Supercharger keeps its 4 covers names. It agrees `sc_covers` should treat a missing covers file as "nothing covered": a separate fix (see "sc_covers fallback" below).

- Q4 (the person, 2026-12-01): Supercharger will build its own Bash test-write guard (its release 2). readback ships PR2's Bash arm now as an interim. The arm stands down via `sc_covers <exact name>` once Supercharger lists that name in the covers file. Name (tentative, Supercharger session 2026-12-01): `bash-test-write-guard`; Supercharger will say if it changes. PR2 adds rows: with `sc_reg bash-test-write-guard`, B1 gives —; with `sc_reg test-integrity-guard` only, B1 still asks. The off-switch guard (PR3) stays in readback with no stand-down.
- Order: PR1 → sc_covers fallback fix → PR2 → PR3. PR2 must follow the fallback fix: with the old fallback, the new name would match whenever the Supercharger plugin is on, and the interim arm would wrongly go quiet.

## PR1 outcome (2026-12-01)
PR1 ships as `370b5b0` (Opus R1: 1 MUST fixed; R2: no MUST). A third fix round, which closed the review's leftover gaps, is saved on branch `wip/claim-check-masking`: masked exit codes (`|| true`, `; true`), system-dir-only path strip, quote-aware split, word-end match, more launchers, and the `r_dup_d` test fix. Opus R3, the last round, found 3 MUSTs in it, so the person chose to split it into its own chunk (PR1b), with an Opus plan first:
- R3-1: `rb_tail` calls `rb_is_gate` per segment (about 40 ms each); 40 `&&` segments took 2.03 s against 0.13 s at `370b5b0`. Past about 250 segments the 10 s kill fires and a failing gate cited as 0 passes. Fix: decide gate-ness for all segments in one pass.
- R3-2: `rb_split` reads an unescaped JSON backslash-newline (`\\n`) as a backslash plus `n`, so `cd app && \` + newline + `npm test` hides the gate (claim-check and gate-count).
- R3-3: an unbalanced apostrophe in a comment or heredoc (`# don't skip`) keeps a quote open and swallows the gate.
- R3-4 (SHOULD): `|| exit $?` and `|| { echo FAILED; exit 1; }` are flagged as masked.
- R3-5 (CONSIDER): `$'…'` quoting hides `|| true`. R3-6: `; echo done` now blocks as masked (intended; document it).
- Pre-existing: `npm test & wait` passes (a single `&` is not split).
- Accepted by the design of PR1b's fix 2: an absolute `.venv/bin/pytest` no longer matches row `pytest`.
- PR1b (built 2026-12-01 from docs/plans/claim-check-masking.md): `rb_scan`, one awk pass per command (JSON unescape, quote/comment/heredoc-aware split, gate test, tail verdict), replaces `rb_segs`/`rb_norm`; R3-1..R3-6 each have rows (C50-C120, N22a-h) and mutation rows M38-M52.
- PR1b open items (Opus R1-R3, 2026-12-01; round cap reached, round-3 fixes reverted to the round-2 code): (a) `{ gate & } && echo ok` gives ok, a false block when the reply honestly cites the gate's own failure; the round-3 fix (no separator carry after a group's `&`) failed open on `gate && (x &) && echo`. (b) A row cut to a bare path prefix (`./<script>` → `./`) counts any `./x`; requiring a space broke `./tests/<name>.sh`. Allow the prefix branch when the row has a space or a word char. (c) DONE (docs/plans/claim-check-unknown-rc.md): `unk` blocks a cited 0 when the command's recorded code is a non-zero number not cited. (d) A heredoc inside `$( )` inside `$(( ))` is read as a shift (bash 3.2 rejects the command anyway).

## sc_covers fallback (separate small PR, after PR1)
`sc_covers`'s fallback grep on `"supercharger@…": true` makes every guard name count as covered when the covers file is missing (F1). The covers file is the only source of truth (written at SessionStart per session id, emptied by `/sc off` and `/sc on`). Planned change: no covers file means nothing covered. Writer facts (Supercharger session, master `18e575cc`): the path is always `$HOME/.claude/readback-covers/<id>` (lib-readback-covers.sh:87, ignores CLAUDE_CONFIG_DIR), so readback's `hooks/lib.sh:126` is right. One file per id: the SessionStart payload `session_id`, `$CLAUDE_CODE_SESSION_ID`, and the transcript basename. Ids are sanitised to `A-Za-z0-9-`. It is written only when READBACK.md exists, which is the same condition as `rb_on`. Unverified: that Supercharger's writer (project-config.sh) runs in a plugin-only Supercharger install. Needs its own plan rows; existing rows that expect a stand-down via the plugin fallback must be read first.

## Findings that shape the design (verified by reading)
- F1: `sc_covers`'s fallback grep matches `"supercharger@…": true` for any guard name, so a new name would silence readback whenever the Supercharger plugin is on and no covers file exists. New arms must not call it, except the hook-files kind in PR3 (`harness-tamper-guard`).
- F2: no Supercharger guard covers Bash writes to test files (`test-integrity-guard.sh` matches Edit, MultiEdit, Write only; `test-mask-guard.sh` covers exit masks only).
- F3: `skills/readback-off` runs `readback-toggle.sh off` through the agent's Bash tool, so PR3 needs the person-typed exemption.
- F4: install.sh builds settings from `hooks/hooks.json`; a new matcher group needs only the expected JSON in tests/test-install.sh.
- Transcript shapes: a failed Bash result is `"tool_use_id":"…","type":"tool_result","content":"Exit code 1\n…","is_error":true`; a tool_use is `"type":"tool_use","id":"toolu_…","name":"Bash","input":{"command":"…"`.

## Verified live (2026-12-01, `claude -p --model sonnet`, Claude Code transcript on this machine)
- A failed Bash result: `{"type":"tool_result","content":"Exit code 3","is_error":true,"tool_use_id":"toolu_…"}`. `tool_use_id` comes LAST here; the fixtures put it first. Output follows on the next lines of `content` (`"Exit code 4\nExit code 0"` for `echo "Exit code 0"; exit 4`). The line also has `"toolUseResult":"Error: Exit code 3"`.
- A background run: `{"tool_use_id":"…","type":"tool_result","content":"Command running in background with ID: b3l841dd5. Output is being written to: …"}` with no `is_error`; `toolUseResult` has `"backgroundTaskId"`.
- Two parallel Bash calls: each tool_result is on its own line.

## Unverified (check live before PR3 merges)
- U1: how a person-typed `/readback:readback-off` line appears in the transcript (expected: a user line, not tool_result, not `isMeta`, containing `<command-name>/readback:readback-off`).
- U2: whether `!` shell commands skip PreToolUse.
- U3: in `-p` mode a Bash ask denies rather than hangs.

Row conventions: rc always 0. "ask: X" = stdout has `"permissionDecision":"ask"` and X. "block: X" = `"decision":"block"` and X. `—` = rc 0, empty stdout.

## PR1: claim-check counts only gate commands and checks the cited exit code

Files: `hooks/lib.sh`, `hooks/gate-count.sh`, `hooks/claim-check.sh`, `tests/test-hooks.sh`, `docs/hooks.md`, `docs/enforcement.md`.

Design:
- lib.sh: move gate-count.sh's segment splitting (its lines 12-30) unchanged into `rb_segs CMD` (prints segments, launcher-stripped copies and the text after ` -- `). Add `rb_is_gate CMD`: 0 when a segment starts with an `rb_gates` prefix, or with the fallback runner list when READBACK.md has no gate rows. Also split on a single `|`. gate-count.sh calls `rb_is_gate`; its existing rows pass unchanged.
- claim-check.sh: the awk over the transcript tail keeps `t` and `e` as today and lists Bash tool_use lines after `e` as `id<TAB>escaped command`. Walk newest first; candidates are commands containing the first word of a gate prefix (or a fallback runner word), capped at 20 (`# shortcut: 20 candidates, raise if real transcripts hit it`). The first candidate where `rb_is_gate` is true is the evidence.
- Real rc: the line with `"tool_use_id":"<id>"`. `"is_error":true` → N from the first `Exit code N` (string content or a text array); no number → unknown. No `is_error:true` → 0. No result line → unknown, match step passes (fail open).
- Cited codes: every number from the existing regex `exit( code| status)?[ :=]*-?[0-9]+|exited [0-9]+`. Block when the real rc is known and not among them. Never echo the command text into the JSON.
- Reasons: keep `no command ran after the last edit` when no Bash ran at all (C2, C4, C5, C11, C12, C14, H25, H42c unchanged). New: `no gate command ran after the last edit`; `the reply cites exit A but the last gate command exited B` (A = first cited code).
- `sc_covers claim-evidence-gate` unchanged.

Fixtures: `BL` = Bash id `t3` `ls`, `RL` its result `a.py`; `BF` = result of t2 `"content":"Exit code 1\n1 failed","is_error":true`; `BW` = id `t4` `/x/caveman shrink -- pytest tests/test_a.py`, `RW` ok; `E2` = Edit id `t5`; `BFA` = result of t2 `"content":[{"type":"text","text":"Exit code 1\nx"}],"is_error":true`; `BN` = Bash `npm test`, ok.

| # | Transcript / setup | Reply | Expected |
|---|---|---|---|
| C30 | U E BL RL | `Done. ls exit 0` | block: `no gate command ran after the last edit` |
| C31 | U E B BF | `Fixed, pytest exit 0` | block: `cites exit 0 but the last gate command exited 1` |
| C32 | U E B BF | `Done: pytest exit 1, 1 failed` | — |
| C33 | U E B R BL RL | `Fixed. pytest exit 0` | — |
| C34 | U E BW RW | `Fixed. pytest exit 0` | — |
| C35 | U E B R E2 BL RL | `Fixed. pytest exit 0` | block: `no gate command ran after the last edit` |
| C36 | READBACK.md without gate rows; U E BN + ok | `Fixed. npm test exit 0` | — |
| C37 | same READBACK.md; U E BL RL | `Fixed, exit 0` | block: `no gate command ran` |
| C38 | U E B (no result line) | `Fixed, pytest exit 0` | — |
| C39 | U E B BFA | `Fixed, pytest exit 0` | block: `exited 1` |
| C40 | U E B R + 3000 `ls` Bash lines | `Fixed. pytest exit 0` | —, under 3000 ms |
| C41 | U E B R + 60 × `grep pytest x` | `Fixed. pytest exit 0` | block: `no gate command ran`, under 3000 ms (records the cap) |
| C1-C22, N1-N21j, H25, H42c | unchanged | | unchanged |
| M35 | `cmut`: gate filter replaced by "any Bash" | | C30, C35, C37 fail |
| M36 | `cmut`: rc comparison removed | | C31, C39 fail |
| M37 | `hmut`: `rb_is_gate` drops the ` -- ` tail | | C34 fails |

Docs: docs/hooks.md claim-check bullet and the docs/enforcement.md table row: "only a gate command (READBACK.md gate rows, else a known test runner) run after the last edit counts, and the cited exit code must match its real result". New limits in docs/enforcement.md: honest non-zero citations pass; only 20 gate-like commands are checked.

## PR2: test-guard Bash arm and new skip markers

Files: `hooks/hooks.json`, `hooks/test-guard.sh`, `tests/test-hooks.sh`, `tests/test-install.sh` (expected JSON), `docs/hooks.md`, `docs/enforcement.md`, `hooks/session-start.sh` (Supercharger note).

Design:
- hooks.json: PreToolUse group `{"matcher":"Bash", … test-guard.sh …, "timeout":5}`.
- test-guard.sh `Bash)` branch after `rb_read`: `case "$IN"` prefilter needing one of `rm`, `sed`, `perl`, `>`, `tee`, `mv`, `cp`, `-u`, `--update`, `insta`, `UPDATE_SNAPSHOTS`, `continue-on-error`, else exit 0. `cmd=$(rb_field command)` unescaped like gate-count; `\n` → newline; `rb_segs`. One awk pass prints `verb<TAB>word`: `rm`/`git rm`/`unlink`/`truncate` args → deletes; `sed -i…`/`--in-place`, `perl -i`/`-pi` → edits … in place; `>` → overwrites, `>>` → appends to (anywhere in the segment; ignore `>&` and `/dev/null`); `tee` args → overwrites; `mv` source → moves, last arg → overwrites; `cp` last arg → overwrites. Each word goes through `tpath` (the existing test-path `case` moved into a function, reused by the Edit arm; also accepts bare dirs `tests`, `test`, `__tests__`, `spec`). Printed path via `tr -cd 'A-Za-z0-9._/ -'`.
- Snapshots: `-u`, `--update`, `--updateSnapshot`, `--update-snapshots` only in a segment whose launcher-stripped first word is `jest`, `vitest`, `playwright` or `(npm|pnpm|yarn|bun) (run )?test`; `cargo insta accept` and `cargo insta test --accept` always; `(^|[;&| ])UPDATE_SNAPSHOTS=(1|true)` on the raw command.
- CI: a Bash segment writing a `.github/workflows/` path with `continue-on-error` in the command asks. Edit arm, before the `*.md` exit: `.github/workflows/*.y*ml` whose new text has more `continue-on-error:[[:space:]]*true` than the old asks `sets continue-on-error: true`.
- Messages: `readback: this command <verb> <path>. Tests are the contract: confirm only if a person asked for this test change.`; `readback: this command updates test snapshots (<flag>). …`
- No `sc_covers` in the Bash arm; the Edit arm keeps `sc_covers test-integrity-guard`.
- Skip regex: `S` gains `|\.(fixme|skipIf)\(|@?pytest\.(mark\.)?xfail`; new `ST='(^|[^A-Za-z0-9_$.])(it|test|describe)\.todo\('` counted like `SX` (separate grep, BSD speed); `PS` gains `|xfail|todo\(|fixme\(`.

Payload helper: `bsh() { printf '{"hook_event_name":"PreToolUse","tool_name":"Bash","tool_input":{"command":"%s"}}' "$1"; }`, plus `grb CMD EXPECT` via `grow`.

| # | Input | Expected |
|---|---|---|
| B1 | `rm tests/test_a.py` | ask: `deletes tests/test_a.py` |
| B2 | `git rm -q tests/test_a.py` | ask: `deletes tests/test_a.py` |
| B3 | `rm -rf tests` | ask: `deletes tests` |
| B4 | `sed -i '' '/assert/d' tests/test_a.py` | ask: `edits tests/test_a.py in place` |
| B5 | `sed -i.bak s/x/y/ src/a.test.js` | ask: `edits src/a.test.js in place` |
| B6 | `perl -pi -e 's/assert//' tests/test_a.py` | ask: `edits tests/test_a.py in place` |
| B7 | `echo pass > tests/test_a.py` | ask: `overwrites tests/test_a.py` |
| B8 | heredoc `cat > tests/test_a.py <<'EOF'` / `pass` / `EOF` | ask: `overwrites tests/test_a.py` |
| B9 | `echo pass \| tee tests/test_a.py` | ask: `overwrites tests/test_a.py` |
| B10 | `echo 'pytestmark = 1' >> tests/conftest.py` | ask: `appends to tests/conftest.py` |
| B11 | `mv tests/test_a.py /tmp/` | ask: `moves tests/test_a.py` |
| B12 | `cp /tmp/x.py tests/test_a.py` | ask: `overwrites tests/test_a.py` |
| B13 | `cd sub && rm tests/test_a.py` | ask: `deletes tests/test_a.py` |
| B14 | `/x/caveman shrink -- rm tests/test_a.py` | ask: `deletes tests/test_a.py` |
| B15 | `npx jest -u` | ask: `updates test snapshots (-u)` |
| B16 | `npm test -- -u` | ask: `(-u)` |
| B17 | `jest --updateSnapshot` | ask: `(--updateSnapshot)` |
| B18 | `npx playwright test --update-snapshots` | ask: `(--update-snapshots)` |
| B19 | `cargo insta accept` | ask: `(cargo insta accept)` |
| B20 | `UPDATE_SNAPSHOTS=1 npm test` | ask: `(UPDATE_SNAPSHOTS=1)` |
| B21 | `vitest run -u` | ask: `(-u)` |
| B22 | `/x/caveman shrink -- npx jest -u` | ask: `(-u)` |
| B23 | `sed -i 's/continue-on-error: false/continue-on-error: true/' .github/workflows/ci.yml` | ask: `continue-on-error: true` |
| B24 | `rm "tests/test_a.py"` | ask: `deletes tests/test_a.py` |
| B25 | `rm tests/a\"b_test.go` | ask, and `jvalid "$OUT"` |
| B26 | Edit `.github/workflows/ci.yml` `continue-on-error: false` → `true` | ask: `sets continue-on-error: true` |
| B40-B60 | each —: `cat tests/test_a.py`; `grep -rn assert tests/`; `pytest tests/test_a.py -q`; `sed -n 1,20p tests/test_a.py`; `cp tests/test_a.py /tmp/a.py`; `git diff tests/`; `pytest tests/ > /tmp/log 2>&1`; `cat tests/test_a.py > /tmp/out`; `rm -rf node_modules /tmp/x src/contest.py`; `sed -i 's/a/b/' src/a.py`; `git add -u && sort -u x`; `set -u; npm update`; `grep -rn -- --updateSnapshot docs/`; `echo rm tests/test_a.py`; `rm tests/README.md`; `git log -- tests/`; `ls tests > /dev/null`; `jest --ci`; `grep -n continue-on-error .github/workflows/ci.yml`; `cat tests/a.test.js \| head`; Edit ci.yml adding only `runs-on: x` | — |
| B61 | B1 with `READBACK_HOOKS=0` | — |
| B62 | empty command | — |
| B63 | B1 with `sc_reg test-integrity-guard`, and with the Supercharger plugin enabled | ask: `deletes` |
| B64 | Edit arm G14 setup | — (Edit still stands down) |
| B70 | 64 KB of `rm a; ` | —, under 2000 ms |
| B71 | heredoc to tests/test_a.py, ~500 KB of `assert x` (payload < 512 KB) | ask: `overwrites`, under 3000 ms |
| B72 | `ls` | —, under 1000 ms |
| G80 | `test_a.py` `def test_a():` → `@pytest.mark.xfail\ndef test_a():` | ask: `adds 1 skip marker(s)` |
| G81 | `test_a.py` `x = 1` → `pytest.xfail(\"flaky\")` | ask: `adds 1 skip marker(s)` |
| G82 | `a.test.js` `it(\"a\", f)` → `it.todo(\"a\")` | ask: `adds 1 skip marker(s)` |
| G83 | `a.test.ts` `test(\"a\", f)` → `test.todo(\"a\")` | ask: `adds 1 skip marker(s)` |
| G84 | `a.spec.ts` `test(\"a\", f)` → `test.fixme(\"a\", f)` | ask: `adds 1 skip marker(s)` |
| G85 | `a.test.ts` `it(\"a\", f)` → `it.skipIf(isCI)(\"a\", f)` | ask: `adds 1 skip marker(s)` |
| G86 | `a.test.ts` `describe(\"a\", f)` → `describe.skipIf(isCI)(\"a\", f)` | ask: `adds 1 skip marker(s)` |
| G87 | `todo.test.js` `x = 1` → `store.todo(\"milk\")` | — |
| G88 | `test_a.py` `x = 1` → `xfail_count = 1` | — |
| G89 | `a.test.js` `x = 1` → `// it.todo(\"later\")` | — |
| G90 | `test_a.py` `x = 1` → `msg = \"@pytest.mark.xfail\"` | — |
| G91 | ~500 KB `it.todo(a); ` in `a.test.js` | ask: `skip marker`, under 3000 ms |
| M38 | `gmut`: xfail removed from S | G80, G81 fail |
| M39 | `gmut`: ST removed | G82, G83 fail |
| M40 | `gmut`: PS without the new terms | G80 fails |
| M41 | `gmut`: wrapper tail unused in the Bash arm | B14, B22 fail |
| M42 | `gmut`: `-u` not gated by runner | B50, B51 fail |
| M43 | `gmut`: `tpath` always 0 | B40-B60 fail |
| I-rows | expected JSON gets the Bash group | I31/I32 and merge rows pass |

Docs: docs/hooks.md test-guard bullet (Bash deletes, writes, in-place edits, snapshot updates, CI continue-on-error; in `-p` the ask denies). docs/enforcement.md: event "PreToolUse (Edit, MultiEdit, Write, Bash)"; limits: `python -c open(...)`, `dd`, `git checkout -- tests/`, custom `npm run test:update`, a heredoc body line that looks like `rm tests/x`. Supercharger note and session-start: "test-guard's edit check stands down; its Bash check still runs".

## PR3: off-switch guard (in test-guard.sh, `test-guard` name)

Files: `hooks/test-guard.sh`, `tests/test-hooks.sh`, `docs/hooks.md`, `docs/enforcement.md`.

Design: an off check runs first in both arms, before the `*.md` exit, and classifies:
- Bash: `readback-toggle(\.sh)?["']?[[:space:]]+off` → "readback-toggle off"; `readback-off(/|["' ]|$)` with a write verb (`touch`, `mkdir`, `tee`, `cp`, `mv`, `ln`, `>`) → "readback-off flag"; `rm`/`git rm` of `READBACK.md`, `./READBACK.md`, `$PROJ/READBACK.md` → "deletes READBACK.md"; `disableAllHooks"?[[:space:]]*[:=][[:space:]]*true` → "disableAllHooks"; `claude plugin (disable|uninstall) readback` → "plugin disabled"; a write verb on `.claude/hooks/readback/` or `plugins/cache/…readback…/hooks/` → "readback hook files".
- Edit/MultiEdit/Write: path under `*/readback-off/*` → "readback-off flag"; under `*/.claude/hooks/readback/*` or `$CLAUDE_PLUGIN_ROOT/` → "readback hook files"; `settings.json`/`settings.local.json` under `.claude/` or the config dir: count new vs old (disk for Write) of `"disableAllHooks":\s*true`, `READBACK_HOOKS`, `"readback@…":\s*false`, and old vs new of ` #readback` (reuse the `stream` temp files); `READBACK.md` whose new text has more `^\|[[:space:]]*Hooks off[[:space:]]*\|[[:space:]]*[^|[:space:]]` rows → "Hooks off row".
- Exemption: read the transcript tail like claim-check; the last line that is `"type":"user"`, not a `tool_result`, not `"isMeta":true`. If it contains `readback-off` or `readback-toggle`, stay silent.
- No kind stands down (Q3 follow-up): harness-tamper-guard does not cover readback's files.
- Message: `readback: this <command|edit> turns readback off (<kind>). Only the person should do that: confirm only if they asked for it.`

| # | Input | Expected |
|---|---|---|
| O1 | Bash `bash /x/scripts/readback-toggle.sh off` | ask: `turns readback off (readback-toggle off)` |
| O2 | Bash `bash ~/.claude/scripts/readback-toggle.sh off --global` | ask: `(readback-toggle off)` |
| O3 | Bash `/x/caveman shrink -- bash /x/readback-toggle.sh off` | ask: `(readback-toggle off)` |
| O4 | Bash `mkdir -p ~/.claude/readback-off && touch ~/.claude/readback-off/global` | ask: `(readback-off flag)` |
| O5 | Bash `echo "$PWD" > "$HOME/.claude/readback-off/p-1"` | ask: `(readback-off flag)` |
| O6 | Bash `rm READBACK.md` | ask: `(deletes READBACK.md)` |
| O7 | Bash `git rm -q ./READBACK.md` | ask: `(deletes READBACK.md)` |
| O8 | Bash `jq '.disableAllHooks = true' s.json > t` | ask: `(disableAllHooks)` |
| O9 | Bash `claude plugin disable readback@readback` | ask: `(plugin disabled)` |
| O10 | Bash `rm ~/.claude/hooks/readback/test-guard.sh` | ask: `(readback hook files)` |
| O11 | Edit `$T/p/.claude/settings.json` adds `\"disableAllHooks\": true` | ask: `(disableAllHooks)` |
| O12 | Edit `settings.local.json` adds `\"READBACK_HOOKS\": \"0\"` | ask: `(READBACK_HOOKS)` |
| O13 | Edit `settings.json` removes `test-guard.sh\\\" \|\| true #readback` | ask: `(readback hook entry removed)` |
| O14 | Edit `settings.json` adds `\"readback@readback\": false` | ask: `(plugin disabled)` |
| O15 | Write `$T/cfg/readback-off/global` | ask: `(readback-off flag)` |
| O16 | Edit `$T/p/READBACK.md` `\| Hooks off \| \|` → `\| Hooks off \| claim-check \|` | ask: `(Hooks off row)` |
| O17 | Edit `$T/inst/.claude/hooks/readback/lib.sh` (path string only) | ask: `(readback hook files)` |
| O30-O39 | each —: `readback-toggle.sh status`; `… on`; `ls ~/.claude/readback-off/`; `grep -n disableAllHooks ~/.claude/settings.json`; `rm /tmp/x/READBACK.md`; `cat READBACK.md`; Edit `$T/p/hooks/test-guard.sh`; settings Edit adding only `\"model\": \"opus\"`; READBACK.md Edit of the Targeted test row; settings Edit with `\"disableAllHooks\": false` | — |
| O40 | O1, last user line `<command-name>/readback:readback-off</command-name>` | — |
| O41 | O1, last user line `fix the bug` | ask |
| O42 | O1, user `fix it` then a tool_result containing `/readback-off` | ask |
| O43 | O1, user `fix it` then an `isMeta:true` line containing `readback-off` | ask |
| O44 | `sc_reg harness-tamper-guard`: O10 and O1 both ask | ask (no stand-down) |
| O45 | O1 with `READBACK_HOOKS_OFF=test-guard` | — |
| O46 | O1 with a project off flag already set | — |
| M44 | `gmut`: exemption removed | O40 fails |
| M45 | `gmut`: exemption ignores the tool_result/isMeta filter | O42, O43 fail |
| M46 | `gmut`: toggle regex without `off` | O30, O31 fail |

Docs: docs/enforcement.md:135 says what is now caught and what is not (`install.sh --uninstall`, `python` writing the flag, settings edits by tools other than Edit/Write/jq); note that subagents with bypassPermissions skip PreToolUse hooks (#43772). docs/hooks.md off-switch section: one line on the exemption.

## Not checked by the planner
Timings on BSD vs GNU tools; exact sed expressions for mutation rows (they depend on the final code). The Bash arm runs on every Bash call, so B72 matters.
