# Plan: Supercharger + readback coexistence (division of responsibility)
Tier: T0 (this file). Proposed changes carry their own tiers below.
Planner: Opus, 2026-12-08. Read-only survey; no suite, installer or hook was run.
Against: readback `64a87ea` (branch `fix/plugin-off-cli`, uncommitted edits in `hooks/test-guard.sh`, `tests/test-hooks.sh`, docs: another session is mid-change there). Supercharger (SC) clone master `6a2fc62f`, `lib/utils.sh:12` `VERSION="4.5.2"`; installed `~/.claude/supercharger` also 4.5.2. `gh pr list` / `gh issue list` on SC: empty.
This machine: SC classic install (187 `#supercharger` entries in `~/.claude/settings.json`); readback via `install.sh --user` (5 `#readback` entries, `~/.claude/hooks/readback/`, `~/.claude/rules/readback.md` identical to repo `rules/readback.md`); no readback plugin enabled.

Owner intent (input): each works alone; SC = guardrails, readback = review loop; together they complement, no double work, no duplicated defence, each guards its own core and trusts the other.

## 1. Finding up front
Most of the coexistence layer is already built and merged on both sides (SC 4.5.0/4.5.1, readback PRs #42-#45). It works by one direction of trust: SC tells readback what it covers; readback stands down. What is left is small and specific:
- G1 parity hole: when SC covers `claim-evidence-gate`, readback's own rule "cite command and exit code" is no longer checked by anyone.
- G2 readback's off switch does not reach SC's readback arms (documented as intended, `docs/hooks.md:56`), and those arms also run with readback uninstalled.
- G3 readback's Bash `.claude` deny blocks SC's own slash-command tools in READBACK.md projects (plugin route always; classic route for some commands).
- G4 rule-text overlap with two conflicting numbers (3 attempts vs 2 per gate) and a skills-table route for "code review" that bypasses readback-review.
- G5 two READBACK.md gate parsers (SC `sc_rb_gates`, readback `rb_gates`) with no shared test: a gate SC fails to parse makes readback stand down while SC never counts it.
- G6 friction candidates not yet measured: SC `agent-handoff-gate` refusing reviewer handbacks once; SC `skill-poisoning-scanner` on readback skills; economy minimal tier compressing reproductions.
- G7 `/sc-autopilot full` auto-approves the test-weakening ask whichever side raises it (D-U1 in `docs/plans/off-switch-bash-guard.md`).

## 2. Map

### 2.1 Supercharger (relevant surfaces)
| Surface | Where | Notes |
|---|---|---|
| Rules (always loaded, classic) | `configs/universal/{CLAUDE.md,supercharger.md,guardrails.md,economy.md,anti-patterns.md}` -> `~/.claude/CLAUDE.md`, `~/.claude/rules/*.md` | plugin route injects the same via `hooks/prompt-layer-inject.sh` (plugin-only, `:22-23`) |
| Economy tiers | `configs/economy/{standard,lean,minimal}.md`; `economy-reinforce`, `adaptive-economy`, output style Concise | minimal Safety Override `configs/economy/minimal.md:24-30` |
| Hooks | `hooks/` (~150 registered, catalog `docs/HOOKS.md`) | per-Bash call ~18 blocking hooks (`hooks/agent-router.sh:18` comment) |
| Toggles | `/sc off|on` (`tools/sc-toggle.sh`), `.supercharger.json disableHooks`, `scope/.disabled-hooks`, per-hook env `SUPERCHARGER_*=0`, profiles | `/sc off` also empties readback covers files (`tools/sc-toggle.sh:58-64`) |
| Autopilot / smart-approve | `commands/autopilot.md:8,14`; `hooks/lib-smart-approve.sh` | `full` approves SC guard asks |
| Commands | `commands/*.md` incl. `handoff`, `multi-review`, `stuck`, `scope` | overlap with readback-handoff / readback-review by topic |
| Plugin vs classic | `docs/PLUGIN.md:30` "Pick one channel ... setup detects a classic install and stands down" | SC's own stand-down equivalent exists for its two routes |
| Readback integration | `hooks/lib-readback.sh`, `hooks/lib-readback-covers.sh`, `hooks/project-config.sh:460-469`, `hooks/failure-tracker.sh:26-78`, `hooks/claim-evidence-gate.sh:84-97,148-151,623-628,675-…,860-888`, `hooks/lib-smart-approve.sh:270-301`, `hooks/path-guard.sh:553-561`, `hooks/safety.sh:1873-2040`, strip/restore `lib/hooks.sh:932`, `tools/sc-toggle.sh:361` | tests: `tests/test-readback-{arm,coexist,covers,dirs-selfmod}.sh`, `tests/test-claim-readback-arm.sh` |
| Backlog on readback | `docs/PENDING-2026-11-26.md:110-153` (2.10, item 8: selfmod spellings accepted; checksum follow-up rejected by readback once) | |

### 2.2 readback (matching surfaces)
| Surface | Where |
|---|---|
| Rule | `rules/readback.md` (14 lines, 2.6 KB); plugin session-start prints it; install.sh copy relies on `<cfg>/rules/readback.md` (`hooks/session-start.sh:3-5,19`) |
| Hooks | `hooks/hooks.json`: SessionStart session-start; PreToolUse `Edit|MultiEdit|Write|NotebookEdit|Bash` test-guard; Stop claim-check; PostToolUse(+Failure) Bash gate-count |
| Stand-down for SC | `hooks/lib.sh:251-257` `sc_covers` reads `$HOME/.claude/readback-covers/<sid>`; callers `test-guard.sh:249` (test arm only), `claim-check.sh:8`, `gate-count.sh:7`; notice `session-start.sh:25-35` |
| Never stands down | test-guard config-dir arm (`test-guard.sh:2-3`), by decision Q3/D-U3 |
| SC tool allowlist | `test-guard.sh:89-102` A3: `^bash +(~|<HOME>)/\.claude/supercharger/tools/[a-z0-9_-]+\.sh( +[a-z0-9_.=-]+)* *$` |
| Ask registry writer | `hooks/lib.sh:260-…` `rb_ask_reg` -> `${CLAUDE_CONFIG_DIR:-~/.claude}/hook-asks/<sid>`, no `keep` prefix |
| Off switch | `scripts/readback-toggle.sh` (`p-<cksum root>` `:41-43`), witness check `hooks/lib.sh:171-…`; docs `docs/hooks.md:36-57` |
| Install route stand-down | `hooks/lib.sh:9-30` (`rb_plugin_on`, `rb_dup_user`), `docs/install.md:24` |
| Coexistence docs | `docs/hooks.md:59-63`, `docs/enforcement.md:148,161-182` |
| Tests touching SC | `tests/test-hooks.sh:69,105-112,323,621-743,926` |

## 3. Overlap and conflict matrix
Status: OK = coordinated, no double work. DUP = same logic in both, one fires. CONFLICT = contradictory instruction or block. GAP = nobody does it when both installed. FRICTION = false block / extra round trip.

| # | Concern | SC evidence | readback evidence | Status |
|---|---|---|---|---|
| M1 | Test weakening on Edit/Write | `test-integrity-guard` (Edit,MultiEdit,Write) | `test-guard.sh:249` stands down via covers | OK |
| M2 | Exit masking before run | `test-mask-guard` (Bash) | none pre-run; covers lists it, only the notice uses it (`session-start.sh:25`) | OK (complementary) |
| M3 | Claim vs evidence at Stop | `claim-evidence-gate` readback arm: unevidenced edit, masked gate, contradicted | `claim-check.sh:8` stands down | DUP (one fires) |
| M4 | Reply cites command + exit code | absent (`grep -n 'cite' hooks/claim-evidence-gate.sh` → none) | `claim-check.sh:52` "the reply cites no exit code"; rule `rules/readback.md:10` | GAP when covered (G1) |
| M5 | Cited code differs from real rc | `contradicted` uses failure text / is_error, not cited number | `claim-check.sh:56-59` | partial GAP when covered |
| M6 | 2 failures at one gate -> handoff | `failure-tracker.sh:38` same text as readback | `gate-count.sh:7,28` stands down | DUP (one fires; SC hosts a readback rule) |
| M7 | Attempts limit (rule text) | `configs/universal/supercharger.md:32` "After 3 attempts" | `rules/readback.md:11` "Two failed attempts at the same gate" | CONFLICT (G4); hooks enforce 2 at gates, so text only |
| M8 | Issues list | `supercharger.md:78-83` (BROKEN/RISK/NOT DONE/UNKNOWN, Fix, "I caused this") | `rules/readback.md:14`; `skills/readback-triage/SKILL.md:42-46`, `skills/readback-handoff/SKILL.md:13` same tags | OK (compatible; wording "not checked" vs UNKNOWN in rule line 14) |
| M9 | Verification gate text | `configs/universal/CLAUDE.md:14-18`, `supercharger.md:66-76`, `guardrails.md:7` | `rules/readback.md:5,10` | DUP text, compatible |
| M10 | Code-review route | global CLAUDE.md skills table "Code review → superpowers:requesting-code-review" (installed `~/.claude/CLAUDE.md`; source not in SC repo `configs/`: UNKNOWN who writes it) | `skills/readback/SKILL.md` "any code change in a project with READBACK.md" | CONFLICT (G4) |
| M11 | Model routing | "Model & Effort Routing (by Token Optimizer)" block in `~/.claude/CLAUDE.md` (haiku/sonnet/opus by difficulty; third party, not in SC `configs/`) | `rules/readback.md:3` mid-tier builds, stronger reviews; `~/.claude/rules/workflow.md` (user file) | CONFLICT in user config, not in either repo |
| M12 | Handoff | `commands/handoff.md` (`disable-model-invocation: true`) | `skills/readback-handoff` | OK (SC one is person-invoked) |
| M13 | Multi-reviewer | `commands/multi-review.md` (model-invocable) | `skills/readback-review` | overlap by topic; FRICTION only if agent picks SC's in a READBACK.md project (UNKNOWN) |
| M14 | Shared state: covers | written `lib-readback-covers.sh:87-98`, emptied `sc-toggle.sh:58-64`; protected `path-guard.sh:553-561`, `safety.sh:1873-2040` | read `lib.sh:253-257`; protected `test-guard.sh` (Bash + Edit arms) | DUP defence |
| M15 | Shared state: hook-asks | read `lib-smart-approve.sh:280-301`, deleted `session-end.sh:71` (per hook-asks plan); protected same as M14 | written `lib.sh:260-…`; protected `test-guard.sh` | DUP defence |
| M16 | readback-off flags | not protected, not read | written by toggle, protected by test-guard (`docs/hooks.md:47`) | OK (readback owns) |
| M17 | readback off -> SC readback arms | arms key only on `READBACK.md` (`claim-evidence-gate.sh:87`, `project-config.sh:464`, failure-tracker) | `docs/hooks.md:56` "not affected" | GAP (G2) |
| M18 | readback uninstalled, READBACK.md committed | SC arms still run; failure-tracker text says "write readback-handoff" (`failure-tracker.sh:38`), a skill that is absent | n/a | standalone leak (G2) |
| M19 | SC slash-command tools in a READBACK.md project | plugin commands call `${CLAUDE_PLUGIN_ROOT}/tools/*.sh|*.py` (`commands/why.md:26,37`, `status.md:25`, `mcp-audit.md:13`, …); classic installed `~/.claude/commands/*.md` mostly `bash ~/.claude/supercharger/tools/x.sh`, one `bash "$HOME/.claude/supercharger/tools/cache-clear.sh` | A3 allows only `bash ~|<HOME>/.claude/supercharger/tools/<name>.sh` + args `[a-z0-9_.=-]` (`test-guard.sh:101`) | FRICTION (G3): plugin route, `python3 …`, quoted `$HOME`, args with `:` or `/` denied |
| M20 | Agent writing project `.claude/...` via Bash (SC `/sc-learn` -> `.claude/supercharger/lessons.jsonl`, `/sc-reflect`) | `commands/learn.md:14`, `reflect.md:48` | Bash `.claude` mention denied (`test-guard.sh:132`); Write tool allowed | FRICTION, minor (agent retries with Write) |
| M21 | Ask under autopilot | `full` approves SC guard asks (`autopilot.md:14`); readback lines without `keep` are approved under full (`lib-smart-approve.sh:297-299`) | `rb_ask_reg` writes no `keep` | G7: decision needed |
| M22 | Reviewer handback | `agent-handoff-gate.sh` refuses first report matching `failed to`, `i could not`, `todo`, `error when` once per agent | reviewer findings quote failures and "could not reproduce" by design | FRICTION, UNKNOWN rate (G6) |
| M23 | Economy vs reviewer/triage output | minimal tier: "Max 4 bullets", fragments; `supercharger.md:22-25` says other rules set content | reproduction per finding, literal test rows | RISK of compressed repros (G6) |
| M24 | Session-start injections | `prompt-layer-inject` (plugin only), `standards-inject`, `learn-from-blocks`, `session-memory-inject`, … | plugin copy prints rule 2.6 KB; install copy prints only notices | OK; double rule only if readback plugin + install.sh both (documented `docs/install.md:24`) |
| M25 | Instruction double load | ~21 KB always-loaded on this machine (`wc -c`): SC 17.9 KB incl. CLAUDE.md | `readback.md` 2.6 KB + user `workflow.md` 1.8 KB that restates readback.md almost line for line | DUP text ≈ 2 KB ≈ 500 tokens/session; not a driver |
| M26 | Per-prompt / per-call cost | several UserPromptSubmit injectors; ~18 blocking hooks per Bash | 0 per prompt; +1 PreToolUse (Bash/Edit) +1 PostToolUse (Bash), only after `rb_on` (READBACK.md) | UNKNOWN ms; readback adds ≈2 processes per Bash call |
| M27 | settings.json strip/restore | per-hook tag strip (`lib/hooks.sh:932`, `sc-toggle.sh:361`), tested `test-readback-coexist.sh` | install adds tagged groups, keeps others (`docs/hooks.md:15`) | OK |
| M28 | Uninstall | SC leaves `readback-covers/` files (pruned >7 d, `lib-readback-covers.sh:100`); harmless: new sid = no file = readback acts | `--uninstall` removes tagged entries; leaves `hook-asks` files SC reads until session-end | OK |
| M29 | `disableAllHooks` | rule `supercharger.md:51-57` tells agent to report; covers empty (`lib-readback-covers.sh:39-46,55`) | not covered (`docs/enforcement.md` "What this does not cover") | OK (both dead; SC rule is the only notice) |
| M30 | Version skew | SC < 4.5.0 writes no covers | readback then runs all hooks; SC old claim gate generic arm also runs → two Stop nudges possible | RISK, documented (`tests/test-hooks.sh:730` V3) |
| M31 | Path bases | covers `$HOME/.claude` on both sides (ignores `CLAUDE_CONFIG_DIR`); hook-asks `${CLAUDE_CONFIG_DIR:-$HOME/.claude}` on both | sid sanitiser `[A-Za-z0-9-]` (covers) vs `[A-Za-z0-9_-]` (hook-asks), consistent per dir | OK, but two conventions |
| M32 | Gate parsing | `lib-readback.sh:22-48` (64 KB, drop cut last line, odd-quote skip, `(`/`<` cut, substring match `claim-evidence-gate` `_glike`) | `rb_gates` / `rb_scan` (word-boundary match, `docs/hooks.md:6`) | DUP parser, no shared fixture (G5) |
| M33 | SC blocks readback's own work | memory note: SC harness-tamper blocks agent `claude --plugin-dir`, abs paths outside project, `.env`-like jq | n/a | owner workflow friction, not runtime; keep (SC core) |

## 4. Division of responsibility
| Concern | OWNER | Non-owner must NOT | Interface (exists / proposed) |
|---|---|---|---|
| Shell/Edit safety, secrets, git, MCP, self-protection of own files and kill switch | SC | readback adds no general guards; does not protect SC's off switch | — |
| Tests not weakened (Edit) | SC when present, readback standalone | readback test arm runs only when not covered | covers file (exists) |
| Exit masking pre-run | SC | readback adds no pre-run mask guard | — |
| Evidence vs claim at Stop (ran after edit, masked, contradicted) | SC when present, readback standalone | double-blocking the same reply | covers (exists) |
| Citation format (command + exit code + environment) | readback | SC must not add a citation arm | C4: claim-check keeps citation arm when covered |
| 2 fails at one gate -> handoff | readback rule; SC hosts the counter when present | two nudges | covers (exists); C8 shared fixture |
| Generic retry limit | SC | readback states only the per-gate case | C2: SC rule defers to a stricter project rule |
| Tiers, plan, review, triage, round caps, handoff note | readback | SC skills table / commands must not be preferred in a READBACK.md project | C11 one line |
| Issues list format | SC for any reply; readback for triage/handoff | diverging tag names | keep identical tags (C10 wording) |
| Reply length | SC economy | readback adds no length rules | C3 floor: repros/test rows verbatim |
| Models per role | readback (per project) | SC routing other than the Fable ask | user-config cleanup (C1) |
| readback off switch and its flags | readback | SC must not protect or parse the witness | C6: SC treats any flag present as "drop readback arms, cover nothing"; readback then decides |
| SC off switch | SC | readback must not guard it | A3 allowlist (exists), widened by C9 |
| covers / hook-asks integrity | readback (both files protect readback's asks and stand-down) | SC adds no new spellings | freeze SC code (Section 8); keep it for the non-READBACK.md-project window |
| Ask never auto-approved | owner decision D3 | — | `keep<TAB>` prefix (exists in SC reader) |
| disableAllHooks notice | SC rule | readback adds none | — |
| Reviewer handback quality gate | SC (generic), but reviewer output exempt if measured FP | — | C5 after measurement |

Detection is by presence only, both ways: covers file (SC -> readback), hook-asks file and readback-off dir (readback -> SC). No env vars across processes, no hard dependency.

## 5. Proposed changes
Tier for readback per `CLAUDE.md` tier map (hooks/** T2; docs/tests T0; else T1). SC side: risk only.

| ID | Repo | Files | Tier / risk | Change | Test row (input -> expected) | Effort | If skipped |
|---|---|---|---|---|---|---|---|
| C1 | none (user config) | `~/.claude/rules/workflow.md` | user | Cut lines that restate `rules/readback.md`; keep only deltas (Fable ban, cap wording). Decide whether the token-optimizer routing block in `~/.claude/CLAUDE.md` yields to readback's model rule in READBACK.md projects | `grep -c 'Tiers by path' ~/.claude/rules/workflow.md` -> `0` | S | ~450 tokens/session of duplicate text; three model-routing statements |
| C2 | SC | `configs/universal/supercharger.md:32` | low | Append: "A stricter limit set by a project rule (e.g. two failures at one gate) wins." Also `:51-57`: "every hook" instead of "Supercharger's guards" (covers other plugins' hooks) | `grep -c 'stricter limit set by a project rule' configs/universal/supercharger.md` -> `1` | S | agent sees 3 vs 2; hooks still nudge at 2 |
| C3 | SC | `configs/economy/minimal.md:24-30` (and lean if it has an override) | low | Safety Override bullet: "Reproduction steps, test rows and commands someone must run: keep verbatim" | `grep -c 'Reproduction steps, test rows' configs/economy/minimal.md` -> `1` | S | reviewer repro/test rows compressed to fragments at minimal |
| C4 | readback | `hooks/claim-check.sh`, `tests/test-hooks.sh`, `docs/hooks.md` | T2 | When `sc_covers claim-evidence-gate`: skip the "no command/no gate/masked" verdicts (SC owns), keep only "reply cites no exit code" and "cited code differs" | R1: covers `claim-evidence-gate`, gate run after edit rc 0, reply `Done, tests pass.` -> `{"decision":"block"…"the reply cites no exit code"…}` · R2: same, reply `Done: npm test exit 0.` -> rc 0, empty stdout · R3: covers set, no gate run after edit, reply `Done.` -> empty stdout (SC owns) · R4: no covers, R3 input -> block "no gate command ran after the last edit" (unchanged) | M | readback's citation rule silently unchecked whenever SC is present |
| C5 | measure first, then SC | `hooks/agent-handoff-gate.sh` | medium | Replay real readback reviewer handbacks (SC's own replay method, `agent-handoff-gate.sh` comment "2026-11-10 replay") through the gate; build only if FP rate > 0. Then: skip refusal when the report has the readback review header line `Reviewer model:` (quality nudge, not security) | replay set: count of refusals -> recorded number; after fix, header report with `I could not reproduce M2` -> no deny | M | one extra handback per reviewer, maybe |
| C6 | SC | `hooks/claim-evidence-gate.sh:87`, `hooks/failure-tracker.sh` (readback branch), `hooks/lib-readback-covers.sh:51-55` | medium | readback arms and covers names run only when `${CLAUDE_CONFIG_DIR:-$HOME/.claude}/readback-off/` holds no entry. Presence only, no witness parsing: when SC drops coverage, readback's own hooks (which verify the witness) take over | F1: READBACK.md, `readback-off/global` exists, SessionStart -> covers file empty · F2: same, Stop with unevidenced edit claim -> claim gate readback arm silent (generic arm only) · F3: no flag dir -> covers lists `claim-evidence-gate` (unchanged) | M | `/readback-off` leaves SC enforcing readback rules; person sees readback "off" but still blocked |
| C7 | SC | `hooks/failure-tracker.sh:38` | low | Text: "write a handoff note (readback-handoff if installed)" | READBACK.md, gate fails twice -> additionalContext contains `if installed` | S | dangling skill name when readback is absent |
| C8 | both | `tests/fixtures/readback-gates.md` + `tests/test-hooks.sh` (readback, T0), `tests/test-readback-arm.sh` (SC, low) | T0 / low | One shared fixture (byte-identical copy in each repo, header says so) with rows: plain, backticked, `( … )`, `< file`, odd quote, escaped `\|`, 64 KB cut; each repo asserts its parsed gate list against the same literal expected list. Declared divergences listed in the fixture header | each row -> literal expected gate string (e.g. `` `npm test -- --grep (unit)` `` -> `npm test -- --grep` in both) | M | readback stands down for failure-tracker while SC never sees the gate: 2-fail nudge lost |
| C9 | readback | `hooks/test-guard.sh:89-102`, `tests/test-hooks.sh`, `docs/hooks.md:5` | T2 | Widen A3 to SC's real invocation forms: `bash|python3`; prefixes `~`, `<HOME>`, `"$HOME`, and `<cfg>/plugins/cache/<market>/supercharger/<ver>/`; `tools/<name>.(sh|py)`; args add `:`. Still one simple command, no `;&|<>$\``, quotes only around the path | P1: `bash "$HOME/.claude/supercharger/tools/cache-clear.sh"` -> allow · P2: `python3 ~/.claude/supercharger/tools/mcp-audit.py` -> allow · P3: `bash ~/.claude/plugins/cache/m/supercharger/4.5.2/tools/subagent-report.sh --latest` -> allow · P4: `bash ~/.claude/supercharger/tools/x.sh; rm ~/.claude/readback-off/global` -> deny · P5: `bash ~/.claude/readback-off/x.sh` -> deny | M | SC slash commands fail in READBACK.md projects (plugin route: all of them) |
| C10 | readback | `rules/readback.md:14` | T1 | "broken, risky, not done, not checked" -> "BROKEN, RISK, NOT DONE, UNKNOWN" (same tags as SC and readback-triage) | `grep -c 'BROKEN, RISK, NOT DONE, UNKNOWN' rules/readback.md` -> `1` | S | cosmetic drift |
| C11 | SC (or user CLAUDE.md, see U3) | skills table in `~/.claude/CLAUDE.md` | low | One line under the table: "A project's own review protocol (READBACK.md) replaces the review rows." | `grep -c "project's own review protocol" ~/.claude/CLAUDE.md` -> `1` | S | agent may run superpowers review instead of readback-review |
| C12 | readback | `docs/hooks.md:59-63`, `docs/enforcement.md:161-182` | T0 | Replace prose with the Section 4 table (owner / interface), name C4/C6 behaviour | doc check: `grep -c 'Owner' docs/hooks.md` -> ≥1 | S | contract lives only in this plan |

Decisions the owner must make (not builder calls):
- D1 (C4): accept two Stop messages on one reply when SC blocks unevidenced and readback blocks no-citation? Alternative: readback citation check runs only when SC's arm let the stop through (needs an SC "verdict" file: rejected here as a new shared state file).
- D2 (C6): presence-only flag check means a stale flag for another project also drops SC arms; readback's hooks then enforce, so nothing goes unguarded. Accept?
- D3 (G7): should test-weakening asks be `keep` (never auto-approved, even under `/sc-autopilot full`)? readback side: `rb_ask_reg` writes `keep<TAB>` (1 line, T2). SC side, when it covers: test-integrity-guard registers `keep` in READBACK.md projects. Default today: both auto-approved under full.
- D4: move the 2-fails counter back into readback only (SC drops its readback branch and `failure-tracker` from covers)? Recommendation: no; it works and C8 removes the drift risk.

## 6. PR order (smallest first)
| PR | Contents | Repo | Independent? |
|---|---|---|---|
| P1 | C10 + C12 | readback | yes |
| P2 | C2 + C3 + C7 | SC | yes |
| P3 | C1 (+ C11 if the table is user-owned) | user config, by the person | yes |
| P4 | C8 fixture | both (two PRs, same fixture bytes) | yes; do before P6 |
| P5 | C9 A3 widening | readback, T2 (Opus plan, R1/R2) | coordinate with the uncommitted test-guard work on `fix/plugin-off-cli` |
| P6 | C4 citation arm | readback, T2 | yes; D1 first |
| P7 | C6 off flag | SC | after D2; readback needs no change |
| P8 | C5 | SC | only after the replay shows FPs |

## 7. Do-nothing baseline
- No double firing today on the three covered pairs (M1, M3, M6); tags keep install/uninstall/`/sc off` safe (M27).
- Costs of doing nothing: G1 citation unchecked with SC present; G2 `/readback-off` only half off; G3 SC commands denied in readback projects; G5 silent drift between parsers; ~500 tokens/session duplicate text. None is a security hole for SC's core; G1 and G5 weaken readback's core.

## 8. What NOT to build
- No mutual protection of off switches: SC does not guard `readback-off/`; readback does not guard SC's kill switch or `sc-toggle` (A3 keeps allowing it).
- No new spellings in SC's readback-dir selfmod code (`safety.sh:1873-2040`, `path-guard.sh:553-561`): freeze it. Keep it only because readback's test-guard is inactive outside READBACK.md projects (an agent elsewhere could touch another session's covers). readback stays the owner.
- No checksum/nonce scheme on covers (already rejected; `PENDING-2026-11-26.md:153`).
- No SC parsing of readback's witness lines; no readback parsing of SC's disabled-hooks/profile files (`sc_covers` fallback was removed on purpose).
- No new shared state files or cross-repo env vars beyond the three existing presence signals.
- No readback economy/length rules; no SC tier/review/triage logic.
- No readback stand-down of its config-dir arm for any SC guard (SC does not cover `readback-off` or transcripts).
- No SC Bash test-write guard just for readback until SC builds it for itself (`PENDING-2026-11-26.md:135-137`); then add its name to covers and to a readback `sc_covers` call.

## 9. Unknowns the owner must run live
- U1 Latency: `/sc-perf` (SC) with and without readback hooks, in a READBACK.md project, 20 Bash calls; record per-call ms.
- U2 Plugin-route SC + readback: does any SC `${CLAUDE_PLUGIN_ROOT}/tools` command run in a READBACK.md project today (expect deny, confirms G3)? Do `!`-prefixed command lines (`commands/perf.md:13`) pass through PreToolUse at all?
- U3 Who writes the "Skills" and "Model & Effort Routing" blocks in `~/.claude/CLAUDE.md` (not in SC `configs/universal/CLAUDE.md`): SC installer, token-optimizer, or the person? Decides where C11 lives.
- U4 `skill-poisoning-scanner` / `skill-integrity-guard` on readback skills (they mention `git push`, `--no-verify`, deny rules): any ask or deny?
- U5 Reviewer handbacks through `agent-handoff-gate` (C5 replay).
- U6 Does SC `subagent-safety` context ("Run tests after changes") reach readback's read-only reviewer and cause it to try writes?
- U7 Are subagents under the economy tier/output style at all (M23)?
- U8 `rb_root` vs SC `CLAUDE_PROJECT_DIR:-$PWD` when `CLAUDE_PROJECT_DIR` is unset and cwd is a subdir: do both pick the same READBACK.md?
- U9 `/sc-multi-review` vs readback-review selection in a READBACK.md project (one prompt "review this diff").
- Live method: `memory/live-hook-check-method.md` (person runs the headless script; agents cannot launch `claude --plugin-dir`).

## Issues
- UNKNOWN: all latency/token numbers except static byte counts; nothing was run. Fix: U1.
- UNKNOWN: G6 friction items (U4-U7, U9) are inferred from code, not observed. Fix: live checks above.
- UNKNOWN: origin of the skills/model-routing blocks in `~/.claude/CLAUDE.md` (U3). Fix: grep the token-optimizer plugin and SC installer output.
- RISK: C9 widens a T2 deny allowlist; needs an Opus plan and mutation rows. Fix: not done.
- RISK: C4 may give two Stop messages per reply (D1). Fix: owner decision.
- RISK: readback `hooks/test-guard.sh` has uncommitted edits by another session; C9 must rebase on them. Fix: not done.
- NOT DONE: no code, tests or docs outside this file were changed (by instruction).
- NOT DONE: SC `docs/KNOWN-ISSUES.md` and `PENDING` 2.14 not read in full; may hold more readback items.

Decided (person, 2026-12-08, "do all one by one" on the orchestrator's recommendations): D1 accept two Stop messages. D2 accept. D3 yes, test-weakening asks are `keep` (never auto-approved, also under `/sc-autopilot full`). D4 no, counter stays in Supercharger; C8 fixture removes the drift risk. C10 review waived (one-line tag change, gates green). C1 (workflow.md trim, model-routing block) is the person's own config edit.
