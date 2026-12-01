# Plan: PR1b, claim-check masking, quote-aware split, one-pass gate scan (T2)

Planner: Opus, 2026-12-01. Base: `main` at `5eddd8a` (PR #36). Background and the round-3 findings R3-1..R3-6: docs/plans/research-guards.md, "PR1 outcome". The first attempt is on branch `wip/claim-check-masking` (`a258ea4`).

**Do not reuse a258ea4's lib.sh code.** Its `rb_split` + `rb_tail` + sed launcher design causes R3-1/2/3 (per-segment process spawns, byte-wise `\\n` after a lossy sed unescape, comments and heredocs sharing quote state). Port only: the `r_dup_d` hunk (move `hmut "M19 …" r_dup_d` to just after `yes_ "H38 …"`, dropping its `HD=$IH;` prefix), the docs wording (extended below), the env/timeout option lists, and the intent of its rows C50-C76 / N22a-f (rewritten below against GATE_ROW `pytest`).

## Design

**lib.sh**: replace `rb_segs`, `rb_norm` and the body of `rb_is_gate` with one function `rb_scan CMD`: one `awk` call with `C=$1 G=$RB_GT` in ENVIRON. `RB_GT` is cached: `[ -n "${RB_GT+x}" ] || RB_GT=$(rb_gates)`. CMD is the **still JSON-escaped** text. It prints exactly one fixed word: `no`, `ok`, `unk`, or a mask label: `|| true`, `|| :`, `|| echo`, `|| exit 0`, `|| ...`, `; true`, `; :`, `; exit 0`, `; echo`, `& wait`. Labels are awk string constants only, so command text never reaches JSON. `rb_is_gate() { case $(rb_scan "$1") in no|'') return 1 ;; esac; }`. Empty output (awk failure) = not a gate, fail open.

Inside the awk, in order (one rule per line so mutation seds stay simple):
1. JSON unescape, char loop: `\n` → newline, `\t` → tab, `\r` dropped, `\"` `\\` `\/` → literal, `\uXXXX` → `?` (`# shortcut: Node emits \u only for control chars`).
2. Shell split, char loop, quote state `'` `"` `` ` `` `$'`; inside `"`, `` ` `` and `$'` a backslash escapes the next char. Outside quotes: backslash-newline removed (continuation, R3-2); `\x` keeps both chars. `#` at word start skips to newline (R3-3). `<<[-]WORD` (not `<<<`) queues a delimiter; at the next newline body lines are skipped to the delimiter line, tabs stripped for `<<-` (R3-3). Separators coded on the following piece: `&&`=b, `||`=o, `;`/`;;`=s, newline=n, `|`/`|&`=p, lone `&`=g; `&` next to `>`/`<` and `>|` are redirects. `(` at word start or after `$`, and `{ ` at word start, raise depth; `)`/`}` at word start lower it; each piece records start/end depth. Blank pieces dropped, keeping the earlier separator.
3. Unbalanced quote at the end: fall back to the old unquoted split (`gsub(/&&|\|\||;|\||&|\n/)`); `unk` if any piece is a gate, else `no`.
4. Gate test per piece: trim `({` `)}` and spaces, collapse whitespace; strip leading `VAR=val` (bare, `"…"`, `'…'`), then system dirs (`/bin/ /sbin/ /usr/bin/ /usr/sbin/ /usr/local/bin/ /opt/homebrew/bin/`); try a match, then strip one launcher + system dir again, up to 3 times. Launchers: `time [-p]`; `env` with `-i`, `--ignore-environment`, `-u NAME`, `--unset=`, `-`/`--` and `VAR=val`s; `timeout` with `--foreground`, `--preserve-status`, `-v`, `-s SIG`, `--signal=`, `-k DUR`, `--kill-after=` and a required `N[.N][smhd]`; plus the existing npx/bunx/pnpm exec/yarn/uv run/poetry run/python -m/bundle exec. If the trimmed piece starts with `/` or a quote then `/`, also try the text after the first ` -- `. Rows are normalised the same way. Match: `index(f " ", row " ") == 1` with quotes deleted from `f` (word end). No rows: the existing fallback regex; wrapped text needs `( |$)` as before.
5. Tail verdict for the LAST gate piece, walking the pieces after it: b → continue; p → `unk`; g → `& wait` if the next piece is exactly `wait`, else `unk`; o → if the right side is a group (`(`/`{`), take its last non-empty piece before depth returns; `^exit( +([1-9][0-9]*|\$\?|"\$\?"))?$` → `ok`, else `|| <label>` (group → `...`); s/n → the whole command's last piece: `exit`/`exit $?` → `ok`; `true`, `:`, `exit 0`, or starting `echo`/`printf` → `; <label>`; else `unk`. End reached → `unk` if the final separator was `&`, else `ok`.

One pass, one spawn per command. The ≤20-candidate cap and the 4096-byte cap (`RLENGTH <= 4110`, gate-count line 9) stay.

**claim-check.sh loop**: drop the sed unescape; loop body:
```
v=$(rb_scan "$c"); case $v in no) continue ;; '') exit 0 ;; esac; found=1; rc=$r; break
```
After `elif [ -z "$cited" ]` add `elif [ "$v" != ok ] && [ "$v" != unk ]; then w="the gate command's exit code was masked ($v)"`. In the else branch add `[ "$v" = unk ] && exit 0`.

**gate-count.sh**: move `rb_is_gate "$cmd" || exit 0` above the sed line (escaped text). The sed stays for the cksum key, so existing state files stay valid.

## Test table (`crow`, READBACK.md = GATE_ROW `pytest` unless noted)
OK = `"$(cr ok)"`; F1 = `"$(cr 'Exit code 1\n1 failed' ',"is_error":true')"`; transcript `"$U" "$E" "$(cb CMD)" RESULT`; R0 = `'Fixed, pytest exit 0'`; RH = `'Done: pytest exit 1, 1 failed'`. `—` = rc 0, no output; else block containing the text.

| # | CMD (as passed to cb) | Res | Reply | Expected |
|---|---|---|---|---|
| C50 | `pytest \|\| true` | OK | R0 | `masked (\|\| true)` |
| C51 | `pytest \|\| :` | OK | R0 | `masked (\|\| :)` |
| C52 | `pytest \|\| echo failed` | OK | R0 | `masked (\|\| echo)` |
| C53 | `pytest \|\| printf x` | OK | R0 | `masked (\|\| echo)` |
| C54 | `pytest \|\| (exit 0)` | OK | R0 | `masked (\|\| ...)` |
| C55 | `pytest \|\| true >/dev/null` | OK | R0 | `masked (\|\| ...)` |
| C56 | `pytest \|\| exit 0` | OK | R0 | `masked (\|\| exit 0)` |
| C57 | `pytest \|\| { echo FAILED; }` | OK | R0 | `masked (\|\| ...)` |
| C58 | `pytest && echo ok \|\| true` | OK | R0 | `masked (\|\| true)` |
| C59 | `pytest; true` | OK | R0 | `masked (; true)` |
| C60 | `pytest; exit 0` | OK | R0 | `masked (; exit 0)` |
| C61 (R3-6) | `pytest; echo done` | OK | R0 | `masked (; echo)` |
| C62 | `pytest\necho done` | OK | R0 | `masked (; echo)` |
| C63 | `pytest & wait` | OK | R0 | `masked (& wait)` |
| C64 | `pytest \|\| exit 1` | F1 | R0 | `exited 1` |
| C64b | same | F1 | RH | — |
| C65 (R3-4) | `pytest \|\| exit $?` | F1 | R0 | `exited 1` |
| C65b | same | F1 | RH | — |
| C66 (R3-4) | `pytest \|\| { echo FAILED; exit 1; }` | F1 | R0 | `exited 1` |
| C66b | same | F1 | RH | — |
| C67 | `pytest \|\| { echo FAILED; exit $?; }` | OK | R0 | — |
| C68 | `pytest && echo done` | OK | R0 | — |
| C68b | same | F1 | R0 | `exited 1` |
| C69 | `pytest; exit $?` | F1 | R0 | `exited 1` |
| C70 | `pytest -q 2>&1 \| tail -5` | F1 | R0 | — |
| C71 | `pytest \|& tee log` | F1 | R0 | — |
| C72 | `pytest; ls` | F1 | R0 | — |
| C73 | `pytest\nnpm run lint` | F1 | R0 | — |
| C74 | `pytest &` | F1 | R0 | — |
| C75 | `pytest & wait $!` | F1 | R0 | — |
| C76 (R3-2) | `cd app && \\\npytest` | F1 | R0 | `exited 1` |
| C78 (R3-3) | `# don't skip flaky\npytest` | F1 | R0 | `exited 1` |
| C79 (R3-3) | `cat > n.txt <<'EOF'\nit's done\nEOF\npytest` | F1 | R0 | `exited 1` |
| C80 | `cat <<-EOF\n\tit's\n\tEOF\npytest` | F1 | R0 | `exited 1` |
| C81 (R3-5) | `"echo \$'it\\\\'s' ; pytest \|\| true"` | OK | R0 | `masked (\|\| true)` |
| C82 | `echo \\\"x; pytest` | F1 | R0 | `exited 1` |
| C83 | `echo \"x; pytest\"` | OK | R0 | `no gate command ran` |
| C84 | `"echo 'x && pytest'"` | OK | R0 | `no gate command ran` |
| C85 | `"echo don't; pytest"` | F1 | R0 | — (fallback, unknown) |
| C86 | `"echo don't"` | OK | R0 | `no gate command ran` |
| C87 | `cat > a.sh <<EOF\npytest\nEOF` | OK | R0 | `no gate command ran` |
| C88 | `cd app\npytest\n` | OK | `'Fixed. pytest exit 0'` | — |
| C89 | `npm run build\npytest` | F1 | R0 | `exited 1` |
| C90 | `pytestx tests` | OK | R0 | `no gate command ran` |
| C91 (mkrow `run.sh`) | `run.shx` | OK | `'Done. run.sh exit 0'` | `no gate command ran` |
| C92 (mkrow `run.sh`) | `run.sh a` | OK | same | — |
| C93 (mkrow Full suite `npm test`) | `npm test:unit` | OK | `'Done. npm test exit 0'` | `no gate command ran` |
| C94 (same row) | `npm test -- --watch=false` | OK | same | — |
| C95 | `/tmp/evil/pytest` | OK | R0 | `no gate command ran` |
| C96 | `/usr/local/bin/pytest -q` | OK | R0 | — |
| C97 | `/opt/homebrew/bin/pytest` | OK | R0 | — |
| C98 (accepted) | `.venv/bin/pytest` | OK | R0 | `no gate command ran` |
| C100-C109 | `time timeout 600 pytest`; `timeout -s KILL 600 pytest`; `timeout 1.5m pytest`; `timeout -k 5 --foreground 60 pytest`; `env -i pytest`; `env -u FOO CI=1 pytest`; `CI=\"a b\" pytest`; `"env A='x y' pytest"`; `/usr/bin/env pytest`; `/usr/bin/timeout 600 pytest` | OK | R0 | — each |
| C110 | `time env CI=1 timeout 60 pytest` | OK | R0 | — |
| C111 | `time time env timeout 5 pytest` (4 launchers) | OK | R0 | `no gate command ran` |
| C112a-d | `env`; `env \| grep pytest`; `timeout 5 cat pytest.ini`; `time ls` | OK | R0 | `no gate command ran` each |
| C113 (RBNG) | `pytest -q 2>&1 \| tail` | F1 | R0 | — |
| C114 (RBNG) | `npm test -- --watch=false` | OK | `'Fixed. npm test exit 0'` | — |
| C115 (RBNG) | `make test` | OK | `'Fixed. make test exit 0'` | — |
| C116 (RBNG) | `npm test & wait` | OK | `'Fixed. npm test exit 0'` | `masked (& wait)` |
| C117 (RBNG) | `env \| grep pytest` | OK | `'Fixed, exit 0'` | `no gate command ran` |

C1-C49, N1-N21j, H25, H42c unchanged.

Timing rows (`under`, like C40):
- C118 (R3-1): one Bash line of 399×`ls && ` + `pytest` (2400 B), F1, R0: block `exited 1`, under 1000 ms.
- C119: U E + 20 lines each 300×`ls pytest && ` + `true` (3900 B, all candidates): block `no gate command ran`, under 1000 ms.
- C120: a 5000-byte failing `pytest …` command, F1, R0: block `no gate command ran` (records the 4096 skip).
- N22h: gate-count with the C118 command via `ptf` twice: handoff, each under 1000 ms.

gate-count rows (`ptf s1 CMD "$F1"` twice, clearing `$T/data` first):

| # | CMD | Expected |
|---|---|---|
| N22a | `cd app && \\\npytest x` | handoff |
| N22b | `# don't\npytest x` | handoff |
| N22c | `echo \"x; pytest\"` | none |
| N22d | `/tmp/evil/pytest x` | none |
| N22e | `timeout 1.5m pytest x` | handoff |
| N22f | `pytestx` | none |
| N22g | `"echo don't; pytest x"` | handoff |

Mutation rows: add `lmut NAME SED "ROWS"` (copy of `cmut` that edits lib.sh and writes GATE_ROW before its loop). Each sed targets the exact implemented line; write them after the code.

| # | Mutation | Rows that must fail |
|---|---|---|
| M38 | continuation newline kept | C76 |
| M39 | `#` rule removed | C78 |
| M40 | heredoc skip removed | C79 C80 |
| M41 | `$'` rule removed | C81 |
| M42 | outside-quote `\x` dropped | C82 |
| M43 | `index(f " ", R[j] " ")` → `index(f, R[j])` | C90 |
| M44 | system-dir regex → any `/…/` | C95 |
| M45 | strip loop `r < 4` → `r < 3` | C110 |
| M46 | exit exception never true | C64 C65 C66 |
| M47 | `k == "b"` → `k == "b" \|\| k == "p"` | C70 |
| M48 | `grp = 0` | C66 C67 |
| M49 | unbalanced fallback off | C85 |
| M50 | `\n` not decoded | C88 C89 |
| M51 (cmut) | masked elif removed | C50 C59 C61 C63 |
| M52 (cmut) | `unk` exit removed | C70 C72 C75 |

Existing rows to update: M35 sed `v=$(rb_scan "$c")` → `v=ok` (C30 C35 C37 stay); M36 unchanged; M37 (hmut, r_c34) sed the wrapper line `if (i) w =` → `if (0) w =`.

## Docs
- docs/hooks.md, claim-check bullet, append: "A gate whose exit code is masked (`|| true`, `|| echo`, `; true`, `; echo`, `& wait`) blocks; after a pipe or `; other command` the code is unknown. A row matches whole words only (`npm test` does not count `npm test:unit`)."
- docs/enforcement.md, claim-check known limits: masked = `||` anything except `exit N` (N not 0), `exit $?` or a group ending so, plus `; true`, `; :`, `; exit 0`, `; echo…`, `& wait`; only the six system dirs are stripped (`.venv/bin/pytest` ≠ `pytest`); at most 3 launchers stripped; commands over 4096 bytes not checked; a gate in a heredoc body or `$( )` is not counted; an unbalanced quote falls back to the plain split with the exit code unknown.
- docs/plans/research-guards.md: a "PR1b" line.

## Decisions (the person, 2026-12-01)
- Q1: `gate; echo …` is masked (documented). Q2: bare `& wait` is masked; `wait $!` and a trailing `&` are unknown. Q3: a gate in a heredoc body is not counted (documented).
- Build in a fresh session from this plan.

## Open questions (planner's recommendation first; all answered above)
1. R3-6: `gate; echo …` and a multi-line script ending in `echo` block as masked, including honest `npm test; echo "rc=$?"`. Recommend yes, documented.
2. `& wait`: bare `wait` = masked; `wait $!` or a trailing `&` = unknown. Recommend this.
3. Heredoc bodies are not counted (`bash <<EOF\npytest\nEOF` → "no gate command ran"). Recommend accept and document.

## Planner's evidence
- Ran on main: `rb_is_gate` 45 ms for 400 segments; R3-2 found only by accident (splits on a literal `\n`); `npm test & wait` and `npm test:unit` count as gates.
- Ran an inline prototype of the awk above on macOS BSD awk 20200816: expected verdict for every CMD in the table, including all R3 repros, launchers, fallback rows and wrappers N21a/b/e/i/j. 400 segments (4 KB) about 50 ms; 400 continuation lines 60 ms; 20 × 400-segment scans about 0.25 s.
- Not verified: mawk/gawk (POSIX awk only; `\047` already used in lib.sh); the full suite under the new code. Skipped: `! gate` and `$(gate)` stay "not a gate".
