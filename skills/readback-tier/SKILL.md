---
name: readback-tier
description: Use at the start of any change, and again when the diff grows, to classify it T0, T1 or T2 by file path and escalate on risky constructs.
---
# readback-tier

Tiers are set by path and by what the diff adds, never by the author's opinion.

## Steps
1. Read the tier map in the per-project table: `READBACK.md` at the repo root, or the readback section of CLAUDE.md/AGENTS.md. If missing, ask the user to fill in the template next to this skill ([PROJECT.md](PROJECT.md)) and save it as `READBACK.md` first.
2. Define `<base>` as the merge-base with the target branch (`git merge-base HEAD <target>`).
3. List changed files: `git diff --name-only <base>`, plus `git status --short` for uncommitted and untracked files.
4. Match each file to the map. The change takes the highest tier of any file.
5. Scan the added lines for escalation triggers: the `Escalation triggers` row of the per-project table if filled in (it replaces the defaults), else the defaults below. Any hit raises T1 to T2:
   - a new regular expression
   - a new loop over input you do not control
   - a new timeout or time budget
   - a new exemption, allowlist or bypass
   - new concurrency: a task, thread, spawn or async callback
   - new shared mutable state, a state machine, or a handler that can re-enter during its own update
   Deterministic first pass (a hit raises the tier; no hit lowers nothing, so still read the diff for loops over input and state machines, which grep cannot see):
   ```
   added()   { git diff -U0 <base> | grep -E '^\+([^+]|$)'; }
   removed() { git diff -U0 <base> | grep -E '^-([^-]|$)'; }
   added | grep -nE 'Regex::new|regex!|re\.compile|new RegExp|Pattern\.compile|regexp\.(Must)?Compile'   # regex
   added | grep -niE 'timeout|deadline|setTimeout|setInterval|Duration::from|time\.sleep|asyncio\.sleep'  # timeout
   added | grep -niE 'allowlist|whitelist|bypass|exempt|skip_auth|noqa|eslint-disable|#\[allow|@SuppressWarnings'  # exemption
   added | grep -nE 'async |await|spawn|thread::|go func|Promise|asyncio|Task\.Run|addEventListener|\.on\('  # concurrency
   added | grep -nE 'Mutex|RwLock|RefCell|Rc<|Arc<|[Aa]tomic|static mut|lazy_static|OnceCell|global '  # shared state
   added | grep -nE '\.skip\(|xit\(|xdescribe\(|@pytest\.mark\.skip|#\[ignore\]|t\.Skip|@Disabled'  # skipped tests -> T1 at least
   removed | grep -nE 'fn test_|#\[test\]|def test_|\bit\(|\btest\(|@Test'  # deleted tests -> T1 at least
   ```
   Adjust the patterns to your stack in the per-project table's `Escalation triggers` row.
   Probe selectors choose readback-review's probe lists and never change the tier. Report each that fires:
   - async: the concurrency or shared-state trigger above fired.
   - error-path: added | grep -nE 'trap |finally|defer |\|\| *(return|exit)|unlink|\.delete(Many)?\(|DELETE FROM|catch *(\([^)]*\))? *\{ *\}|except[^:]*: *(pass)?$|\.catch\(\(\) *=>'
   - wiring: a new file in a folder the base does not have (`git diff --name-status <base>`, then `git cat-file -e <base>:<dir>` fails), or a changed routing, rules, schema or app-config file: `git diff --name-only <base> | grep -E '(^|/)(middleware|routes?|router)\.[a-z]+$|\.rules$|schema\.prisma$|(next|vite)\.config|vercel\.json$|netlify\.toml$|\.env\.example$|manifest\.json$|settings\.json$|hooks\.json$'`
   - test-integrity: step 6 applies, or an existing test file loses lines: `git diff -U0 --diff-filter=MD <base> -- <test paths> | grep -E '^-([^-]|$)'` prints anything. New test files alone do not fire it.
   On the 30 changes of the 2026-11 pilot, error-path fired on 13 and wiring on 11.
6. A diff that deletes, skips or weakens tests is T1 at least, even when the files sit under a T0 path.
7. A person may raise a tier, never lower it. The builder cannot lower one.

## Tier process
- T0 (docs, tests, copy): automated gates only.
- T1 (features, refactors): gates, one fresh review.
- T2 (auth, payments, security checks, migrations, input parsing, CI/deploy): readback-plan, gates, reviews as capped in readback-triage.

## Output format
```
## Tier: <T0|T1|T2>
Base: <sha>
Files: <file -> tier, one per line>
Escalations: <trigger and file:line, or none>
Probe lists: <async, error-path, wiring, test-integrity, or none>
Process: <one line>
```
