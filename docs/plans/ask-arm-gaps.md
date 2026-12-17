## Plan: ask-arm gaps G1-G3 in `bbuild` (follow-up to docs/plans/pr-e3.md)
Tier: T2 (`hooks/test-guard.sh` is under `hooks/**`; a security regex over untrusted Bash text that changes when the ask fires).
Planner: Opus, 2026-12-15, against main `3a9557f`. Tested on macOS bash 3.2, BSD grep and BSD sed by building the edited hook in memory and running it through the throwaway-HOME harness; no repo file was written. GNU sed/grep untested (U41).
Owner answers (2026-12-15): Q1 withdrawn (option A: scan the original copies first, so nothing that asked before stops asking), Q2 yes (the existing `python<TAB>` shapes go to a separate performance PR).

### Goal
A command that names `claude` or `readback` as a word also asks when:
- **G1** a redirect sits between the interpreter and its option (`python3 2>/dev/null -c x`, `perl >/dev/null -e x`);
- **G2** the pipe is `|&`, or the interpreter sits in a `( )` or `{ }` group after the pipe (`| (perl)`, `| { perl; }`); `tee >(perl)` and `| 2>/dev/null perl` also count;
- **G3** (docs only) the commit-heredoc false positive is recorded.

Design note: the brief's "bounded redirect groups inside B5, the TC suffix and the U pass" route was built and measured first: `readback`+(`python3 >a<TAB>`)xN went 2.0 s to 3.0 s and control-byte shapes gained 0.8-1.0 s. So the design is one normalising sed copy (RX), which costs less and has no limit on how many redirects it handles.

### Scope
In: `hooks/test-guard.sh` `bbuild` only (about lines 124-160); `tests/test-hooks.sh` (new BA rows, two CPU rows, M343-M351, the M339 row list); `docs/enforcement.md:135`, `docs/hooks.md:5`; a one-line pointer in `docs/plans/pr-e3.md`.
Out: the deny chain (lines 188-199, `PR`, `pdis`); `bash_allowed` (99-111); the 1 MB cap (165) and no-temp-dir fallback (22); the word rule (133-139) and idiom cut BI (129, 147); B1 (`$`, backquote) and the brace builders (148-150). No new deny spelling, no new decision kind.

### Facts checked (main 3a9557f)
- `bbuild` is lines 127-162. IP line 130. Z and `lwj` line 137. Idiom gate line 140. Loop over T4 and T line 141. TC token pass line 145: `grep -aoE '([|][ ]*)?[^ ;&|()<>]*[[:cntrl:]][^ ;&|()<>]*( +-| *<)?' "$d/U" | tr -d ... > "$d/TC"`. Idiom cut line 147. B1 line 148. Brace builders 149-150. Fixed-string gate line 151. B3/B4/B5 are the three `-e` terms of line 152: B3 `(^|[^a-z0-9_.-])(eval|xargs|base64|xxd|printf)([^a-z0-9_.-]|$)`; B4 `[|][ ]*([^ ;&|()<>]*/)?$IP([^a-z0-9_.-]|\$)`; B5 `(^|[^a-z0-9_.-])$IP( +-| *<)`. U interpreter pass lines 154-160 (gate 156, I 158, grep on `"$d/U"` 159).
- Tests: `bsh` line 796; `AKX`, `gak`, `gr_pk`, `pk` lines 824-827; BA rows lines 1047-1113 (BA62 line 1109 is the highest BA id; BA60/BA61 follow); `gmut` line 2401 uses plain `sed "$expr"` (BRE); M322-M342 at lines 2494-2514.
- Baseline (verified): every gap is ALLOW today: `claude zz; python3 2>/dev/null -c x`, `claude zz; python3 >/dev/null -c x`, `echo readback; perl 2>/dev/null -e x`, `echo readback |& perl`, `echo readback | (perl)`. G3 is ASK today (commit heredoc `fix: bump readback for node<LF>- update lockfile`; T4 turns the newline into a space so B5 sees `node -`).

### Design
**D-1. One normalising sed, RX, applied to copies only.** Insert after line 140:
```
  # G1/G2 (docs/plans/ask-arm-gaps.md): RU and R are copies for the pipe, interpreter and builder-word tests: |& and a ( or { after a pipe become a
  # plain pipe, >( becomes a pipe, an output redirect (N>f N>>f &>f N>&M >|f, its target too) becomes a space, N< becomes <. One sed pass per file.
  local RX="s/>[(]/| /g; s/[|][&]/|/g; s/[|][ ({$Z]+/| /g; s/[0-9]{0,2}[&]?>[>&|]?[ $Z]*[^ ;&|()<>$Z]+($Z+[^ ;&|()<>$Z-][^ ;&|()<>$Z]*)*/ /g; s/[0-9]</ </g" u=$d/U r
  [ "$d/U" -ef "$d/T4" ] || ! grep -aqF -e ">" -e "<" -e "|" "$u" || { sed -E "$RX" "$u" > "$d/RU" && u=$d/RU; }
```
(Z must already be defined at that point; if line 137 comes after, place the block after the Z/`lwj` definition; keep the order so the existing code is untouched. The condition `[ "$d/U" -ef "$d/T4" ] ||` as written means: skip the strip when U and T4 are the same file with no control byte case is handled by the builder; if the builder finds the semantics differ, follow the intent: build RU from U only when U holds one of the characters > < |.)
- Line 145: the TC grep reads `"$u"` instead of `"$d/U"` (the regex literal is unchanged, so the M340 sed still applies).
- Lines 151-152 become:
```
    grep -aqF -e eval -e xargs -e base64 -e xxd -e printf -e sh -e perl -e ruby -e node -e php -e python -e osascript "$f" || continue
    r=$f; [ "$pf" = T ] || ! grep -aqF -e ">" -e "<" -e "|" "$f" || { sed -E "$RX" "$f" > "$d/R" && r=$d/R; }
    grep -aqE -e '<B3 unchanged>' -e "<B4 unchanged>" -e "<B5 unchanged>" "$r" && return 0
```
- Line 159: the U-pass grep reads `"$u"` instead of `"$d/U"`.
- B3, B4, B5, TC and the U-pass regexes are NOT changed. B1 and the brace builders still read the unstripped `$f`, so a `$`, a backquote or a brace inside a redirect target still asks.

**D-2. Why each RX term exists (bracket forms only; the only bounded repeat is `{0,2}`).**
- `>[(]` becomes `| `: `tee >(perl)` is a pipe into perl.
- `[|][&]` becomes `|`: `|&`.
- `[|][ ({$Z]+` becomes `| `: `| (`, `|(`, `| ( (`, `| {`, `|<TAB>(`; lets TC see `| \<LF> pe\<LF>rl` directly.
- The redirect term covers `N>f`, `N>>f`, `&>f`, `&>>f`, `N>&M`, `2>&-`, `>|f`, with or without a space before the target. `{0,2}` caps the fd digits so no start position scans a long run of digits. The target class leaves out `\001`; a `\001` run joins the target only when a character other than space or `-` follows it (covers a split target `/dev/nu\<LF>ll`, keeps `<TAB>-e` as an option). Where a TAB is ambiguous it leans toward asking.
- `[0-9]<` becomes ` <`: `0</dev/null` then meets B5's ` *<` rule.
- `<` and `<<` themselves are left alone, so `python3 2>x <<EOF` still asks (BA79). `| {` is included.

**D-3. Cost** (measured locally, macOS, 1 MB, hook CPU user+sys, 2-3 runs): sh_tab 1.70-1.98 before / 1.63-1.74 after; BA61 shape 1.24-1.29 / 1.27-1.28; `>`+TAB repeated 1.0-1.1 / 1.18-1.36; `a<TAB>>` repeated 0.92-1.16 / 1.17-1.42 (worst new); `9<`+TAB 1.0 / 1.06-1.17; `python3 2>a ` 1.14-1.45 / 1.19-1.41; `python3 >a<TAB>` 2.0-2.44 / 1.46-1.64; `pe\<LF>rl 2>a<TAB>` 1.14-1.20 / 0.68. Commands without the word pay nothing; with the word but no interpreter/builder string they stop at `|| continue` before any sed; commands without control bytes run one sed and skip the U copy. Pre-existing and NOT from this change: `python<TAB>` and `python.<TAB>` 1 MB shapes are already 1.9-2.3 s locally (no row; separate performance PR, Q2).
Rejected: scanning both the original and the stripped copies (keeps the old asks exactly, but measured `python3 >a<TAB>` 3.1 s and `python<TAB>>` 2.4 s).

### Test rows (`pk` = ask, `pa` = allow; bsh notation; insert after BA62, line 1109)
G1 (ask): BA70 `claude zz; python3 2>/dev/null -c x` / BA71 `claude zz; python3 >/dev/null -c x` / BA72 `echo readback; perl 2>/dev/null -e x` / BA73 `claude zz; python3 2>&1 -c x` / BA74 `claude zz; python3 0</dev/null -c x` / BA75 `claude zz; python3 &>>log -c x` / BA76 `claude zz; python3 2> /dev/null >|f -c x` / BA77 `claude zz; python3>/dev/null -c x` / BA78 `claude zz; python3 2>a 3>b 4>c 5>d 6>e 7>f -c x` / BA79 `claude zz; python3 2>/dev/null <<EOF<LF>x<LF>EOF`.
G2 (ask): BA80 `echo readback |& perl` / BA81 `echo readback | (perl)` / BA82 `echo readback | { perl; }` / BA83 `echo readback | 2>/dev/null perl` / BA84 `echo readback | tee >(perl)` / BA85 `echo readback |& ( /usr/bin/perl )`.
Control bytes (ask): BA90 `claude zz; pe\<LF>rl<TAB>2>/dev/null<TAB>-e x` / BA91 `claude zz; pe\<LF>rl 2>/dev/nu\<LF>ll -e x` / BA92 `echo readback | (<TAB>pe\<LF>rl)` / BA93 `echo readback |& pe\<LF>rl` / BA94 `claude zz; python3<TAB>2>/dev/null<TAB>-c x`.
False-positive guards (allow): BA96a `echo readback > out.txt` / BA96b `cat CLAUDE.md 2>/dev/null` / BA96c `node --version` / BA96d `python3 -V` / BA96e `claude --version 2>/dev/null` / BA96f `echo readback |& tee log` / BA96g `echo readback | (sort)` / BA96h `echo readback | { cat; }` / BA96i `node 2>err-log.txt && echo readback` / BA96j `bash scripts/readback-tier.sh 2>&1 | tail -3` / BA96k `claude plugin list 2>&1 | grep readback` / BA96l `python3 2>&1 scripts/x.py -v && echo readback` / BA96m `npm test 2>&1 | tail -5 && echo readback` / BA96n `echo readback | tee >(cat) >/dev/null` / BA96o `git commit -m "$(cat <<'EOF'<LF>fix readback 2>/dev/null note<LF>EOF<LF>)" 2>&1 | tail -2`.
Pinned: BA97 `echo readback >python3 -c` gives **ask** (as on main; the Q1 narrowing is withdrawn) / BA98 `echo readback | (cd x && perl)` gives allow (residual: the interpreter is not the group's first command) / BA99 `python3 -V && echo readback` gives ask (baseline: `python3 -V` alone allows, BA96d; with the word it asks through B5, like BA53).
G3, accepted false positives (ask): BA100 `git commit -m "$(cat <<'EOF'<LF>fix: bump readback for node<LF>- update lockfile<LF>EOF<LF>)"` / BA101 `git commit -m "$(cat <<'EOF'<LF>fix: readback for node<LF>> quoted -x<LF>EOF<LF>)"` (the one new false positive G1 adds; re-run before relying on it: a body line `> see the note -x` gives allow because `see` is taken as the redirect target) / BA102 `gh pr create --title "x" --body "$(cat <<'EOF'<LF>## Summary<LF>- readback: run under python<LF>- keep docs<LF>EOF<LF>)"`.
CPU rows (allow, `fast 2000`), next to BA61: `gx_BA103() { reset; bign 1048576 "readback $(brep 'a\t>' 260000)" ''; rhf; gal && fast 2000; }` and `gx_BA104() { reset; bign 1048576 "readback $(brep 'python3 2>a ' 87000)" ''; rhf; gal && fast 2000; }` (follow the exact helper shape of BA61 in the file).
If any row's expected value is wrong on the real suite, STOP and report; do not change the expected value.

### Mutation rows (after M342; plain BRE, `#` delimiter, `[$]` for `$`, no `\$`; GNU-sed-safe forms)
| # | sed | Rows that must fail |
|---|---|---|
| M343 redirect strip never matches | `s#\[&\]?>\[>&|\]?#[\&]?>zzq[>\&|]?#` | BA70 BA71 BA72 BA73 BA75 BA76 BA77 BA78 BA79 |
| M344 `|&` not made a pipe | `s#s/\[|\]\[&\]/|/g; ##` | BA80 |
| M345 `(`/`{` after a pipe kept | `s#s/\[|\]\[ ({[$]Z\]+/| /g; ##` | BA81 BA82 (BA83 left out: it still asks via the redirect strip) |
| M346 T4 copy not stripped | `s#r=[$]d/R; }#:; }#` | BA70 BA72 BA74 BA80 BA81 BA84 |
| M347 U copy not stripped | `s#u=[$]d/RU; }#:; }#` | BA90 BA91 BA92 BA93 |
| M348 `N<` not made `<` | `s#; s/\[0-9\]</ </g"#"#` | BA74 |
| M349 `>(` not made a pipe | `s#s/>\[(\]/| /g; ##` | BA84 |
| M350 pipe-only commands not stripped | `s#-e "<" -e "|" "[$]f"#-e "<" "$f"#` | BA81 BA82 |
| M351 N< not a reason for the second pass | `s#-e .[[]0-9[]]<. ##` | BA74 |
| M352 original-copy pass removed | `s#for st in 0 1; do#for st in 1; do#` | BA97 BA105-BA107 BA112 BA113 |
| M353 `\|&`, `(`, `{` not a reason for the second pass | `s# -e "[[][|][]][[] [$]Z[]][*][[]&({[]]"##` | BA80 BA81 BA82 |
The builder must adapt each sed to the final text of the code it writes so that each mutant changes exactly one line on BSD sed (gmut fails with "sed changed nothing" otherwise) and verify each listed row fails on the mutated copy. Existing row to change: in M339 (line ~2511) the row list becomes `"BA59b BA59d BA59e"` because RU now lets TC catch BA59c; this is a person-approved retarget (same mutation, new list; the owner's "go" covers it).

### Docs (same PR)
- `docs/enforcement.md:135`: after "a pipe into a shell, `python3 -c`)" add: "; a redirect between the interpreter and its option (`python3 2>/dev/null -c`), `|&`, a `( )` or `{ }` group after the pipe, `| 2>x perl` and `tee >(perl)` count too". In the accepted residuals add: "a pipe into a group whose interpreter is not its first command (`| (cd x && perl)`)". At the end of the false-positive list add: "; and for a heredoc line that ends in an interpreter name followed by a line starting with `-`, `<` or a `>` quote with an option-like word (`fix: bump readback for node` then `- update lockfile`), because a newline counts as a space there; put such text in a file and use `git commit -F <file>`". Add: "An interpreter or builder name that is only the file of an output redirect (`>python3`) does not count."
- `docs/hooks.md:5`: after "or a shell or interpreter with an option or `<`" add: "(also with a redirect in between, after `|&`, inside `( )` or `{ }` after the pipe, or as `>(...)`)".
- `hooks/test-guard.sh` bbuild header: append "The pipe and interpreter tests read a copy with redirects cut and `|&`, `| (`, `| {`, `>(` made plain pipes (RX)."
- `docs/plans/pr-e3.md`: a one-line pointer to this plan. Do not touch the sentences tests/test-install.sh greps (lines 60, 578, 579).

### Failure path
Everything still fails open as `bashcheck` does. If a sed fails, `r` or `u` keeps the unstripped file (the old asks still hold). If a grep -F gate fails, nothing is stripped. Cap, no-temp-dir fallback and the 5 s timeout unchanged. The new code wrote nothing to stderr on any probe; `bash -n` passes.

### Unknown rows
- U41 (CI): GNU sed/grep on ubuntu: RX with a raw `\001` inside brackets, `{0,2}`, the unbounded `(...)*` group, GNU-BRE parsing of the M343-M351 seds.
- U42 (CI): BA103/BA104 CPU on the macOS runner vs 2000 ms (1.2-1.42 s locally). If either goes over, drop `s/[|][ ({$Z]+/| /g` from the U copy only. Do not raise the bound.
- U43: ask under auto or bypass modes is still U38 from pr-e3.

### Accepted narrowing and residuals (owner, 2026-12-15)
- Q1 withdrawn: bbuild scans the original (unstripped) copies first, exactly as main, and the RX copies only as a second pass when the text holds `>`, `N<`, `|&`, `|(` or `|{`; the ask set is a superset of main's, so BA97 asks. The RX target no longer joins a word split by a TAB or joined LF (BA91 now uses an unsplit target); an uncut target leaves a stray word and the original pass keeps the old ask.
- Q2: the `python<TAB>`/`python.<TAB>` 1 MB shapes (1.9-2.3 s locally, no row) go to a separate performance PR.

### Issues
- Plan only; nothing built.
- RISK: GNU sed/grep untested (U41); runner CPU for BA103/BA104 untested (U42).

### Post-build corrections (2026-12-15, after Opus R1 and R2)
- D-1/D-2 as written above describe the first build. The shipped design runs two passes: pass 0 scans the ORIGINAL copies exactly as main 3a9557f does (so the ask set is a superset of main's); pass 1 runs the RX-stripped copies only when U holds `>`, `N<`, or `|` followed by `&`, `(` or `{`. RX has no redirect-target joiner group and no `$Z` before the target. The "rejected: scan both copies" note is withdrawn (R1 MUST-1: a quoted or escaped `>` made the cut swallow a real command).
- Q1 (narrowing) is withdrawn: `echo readback >python3 -c` asks again (BA97 is ask). BA105-BA116 pin the R1 findings.
- BA91 now uses the unsplit target (`pe\<LF>rl 2>/dev/null -e x`). The split-target form (`2>/dev/nu\<LF>ll`) is allowed on main and here; accepted residual (docs/enforcement.md).
- M339 row list is `BA59b BA59c BA59d BA59e BA114 BA115 BA116`. BA103/BA104 workloads were halved (130000 and 43500 repeats) after a loaded run failed them at 1.6-1.8 s local CPU against the 2000 ms bound; they still catch a quadratic blowup.
- Known cost: pass 1 adds about 0.4-0.7 s CPU on 1 MB shapes with `>` or `|(` characters; a 1 MB `python<TAB>` pad makes pass-1 control-byte asks (BA90-BA93) exceed the 5 s hook timeout on a slow machine (main allows those commands anyway). A separate performance PR owns the TC/U-pass cost (Q2).
