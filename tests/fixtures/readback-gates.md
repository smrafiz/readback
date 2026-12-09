# readback-gates fixture (shared, byte-identical in two repos)

This file is the SAME BYTES in the readback repo (`tests/fixtures/readback-gates.md`) and the
Supercharger repo. Change both together. Plan item: `docs/plans/supercharger-coexistence.md` C8.

Parsers under test: readback `rb_gates` (`hooks/lib.sh`) and Supercharger `sc_rb_gates`
(`hooks/lib-readback.sh`). Each repo's test builds a READBACK.md and asserts the parsed gate list.

## Format (parse with grep/sed, no jq/python)
Rows are key=value lines, not a table (a cell may hold a literal `|`).
- `@row ID` starts a row.
- `cell=TEXT` is the READBACK.md "Your value" cell (column 3), verbatim after `cell=`.
  Build: `| Item | Your value | Example |`, `|---|---|---|`, `| Targeted test | TEXT | x |`.
- `rb=GATE` / `sc=GATE`: expected output lines of the parser, in order, verbatim after `rb=`/`sc=`.
  No `rb=` line means the parser prints nothing. A row with only `gate=` has both equal.
- `big=1` (row r7 only): build header + `| Targeted test | `npm test` | x |`, then a padding line of `a`, then
  `| Full suite | CELL | x |`, with the padding sized so byte 65536 is the `t` of `npm test` (final line cut
  mid-cell, before the closing backtick). File is then 65537+ bytes.

## Declared divergences
1. r7 (64 KB cut): readback keeps the cut final row (cut text, may be shorter than the real gate);
   Supercharger drops the final line when the file is over 64 KB. Both literals below.
2. Matching, not parsing (outside this fixture): Supercharger `sc_rb_is_gate` matches a gate by
   substring after `&& `/`; `; readback `rb_scan` matches on word boundaries. Not tested here.

## Rows
@row r1-plain
cell=npm test
gate=npm test

@row r2-backticked
cell=`npm test -- --grep unit` (prose after)
gate=npm test -- --grep unit

@row r3-paren-in-backticks
cell=`npm test -- --grep (unit)`
gate=npm test -- --grep

@row r3b-paren-bare
cell=npm test (all)
gate=npm test

@row r4-redirect
cell=`node t.js < in.txt`
gate=node t.js

@row r5-odd-quote-cut-skipped
cell=`bash -c "(cd web && npm test)"`

@row r5b-odd-quote-no-cut-kept
cell=`echo 'a b`
gate=echo 'a b

@row r6-escaped-pipe
cell=`grep a \| b`
gate=`grep a \

@row r7-64kb-cut
big=1
cell=`npm test -- --grep unit`
rb=npm test
rb=`npm test
sc=npm test
