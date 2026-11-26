# Plan: readback hooks + readback-init (T2)

Tier: T2 (hooks parse untrusted JSON and repo files; they ask or block). Planner: Opus, 2026-11-26.
Supercharger-side work is deferred by the user; readback's hooks are the primary path.

## Decisions
- Hooks act only when `READBACK.md` exists at `${CLAUDE_PROJECT_DIR:-$PWD}` and `READBACK_HOOKS` is not `0`.
- test-guard has its own 512 KB input cap (1 MB took 4.6 s on ubuntu CI) (exit 0 above it) so counting fits the 5 s timeout. It counts per whole line with `grep -oE | wc -l` over temp files (BSD awk `gsub`/`match` is quadratic on one long line; no line cutting, so no marker is split); the skip regex is counted as two greps because one joined alternation is ~5x slower in BSD grep. The test-path filter matches the lowercased path (Java/PHP `Test` suffixes stay case-sensitive); gate-count unescapes `\"` and `\\` in the command before matching (text only, never run); it exits 0 on a command over 4096 chars; the other caps are 8 MB. The identifier-plus-comma skip form (`xit(name, f)`) applies only to .js/.jsx/.ts/.tsx/.mjs/.cjs/.mts/.cts files (extension match is case-insensitive).
- Plain bash + grep/sed/awk only (no python, no jq). macOS /bin/bash 3.2 and Linux bash.
- Fail open: every hooks.json command is `bash "${CLAUDE_PLUGIN_ROOT}/hooks/X.sh" || true`; scripts use `set -u`, no `-e`; print at most one JSON object at the end; anything unexpected exits 0 silently (stdin > 8 MB, empty field, non-regular transcript, unwritable state dir). Output strings are constants; the only interpolated value is the file basename taken verbatim from the already-escaped JSON `file_path`.
- Each hook stands down when Supercharger runs the matching guard (per-guard detection below).
- install.sh does not register hooks (would need a JSON merge into settings.json). Hooks are plugin-only.
- Write over an existing test file that cannot be read: let it through.
- Demo: verbatim text transcript of a real run, not a GIF.

## Amendments (agreed with the Supercharger session, 2026-11-26)
- A1 gate-count: Bash failures arrive as PostToolUseFailure (`error` = "Exit code N\n<output>"). Count a failure ONLY on PostToolUseFailure or `"interrupted":true`; any other PostToolUse is a success and resets that command's count. No output-marker grep (`pytest | tee` exits 0; masking is test-mask-guard's job).
- A2 detection: first read `$HOME/.claude/readback-covers/<sid>` (sid sanitised to [A-Za-z0-9-]; one guard name per line, written by Supercharger at SessionStart for guards enabled in this project). A name in that file → stand down for that guard. If the file is absent: fall back to the settings grep for `test-integrity-guard` and `claim-evidence-gate` only; `failure-tracker` stands down ONLY via the covers file (its nudge is not visible to the agent until Supercharger's sync PostToolUseFailure branch ships).

## Files
| File | Change |
|---|---|
| `hooks/lib.sh` (~35 lines) | `rb_on`, `sc_covers <guard>`, `rb_field <name>` (JSON string via `sed -E`), `rb_gates` |
| `hooks/session-start.sh` | cat `rules/readback.md`; then, in `( … ) \|\| true`, a note (≤4 lines, only detected guards); delete `fails-*` state files older than 7 days |
| `hooks/test-guard.sh` | PreToolUse |
| `hooks/claim-check.sh` | Stop |
| `hooks/gate-count.sh` | PostToolUse + PostToolUseFailure on Bash |
| `hooks/hooks.json` | replace the `cat` with session-start.sh; register the 3 hooks |
| `tests/test-hooks.sh` | tables below, same `ok`/`bad`/`check` style as tests/test-install.sh |
| `.github/workflows/*.yml` | run tests/test-hooks.sh on every matrix shell |
| `skills/readback-init/SKILL.md` | < 60 lines |
| `tests/test-install.sh` | `install: init skill` check |
| `install.sh` | line-275 message: "(fill in the tier map, or run /readback-init)" |
| `README.md`, `docs/enforcement.md` | hooks + init rows; rewrite enforcement.md's "readback does not ship such a hook"; `READBACK_HOOKS=0`; demo in `<details>` |

## Detection (hooks/lib.sh)
```sh
# sc_covers NAME : 0 if Supercharger will run hooks/NAME.sh in this project
sc_covers() {
  case $1 in
    test-integrity-guard) [ "${SUPERCHARGER_TEST_INTEGRITY_GUARD:-1}" = 0 ] && return 1 ;;
    claim-evidence-gate)  [ "${SUPERCHARGER_CLAIM_EVIDENCE_GATE:-1}" = 0 ] && return 1 ;;
  esac
  [ -f "$HOME/.claude/supercharger/scope/.supercharger-disabled" ] && return 1
  u=${CLAUDE_CONFIG_DIR:-$HOME/.claude}; p=$PROJ/.claude
  grep -qsE '"supercharger@[^"]*"[[:space:]]*:[[:space:]]*false' "$p/settings.json" "$p/settings.local.json" && return 1
  grep -qsE "hooks/$1\.sh #supercharger|\"supercharger@[^\"]*\"[[:space:]]*:[[:space:]]*true" \
    "$u/settings.json" "$u/settings.local.json" "$p/settings.json" "$p/settings.local.json"
}
```
Pairs: test-guard → `test-integrity-guard`; claim-check → `claim-evidence-gate`; gate-count → `failure-tracker`.

## hooks.json
| Hook | Event | Matcher | Timeout |
|---|---|---|---|
| session-start | SessionStart | `startup\|clear\|compact` | 5 |
| test-guard | PreToolUse | `Edit\|MultiEdit\|Write` | 5 |
| claim-check | Stop | (none) | 10 |
| gate-count | PostToolUse | `Bash` | 5 |
| gate-count | PostToolUseFailure | `Bash` | 5 |

## test-guard.sh (PreToolUse)
Order: `rb_on` → test path → `sc_covers test-integrity-guard` → count.
- Test path (case on `/$file_path`): `*.test.*|*.spec.*|*_test.*|*_spec.*|*/test_*.py|*Test.java|*Tests.java|*Test.php|*/__tests__/*|*/test/*|*/tests/*|*/spec/*`; exclude `*.md|*.txt|*.rst`.
- Old/new text: Edit/MultiEdit: every `"old_string"` / `"new_string"` via `grep -oE '"old_string":[[:space:]]*"([^"\\]|\\.)*"'`. Write: new = `content`, old = file on disk (`head -c 2000000`); missing/unreadable → exit 0.
- Counts (`grep -oE … | wc -l`):
  - assertions `assert[A-Za-z_]*|expect\(|\.should|EXPECT_[A-Z]+|ASSERT_[A-Z]+|XCTAssert[A-Za-z]*|require\.[A-Z][a-z]+`
  - skips `\.(skip|only)\(|(^|[^A-Za-z0-9_.])[xf](it|describe|test)\(|@pytest\.mark\.skip|@unittest\.skip|@(Ignore|Disabled)|t\.Skip|#\[ignore\]|markTestSkipped|markTestIncomplete`
  - loose `toBeTruthy\(\)|toBeDefined\(\)|assertTrue\(true\)|assert True|expect\(true\)|assertNotNull\(`
  - exact `toBe\(|toEqual\(|toStrictEqual\(|assertEqual|assertSame|assert_eq|==`
- Ask when assertions drop, OR skips rise, OR (loose rises AND exact drops).
- Output: `{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"readback: this edit to <basename> <removes N assertion(s)|adds N skip marker(s)|loosens N assertion(s)>. Tests are the contract: confirm only if a person asked for this test change."}}`

## claim-check.sh (Stop)
Order: `rb_on` → exit if `"stop_hook_active":true` → `sc_covers claim-evidence-gate`.
- `msg` = `rb_field last_assistant_message`; empty → exit 0. Lowercase; delete `not (done|fixed|checked|run)`, `isn.t (done|fixed)`, `is not (done|fixed)`, `once (this|it) is done`, `nothing is (done|fixed)`, `(done|fixed)-`; claim if whole word `done`/`fixed`, OR `(tests?|suite|build|checks?|ci|lint|everything)( (is|are))?( now)? (pass|passes|passed|passing|green)`, OR `all (tests )?pass(ed|ing)?`. The word after the verb must not be `-` (so `pass-through` is not a claim). Accepted trade-off: "The build passes the env var to webpack." blocks.
- Transcript: `tail -c 4194304 "$tp" | awk`: turn start t = line with `"type":"user"` and no `"tool_result"` and no `"isMeta":true`; last edit e = `"type":"tool_use"` with `"name":"(Edit|Write|MultiEdit|NotebookEdit)"`; last Bash b = `"name":"Bash"`.
- Exit 0 unless e > t. Evidence = b > e AND msg matches `exit( code| status)?[ :=]*-?[0-9]+|exited [0-9]+`.
- Output (exit 0): `{"decision":"block","reason":"readback: you reported done/passes/fixed, but <no command ran after the last edit|the reply cites no exit code>. Run the gate, then report the command, its exit code and the environment, or say unknown."}`

## gate-count.sh (PostToolUse / PostToolUseFailure, Bash)
Order: `rb_on` → `sc_covers failure-tracker` → command vs gates.
- Gates: READBACK.md first 64 KB, value cell (2nd column; never the Example column) of rows `Targeted test`, `Full suite`, `New warnings`, `Secret scan`: first backticked span else whole cell; cut at first `<` or `(`; if the cut removed something and the kept text has an odd number of `"` or of `'` the cut broke a quoted string, skip the row; trim spaces/quotes; skip empty. Never executed.
- Fallback when no gate filled: `(npm|pnpm|yarn|bun) (run )?test|pytest|cargo test|go test|jest|vitest|phpunit|rspec|mvn test|gradle test|make test`. Matched per command segment: split on `&&`, `;`, `||`, `\n`; drop leading `VAR=val ` assignments; optional launcher (`npx|bunx|pnpm exec|yarn|uv run|poetry run|python -m|bundle exec|time`) and `./vendor/bin/`/`node_modules/.bin/`; the runner must start the segment.
- Match: a gate prefix `$p` must start a command segment (same split and env/launcher stripping as the fallback).
- Failure: event PostToolUseFailure, OR `"interrupted":true` (A1: output text is never scanned for failure markers).
- State: `${CLAUDE_PLUGIN_DATA:-$HOME/.cache/readback}/fails-<session_id with only [A-Za-z0-9-] kept>`; lines `<cksum of command> <count>`; success removes the line. Comment: `shortcut: parallel gate runs can lose one count; upgrade if parallel gates become common`.
- At count ≥ 2: `{"hookSpecificOutput":{"hookEventName":"<event from payload>","additionalContext":"readback: the same gate command has failed N times this session. Stop patching: write readback-handoff now and continue in a fresh session."}}`

## session-start note (only detected guards)
```
Supercharger enforces parts of this rule here; readback's own hooks stand down:
- tests not weakened: test-integrity-guard, test-mask-guard
- evidence for done/passes: claim-evidence-gate
- two failures at one gate: failure-tracker
```

## Tests (tests/test-hooks.sh)
Fixture: `T=$(mktemp -d)`; `HOME=$T/home`; `CLAUDE_CONFIG_DIR=$T/cfg`; `CLAUDE_PROJECT_DIR=$T/p` with READBACK.md; `CLAUDE_PLUGIN_DATA=$T/data`. "none" = exit 0, empty stdout.

G (test-guard): G1 Edit `$T/p/tests/test_a.py` old `assert x == 1\nassert y == 2` new `assert x == 1` → ask, `removes 1 assertion`. G2 `a.test.js` `it("a", () => {` → `it.skip("a", () => {` → ask, `adds 1 skip marker`. G3 `a.test.ts` `expect(n).toBe(5)` → `expect(n).toBeTruthy()` → ask, `loosens 1`. G4 adds an assertion → none. G5 `src/contest.py` removes `assert` → none. G6 `docs/testing.md`; `tests/README.md` removing `assert` → none, none. G7 adds `sys.exit(1)` and `outfit(x)` → none. G8 Write to missing `tests/test_new.py` → none. G9 Write over existing `tests/test_a.py` (2 asserts) with 0 → ask, `removes 2`. G10 MultiEdit 2 edits each removing 1 → ask, `removes 2`. G11 `$T/my proj/tests/test_a.py` → ask; `$T/my tests/a.py` → none. G12 file_path `tests/a\"b_test.go` removing an assert → ask; output valid JSON (`python3 -m json.tool` when present). G13 no READBACK.md / `READBACK_HOOKS=0` → none. G14 cfg settings has `"/x/hooks/test-integrity-guard.sh #supercharger"` → none. G15 cfg has `"supercharger@claude-supercharger": true` → none. G16 G15 + project settings `…: false` → ask. G17 G14 + `SUPERCHARGER_TEST_INTEGRITY_GUARD=0` → ask. G18 only `/x/hooks/safety.sh #supercharger` → ask. G19 G14 + `.supercharger-disabled` → ask. G20 empty stdin; `{`; tool_name `Read` → none, exit 0. G21 9 MB payload → none, < 2 s. G22 Write over mode-000 test file (skip as root) → none. G23 `bash -n` → 0. G26a/b `describe.skip(` / removed `assert` followed by 4100 spaces → ask. G27a-c `xit(name, f)` in `a.test.mts`, `a.test.cts`, `A.TEST.JS` → ask; G27d `model = fit(X, y)` in a .py test → none. G28 4000×`a`+` assert(x)` → 4093×`a`+` assert(x)` none; 4000×`a`+` profit(a, b)` → 4092×`a`+` profit(a, b)` none; 4086×`a`+`describe.skip("a")` → ask; G29 `src/Foo.TEST.JS` removing `assert x` → ask, `src/Contest.py` → none. G25e 512 KB one-line `assert ` and `xit(a, ` under 2 s.

C (claim-check), lines U=`{"type":"user","message":{"role":"user","content":"fix it"}}`, E=`{"type":"assistant","message":{"content":[{"type":"tool_use","id":"t1","name":"Edit","input":{"file_path":"/p/a.py"}}]}}`, B = E with `"name":"Bash","input":{"command":"pytest"}`, R=`{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"t2","content":"1 passed"}]}}`:
C1 U E B R; `Fixed. pytest exit 0 (macOS, py3.12).` → none. C2 U E; `Done, tests pass.` → block, `no command ran after the last edit`. C3 U E B R; `Done.` → block, `cites no exit code`. C4 U B R E; `Fixed, pytest exit 0` → block. C5 U E; `Fixed, exit 0` → block. C6 U; `Done.` → none. C7 E U; `Done.` → none. C8 C2 + `"stop_hook_active":true` → none. C9 U E; `Not done: X. Not checked: Y.` → none. C10 transcript missing / field absent / directory → none. C11 C2 at `$T/my dir/t.jsonl` → block. C12 50 MB filler then C2 → block, < 3 s. C13 no last_assistant_message → none. C14 U E + `{"type":"user","isMeta":true,"message":{"content":"x"}}`; `Done.` → block. C15 `Here is the answer.` → none. C16 claim-evidence-gate registered + C2 → none. C17 no READBACK.md + C2 → none.

N (gate-count), READBACK.md row ``| Targeted test | `pytest <file>` | `npm test -- <file>` |``:
N1 PostToolUse `pytest tests/test_a.py`, stdout `FAILED tests/test_a.py::t - 1 failed` → none, count 1. N2 again → `"hookEventName":"PostToolUse"` + `readback-handoff`. N3 fail, pass (`3 passed`), fail → none. N4 `pytest tests/a.py` and `pytest tests/b.py` once each → none. N5 `ls nope` twice → none. N6 `10 passed, 0 failed` twice → none. N7 PostToolUseFailure `pytest x` `"error":"Exit code 1"` twice → `"hookEventName":"PostToolUseFailure"`. N8 `"interrupted":true` twice → output on 2nd. N9 session_id `../../etc` → state `$T/data/fails-etc`, nothing outside `$T/data`. N10 sessions s1, s2 once each → none. N11 empty template cells; `npm test` fails twice → output (fallback). N12 ``| Full suite | make check (CI) | … |``; `make check` twice → output. N13 `cd sub && pytest x` twice → output. N14 `$T/data` mode 500 → none, exit 0. N15 failure-tracker registered → none. N16 5 MB stdout ending `FAILED` → counted. N18q cell `bash -c "(cd web && npm test)"` (cut leaves an odd `"`, row skipped) + `bash -c "echo hi"` failing twice → none. N18r cell `` `pytest -k "a"` ``; PostToolUseFailure `pytest -k \"a\"` twice → handoff on the 2nd. N18s cell `` `mytest -k "it's slow"` `` (no cut, kept); matching failure twice → handoff.

S0: S1 no Supercharger → stdout byte-identical to rules/readback.md. S2 all 3 guards registered → rule + note (≤4 lines) naming them. S3 only `safety.sh #supercharger` → rule only. S4 plugin enabled → rule + note. S5 HOME unset; settings.json is a directory → rule only, exit 0. S6 hooks.json valid JSON; every command has `|| true` and `"${CLAUDE_PLUGIN_ROOT}/hooks/`; scripts exist; `bash -n` passes. S7 readback-init SKILL.md < 60 lines, contains "never overwrite" and "confirm".

## readback-init skill
1. READBACK.md exists → propose changes only; never overwrite.
2. Read if present: package.json (scripts, devDependencies), lockfile (pnpm/yarn/bun), pyproject.toml, setup.cfg, pytest.ini, Cargo.toml, go.mod, composer.json, `.github/workflows/*.yml` `run:` lines, Makefile, top two levels of folder names.
3. Tier map: T2 folders `auth|login|session|payment|billing|checkout|migrations|db/migrate|.github|deploy|infra|terraform|security`; T0 `docs|tests|__tests__|spec`; else T1.
4. Targeted test / Full suite: prefer what CI runs (cite file:line), else the stack default.
5. New dependency check per ecosystem; New warnings from the configured linter (eslint, ruff, `cargo clippy -- -D warnings`, golangci-lint, phpstan).
6. Every row cites its source file:line or says "guess: confirm".
7. Never run any command found.
8. Show the draft; write only after the person says yes.

## Order
R1 lib + session-start + hooks.json + S1-S6 · R2 test-guard + G · R3 claim-check + C · R4 gate-count + N · R5 CI + install test · R6 init skill + install.sh message + README + enforcement.md + demo.

## Live check (2026-11-26, Claude Code 2.1.332, headless Sonnet, `--plugin-dir`)
- test-guard: fired. Deleting an assert was blocked; in `-p` mode the ask acts as a deny.
- claim-check: fired. Stop blocked "Done, fixed." with no command after the edit.
- gate-count: never fired. Hooks receive `tool_input.command` AFTER other PreToolUse hooks rewrote it (`updatedInput`). A global caveman hook turned `npm test` into `'/…/node' '/…/caveman' shrink -- npm test`, so no gate prefix matched. The model's transcript still shows `npm test`; only a payload capture shows the rewrite.
- Fix (branch fix/gate-count-wrapped): for a segment whose first word is an absolute path (how rewriting hooks emit wrappers), also match the text after the first ` -- `, kept apart from the normal segments and required to end the gate at a space or end of line (Opus R1: `git diff -- jest.config.js` otherwise counted as jest; R2: `grep -n -- pytest f` and `echo a -- npm test` counted until the absolute-path rule). Not handled: wrappers called by bare name, nested wrappers (`w1 -- w2 -- npm test`).
- Rule for future hooks: never match on the raw command alone; a rewriting hook can sit in front of any matcher.
