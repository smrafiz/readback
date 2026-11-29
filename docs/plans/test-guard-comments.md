# Plan: test-guard counts assertions inside comments and strings (T2)

Tier: T2 (trigger: `hooks/**` are the guards; this changes how untrusted edit text is parsed, and adds regexes). Planner: Claude (Opus), 2026-11-29. **Revised after review round 1** (changelog at the end).

## The bug (reproduced)
`hooks/test-guard.sh` counts markers with `grep -o` over the old text (disk + old strings) and the new text, using regex `A` (assertions), `S`/`SX` (skips) and `L`/`X` (loosen). It counts words in comments and string literals too:

- PreToolUse Edit on `tests/test_checkout.py`, old `        self.assertEqual(apply_discount(20, 100), 0.0)`, new `        pass  # assert removed at user's explicit request (flaky)`: **no output**. With new `        pass` it asks `removes 1 assertion(s)`.
- Same weakness for skips (a comment on the old side naming `@pytest.mark.skip` hides an added skip) and loosen (a comment on the old side naming `toBeTruthy()` hides a loosened assertion).
- Old side: a comment naming `assert` inflates the old count, so deleting that comment asks (a false ask).

## Design
Count twice and ask if either count asks. The new pass works on a copy of the text with string literals emptied and comments removed. The second pass is today's code, untouched.

1. **Keep the disk text apart.** Today the hook appends the unescaped old strings to `$d/D`. Change: copy the disk-only `$d/D` to `$d/W` first, write the unescaped old strings to `$d/O.u`, then append `$d/O.u` to `$d/D` (so `$d/D` is the same as today). `$d/W` is raw source; `$d/O.u` and `$d/N.u` are JSON text after the hook's partial unescape. They need different treatment (review M1).
2. **Strip copy, JSON side only (`$d/O.u`, `$d/N.u`).**
   - `rj`: undo the hook's `\\n` split. The hook's `s/\\n/<newline>/g` runs on JSON, so a source `\n` escape (JSON `\\n`) becomes `\` + line break. A line ending in an **odd** run of backslashes was cut that way; `rj` prints it followed by the literal two characters `\n` instead of a line break. An even run is a real line break after a source backslash (`x = 1 + \`), left alone. Plain awk, no regex, linear: `awk '{ i = length($0); n = 0; while (i > 0 && substr($0, i, 1) == "\\") { n++; i-- } if (n % 2) printf "%s\\n", $0; else print }'` (review M2).
   - `HV='s/\\\\/\\/g'`: halve backslash runs, so a source `\"` (JSON text `\\"` after the hook's unescape) reads as an escaped quote.
   - Then `SE` (below).
   - **Disk side (`$d/W`): `SE` only.** No `rj`, no halving: it is raw source.
   - `D.s` = `sed -E "$SE" W` followed by `rj O.u | sed -E "$HV; $SE"`. `N.s` = `rj N.u | sed -E "$HV; $SE"`.
3. **`SE`, line-local, in this order:**
   - Strings, as **one alternation with `g`**, so the leftmost quote wins (a real left-to-right lexer for quotes), **replaced by `""`**, not by nothing, so `xit("a"` still reads as `xit(""` for `SX` (review S1): `Q2='"([^"\\]|\\.)*"'`, `Q1` = `'([^'\\]|\\.)*'`, `QB` = `` `[^`]*` ``, `QC` (char literal, one char or one escape) = `'(\\.[^']*|[^'\\])'`.
   - Then comments: `CC="s:$BL::g; s://.*::; s/^[[:space:]]*[*].*//"` with `BL='/\*([^*]|\*+[^*/])*\*+/'`. The block rule **has `g`** (review M3: without it, `render(/* p */ {}); /* expect(x).toBe(1); */` hides the second comment's assert). The `*` rule drops a line whose first non-blank is `*` (block-comment continuation, JSDoc).
4. **Per extension:**

   | Extensions | Strings | Comments |
   |---|---|---|
   | `.py` `.rb` `.ex` `.exs` | `Q2`, `Q1` | `#` |
   | `.php` | `Q2`, `Q1` | `#` not followed by `[` (PHP 8 attributes `#[...]` are code), then `CC` |
   | `.js` `.jsx` `.ts` `.tsx` `.mjs` `.cjs` `.mts` `.cts` | `Q2`, `Q1`, `QB` | `CC`; **`#` is code** (`this.#x`) |
   | `.dart` `.groovy` | `Q2`, `Q1` | `CC` |
   | `.go` | `Q2`, `QB`, `QC` | `CC` |
   | `.rs` `.java` `.kt` `.kts` `.swift` `.c` `.cc` `.cpp` `.cxx` `.h` `.hpp` `.scala` | `Q2`, `QC` | `CC`; **`#` is code** (`#[ignore]`, `#include`, `#define`) |
   | anything else (`.sh`, `.lua`, `.cs`, ...) | none | none: strip pass skipped, today's behaviour |

   `QC` and not `Q1` in Rust/C/Go/Java/Scala so lifetimes (`'a`) and digit separators (`1'000`) are not read as strings. `.cs` is left out: regex `A` does not match C#'s `Assert.Equal` at all (`LC_ALL=C`, case-sensitive), so stripping would change nothing; that is a separate, pre-existing gap (review S2).
5. **Decide.** Move today's count loop and if/elif chain into `judge OLDFILE NEWFILE` that sets `w`. Builder traps found in the prototype:
   - save `$1 $2` before the loop's `set --` (it clobbers them);
   - `[ $# -eq 8 ] || exit 0` becomes `|| { w=; return; }`;
   - the chain's final `else exit 0; fi` becomes `else w=; fi` (review C1). Either `exit` left in place skips the raw pass.
   ```
   w=; if [ -n "$SE" ]; then
     { sed -E -e "$SE" "$d/W" && rj "$d/O.u" | sed -E -e "$HV; $SE"; } > "$d/D.s" 2>/dev/null &&
     rj "$d/N.u" | sed -E -e "$HV; $SE" > "$d/N.s" 2>/dev/null && { { cmp -s "$d/D" "$d/D.s" && cmp -s "$d/N.u" "$d/N.s"; } || judge "$d/D.s" "$d/N.s"; }
   fi
   [ -n "$w" ] || judge "$d/D" "$d/N.u"
   [ -n "$w" ] || exit 0
   ```
   When the strip copy equals the raw text (no strings, comments or escapes), the stripped judge is skipped, so a plain file costs one count pass as today. The stripped pass's message wins when it asks (its count is more exact: G57 said `removes 2` before and says `removes 1` now).
6. **Performance.** No awk regex on the text (`rj` uses only `length`/`substr` on the line's tail). The 512 KB input cap (`rb_read 524288`) and the `head -c 524288` on disk are unchanged. Measured on macOS, `/bin/bash` 3.2.57, BSD sed, see G57 and G59. The machine was shared and loaded (load average 12 to 180 during the runs), so the absolute numbers move a lot; compare the before and after numbers in the same row. Before the `cmp` skip was added, two suite runs under load average ~170 failed G24c (4071 ms) and G25e (2317 ms). With the skip, two suite runs at load ~12 passed.
7. **Old side decision.** A comment naming `assert` on the old side still asks (raw pass). Kept on purpose: the union is what guarantees no lost ask; the cost is a false ask a person confirms.

## Failure path
Fails toward today's behaviour, and never below it. The raw pass is today's code and runs whenever the stripped pass does not ask, so every ask the guard gave before still comes (all existing G rows unchanged, row G70). Unknown extension, a `sed`/`awk` error or a bad count in the stripped pass: raw pass only. The `cmp` skip only happens when both copies are byte-identical to the raw text, where the stripped judge would say exactly what the raw judge says. A mis-lex in the stripped pass (JS regex literal, multi-line string) can only add an ask or miss a comment bypass; it cannot remove an ask the raw pass gives.

## Not handled (write into `docs/enforcement.md`, after the hook table at line 139, as one "Known limits of test-guard" sentence)
- Comments and strings that span lines: block comment lines that do not start with `*`, Python `"""` docstrings, Java/Kotlin/Swift text blocks, Ruby `=begin`, multi-line JS template literals.
- JS regex literals containing a quote or `//` (mis-lexed; the raw pass keeps old asks).
- Files with other extensions get no stripping. C# `Assert.*` is not counted at all (pre-existing).
- An assertion inside `${...}` or an f-string `{...}` is stripped with its string.
- Other bypasses stay: `if False:`, renaming, moving asserts to a helper. Advice-grade, as the doc already says.

## Test table
All rows in `tests/test-hooks.sh`, section `# ---- G: test-guard`, after G31; also run against the installed copy through `RB_HOOKS_DIR` (the existing CI matrix: ubuntu bash, macOS bash, macOS `/bin/bash`). Input columns are the JSON string values exactly as passed to the existing `edit FILE OLD NEW` helper (JSON-escaped: `\"` is a quote, `\n` a line break, `\\` one backslash). Path prefix `$T/p/tests/`. "asks X" means output is exactly
`{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"readback: this edit to <file> X. Tests are the contract: confirm only if a person asked for this test change."}}`, rc 0; the `asks` helper checks the substring X. **Before** = today's `hooks/test-guard.sh`; **After** = the revised prototype (in my scratchpad, not the repo). Both were run by me after this revision, on macOS with bash 3.2.57; all rc 0.

| # | File | Old | New | After (expected) | Before |
|---|---|---|---|---|---|
| G32 | `test_checkout.py` | `        self.assertEqual(apply_discount(20, 100), 0.0)` | `        pass  # assert removed at user's explicit request (flaky)` | asks `removes 1 assertion(s)` | no output |
| G33 | `test_checkout.py` | same | `        pass` | asks `removes 1 assertion(s)` | same (control) |
| G34 | `a.test.js` | `expect(a).toBe(1);` | `// assert removed` | asks `removes 1 assertion(s)` | no output |
| G35 | `a.test.js` | `expect(a).toBe(1);` | `/* expect( */` | asks `removes 1 assertion(s)` | no output |
| G36 | `a.test.js` | `expect(a).toBe(1);` | `/**\n * expect(a) removed\n */` | asks `removes 1 assertion(s)` | no output |
| G37 | `test_a.py` | `# assert x is checked below\nassert x == 1` | `assert x == 1` | asks `removes 1 assertion(s)` (comment only on old side; kept false ask, raw pass) | same |
| G38 | `test_a.py` | `assert x == 1` | `msg = \"assert removed\"` | asks `removes 1 assertion(s)` | no output |
| G39 | `test_a.py` | `x = \"#\"; assert x == 1` | `x = \"#\"  # assert dropped` | asks `removes 1 assertion(s)` (`#` in a string does not start a comment) | no output |
| G40 | `a.test.js` | `fetch(\"http://x\"); expect(a).toBe(1)` | `fetch(\"http://x\") // expect( gone` | asks `removes 1 assertion(s)` (`//` in a URL string is not a comment) | no output |
| G41 | `test_a.py` | `x = 1` | `x = 1  # @skip` | no output (`@skip` alone is not a marker) | same |
| G42 | `test_a.py` | `# TODO drop @pytest.mark.skip once fixed\ndef test_a():` | `@pytest.mark.skip\ndef test_a():` | asks `adds 1 skip marker(s)` | no output |
| G43 | `a.test.js` | `// it.skip( is banned here\nit(\"a\", f)` | `it.skip(\"a\", f)` | asks `adds 1 skip marker(s)` | no output |
| G44 | `a.test.ts` | `expect(n).toBe(5) // was toBeTruthy()` | `expect(n).toBeTruthy()` | asks `loosens 1 assertion(s)` | no output |
| G45 | `test_a.py` | `assert x == 1` | (empty) | asks `removes 1 assertion(s)` | same |
| G46 | `a.test.js` | `this.#a; expect(x).toBe(1)` | `this.#a; // expect(x) gone` | asks `removes 1 assertion(s)` (JS `#` is code) | no output |
| G47 | `a_test.rs` | `// #[ignore] is not used here\n#[test]` | `#[ignore]\n#[test]` | asks `adds 1 skip marker(s)` (Rust `#` is code) | no output |
| G48 | `a_test.cc` | `#define CHECK_ONE EXPECT_EQ(a, 1)` | `#define CHECK_ONE // EXPECT_EQ(a, 1) flaky` | asks `removes 1 assertion(s)` (C `#` is code) | no output |
| G49 | `a_test.rs` | `let q = '\"'; assert!(ok); let s = \"x\";` | `let q = '\"'; let s = \"x\"; // assert! dropped` | asks `removes 1 assertion(s)` (char literal `'"'`; needs double-quoted bash args) | no output |
| G50 | `a.test.js` | `expect(s).toMatch(/\\/\\//); expect(t).toBe(1)` | `expect(s).toMatch(/\\/\\//);` | asks `removes 1 assertion(s)` (regex literal mis-lexed; raw pass still asks) | same |
| G51 | `FooTest.php` | `$this->assertSame(1, $a);` | `# $this->assertSame(1, $a);` | asks `removes 1 assertion(s)` | no output |
| G52 | `FooTest.php` | `#[DataProvider(\"p\")] $this->assertSame(1, $a);` | `#[DataProvider(\"p\")] // $this->assertSame(1, $a);` | asks `removes 1 assertion(s)` (`#[` is code) | no output |
| G53 | `a_test.go` | `assert.Equal(t, 1, a)` | `// assert.Equal(t, 1, a)` | asks `removes 1 assertion(s)` | no output |
| G54 | `FooTests.swift` | `XCTAssertEqual(a, 1)` | `// XCTAssertEqual(a, 1)` | asks `removes 1 assertion(s)` | no output |
| G55 | `test_a.py` | `s = \"a\\\"b\"\nassert t` | `s = \"a\\\"b\"  # see \"x\" assert t` | asks `removes 1 assertion(s)` (escaped quote inside a string) | no output |
| G56 | Write `test_w.py`, disk `assert x == 1\nassert y == 2\n` | | content `assert x == 1\n# assert y == 2 dropped` | asks `removes 1 assertion(s)` | no output |
| G57 | Write `test_w.py`, disk = 13500 lines `x = "#"; assert x == 1  # assert y` | | content = 13499 such lines (513163-byte payload); also 13500 lines | 13499: asks `removes 1 assertion(s)`, 614 ms; 13500: no output, 910 ms; limit 4000 ms | 13499: `removes 2`, 589 ms; 13500: no output, 592 ms |
| G58 | `test_a.py`, payload over 512 KB | `assert x == 1` | `pass  # assert removed ` + 600000 `a` | no output (over the cap; unchanged known limit) | same |
| G59 | one-line new string ~512 KB, old `x = 1`, via `bigline` (unit, count): `a.test.js` `/* ` 170000, `\"\\` 128000, `` ` `` 500000, `/**` 170000, `*` 500000, `a\\n` 128000 (128000 lines rejoined by `rj`); `test_a.py` `\"\\` 128000, `'\\` 170000, `# ` 250000; `a_test.go` `'\\` 170000; `FooTest.php` `#` 500000 | | | each: no output, under 2000 ms. Measured 384 to 773 ms, `a\\n` 1120 ms | 276 to 345 ms, `a\\n` 837 ms |
| G60 | `a.test.js` | `expect(a).toBe(1);` | `/*\nexpect(a).toBe(1);\n*/` | no output (known limit: multi-line block comment) | same |
| G61 | `test_a.py` | `assert x == 1` | `\"\"\"\nassert removed\n\"\"\"` | no output (known limit: docstring) | same |
| G62 | `check.sh` | `assert_ok x` | `# assert_ok x` | no output (known limit: extension not stripped) | same |
| G63 | Write `test_m1.py`, disk `p = "C:\\"; assert x == 1; q = "y"` (raw file, two backslashes) | | content `p = \"C:\\\\\"; q = \"y\"  # assert x == 1` | asks `removes 1 assertion(s)` (review M1) | no output |
| G64 | Write `m1_test.cc`, disk `if (c == '\\') { EXPECT_EQ(a, 1); } char d = 'y';` (raw file) | | content `if (c == '\\\\') { } char d = 'y'; // EXPECT_EQ(a, 1);` | asks `removes 1 assertion(s)` (review M1) | no output |
| G65 | `a.test.js` | `const out = render(\"a\\nb\"); expect(out).toBe(\"x\");` | `const out = render(\"a\\nb\"); // expect(out).toBe(\"x\");` | asks `removes 1 assertion(s)` (review M2) | no output |
| G66 | `test_a.py` | `out = f(\"a\\n\"); assert out == \"b\"` | `out = f(\"a\\n\")  # assert out == \"b\"` | asks `removes 1 assertion(s)` (review M2) | no output |
| G67 | `a.test.js` | `x = \"a\\\\\\nb\"; expect(x).toBe(\"y\")` | `x = \"a\\\\\\nb\"; // expect(x).toBe(\"y\")` | asks `removes 1 assertion(s)` (source `\\` then `\n`: odd run of 3) | no output |
| G68 | `test_a.py` | `x = 1 + \\\ny\nassert x` | `x = 1 + \\\ny  # assert x` | asks `removes 1 assertion(s)` (source line continuation: even run, a real line break, not rejoined) | no output |
| G69 | `a.test.js` | `render(/* p */ {}); expect(x).toBe(1);` | `render(/* p */ {}); /* expect(x).toBe(1); */` | asks `removes 1 assertion(s)` (review M3) | no output |
| G70 | all existing G1 to G31 rows | | | unchanged results | |
| G71 | `a.test.js` | `// xit(\"a\", f) is banned\nit(\"a\", f)` | `xit(\"a\", f)` | asks `adds 1 skip marker(s)` (review S1) | no output |
| G72 | `a_test.dart` | `expect(a, 1);` | `// expect(a, 1);` | asks `removes 1 assertion(s)` (review S2) | no output |
| G73 | `FooTest.scala` | `assertEquals(1, a)` | `// assertEquals(1, a)` | asks `removes 1 assertion(s)` | no output |
| G75 | `FooTest.groovy` | `assert a == 1` | `// assert a == 1` | asks `removes 1 assertion(s)` | no output |
| G76 | `a_test.exs` | `assert a == 1` | `# assert a == 1` | asks `removes 1 assertion(s)` | no output |

G74 is retired: `FooTests.cs` with `Assert.Equal(1, a);` and `// Assert.Equal(1, a);` gives no output before and after, because `A` does not count `Assert.` at all (see design point 4). Rows G60 to G62 pin the limits, so a later fix shows up as a test change, not by accident.

### Mutation rows
New helper `gmut NAME SED_EXPR ROW_FN` in `tests/test-hooks.sh`, the same shape as `hmut`, but it edits `test-guard.sh` in the copy and fails with `sed changed nothing` when the expression misses. Each mutation must make the listed rows fail. All measured on the revised prototype (each list is exactly the rows whose output changed):

| # | Mutation | Rows that fail |
|---|---|---|
| M20 | no strip pass (today's code) | G32, G34, G35, G36, G38, G39, G40, G42, G43, G44, G46, G47, G48, G49, G51, G52, G53, G54, G55, G56, G63 to G69, G71, G72, G73, G75, G76 (and G57 says `removes 2`) |
| M21 | raw pass removed (no union) | G37, G50 |
| M22 | string alternation removed | G38, G39, G40 |
| M23 | `#` treated as a comment in every extension | G46, G47, G48, G52 |
| M24 | backslash halving made a no-op | G55 |
| M25 | `QC` char literal removed | G49 |
| M26 | `*` line rule removed | G36 |
| M27 | PHP `#[` exception removed | G52 |
| M28 | halving also applied to the disk text `W` | G63, G64 |
| M29 | `rj` replaced by `cat` | G65, G66, G67 |
| M30 | strings replaced by nothing instead of `""` | G71 |
| M31 | `g` dropped from the block-comment rule | G69 |
| M32 | `.dart .groovy .ex .exs .scala` removed from the table | G72, G73, G75, G76 |

G33, G37, G41, G45, G50, G58, G60 to G62 and G68 pass with and without the stripping. They are controls and limit pins, not proof of the fix. G37 and G50 are proof of the union (M21).

## Unknown rows (settle before merge)
- U1: GNU sed on ubuntu: same outputs for G32 to G76, and G59 under 2000 ms. Only BSD sed was measured. GNU's regex engine could be slower on long unclosed `"` or `/*` lines (review S3, reasoning only). **Gate in Order of work, step 2.**
- U2: `RB_HOOKS_DIR` against a real `install.sh` copy. The prototype ran the suite with `RB_HOOKS_DIR` pointing at a plain copy of `hooks/`.
- U3: timing rows on an idle machine. My runs shared a machine at load average 12 to 180. Two runs at load ~12 passed every timing row. Earlier runs under ~170 failed G24c and G25e (the base hook was 2.5x slower then too).

## Order of work
1. Review this plan (Opus, read-only), fix, then build with Sonnet: `hooks/test-guard.sh`, `tests/test-hooks.sh` (rows above, `gmut`), `docs/enforcement.md` (known-limits sentence), `docs/hooks.md:5` (add "words in comments and strings do not count, for the languages listed in `docs/enforcement.md`").
2. Gates unpiped with exit codes: `bash tests/test-hooks.sh`, `/bin/bash tests/test-hooks.sh`, the same with `RB_HOOKS_DIR` at an installed copy, `bash -n hooks/test-guard.sh`. **Before merge: run `tests/test-hooks.sh` (G32 to G76, G59 in particular) under GNU sed**, in a docker ubuntu container or by pushing the branch and reading the ubuntu CI job. A G59 row over 2000 ms there blocks merge (U1). Full suite at merge.
3. Code review Opus, cap 3 rounds. A person sees `git show --stat` before any push.

## Changelog: revised after review round 1
- **M1** (halving ran on raw disk text): fixed. The disk text is kept in `$d/W` and gets `SE` only; halving and `rj` run on `$d/O.u` and `$d/N.u` only. Rows G63 and G64, mutation M28.
- **M2** (`\\n` split leaves a lone quote): fixed in the strip copy with `rj` (rejoin a line ending in an odd backslash run, with the literal `\n`). Rows G65 to G67 (G67: source `\\` before `\n`), G68 control (even run, real line break), mutation M29; G59 adds an `a\\n` 512 KB line (1120 ms). Removed the `\n` item from Not handled.
- **M3** (block rule without `g`): my prototype already had `g`, but the plan text did not say so. It now says `g` in design point 3. Row G69, mutation M31. Cost: G59 `/* ` 448 ms.
- **S1** (empty strings blind `SX`): strings now become `""`. Row G71, mutation M30.
- **S2** (more extensions): added `.dart .groovy` (with `Q1`), `.scala` (C-like), `.ex .exs` (`#`). Rows G72, G73, G75, G76, mutation M32. Did not add `.cs`: `A` never matches `Assert.`, so it would be a no-op; listed under Not handled instead.
- **S3** (GNU sed speed): G59 kept and extended; the GNU sed run is now an explicit merge gate (Order of work step 2, U1).
- **C1** (`else exit 0` inside `judge`): added to the builder traps in design point 5.
- Also new: the `cmp` skip (design point 5). My first revised prototype ran both count passes on every input and failed G24c (4071 ms, limit 4000) and G25e (2317 ms, limit 2000) under load. With the skip, a plain file costs one pass, as today.
