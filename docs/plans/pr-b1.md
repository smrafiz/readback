## Plan: PR-b1, a row filter for tests/test-hooks.sh and a 45-minute CI limit
Tier: T2 (trigger: path `.github/**`; escalations: a timeout, and a filter that decides which checks run)
Planner: Opus, 2026-12-29, against main `34315b2`. Builder: Sonnet. Reviews: Opus R1 (full diff), R2 (fix diff only), cap 3.
Second half of PR-b: `docs/plans/pr-b2.md` (agents and skills), its own branch and session, after this one merges. Neither is `pr-b-followups.md`; that name belongs to an older PR-b.

### 1. Problem, measured

| Fact | Value | Source |
|---|---|---|
| Slowest job, `macos-latest, /bin/bash` | 25m24s and 25m58s of a 30-minute limit | runs 52290573442, 52441995823 |
| Other jobs, run 52441995823 | macOS bash 23m47s, Ubuntu 14m49s | same |
| test-hooks step in the slowest job of run 52290573442 | 19m54s, of which installed-copy half 327 s, mutations that hang on purpose 229 s | job 161723216289 log |
| Local full run on this Mac at load 380-660 | first half 110 min, second half stopped after an hour | handoff af596937 |
| Prototype v1: skip unselected table rows and mutations, still run every inline row; 5 ids | 312 s CPU, 12m53s wall at load about 220, both halves, includes M440 (about 80 s of deliberate hang); no inline row failed in the first half | `.claude/pr-b-scratch/probe.log` |
| Prototype v2: v1 plus `rh`, `rhx`, `rhf`, `ss` do nothing outside a selected row; 5 ids, first half only | 67 s CPU, 3m32s wall at load about 250; 4 of the 5 ids ran, K1 (an inline row) silently did not | `.claude/pr-b-scratch/probe2.log` |

INFERRED, not measured: 25-35 s CPU per half on a quiet machine (CPU time was seen to inflate about 2.5 times at load 200).

### 2. Design

**D1. Usage.** `bash tests/test-hooks.sh [ID...]`. An ID is the first word of a row's name (`PV243`, `M440`, `K1`). No arguments: today's full run, unchanged. Arguments, not the `ONLY=` variable the old handoffs suggest: a variable left in someone's shell would silently shrink a full gate. Exact IDs only, no globs. An ID used by several rows (`G23`, `N18`) runs all of them.

**D2. The logic lives in `tests/lib-rows.sh`**, sourced by test-hooks.sh, so `tests/test-rows.sh` can test it on a tiny fixture suite in seconds. It holds `ok`, `bad`, the selection test, the list of IDs seen and the final report.

**D3. Two passes.**
- Pass 1: a table helper (`grow`, `crow`, `crf`, `yr`, `cfr`, `yes_`) defines its row function and then returns if the ID is not selected. Each mutation helper returns at its top if not selected. The hook runners (`rh`, `rhx`, `rhf`, `ss`) and direct timed calls do nothing outside a selected row. `ok`/`bad` outside a selected row print and count nothing. Inside a selected row every `ok`/`bad` prints and counts, whatever its first word (`has x`, `bad "bign N ..."`), and the row's ID is what was seen; a nested helper keeps the outer ID. A row that ends without any `ok`/`bad` is not seen.
- Pass 2, for selected IDs that pass 1 did not see, and for those it saw that also have inline rows (their pass 1 results do not count; "an ID runs all its rows" from D1 would fail otherwise): inline rows depend on the lines before them, so all inline rows run for real, table rows stay skipped, and only the selected IDs report. It prints `note: inline rows, slower: K1`. A `bad` there for an ID that was not asked for prints `note: unselected row failed: <name>` and is not counted; the installed half forwards it.
- An ID still not seen: `FAIL K999 no such row`, exit 2. This rule is what keeps a filter from reporting green for a check that never ran.
- An ID whose letters-and-digits stem occurs nowhere in the suite is refused before anything runs. The stem, not the ID, because some IDs are built at run time (`G59a.test.js`).

**D4. A selected mutation first runs its listed rows on unmodified code**; if one fails there, the mutation is `FAIL M440 (control: pv243 fails on unmodified code)`. In a full run the rows themselves are that control. Without it a broken fixture makes every mutation "pass", which happened in PR-e9.

**D5. The installed copy runs the same IDs.** The outer run passes them on. The inner run reports the IDs it saw and does not fail on IDs that exist only in the outer half (H rows, mutations); the outer run judges the union. An ID the outer pass 1 reported from table rows or mutations only needs just pass 1 in the inner run: the outer passes that list in the internal `--rb-child` form, not in the environment. Every other ID (inline, or not seen yet) gets pass 1 and pass 2 there. All table and mutation calls stand before the inner run, so the list is complete. Pass 2 of the outer run starts no inner run.

**D6. The last line of a filtered run is `partial: ran N rows of ID..., failed N`**, never `passed N, failed N`. The CI badge sums `^passed [0-9]+, failed 0$`, and a person or agent must not mistake a partial run for the full gate.

**D7. `timeout-minutes: 45`** in `.github/workflows/test.yml`. The slowest job then uses 58% of the limit instead of 87%. A hung job still ends at 45 minutes. No row's time bound changes.

**D8. The gate rule in CLAUDE.md** names the filter for rows a change touches and CI as the full run before merge (wording in section 4, question Q1).

Rejected:
- Splitting test-hooks into more jobs: GitHub twice gave the macOS jobs no runner on 2026-12-28, and in both runs above the macOS jobs did not start together. More macOS jobs add waiting.
- Running the installed-copy half in parallel with the first half: saves up to 5 minutes, but the timed rows would compete for CPU.
- Finishing `.claude/pr-e9-scratch/keep/rows-hooks.sh`: it is a 270 KB copy of the suite with no answer for inline rows.

### 3. Test table

Rows FR1-FR14 and FR22-FR28 run in `tests/test-rows.sh` on a fixture suite that sources `lib-rows.sh`: table rows `A1` (passes), `A2` (fails), `A3` twice, inline rows `B1` (writes a file) and `B2` (passes only if B1 ran), mutation `M1` listing A1, mutation `M2` listing A2. "Full" is the fixture without A2 and M2 unless a row names them.

| # | Input (literal) | Expected (literal) |
|---|---|---|
| FR1 | no arguments | last line `passed 6, failed 0`, rc 0 (A1, A3, A3, B1, B2, M1) |
| FR2 | `A1` | `ok   A1 ...` is the only `ok` line; last line `partial: ran 1 rows of A1, failed 0`; rc 0 |
| FR3 | `A2` (fixture with A2) | one `FAIL A2` line; last line `partial: ran 1 rows of A2, failed 1`; rc 1 |
| FR4 | `A3` | `partial: ran 2 rows of A3, failed 0`; rc 0 |
| FR5 | `B2` | `note: inline rows, slower: B2`; `ok   B2`; no `ok   B1` line; ran 1; rc 0 |
| FR6 | `A1 B2` | each reported once; `partial: ran 2 rows of A1 B2, failed 0`; rc 0 |
| FR7 | `Z9` | `FAIL Z9 no such row`; no row runs (the B1 file is absent); rc 2 |
| FR8 | `A1 A1x` (stem A1 exists) | `ok   A1`, `FAIL A1x no such row`; rc 2 |
| FR9 | `A` | `FAIL A no such row`; rc 2 (no prefix match) |
| FR10 | `''` (one empty argument) | `FAIL (empty) no such row`; rc 2; not a full run |
| FR11 | `'*'`, and `'A1 A2'` as one argument | `FAIL ... no such row`; rc 2; `*` is not expanded to file names |
| FR12 | `M1` | `ok   M1`; A1 is not reported; rc 0 |
| FR13 | `M2` (A2 fails on unmodified code) | `FAIL M2 (control: A2 fails on unmodified code)`; rc 1 |
| FR14 | `ONLY=A1` in the environment, no arguments | same output as FR1 |
| FR22 | `C1` (fixture with a table row and an inline row `C1`) | both `ok   C1` lines; `partial: ran 2 rows of C1, failed 0`; rc 0 |
| FR23 | `A1 M1` (fixture with a second half) | `installed copy: ran 1 rows, failed 0`; no "no such row"; `partial: ran 3 rows of A1 M1, failed 0`; rc 0 |
| FR24 | `M1` (second half) | no `note: inline rows, slower` line, the B1 file is absent; `partial: ran 1 rows of M1, failed 0`; rc 0 |
| FR25 | `B2` (second half) | both halves run it through pass 2; `partial: ran 2 rows of B2, failed 0`; rc 0 |
| FR26 | `D1` (a selected row calls `bad "helper built the wrong size"`, then passes) | the `FAIL` line is printed; `partial: ran 2 rows of D1, failed 1`; rc 1 |
| FR27 | `E1` (the row function overwrites the global its helper holds the name in) | seen under `E1`, no "no such row"; `partial: ran 1 rows of E1, failed 0`; rc 0 |
| FR28 | `B2` (an unrequested inline row fails in pass 2) | `note: unselected row failed: U1 broken inline`; `partial: ran 1 rows of B2, failed 0`; rc 0 |

Mutations of `lib-rows.sh`, each must turn the named rows red:

| # | Mutation | Rows |
|---|---|---|
| FM1 | the "no such row" exit is removed | FR7 FR8 FR9 FR10 FR11 |
| FM2 | pass 2 is removed | FR5 FR6 |
| FM3 | the control step is removed | FR13 |
| FM4 | exact match becomes prefix match | FR9 |
| FM5 | a filtered run ends with `passed N, failed N` | FR2 |
| FM6 | the second half runs pass 2 for outer-only IDs too | FR24 |
| FM7 | a check in a selected row is dropped unless its first word was asked for | FR26 |
| FM8 | no note for an unrequested failing row | FR28 |

Wiring, on the real suite. FR15-FR18 are build gates, run once and not added to CI, because each costs 1-5 minutes there. FR19 and FR20 are rows in `tests/test-install.sh`, FR21 is read from CI.

| # | Input | Expected |
|---|---|---|
| FR15 | `bash tests/test-hooks.sh PV243 M59 K1 BA21 C30` | five IDs reported, rc 0; K1 comes through pass 2 |
| FR16 | `bash tests/test-hooks.sh H1` (outer half only) | `ok   H1`; no "no such row" from the inner run; rc 0 |
| FR17 | every ID that pass 1 can reach, in one call | 0 FAIL lines; the set of IDs equals the same set in the last green CI log |
| FR18 | `test-guard.sh` with the `rb_ask_reg` line deleted (a scratch copy), then `K1` | `FAIL K1`, rc 1: the filter does not hide a real regression |
| FR19 | `grep -c 'timeout-minutes: 45' .github/workflows/test.yml` | `1` |
| FR20 | test.yml runs `tests/test-rows.sh`, and its test-hooks line carries no ID | both true |
| FR21 | CI on the PR | test-hooks totals not below 3567 (macOS) and 3554 (Ubuntu), 0 failed, on 3 jobs |

Failure path: fails closed. Anything the filter cannot match exits 2; a full run never consults the filter.
Unknown rows: none in the expected values. FR17 needs a machine that is not overloaded; if load stays above about 20, run it on a throwaway CI branch that the person pushes.

### 4. Files

| File | Change |
|---|---|
| `tests/lib-rows.sh` | new |
| `tests/test-rows.sh` | new, FR1-FR14 and FM1-FM5; ends with `passed N, failed N` |
| `tests/test-hooks.sh` | source the library; one selection line in each table and mutation helper; pass IDs to the installed copy. No row's input, expected value or bound changes |
| `tests/test-install.sh` | FR19, FR20 |
| `.github/workflows/test.yml` | D7, and one step for `tests/test-rows.sh` |
| `CLAUDE.md` | Targeted test cell: `hooks/**`: the touched row IDs through `bash tests/test-hooks.sh ID...`; the full suites run in CI before merge |

### 5. Gates
`bash tests/test-rows.sh`, `bash tests/test-install.sh`, FR15-FR18, each unpiped with its exit code. Full suites: CI, 3 of 3 green, read in a separate call before any merge.
Stop before: changing any existing row, bound or sleep; touching `hooks/`.

### 6. Questions for the person
- **Q1.** May the filter plus CI replace the full local run as the standing gate in CLAUDE.md? You approved that for PR-e9 only. Plan default: yes.
- **Q2.** 45 minutes for the CI limit? Plan default: yes.
- **Q3.** Shorten the deliberate hangs (`sleep 30` in PV243, the 12 s releaser)? It could save roughly a minute per job but edits existing rows. Plan default: no, leave them.

Decided (person, 2026-12-29): all plan defaults. Q1 yes, Q2 yes (45), Q3 no.
