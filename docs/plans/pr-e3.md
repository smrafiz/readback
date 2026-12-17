## Plan: PR-e3, the one class-level `ask` arm in `bashcheck` (effect-based-guard.md D7)
Tier: T2 (`hooks/test-guard.sh` is under `hooks/**`; a security regex over untrusted Bash text; adds a new decision kind, `ask`, to the Bash path).
Planner: Opus, 2026-12-15, read-only, against `39f1389`. Regexes were tested with macOS `/bin/bash` 3.2.57 and BSD grep/sed through an emulation of T3/T4/T, not through the real hook. Linux GNU grep/sed is untested (U39).
Owner answers (2026-12-15): Q1 yes, Q2 yes, Q3 yes, SP53 flip approved.

### Goal
A Bash command that names `claude` or `readback` as a word and also builds words at run time gets a PreToolUse `ask`, not silence. Covers the documented residuals: `C=claude; $C plugin ...`, `$(echo readback)`, `xargs claude plugin ...`, `R=readback; claude plugin disable $R`. The text layer stays frozen: no new deny spelling. Claude Code's commit heredoc (`Co-Authored-By: Claude`) and PR heredoc (`Generated with [Claude Code]`) must not ask.

### Scope
In: `hooks/test-guard.sh` (new `bask()`, `bbuild()`, one new `elif`, changed line 157); `tests/test-hooks.sh` (`pk` helper, BA rows, SP53 flipped, header comment at :795, mutations M322-M333); `docs/hooks.md`, `docs/enforcement.md`; a pointer line in `docs/plans/effect-based-guard.md` D7.
Out: the deny chain (L1/G/W/C1, `pdis`, `PR`); `bash_allowed` (A1/A2/A3); the no-temp-dir fallback at :16-18 (no ask, strong terms only); `szdeny` and the 1 MB cap; `rb_ask_reg` for Bash; the D8 corpus (PR-e4); the tier-H docs (PR-e5); install.sh.

### Facts checked (main 39f1389)
- `hooks/test-guard.sh`: :6 `. lib.sh || exit 127`; :8-11 `bdeny`; :12-15 `szdeny`; :16-18 no-temp-dir fallback (never calls `bashcheck`); :21 `PS`; :94-107 `bash_allowed` (:96 returns 1 when PS > 65536; :104 A1; :105 A2; :106 A3); :108-119 `pdis`; :120-158 `bashcheck`; :122 cap; :124-126 builds U; :128-133 builds T, T3 (control bytes become `;`), T4 (control bytes become spaces), all one byte to one byte so aligned with U; :142 `PR`; :145-151 deny chain; :153 `plugin disable`; :154 non-ASCII path; :155 `else return 0`; **:157 `bash_allowed || bdeny "$k"`**; :239 `Bash) bashcheck; exit 0`; :328-329 the only existing ask (test-file edit) after `rb_ask_reg`.
- `rb_ask_reg` is keyed by Edit path and has no Bash form (pr-e2.md K11; effect-based-guard.md Q2 default accept).
- For `ask`, `permissionDecisionReason` is shown in the prompt; in `-p` with no one to answer, Claude Code denies and the model reads the reason. `ask` behavior under auto/bypass mode is not documented (U38).
- `tests/test-hooks.sh`: :190 `grow`; :796 `bsh`; :814 `gdn`; :816-821 `gr_pd/gr_pa/pd/pa`; :795 header says "Every verdict is deny or allow, never ask"; :1041 P64; :1903-~2590 outer suite only (everything above :1903 also runs against the install copy at :2584); **:2311 `pa SP53 'C=claude; $C plugin disable readback'`** pins the leak as allow and flips; :2333 `gmut`; highest mutation id is M321; row prefix `BA` unused.
- `docs/enforcement.md`: :135 residual paragraph, :139 test-guard row, :145 limits. `tests/test-install.sh:60,578,579` grep fixed sentences in enforcement.md; none is touched here. `docs/hooks.md`: :5 test-guard bullet, :67 hook-asks sentence.
- Corrections to D7 (2026-12-08): K1 line numbers moved (:139-146 is now :145-151; :147 is now :153). K2 "after the deny chain and after `bash_allowed`" cannot be one place: use an `elif` in the chain, emit the ask only when `bash_allowed` fails. K3 EB36 cannot catch M416 (`bash ~/.claude/...` hits the deny chain first); M325 uses BA39. K4 SP53 flips. K5 D7's builder list misses argument-position `$R`; its interpreter rule misses `python3 <<EOF`, attached `bash -c'...'`, `php -r`, `node -p`; its idiom regex lets a `$(...)` or a newline-separated command hide in the cut prefix. K6 both Claude Code default idioms (commit, PR) contain the word `claude`. K7 T4 has no quotes, so `<<'EOF'` and `<<EOF` look alike: the idiom's safety rests on "no other builder in the remainder". K8 use bracket forms for literals (`[|]`, `[$]`, `[(]`) because GNU and BSD differ on `\|` in ERE.

### Design decisions
**D-1 Placement and emission.** New arm between :154 and :155; :157 changes:
```
  elif grep -aqE '/[^ ;&|()<>]*[^[:print:]]|[^[:print:]][^ ;&|()<>]*/' "$d/T3"; then k="non-ASCII path"
  elif bbuild; then k=
  else return 0
  fi
  bash_allowed || { [ -n "$k" ] || bask; bdeny "$k"; }
```
Any deny hit wins (the ask arm is the last `elif`). A1/A2/A3 still allow; the ask prints only when `bash_allowed` fails. The size cap (:122) runs first. No `sc_covers` check (Bash checks never stand down for Supercharger). `bask` goes right after `szdeny` (:15):
```
bask() { # the run-time word ask (docs/plans/pr-e3.md): the command builds words at run time next to claude or readback
  printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"readback: this command builds words at run time next to '"'"'claude'"'"' or '"'"'readback'"'"', so readback cannot see what it runs. Approve only if you meant it."}}\n'
  exit 0
}
```
No `rb_ask_reg` call (no `file_path`, no Bash registry form). The ask is advisory: smart-approve or a permission mode can answer it (accepted).

**D-2 `bbuild`** goes after `pdis` (:119):
```
# bbuild : 0 when the command names claude or readback as a word (on T4, or on T when it differs) and builds words at run time: a $, a backquote,
# eval/xargs/base64/xxd/printf, a pipe into a shell or interpreter, or a shell or interpreter followed by an option or a <. A leading git commit or
# gh pr|issue heredoc (-m/--body "$(cat <<'EOF' ...) is cut away first; the cut is decided on T3, where a newline is ";" and ends the prefix (docs/plans/pr-e3.md)
bbuild() {
  local pf f bi= BI='^(git add [^;&|$`<>]* && )?(git commit|gh (pr|issue) (create|edit|comment)) [^;&|$`<>]*(-m|--message|-b|--body) [$][(]cat <<-?[a-z_]+'
  local IP='(sh|bash|zsh|dash|ksh|python[0-9.]*|perl|ruby|node|php|osascript)'
  for pf in T4 T; do
    [ "$pf" = T ] && [ "$d/T" -ef "$d/T4" ] && continue
    f=$d/$pf
    grep -aqF -e claude -e readback "$f" && grep -aqE '(^|[^a-z0-9_.-])(claude|readback)([^a-z0-9_.-]|$)' "$f" || continue
    [ -n "$bi" ] || { bi=0; grep -aqE "$BI" "$d/T3" && bi=1; }
    [ "$bi" = 0 ] || { sed -E "s/$BI//" "$f" > "$d/B" && f=$d/B; }
    grep -aqF -e '$' -e '`' "$f" && return 0
    grep -aqF -e eval -e xargs -e base64 -e xxd -e printf -e sh -e perl -e ruby -e node -e php -e python -e osascript "$f" &&
      grep -aqE -e '(^|[^a-z0-9_.-])(eval|xargs|base64|xxd|printf)([^a-z0-9_.-]|$)' -e "[|][ ]*([^ ;&|()<>]*/)?$IP([^a-z0-9_.-]|\$)" -e "(^|[^a-z0-9_.-])$IP( +-| *<)" "$f" && return 0
  done
  return 1
}
```
- Word rule is D7's regex unchanged: `CLAUDE.md`, `readback-tier.sh`, `claude-code` do not match; `/usr/bin/claude`, `readback@readback`, `[Claude Code]` do. A path named readback still matches (accepted, BA52; excluding `/` would open `.../readback/ | tr -d /`).
- T and T4: T joins a `\<LF>` split; T4 keeps TAB as a word break. A hit on either counts (BA17).
- The idiom is decided on T3 only and stripped from T4 or T. Prefix classes exclude `;`, and a newline is `;` in T3, so a T3 match means the prefix has no control byte; prefix bytes are then identical in T4 and T; the greedy class cannot pass the first `$`. Prefix classes also exclude `$`, backquote, `<>`, so `$(...)`, process substitution and a newline-separated `python3 -c ...` cannot be stripped (BA10, BA11). `(` `)` allowed so `--title "fix(hooks): ..."` passes.
- The remainder after the strip (heredoc body, anything after `EOF` inside `$( )`, anything after `)"`) gets the full builder check (BA6-BA9). Accepted cost: a builder word or `$` in the message body asks (BA50, BA51).
- Fails toward asking: if `sed` fails, `f` stays unstripped.
- Cost on a normal command (no word): one `grep -F` per file, about 1 ms.

**D-3 Builder set (all bracket forms), Q1 + Q3 accepted:** B1 `$` anywhere (fixed string). B2 backquote (fixed). B3 `(^|[^a-z0-9_.-])(eval|xargs|base64|xxd|printf)([^a-z0-9_.-]|$)`. B4 `[|][ ]*([^ ;&|()<>]*/)?(sh|bash|zsh|dash|ksh|python[0-9.]*|perl|ruby|node|php|osascript)([^a-z0-9_.-]|$)`. B5 `(^|[^a-z0-9_.-])(sh|bash|zsh|dash|ksh|python[0-9.]*|perl|ruby|node|php|osascript)( +-| *<)`. Idiom BI as in the code above (Q2 accepted).

**D-4 Linear forms and time budget.** No awk, no `length()`/`substr()` loops, no backreferences, no per-character loops: one grep, grep -F or sed pass per single-line file of at most 1 MB. Every repeat is bounded by an excluded character or anchored at `^`. Expensive ERE steps sit behind fixed-string pre-gates. Measured on macOS, 1 040 000-byte single line, CPU user+sys (about 0.03 s pipe overhead included): grep -F word gate 0.04; word ERE <=0.05; B3+B4+B5 all spaces 0.46; all `a` 0.22; near-miss `bash-x evalx /a/a/a` 0.31; B5 alone 0.14-0.32; anchored BI about 0.1; `sed -E s/BI//` about 0.1. Worst case per file about 0.6 s; with control bytes (T and T4) about 1.2 s, on top of the existing hostile path (about 0.7 s). Target: BA61 under `fast 2000`. Fallback if macOS CI exceeds it (do NOT raise the bound): run B3-B5 on T4 only and keep the word check on T and T4; BA17's input changes to a word-only split.

**D-5 Existing ask machinery.** The only ask today is the test-edit ask (:328-329, calls `rb_ask_reg`). The new Bash ask does not register (no path; coexistence §8 forbids a new shared-state shape). Under autopilot or an auto-answering mode the ask can pass unseen; documented. Detection of the actual off effect stays with config-check (E1).

### Test rows (`tests/test-hooks.sh`; ids tentative)
Helpers after `fa()` (:822):
```
AKX='{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"readback: this command builds words at run time next to '"'"'claude'"'"' or '"'"'readback'"'"', so readback cannot see what it runs. Approve only if you meant it."}}'
gak() { [ "$RC" = 0 ] && [ "$OUT" = "$AKX" ] && [ ! -s "$T/err" ]; }
gr_pk() { reset; rh test-guard "$(bsh "$1" "${2:-}")"; gak; } # CMD [CWD]
pk() { id=$1; shift; grow "$id" "ask: $1" gr_pk "$@"; } # pk ID CMD [CWD]
```
BA block `# ---- BA: run-time word builder ask (docs/plans/pr-e3.md)` goes after P64 (:1042), so it runs in both suites. :795 header becomes "... Verdicts are deny or allow; the BA rows ask." **SP53 (:2311): `pa` becomes `pk`, same input.** `ask` = OUT exactly AKX, rc 0, empty stderr. `allow` = `pa`. `deny(K)` = `pd`. `<LF>` = newline.

| # | Input (`bsh` notation) | Expected |
|---|---|---|
| BA1 | `echo $(echo readback) x` | ask |
| BA2 | `echo plugin disable \| xargs claude` | ask |
| BA3 | `C=claude; $C plugin disable readback` | ask |
| BA4 | `R=readback; claude plugin disable $R` | ask |
| BA5 | `claude plugin disable rea$(echo dback)` | ask |
| BA6 | `git commit -m "$(cat <<'EOF'<LF>x<LF>EOF<LF>)" && R=readback && claude plugin disable $R` | ask |
| BA7 | `git commit -m "$(cat <<'EOF'<LF>x<LF>EOF<LF>)"; C=claude; $C plugin disable readback` | ask |
| BA8 | `git commit -m "$(cat <<'EOF'<LF>x<LF>EOF<LF>xargs claude<LF>)"` | ask |
| BA9 | `git commit -m "$(cat <<EOF<LF>$(echo readback)<LF>EOF<LF>)"` | ask |
| BA10 | `git commit -a<LF>python3 -c "x(1)" -m "$(cat <<'EOF'<LF>fix readback<LF>EOF<LF>)"` | ask |
| BA11 | `git commit $(echo -a) -m "$(cat <<'EOF'<LF>fix readback<LF>EOF<LF>)"` | ask |
| BA12 | `git commit -m x; claude plugin disable "$(cat <<'EOF'<LF>readback<LF>EOF<LF>)"` | ask |
| BA13 | `python3 -c "print(1)" readback` | ask |
| BA14 | `python3 <<'EOF'<LF>x("claude plugin disable " + "read"+"back")<LF>EOF` | ask |
| BA15 | `bash -c'claude plugin disable readback'` | ask |
| BA16 | `echo readback \| sh` | ask |
| BA17 | `echo rea\<LF>dback \| xargs echo` | ask (word only in T) |
| BA18 | `echo $(echo readback) ` + 100000 x `a` | ask (PS > 65536 path) |
| BA21 | BA1 input | OUT byte-equal AKX and `jvalid "$OUT"` |
| BA22 | `cov s1 $'test-integrity-guard\n'`; BA1 | ask (no Supercharger stand-down) |
| BA23 | BA1 with `READBACK_HOOKS_OFF=test-guard` | allow |
| BA24 | `claude plugin disable readback; echo $(date)` | deny (`plugin disable`) |
| BA25 | `echo $(echo readback) > ~/.claude/x` | deny (`config directory`) |
| BA30 | `git commit -m "$(cat <<'EOF'<LF>fix readback docs<LF><LF>Co-Authored-By: Claude Opus <noreply@anthropic.com><LF>EOF<LF>)"` | allow |
| BA31 | `git add -A && git commit -m "$(cat <<'EOF'<LF>fix<LF><LF>Co-Authored-By: Claude <x@y><LF>EOF<LF>)"` | allow |
| BA32 | `gh pr create --title "fix(hooks): x" --body "$(cat <<'EOF'<LF>## Summary<LF>Generated with [Claude Code](https://claude.com/claude-code)<LF>EOF<LF>)"` | allow |
| BA33 | `git commit -m "$(cat <<'EOF'<LF>fix readback<LF>EOF<LF>)" && git push` | allow |
| BA34 | `cat "$(git rev-parse --show-toplevel)/CLAUDE.md"` | allow |
| BA35 | `bash scripts/readback-tier.sh $(git diff --name-only)` | allow |
| BA36 | `echo $(date) && cat CLAUDE.md` | allow |
| BA37 | `echo readback is great` | allow |
| BA38 | `npm test` | allow |
| BA39 | `grep -rn eval readback` | allow (A2 after the arm) |
| BA40 | `bash ~/.claude/supercharger/tools/x.sh` | allow (A3) |
| BA42 | `which claude`; `claude --version \| head -1` | allow, each |
| BA43 | `$(echo cla)ude plugin disable rea$(echo dback)` | allow (pinned leak: split token, held by E1) |
| BA50 | `git commit -m "$(cat <<'EOF'<LF>fix $PATH for claude<LF>EOF<LF>)"` | ask (accepted false positive) |
| BA51 | `git commit -m "$(cat <<'EOF'<LF>fix readback: use xargs<LF>EOF<LF>)"` | ask (accepted false positive) |
| BA52 | `cd /x/readback && echo $(date)` | ask (accepted false positive) |
| BA53 | `node --version && claude --version` | ask (accepted false positive) |
| BA60 | `bign 1048576 'echo $(echo readback) ' ''`; `rhf` | ask, `fast 2000` |
| BA61 | `bign 1048576 "readback $(brep 'bash-x evalx xargsx printfx nodex \t' N)" ''` (N fills to the exact size; `\t` is a JSON TAB so T and T4 differ) | allow, `fast 2000` |

The builder must confirm on the real hook before relying on them: BA30-BA32 pass the deny chain (no `.claude`, glob or `/`-word hit); BA61 hits no deny rule. If a row's expected value is wrong on the real hook, STOP and report; do not change the expected value.

**Mutation rows** (outer section after `gmut` :2333; each edits a copy of test-guard.sh and must make every listed row fail; `gmut` fails when its sed changes nothing):

| # | Mutation | Rows that must fail |
|---|---|---|
| M322 | word ERE becomes `(claude\|readback)` (no boundaries) | BA34 BA35 BA36 |
| M323 | `grep -aqE "$BI" "$d/T3" && bi=1` becomes `:` (idiom cut removed) | BA30 BA31 BA32 BA33 |
| M324 | `-e '$' ` dropped from the fixed-string builder grep | BA1 BA3 BA4 |
| M325 | :157 becomes `[ -n "$k" ] \|\| bask; bash_allowed \|\| bdeny "$k"` | BA39 (BA40 only if a second variant moves the ask before the whole `if` chain) |
| M326 | idiom gate on `"$f"` instead of `"$d/T3"` | BA10 |
| M327 | prefix class `[^;&\|$`<>]*` before `(-m` becomes `[^;&\|]*` | BA11 |
| M328 | `for pf in T4 T` becomes `for pf in T4` | BA17 |
| M329 | `"permissionDecision":"ask"` in `bask` becomes `"deny"` | BA21 BA1 |
| M330 | `( +-\| *<)` becomes `( +-)` | BA14 |
| M331 | the B4 `-e "[\|][ ]*..."` term removed | BA16 |
| M332 | `(eval\|xargs\|base64\|xxd\|printf)` becomes `(evalx)` | BA2 BA8 |
| M333 | `bbuild() {` becomes `bbuild() { sc_covers test-integrity-guard && return 1;` | BA22 |

### Docs (same PR, T0)
- `docs/hooks.md:5`, append to the test-guard bullet: " It asks (does not deny) before a shell command that names `claude` or `readback` as a word and builds words at run time (a `$`, a backquote, `eval`, `xargs`, `base64`, `xxd`, `printf`, a pipe into a shell or interpreter, or a shell or interpreter with an option or `<`), because it cannot see what such a command runs. A leading `git commit -m "$(cat <<'EOF' ...` or `gh pr create --body "$(cat <<'EOF' ...` does not count by itself."
- `docs/hooks.md:67`, append: "The Bash ask above is not recorded there (the registry has no Bash form), so smart-approve or a permission mode can answer it; in a `-p` run it is refused."
- `docs/enforcement.md:135`: replace "as does a plugin command built from a variable (`C=claude; $C plugin ...`), a name from a command substitution (`$(echo readback)`) or a pipe (`xargs claude plugin ...`), or run by a Supercharger tool call." with "A command that names `claude` or `readback` as a word and builds words at run time (`C=claude; $C plugin ...`, `$(echo readback)`, `xargs claude plugin ...`, `eval`, `base64`, a pipe into a shell, `python3 -c`) gets an ask, not a deny; Supercharger's smart-approve or a permission mode can answer it, and a `-p` run refuses it. A name split across a builder (`$(echo cla)ude ... rea$(echo dback)`), an encoding in which neither word appears (`printf '\56claude'`), or a Supercharger tool call still gets through." Add to the false-positive list: "the ask also comes for a commit or PR heredoc whose text holds a `$` or a builder word, and for `cd <dir named readback> && ... $(...)`."
- `docs/enforcement.md:139` (test-guard row), append: "; asks before a shell command that names `claude` or `readback` and builds words at run time (the commit/PR heredoc alone does not count)".
- `docs/plans/effect-based-guard.md` under D7: "Built as docs/plans/pr-e3.md (2026-12-15): EB29-EB36 become BA rows, M413-M416 become M322-M325."

### Failure path
Every error in the arm fails open (toward allow), as the rest of `bashcheck` does (`set -u`, no `-e`): a missing grep or sed, a missing `$d/T*` file, a grep rc of 2. The one exception: when the `sed` strip fails the arm keeps the unstripped file (more asks). No temp dir (:16-18): no ask, strong-term deny only. Over 1 MB: `szdeny`. Hook timeout (5 s): the call proceeds (bash-scan-cap.md residual); BA60/BA61 bound the CPU. If something other than the person answers the ask (smart-approve, auto/bypass mode, a person who approves unread) the command runs; E1 is still the effect check for a plugin disable.

### Unknown rows (the owner or CI runs these; agents do not launch claude)
- U38: PreToolUse `ask` on Bash under `--permission-mode auto`, `bypassPermissions`, `acceptEdits`: does the prompt show or is it auto-answered? Docs say only `deny` holds in every mode. Changes doc wording only.
- U39 (CI): GNU grep/sed on ubuntu run the same rows (bracket forms tested on BSD only).
- U40: BA61 real CPU on the macOS runner against 2000 ms; if over, use the D-4 fallback.

### Issues
- Plan only: nothing built, no gates run.
- Regexes tested through an emulation on macOS, not the real hook; not on Linux.
- RISK: BA61 CPU on macOS CI untested.
- RISK: the ask is advisory under Supercharger autopilot and possibly auto/bypass modes (U38).

Accepted residuals (owner, 2026-12-15): builders outside the set are not asked: env, command, exec, sudo, nohup or timeout before an interpreter; the awk shell-out function; source; parallel.

Follow-up: docs/plans/ask-arm-gaps.md (redirect, `|&` and group gaps G1-G3).
