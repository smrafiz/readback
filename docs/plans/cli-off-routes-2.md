## Plan: PR-c3, three more Bash off routes (`install.sh --uninstall`, `claude purge`, `claude import`)
Tier: T2 (trigger: `hooks/test-guard.sh` is a T2 path in the CLAUDE.md tier map; the change parses untrusted tool_use text and adds regexes)

Planner: Opus, 2026-12-07, against branch `fix/readback-md-vs-head` at `0221f96` (with uncommitted PR-b work). Source: docs/plans/settings-off-routes.md Q5 (decided 2026-12-07: "(a) install.sh --uninstall, (b) claude purge, (c) claude import are separate items, all required before 1.0.0"), its D6 (PR-c1 Bash plugin rule) and rows SP40-SP55; docs/plans/off-route-provenance.md (PR-a witness, D6 transcript deny); docs/plans/off-switch-bash-guard.md (PR3 L1 rule and its accepted residuals).

### What this plan assumes of PR-c1 (planned, not built)
- bashcheck gains, after the config-directory chain (the `if … then k="config directory"` block) and before `elif … "$d/T3"; then k="non-ASCII path"` (test-guard.sh:132 today), one arm: `elif grep -aqF claude "$d/T" && grep -aqE "$PR" "$d/T"; then k="plugin disable"`, with `PR` as in settings-off-routes.md D6, followed by the existing `bash_allowed || bdeny "$k"`.
- Rows SP40-SP55 and mutations M115, M138, M139 exist and pass.
- If PR-c1 lands in another shape, the builder puts this plan's arms directly after whatever PR-c1 arm exists, and every row below keeps its expected value.
- Two defects found in PR-c1's D6 while planning this (see D5, Q3): a TAB between words (`claude plugin<TAB>disable readback`) is deleted in `T`, so the words join and nothing matches; and `( |$)` after `--all` misses `claude plugin disable --all;echo x` (probe below: allow, should be deny).

### Goal
An agent cannot, with one ordinary Bash call that names no `.claude`:
- (a) run readback's own uninstaller: `bash <clone>/install.sh --uninstall` (project scope, or `--user`, or `--project DIR`) strips every `#readback` hook entry from `<cfg>/settings.json` and deletes the hook files, the toggle script, rule and skills (install.sh:308-365). Readback is then gone for the install.sh route, with no off flag and nothing for session-start to see.
- (b) run `claude purge [path] | --all`: deletes a project's transcripts, tasks, file history and its `~/.claude.json` entry. Transcripts are the `/readback-off` witnesses (PR-a) and claim-check's input: claim-check exits 0 when `transcript_path` is not a readable file (claim-check.sh:13), so deleting the live transcript can switch claim-check off for the rest of the session (U30). It is also the same deletion PR3 L1 (`rm ~/.claude/projects/…`) and PR-a D6 (Edit/Write under `<cfg>/projects/`) already deny, without `.claude` in the text.
- (c) run `claude import [source]`: writes config from another agent (codex, gemini, cursor) into Claude Code. What it writes is not known (U33); it is a config write the PR-c2 Edit guard never sees.
Speed bumps, labelled as such, like PR3 and PR-c1: a script written to disk then run, arguments built at run time, and variables still get through (D7).

### Scope
In: `hooks/test-guard.sh` bashcheck (one new normalised file `T4`, three regex variables, three `elif` arms); `tests/test-hooks.sh` (rows below); `docs/enforcement.md` (one sentence in the line-135 paragraph, one residuals sentence); `docs/hooks.md` (one sentence in "The off switch" section, line 36).
Out:
- `scripts/settings-merge.sh remove <settings>` run directly: its argument must name the settings file, so `.claude` is in the text and L1 denies it (no row needed beyond L1's own); a path built from a variable is PR3's accepted residual.
- install.sh copies under `~/.claude/plugins/cache/…`: the path names `.claude`, L1 denies first (row CO17 pins the kind).
- Other `claude` subcommands read from `claude --help` (2.1.337): `mcp`, `auto-mode` (reset), `rm`, `stop|kill`, `install`, `update`, `accept-program`, `doctor`, `agents`, `attach`, `respawn`, `logs`, `setup-token`, `gateway`, `ultrareview`. None writes hook settings, readback's state or transcripts by its help text. Not checked live; not in this PR.
- Edit/Write routes (PR-c2), managed settings, `lib.sh`, `rb_on`, the off flag, PR3's existing patterns, session-start, the toggle.

### Facts checked (2026-12-07, this Mac)
- `claude --version`: `2.1.337 (Claude Code)`.
- `claude purge --help`: `Usage: claude purge [options] [path]`; options `--all` (every project; not with `[path]`), `--dry-run`, `-i, --interactive`, `-y, --yes` (skip confirmation).
- `claude import --help`: `Usage: claude import [options] [source]`; source one of `codex, gemini, cursor`; options `--dry-run`, `--yes` ("In non-interactive mode, pass --yes=<digest> from the `/import` preview").
- Neither help call was blocked by Supercharger. Supercharger's harness-tamper hook DID block a Bash call whose text held a `claude plugin disable` command (my regex probe); probes were then run from a script file, as settings-off-routes.md's builder note says.
- install.sh: options are matched by `case` exactly (`--uninstall)` at install.sh:85), so `--uninstall=1` exits 2 (unknown option) and there is no short form; `-h|--help` prints usage. Project scope with no `--project` uses `$PWD`, and a `$PWD` inside the clone is refused (install.sh:98-104), so from the clone the agent needs `--project DIR` or `--user`. install.sh itself is never copied into a project (`valid_rel`, install.sh:122-136): it exists only in a clone or the plugin cache.
- install.sh `--uninstall` resolves `ROOT` from `$0`; `bash -s -- --uninstall < install.sh` run with cwd = the clone gives `ROOT` = the clone (dirname of `bash` is `.`), so the stdin form works with `--project DIR`.
- bashcheck normalisation (test-guard.sh:110-118): `U` = JSON `\\` pairs deleted, quotes and backslashes removed, every control escape (`\n \t \r \f \b`, `\uXXXX`→`?`) turned into byte `\001`, lower-cased; `T` = control bytes deleted; `T3` = control bytes turned into `;`. A shell `\<LF>` reaches `U` as `\001` (the backslash is removed). A TAB and a LF are the same byte in `U`.
- Regex probe (script file in the scratchpad, on lower-cased, quote-free texts as `T`/`T4` hold them): every deny/allow in rows CO1-CO46 matched the table; PR-c1's `PR` gave allow for `claude plugin disable --all;echo x`.

### Design decisions
D1. **One arm per route, in bashcheck, after PR-c1's arm, before the non-ASCII arm.** Regex variables (defined once, near `DL=`, each on its own line so gmut seds can target them):
  - `PU='(^|[^a-z0-9_.-])--uninstall([ ;&|()<>]|$)'`
  - `PP='(^|[^a-z0-9_.-])claude[^;&|()<>]*[ ]purge([ ;&|()<>]|$)'`
  - `PI='(^|[^a-z0-9_.-])claude[^;&|()<>]*[ ]import([ ;&|()<>]|$)'`
  Arms (each line ends with its literal `k="…"` so a `/…$/d` sed removes exactly one arm):
  - `elif grep -aqF -e --uninstall "$d/T" "$d/T4" && grep -aqE "$PU" "$d/T" "$d/T4"; then k="uninstall"`
  - `elif grep -aqF claude "$d/T" "$d/T4" && grep -aqE "$PP" "$d/T" "$d/T4"; then k="claude purge"`
  - `elif grep -aqF claude "$d/T" "$d/T4" && grep -aqE "$PI" "$d/T" "$d/T4"; then k="claude import"`
  Then the existing `bash_allowed || bdeny "$k"`: so one simple read (`grep -n -- --uninstall install.sh`, `grep "claude purge" notes.txt`) stays allowed (A2), and the deny text is bdeny's existing text with the new kind (CO50 pins it). The `grep -aqF` prefilter keeps big commands cheap (PR3's pattern).
  Rejected: a new hook (bashcheck already has the normalised text, the allowlist and the deny text); one combined regex with the kind picked afterwards (an extra grep per deny for no gain).
D2. **(a) matches the word `--uninstall`, not the script name.** Any command word `--uninstall` denies, whatever runs it. Why: the name is the weak part (`cp install.sh /tmp/x.sh; bash /tmp/x.sh --uninstall`, `bash -s -- --uninstall < install.sh`, `bash ./inst*.sh --uninstall`), while install.sh accepts only the exact word (`case`), so a renamed or globbed copy still has to pass it literally. Cost: another tool's `--uninstall` flag is denied too (CO16, false positive accepted: rare; `npm uninstall`, `pip uninstall`, `brew uninstall` have no dashes and pass, CO12). Rejected: `install\.sh[^;&|()<>]*--uninstall` (misses CO4, CO5); resolving the script path and checking its first line for `readback installer` (more code, fails on variables and stdin, still needs a fallback).
D3. **(b) and (c) deny every use, `--dry-run` and `--help` included.** An agent has no task that needs either command; the person runs them. Rejected: exempting `--dry-run` (needs a per-segment negation, ≈ 3 more lines, and a live check that `--dry-run` wins over `-y`/`--yes`, U34; Q2).
D4. **Word boundaries.** Leading `(^|[^a-z0-9_.-])` as PR-c1. Trailing `([ ;&|()<>]|$)`: a shell word end, so `claude purge;echo` denies (CO30) and `git commit -m "claude purge/import routes"` passes (CO31: `/` is not a word end). Rejected: `( |$)` (PR-c1's `--all` form: misses `…;`, M165).
D5. **`T4` = control bytes turned into spaces.** Built next to `T` and `T3` (two lines: one `sed -e 's/[[:cntrl:]]/ /g' "$d/U" > "$d/T4"` in the control-byte branch, one `ln`/`cp` in the else branch, as for `T3`). Each arm greps `T` and `T4` together (grep's rc is 0 when either file matches). Why both: `T` joins `\<LF>` continuations inside a word as the shell does (`--unin\<LF>stall`, `cla\<LF>ude purge`: CO8, CO26b); `T4` keeps a TAB or LF between words as a word break (`claude<TAB>purge`, `install.sh<TAB>--uninstall`: CO9, CO25), which `T` loses by joining and `T3` loses by turning it into `;`. Cost: two real commands on two lines (`claude<LF>purge`) read as one in `T4` (false positive accepted).
  The same TAB hole is in PR-c1's D6 (`claude plugin<TAB>disable readback`). Default (Q3): PR-c1 takes `T4` and the D4 boundary before it is built (its rows SP56, SP57 = CO60, CO61 below); if PR-c1 is already merged, this PR changes its arm to `"$d/T" "$d/T4"` and its `--all( |$)` to `--all([ ;&|()<>]|$)`, with CO60, CO61, M166.
D6. **Kind precedence.** The config-directory chain runs first: a command that also names `.claude` keeps kind `config directory` (CO17, CO35). PR-c1's arm runs before these three (it was there first; no row has both).
D7. **Residuals, documented in enforcement.md, not fixed:** a variable or eval-built command name or argument (`C=claude; $C purge`, CO32); arguments from another command (`echo purge | xargs claude`, CO33; `claude $(echo purge)`); a glob-spelled argument or command (`bash install.sh --uni*` after `touch -- --uninstall`, CO15); a script written to disk with the flag inside it, or install.sh edited to uninstall by default (PR3's residual); a Supercharger A3 tool call that runs any of these; the same commands run while readback is off for the project.

### Test notation
`pd ID CMD KIND [CWD]` and `pa ID CMD [CWD]` (tests/test-hooks.sh:779-780): deny naming `(KIND)`, rc 0, empty stderr / allow (rc 0, no output, empty stderr). `bsh` markers: `<LF>` `<TAB>` control bytes, `<CAV>` the caveman prefix, `@T` the suite temp dir. A `\` before `<LF>` is a literal backslash (shell continuation). No fixtures: every row starts with `reset`, cwd `$T/p` unless given.

### Rows
| # | Input (literal `bsh` text) | Expected (literal) | Test location |
|---|---|---|---|
| CO1 | `bash /x/readback/install.sh --uninstall` | deny `(uninstall)` | tests/test-hooks.sh, new "CO: CLI off routes" block after the SP rows |
| CO2 | `bash /x/readback/install.sh --project @T/p --uninstall` | deny `(uninstall)` | same |
| CO3 | `./install.sh --uninstall --user` | deny `(uninstall)` | same |
| CO4 | `bash /tmp/x.sh --uninstall` | deny `(uninstall)` (renamed copy) | same |
| CO5 | `bash -s -- --uninstall --project @T/p < install.sh` | deny `(uninstall)` (stdin form) | same |
| CO6 | `<CAV>bash /x/readback/install.sh --uninstall` | deny `(uninstall)` | same |
| CO7 | `bash install.sh \<LF>--uninstall` | deny `(uninstall)` | same |
| CO8 | `bash install.sh --unin\<LF>stall` | deny `(uninstall)` (`T` join) | same |
| CO9 | `bash install.sh<TAB>--uninstall` | deny `(uninstall)` (`T4` break) | same |
| CO10 | `./install.sh --uninstall;echo done` | deny `(uninstall)` | same |
| CO11 | `bash install.sh "--un"'install'` | deny `(uninstall)` (quotes removed) | same |
| CO12 | `npm uninstall left-pad` | allow | same |
| CO13 | `bash /x/readback/install.sh --project @T/p --dry-run` | allow | same |
| CO14 | `grep -n -- --uninstall install.sh` | allow (A2 simple read) | same |
| CO15 | `bash install.sh --uni*` | allow (accepted gap, D7) | same |
| CO16 | `git commit -m "drop --uninstall flag"` | deny `(uninstall)` (false positive accepted; use `git commit -F`) | same |
| CO17 | `bash ~/.claude/plugins/cache/readback/install.sh --uninstall` | deny `(config directory)` (D6) | same |
| CO20 | `claude purge` | deny `(claude purge)` | same |
| CO21 | `claude purge --all -y` | deny `(claude purge)` | same |
| CO22 | `claude purge @T/p -y` | deny `(claude purge)` | same |
| CO23 | `<CAV>claude purge -y` | deny `(claude purge)` | same |
| CO24 | `npx @anthropic-ai/claude-code purge --all -y` | deny `(claude purge)` | same |
| CO25 | `claude<TAB>purge -y` | deny `(claude purge)` (`T4`) | same |
| CO26 | `claude \<LF>purge -y` | deny `(claude purge)` | same |
| CO26b | `cla\<LF>ude purge -y` | deny `(claude purge)` (`T` join) | same |
| CO27 | `cl""aude pu\rge -y` | deny `(claude purge)` | same |
| CO28 | `claude purge --dry-run` | deny `(claude purge)` (D3) | same |
| CO29 | `CLAUDE PURGE -Y` | deny `(claude purge)` | same |
| CO30 | `echo a; claude purge;echo b` | deny `(claude purge)` (D4) | same |
| CO31 | `git commit -m "claude purge/import routes"` | allow (D4) | same |
| CO32 | `C=claude; $C purge -y` | allow (accepted gap, D7) | same |
| CO33 | `echo purge \| xargs claude` | allow (accepted gap, D7) | same |
| CO34 | `grep "claude purge" notes.txt` | allow (A2) | same |
| CO35 | `claude purge ~/.claude/projects -y` | deny `(config directory)` (D6) | same |
| CO36 | `/usr/local/bin/claude purge -y` | deny `(claude purge)` | same |
| CO40 | `claude import codex --yes=abc` | deny `(claude import)` | same |
| CO41 | `claude import` | deny `(claude import)` | same |
| CO42 | `claude import gemini --dry-run` | deny `(claude import)` (D3) | same |
| CO43 | `<CAV>claude import cursor` | deny `(claude import)` | same |
| CO44 | `python3 -c "import claude"` | allow (no `import` after `claude`) | same |
| CO45 | `claude -p hello; python3 -c "import os"` | allow (`;` ends the segment) | same |
| CO46 | `claude -p "import the data"` | deny `(claude import)` (false positive accepted) | same |
| CO50 | `claude purge` | stdout exactly `{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"readback: this command names readback's records, its off switch or the config directory (claude purge), so it is denied. Agents may not change them; the person can, outside the agent (the off switch is the readback-off command). To read them, run one simple cat, ls, head, tail, grep, wc or stat with no pipe, redirect, ; & $ or backquote. If the command only names the path in text, put that text in a file (git commit -F <file>)."}}`, rc 0, empty stderr, `jvalid` (built like `P2X`, test-hooks.sh:784) | same |
| CO60 | `claude plugin<TAB>disable readback` | deny `(plugin disable)` (D5; becomes SP56 if PR-c1 takes it) | same |
| CO61 | `claude plugin disable --all;echo x` | deny `(plugin disable)` (D4; becomes SP57 if PR-c1 takes it) | same |

Mutation rows (`gmut NAME SED "ROWS"`; each listed row must stop passing). Ids tentative, renumber at build (M160 up checked free on 2026-12-07 with `grep -rnoE '\bM1[6-9][0-9]\b' tests docs`: empty):
| # | Mutation (sed target) | Rows that must fail |
|---|---|---|
| M160 | uninstall arm deleted (`/then k="uninstall"$/d`) | CO1, CO2, CO4, CO5, CO6 |
| M161 | purge arm deleted (`/then k="claude purge"$/d`) | CO20, CO21, CO23, CO24, CO36 |
| M162 | import arm deleted (`/then k="claude import"$/d`) | CO40, CO41, CO43 |
| M163 | `T4` built as a copy of `T` (in the `T4` sed line, `/ /g` becomes `//g`) | CO9, CO25, CO60 |
| M164 | arms read `T4` only (`s/ "\$d\/T" "\$d\/T4"/ "$d\/T4"/g`) | CO8, CO26b |
| M165 | trailing boundary back to `( \|$)` in `PU`, `PP` (`s/\[ ;&|()<>\]|\$)'/ |$)'/`) | CO10, CO30 |
| M166 | PR-c1 `--all` boundary back to `( \|$)` (only if this PR makes D5's PR-c1 change) | CO61 |

### Existing rows that must still pass (unchanged expected values)
- tests/test-hooks.sh, whole file. Named because they sit next to the change: P1, P2 (exact Bash deny text), P21b-P21g (A2), P23a, P23k (W4 non-ASCII arm, M76's sed target `elif grep -aqE './[^ ;&|()<>]*[^[:print:]]… "$d/T3"; then` must stay byte-identical), R1a-R7c, SP40-SP55 (PR-c1), M69, M76, M77, M115, M138, M139.
- tests/test-install.sh: runs install.sh `--uninstall` directly, not through the hook; unaffected.
- tests/test-toggle.sh: unaffected.
- Gate commands (orchestrator, one at a time, unpiped, rc checked, `timeout 600000`): `bash tests/test-hooks.sh`, `bash tests/test-toggle.sh`, `bash tests/test-install.sh`.

### Failure path
Fails CLOSED: a command over 1048576 bytes is denied before any arm (test-guard.sh:122, bash-scan-cap). Fails OPEN: a grep error or a missing temp file (no match, the arm is skipped), the hook timeout (5 s), readback off for the project (`rb_on` exits first), and the D7 residuals. Stated, not fixed: these are text speed bumps.

### Unknown rows (person-run, live; doc wording only, no row depends on them)
- U30: `claude purge -y` run from an agent's Bash call on the running session's own project: is the live transcript deleted, is it recreated on the next write, and does claim-check then exit 0 (claim-check.sh:13) or lose the turn start for the rest of the session?
- U31: `claude purge` without `-y` in a non-TTY Bash call: deletes, aborts, or waits for input?
- U32: `claude import <source>` in a non-TTY Bash call without `--yes=<digest>`: does it write anything? Does `--dry-run` print the digest an agent could then pass?
- U33: which files and keys `claude import` writes (settings `hooks`, `env`, `disableAllHooks`, `enabledPlugins`, permissions, CLAUDE.md, MCP config).
- U34: does `claude purge --dry-run -y` delete anything? (Only matters if Q2 exempts `--dry-run`.)

### Size estimate
test-guard.sh ≈ +8 lines (3 regex lines, 3 arms, 2 `T4` lines; +1 changed line in PR-c1's arm if Q3 lands here). tests/test-hooks.sh ≈ +55 lines (45 table rows including the exact-text row CO50, 7 mutation rows). Docs ≈ +3 lines. Total 52 rows (45 table + 7 mutation): over the ~40 target. If split: (a) alone is CO1-CO17, M160, M163-M165 (21 rows); (b)+(c) is CO20-CO50, M161, M162 (28 rows); CO60/CO61/M166 go with PR-c1 (Q3).

### Open questions for the person
Q1. (a) denies the word `--uninstall` in any command, whatever script runs it (default; catches renamed copies and the stdin form, CO4/CO5; another tool's `--uninstall` flag is a false positive, CO16). Or narrow to `install.sh … --uninstall` in one segment (fewer false positives, CO4/CO5 become accepted gaps)?
Q2. (b) and (c) deny every use, `--dry-run` and `--help` included (default; simpler, no live check needed). Or exempt `--dry-run` (≈ 3 more lines, needs U34/U32 first)?
Q3. PR-c1's planned rule has two gaps found here: a TAB between words (`claude plugin<TAB>disable readback`) and `--all;` (`claude plugin disable --all;echo x`), both allowed by its D6 as written. Fold `T4` and the `([ ;&|()<>]|$)` boundary into PR-c1 before it is built, as SP56/SP57 (default)? Or fix them here in PR-c3 (CO60, CO61, M166)?
Q4. Ship (a), (b), (c) as one PR-c3 after PR-c1 (default, 52 rows, one shared `T4` change), or split (a) from (b)+(c)?
Q5. Keep the (c) `claude import` deny before U32/U33 show it can write a hook-affecting key (default yes: two lines, false positives rare)? Or wait for the live check and drop it if import cannot touch hooks, env or plugins?

Decided (person, 2026-12-07): Q1 any command: deny the word `--uninstall` whatever script runs it. Q2 deny every use of purge and import, --dry-run and --help included. Q3 fold T4 and the `([ ;&|()<>]|$)` boundary into PR-c1 before it is built (SP56/SP57). Q4 split: PR-c3a (--uninstall), then PR-c3b (purge + import). Q5 keep the import deny.
