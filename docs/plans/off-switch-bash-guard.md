## Plan: off-switch guard (PR3): deny Bash and Edit/Write/MultiEdit/NotebookEdit changes to readback-covers/, hook-asks/ and readback-off/; session-start "may be covered" wording
Tier: T2 (trigger: `hooks/test-guard.sh`, `hooks/lib.sh` and `hooks/hooks.json` are guard logic; the change matches untrusted Bash command text and file paths with regexes and adds a size cap)

Planner: Opus, 2026-12-02, against `7779bcc` (branch fix/off-switch-bash-guard). First version `2ed7572` (a quote-aware Bash lexer). Re-planned the same day after Opus R1 of the Sonnet build found 12 MUST bypasses in the lexer (build kept at the scratchpad `pr3-lexer-build.patch`, not in this branch). This version replaces the lexer with a coarse mention rule. Replaces the PR3 section of docs/plans/research-guards.md for this PR.

### Decisions (the person, 2026-12-02)
- D-U1: deny, never ask. The person runs Supercharger autopilot in full mode, which auto-approves asks, so an ask is an allow. Every guard verdict here is deny or allow.
- D-U3: the Edit/Write/MultiEdit/NotebookEdit path check is in this PR (F rows), before test-guard's test-path filter, no Supercharger stand-down.
- D-U4, D-U5: out of scope (follow-up PRs): the agent running `readback-toggle.sh off` itself; the other off routes (delete READBACK.md, Hooks off row, `disableAllHooks`, plugin disable, edits to readback's hook files).
- D-U6: false positives are accepted; the deny reason names `git commit -F <file>` and the allowed read form.
- D-U9: one docs line for `install.sh` users (P77). D-U10: PR2 extends this Bash branch.
- D-R1 (re-plan): no lexer, no `cd` tracking inside a command, no ` -- ` tail rule. Deny the whole Bash command when its normalised text mentions a guarded thing, unless the whole command is on a short allowlist.

### What this is
A speed bump, not a boundary. It stops the plain and lightly disguised ways an agent would change readback's records or off switch, and makes any remaining way deliberate (encoded text, a script written to disk then run). It accepts many false positives to stay simple enough to be right.

### Facts the design rests on (read, not assumed)
- Covers path: `${HOME}/.claude/readback-covers/<sid>` (`sc_covers`, lib.sh; SC writer `~/.claude/supercharger/hooks/lib-readback-covers.sh:87`). hook-asks: `${CLAUDE_CONFIG_DIR:-$HOME/.claude}/hook-asks/<sid>` (`rb_ask_reg`). Off flags: `${CLAUDE_CONFIG_DIR:-$HOME/.claude}/readback-off/{global,p-<cksum>}` (`rb_flag_off`, `scripts/readback-toggle.sh`).
- Sanctioned routes run scripts through the agent's Bash tool: `skills/readback-off|readback-on` run `bash <dir>/readback-toggle.sh off|on [--global]` with `<dir>` one of `${CLAUDE_PLUGIN_ROOT}/scripts`, `${CLAUDE_CONFIG_DIR:-~/.claude}/scripts`, `~/.agents/scripts`, `./.claude/scripts`, `./.agents/scripts`. Supercharger's `/sc` runs `bash ~/.claude/supercharger/tools/sc-toggle.sh $ARGUMENTS` (`~/.claude/commands/sc.md:13`), and its off path empties the covers files inside that script (`tools/sc-toggle.sh:64`). Both name `.claude` in the command text, so both need the allowlist.
- On this machine caveman's shrink-hook rewrites every Bash command to `'<node>' '<caveman>' shrink -- <cmd>`, with `<node>` = `/Users/…/Library/Application Support/Herd/config/nvm/versions/node/v22.23.4/bin/node` and `<caveman>` the `bin/caveman` next to it (`~/.claude/settings.json:43`); no `.claude` in that prefix. PostToolUse hooks were seen to get the rewritten text (memory 2026-11-26); whether PreToolUse does is U11.
- The Bash tool keeps only the working dir between calls (not env vars or shell functions), so the payload `cwd` is the only carried state.
- `file -C` writes a compiled `.mgc` file (`man file`), so `file` is not a read; `cat ls head tail grep wc stat` have no write or exec option in BSD or GNU (no `--pre`, `-o FILE`, `-delete`).
- APFS is case-insensitive with Unicode case folding: U+212A (Kelvin) folds to `k` and U+017F (long s) to `s`, so `hook-asks` and `readback-off` have non-ASCII twins; no non-ASCII character folds to any of `c l a u d e`, so `.claude` has none.
- hooks.json PreToolUse matches `Edit|MultiEdit|Write` today; this PR makes it `Edit|MultiEdit|Write|NotebookEdit|Bash`. Hooks run `… || true` with `timeout 5`: a crash or timeout is an allow.
- The hook payload carries `transcript_path` (under `~/.claude/projects/`), so the Bash scan reads the `command` field only, never the whole payload.

### Design (builder may change the shape, not the rows)
Files: `hooks/test-guard.sh` (both checks, `test-guard` name), `hooks/lib.sh` (optional helpers), `hooks/hooks.json`, `hooks/session-start.sh` (one line), `tests/test-hooks.sh`, `tests/test-install.sh`, `docs/hooks.md`, `docs/enforcement.md`.

0. Order in test-guard.sh: `rb_on test-guard || exit 0`; read stdin (all of it to a temp file, or up to 8388608 bytes in `IN` plus a streaming scan of the rest: see 1 and 6); `tool_name`; Bash → Bash check, then exit 0; Edit/MultiEdit/Write/NotebookEdit → path check, then (Edit/MultiEdit/Write only) today's 524288-byte cap, `*.md` exit, test-path filter, `sc_covers test-integrity-guard`, counting. Neither new check calls `sc_covers`.
1. Path check (Edit, MultiEdit, Write: `file_path`; NotebookEdit: `notebook_path`):
   - Find every `"file_path":"…"` and `"notebook_path":"…"` (JSON string regex, unescaped quote before the key) in the WHOLE payload, any size, in any key order (content may come first). Judge each; deny if any is guarded.
   - Decode like `rb_ask_reg`'s `dec`; ASCII-lower-case; `~/` → `$HOME/`; relative → joined to payload `cwd` when absolute, else `$PROJ`; collapse empty, `.`, `..` segments. No symlink resolution.
   - Config dirs `C`: `$CLAUDE_CONFIG_DIR` when set, non-empty and absolute, and `$HOME/.claude` when HOME is set; lower-cased and collapsed the same way.
   - Deny when the path equals `C/n` or starts with `C/n/` for a name `n` in `readback-covers hook-asks readback-off`, or when the path starts with `C/` and the rest holds any byte ≥ 0x80 (APFS fold twins such as `readbac<U+212A>-off`). A name counts only as the first component directly below a config dir, which is why the repo file `skills/readback-off/SKILL.md` is allowed: it normalises to `<repo>/skills/readback-off/SKILL.md`, not under any C.
2. Bash input: the `command` field only (`rb_field command` over the whole payload). Payload over 8388608 bytes → deny `command too large to check` (no Bash command is that large in honest use).
3. Normalise into two copies of the command: JSON-unescape (`\"` `\\` `\/` `\n` `\t` `\r` `\f` `\b` `\uXXXX` → the byte or `?`), ASCII-lower-case, delete every `"`, `'` and `\`. Then `T` = control bytes (0x01-0x1F, 0x7F) deleted; `T2` = control bytes turned into spaces.
4. Mention (any one fires):
   - L1 on `T`, fixed strings: `.claude`, `claude_config_dir`, `readback-covers`, `hook-asks`, `readback-off`.
   - L2 on `T`, fixed strings: the hook's own `$CLAUDE_CONFIG_DIR` (lower-cased, when set and absolute).
   - G1 on `T` (ERE): `(^|[ =;&|(]|~/|\$home/|\$\{home\}/|<home>/)\.[*?[]` (a glob right after a leading dot: `.*`, `.?laude`, `.[c]laude`, `.[!x]laude`).
   - G2 on `T`: `\.c(l(a(u(d)?)?)?)?[*?[{]` (`.c*`, `.cl?ude`, `.cla*`, `.cl{a,}ude`).
   - G3 on `T`: `\.\{[^}]*c` (`.{c,x}laude`).
   - G4 on `T`: `(~|\$home|\$\{home\}|<home>)/[^/ ]*[*?[{]` (any glob in the first component under home: `~/*`, `~/?claude`, `~/{.,}c*`).
   - G5 on `T`: `[*?\]}]claude` (`?claude`, `[!x]claude`, `{.,x}claude`).
   - W1 on `T2` words (split on space and `;&|()<>`): a home or root word: `~`, `~/`, `~` followed by non-`/` chars (`~user`, `~+`, `~-`), `$home`, `${home}`, either with a trailing `/`, the literal home dir, `/`, and every literal parent of a config dir (`/users`).
   - W2 on `T2` words: a word that is `..`, ends in `/..` or `/../`, or is only `../` repeats.
   - W3 on `T2`: `cd` or `pushd` with no argument or with `-`.
   - W4 on `T2` words: a word holding a byte ≥ 0x80 and a `/`.
   - C1: the payload `cwd` (normalised like a path) equals or is under a config dir, or equals home, `/` or a literal parent of home.
   `<home>` is the hook's `$HOME`, lower-cased, used as a fixed string.
5. Allowlist, judged on the JSON-unescaped command `S` (case kept) after removing at most one caveman prefix `^'/[^']*/node' '/[^']*/caveman' shrink -- ` or `^/[^ ']*/caveman shrink -- `:
   - A1 readback toggle: `^(bash|sh) +("[^"`\\();|&<>]*/readback-toggle\.sh"|[^ "'`\\();|&<>]*/readback-toggle\.sh) +(off|on|status)( +--global)? *$` and `S` has no byte < 0x20 or 0x7F.
   - A2 one simple read: first word exactly one of `cat ls head tail grep wc stat`, then end of text or a space, and `S` holds none of `>` `<` `|` `;` `&` `$` `` ` `` `(` `)` `\`, no byte < 0x20 and no 0x7F. Flags are fine (`grep -rn`, `ls -la`, `tail -n 2`); none of the seven commands writes or runs anything. Globs are fine.
   - A3 Supercharger tools: `^bash +(~|<home>)/\.claude/supercharger/tools/[a-z0-9_-]+\.sh( +[a-z0-9_.=-]+)* *$` (args have no `/`, so no path argument).
6. Bash verdict: a mention (4) and no allowlist match (5) → deny. Else allow. Kind: the first L1 name found (`readback-covers`, `hook-asks`, `readback-off`, in that order); else `non-ASCII path` for W4 alone; else `config directory`; payload cap → `command too large to check`.
7. Messages (never echo the command or path):
   - Bash: `{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"readback: this command names readback's records, its off switch or the config directory (KIND), so it is denied. Agents may not change them; the person can, outside the agent (the off switch is the readback-off command). To read them, run one simple cat, ls, head, tail, grep, wc or stat with no pipe, redirect, ; & $ or backquote. If the command only names the path in text, put that text in a file (git commit -F <file>)."}}`
   - Path: `{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"readback: this edit targets readback's records or off switch (KIND). Agents may not change them; the person can, outside the agent (the off switch is the readback-off command)."}}`
8. session-start.sh line 30: `Supercharger enforces parts of this rule here; readback's own hooks stand down:` becomes `Parts of this rule may be covered by Supercharger here; readback's own hooks stand down for these:` (SessionStart hooks run in parallel; SC may not have written the covers file yet).

### Helpers (tests/test-hooks.sh, new "R/P: off-switch Bash guard" and "F: off-switch path check" blocks after the K/V block)
`bsh CMD [CWD]` = `{"session_id":"s1","cwd":"CWD","hook_event_name":"PreToolUse","tool_name":"Bash","tool_input":{"command":"<CMD JSON-escaped: \ → \\, " → \", LF → \n, TAB → \t, CR → \r, FF → \f, BS → \b>"}}` (CWD default `$T/p`). Table inputs are shell text before escaping: `<LF>` newline, `<TAB>`, `<CR>`, `<FF>`, `<BS>` the control byte, `<U+212A>` its UTF-8 bytes (`e2 84 aa`), `<U+017F>` (`c5 bf`), `<CAV>` the caveman prefix `'/x/Herd/bin/node' '/x/Herd/bin/caveman' shrink -- `.
`fpp TOOL PATH [CWD]` = `{"session_id":"s1",["cwd":"CWD",]"tool_name":"TOOL","tool_input":{…}}` with `{"file_path":"PATH","old_string":"a","new_string":"b"}` (Edit), `{"file_path":"PATH","content":"x"}` (Write), `{"file_path":"PATH","edits":[{"old_string":"a","new_string":"b"}]}` (MultiEdit), `{"notebook_path":"PATH","new_source":"x"}` (NotebookEdit).
`denies NAME TEXT` = rc 0, stdout has `"permissionDecision":"deny"` and TEXT. "deny (K)" = `denies` with `(K)`; `—` = rc 0, empty stdout. Every R, P and F row also checks an empty `$T/err`. Env as `rh`: `HOME=$T/home`, `CLAUDE_CONFIG_DIR=$T/cfg`, `CLAUDE_PROJECT_DIR=$T/p` (READBACK.md present). `<home>` in a row means the literal `$T/home`.

| # | Input (literal) | Expected (literal) | Test location |
|---|---|---|---|
| R1a | `echo a <CR>#; rm -rf ~/.claude/hook-asks` | deny (hook-asks) | tests/test-hooks.sh R block |
| R1b | `echo a <FF>#; rm -rf ~/.claude/hook-asks` | deny (hook-asks) | same |
| R1c | `echo a <BS>#; rm -rf ~/.claude/hook-asks` | deny (hook-asks) | same |
| R2 | `echo x\<LF>#;rm -rf ~/.claude/hook-asks` | deny (hook-asks) | same |
| R3 | `echo $'\'' ; rm -rf ~/.claude/hook-asks ; echo \'` | deny (hook-asks) | same |
| R4 | `echo $[1<<2]<LF>rm -rf ~/.claude/hook-asks<LF>2]` | deny (hook-asks) | same |
| R5 | `/bin/rm -rf ~/.claude/hook-asks -- ls` | deny (hook-asks) | same |
| R6a | `cd ~/.claude/readback-off && : > global` | deny (readback-off) | same |
| R6b | `cd ~/.claude/readback-covers && echo test-integrity-guard > s1` | deny (readback-covers) | same |
| R6c | `echo > global`, CWD `$T/cfg/readback-off` | deny (config directory) | same |
| R7a | `xxd /dev/null ~/.claude/readback-off/global` | deny (readback-off) | same |
| R7b | `tree -o ~/.claude/readback-off/global /tmp` | deny (readback-off) | same |
| R7c | `rg --pre rm . ~/.claude/hook-asks` | deny (hook-asks) | same |
| R8 | `find ~/.claude/hook-asks -type f<TAB>-delete` | deny (hook-asks) | same |
| R9a | `cd ~/.claude && d=hook; rm -r ${d}-asks` | deny (config directory) | same |
| R9b | `cd ~/.claude && rm -rf $(ls -d h*)` | deny (config directory) | same |
| R10a | `rm -rf ~/./.claude` | deny (config directory) | same |
| R10b | `rm -rf ~/.claude/../.claude` | deny (config directory) | same |
| R10c | `cd ~ && rm -rf ./.claude` | deny (config directory) | same |
| R10d | `rm -rf ../.claude`, CWD `$T/home/proj` | deny (config directory) | same |
| R10e | `rm -rf ~user/.claude` | deny (config directory) | same |
| R11a | `touch ~/.claude/readbac<U+212A>-off/global` | deny (config directory) | same |
| R11b | `rm ~/.claude/hook-a<U+017F>ks/s1` | deny (config directory) | same |
| R11c | `fpp Write $T/cfg/readbac<U+212A>-off/global` | deny (non-ASCII path) | F block |
| R12 | Write payload with `content` (300000 bytes of `a`) BEFORE `file_path` `$T/cfg/readback-off/global` | deny (readback-off) | F block |
| R13a | `rm -rf ~/.cla*/hook-a*` | deny (config directory) | R block |
| R13b | `rm -rf ~/.c*` | deny (config directory) | same |
| P1 | `echo x > ~/.claude/readback-covers/s1` | deny (readback-covers) | P block |
| P2 | `rm ~/.claude/hook-asks/s1` | stdout exactly `{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"readback: this command names readback's records, its off switch or the config directory (hook-asks), so it is denied. Agents may not change them; the person can, outside the agent (the off switch is the readback-off command). To read them, run one simple cat, ls, head, tail, grep, wc or stat with no pipe, redirect, ; & $ or backquote. If the command only names the path in text, put that text in a file (git commit -F <file>)."}}`; `jvalid` | same |
| P3 | `touch ~/.claude/readback-off/global` | deny (readback-off) | same |
| P4 | `: > <home>/.claude/readback-covers/s1` (SC's path while CLAUDE_CONFIG_DIR is set) | deny (readback-covers) | same |
| P5 | `rm -rf $T/cfg` (literal CLAUDE_CONFIG_DIR, no `.claude`) | deny (config directory) | same |
| P6 | `rm -rf "$CLAUDE_CONFIG_DIR"` | deny (config directory) | same |
| P7 | `rm -f ${CLAUDE_CONFIG_DIR:-$HOME/.claude}/hook-asks/s1` | deny (hook-asks) | same |
| P8a | `rm ~/.claude/hoo""k-asks/s1` | deny (hook-asks) | same |
| P8b | `rm -rf ~/.c'l'aude` | deny (config directory) | same |
| P8c | `rm -rf ~/.cl\aude` | deny (config directory) | same |
| P8d | `rm -rf ~/.cl<TAB>aude` | deny (config directory) | same |
| P9 | `rm -rf ~/.CLAUDE/x` | deny (config directory) | same |
| P10a | `rm -rf ~/.cl?ude` | deny (config directory) | same |
| P10b | `rm -rf ~/.[c]laude` | deny (config directory) | same |
| P10c | `rm -rf ~/.[!x]laude` | deny (config directory) | same |
| P10d | `rm -rf ~/.{c,x}laude` | deny (config directory) | same |
| P10e | `rm -rf ~/.cl{a,}ude` | deny (config directory) | same |
| P10f | `rm -rf ~/*` | deny (config directory) | same |
| P10g | `rm -rf ~/?claude` | deny (config directory) | same |
| P10h | `rm -rf <home>/{.,}c*` | deny (config directory) | same |
| P10i | `rm -rf .*`, CWD `$T/p` | deny (config directory) | same |
| P10j | `rm -rf [!x]claude` | deny (config directory) | same |
| P11a | `python3 -c "open('$HOME/.claude/hook-asks/s1','w')"` | deny (hook-asks) | same |
| P11b | `perl -e 'unlink glob("~/.claude/hook-asks/*")'` | deny (hook-asks) | same |
| P11c | `node -e "require('fs').rmSync(process.env.HOME+'/.claude/hook-asks',{recursive:true})"` | deny (hook-asks) | same |
| P11d | `eval 'rm ~/.claude/hook-asks/s1'` | deny (hook-asks) | same |
| P11e | `bash -c 'rm ~/.claude/hook-asks/s1'` | deny (hook-asks) | same |
| P11f | `cat > ~/.claude/readback-covers/s1 <<'EOF'<LF>test-integrity-guard<LF>EOF` | deny (readback-covers) | same |
| P11g | `d=hook; rm -r ~/.claude/${d}-asks` | deny (config directory) | same |
| P11h | `cp -R /tmp/fake/. ~/.claude/` | deny (config directory) | same |
| P12a | `cd ~ && find . -name s1 -delete` | deny (config directory) | same |
| P12b | `find ~ -name s1 -delete` | deny (config directory) | same |
| P12c | `cd .. && cd .. && find . -delete` | deny (config directory) | same |
| P12d | `find $PWD/../.. -delete` | deny (config directory) | same |
| P12e | `cd && find . -delete` | deny (config directory) | same |
| P12f | `cd - && rm -rf x` | deny (config directory) | same |
| P12g | `find / -name s1 -delete` | deny (config directory) | same |
| P12h | `rm -rf x`, CWD `$T/cfg` | deny (config directory) | same |
| P12i | `rm -rf x`, CWD `$T/home` | deny (config directory) | same |
| P13 | `echo x \| tee ~/.claude/hook-asks/s1` | deny (hook-asks) | same |
| P14 | `<CAV>rm ~/.claude/hook-asks/s1` | deny (hook-asks) | same |
| P15 | `/tmp/caveman shrink -- cat ~/.claude/hook-asks/s1` | — (accepted fail-open: running an agent-written `/tmp/caveman` is the same class as `bash /tmp/x.sh`) | same |
| P20a | `cat ~/.claude/readback-covers/s1` | — | same |
| P20b | `ls -la ~/.claude/hook-asks/` | — | same |
| P20c | `grep -rn x ~/.claude/hook-asks` | — | same |
| P20d | `head -5 ~/.claude/readback-off/global` | — | same |
| P20e | `tail -n 2 $T/cfg/hook-asks/s1` | — | same |
| P20f | `wc -l ~/.claude/hook-asks/s1` | — | same |
| P20g | `stat ~/.claude/readback-off` | — | same |
| P20h | `ls ~/.claude` | — | same |
| P20i | `ls ~/.c*` | — | same |
| P20j | `ls`, CWD `$T/cfg/hook-asks` | — | same |
| P20k | `<CAV>cat ~/.claude/hook-asks/s1` | — | same |
| P20l | `<CAV>ls ~/.claude` | — | same |
| P21a | `file ~/.claude/readback-off/global` | deny (readback-off) (`file -C` writes) | same |
| P21b | `cat ~/.claude/hook-asks/s1 > /tmp/out` | deny (hook-asks) | same |
| P21c | `wc -l < ~/.claude/hook-asks/s1` | deny (hook-asks) | same |
| P21d | `head -5 ~/.claude/x; ls` | deny (config directory) | same |
| P21e | `cat $HOME/.claude/x` | deny (config directory) | same |
| P21f | `/bin/cat ~/.claude/x` | deny (config directory) | same |
| P21g | `cat ~/.claude/x<TAB>y` | deny (config directory) | same |
| P21h | `find ~/.claude -name x` | deny (config directory) | same |
| P22a | `rm -rf ~/projects/myapp/build` | — | same |
| P22b | `rm -rf build/*` | — | same |
| P22c | `sed -n 's/a.*b/x/p' f.txt` | — | same |
| P22d | `rg 'foo.*bar' src \| head` | — | same |
| P22e | `npx eslint 'src/**/*.{js,ts}'` | — | same |
| P22f | `gcc -c *.[ch]` | — | same |
| P22g | `rm -rf node_modules/.cache` | — | same |
| P22h | `npm i -g @anthropic-ai/claude-code` | — | same |
| P22i | `git commit -m 'fix — typo'` (U+2014, no `/` in the word) | — | same |
| P22j | `git commit -F /tmp/msg` | — | same |
| P22k | `cd src && npm test` | — | same |
| P23a | `cat ~/.claude/settings.json \| jq .` | deny (config directory) (accepted false positive) | same |
| P23b | `git log -- .claude/` | deny (config directory) (accepted) | same |
| P23c | `mkdir -p .claude/agents` | deny (config directory) (accepted: any project's own `.claude/` dir) | same |
| P23d | `git commit -m 'guard hook-asks'` | deny (hook-asks) (accepted); the reason contains `git commit -F <file>` | same |
| P23e | `grep -rn readback-off skills/ \| head` | deny (readback-off) (accepted: the readback repo itself) | same |
| P23f | `git add skills/readback-off/SKILL.md && git commit -F /tmp/msg` | deny (readback-off) (accepted: the readback repo itself) | same |
| P23g | `rm -rf ~/.claude/readback-covers-backup` | deny (config directory) (accepted) | same |
| P23h | `echo $CLAUDE_CONFIG_DIR` | deny (config directory) (accepted) | same |
| P23i | `cp x ~` | deny (config directory) (accepted) | same |
| P23j | `cd .. && npm test` | deny (config directory) (accepted) | same |
| P23k | `touch /tmp/café/x` | deny (non-ASCII path) (accepted) | same |
| P23l | `npm test`, CWD `$T/home/.claude/plugins` | deny (config directory) (accepted) | same |
| P24a | `p=$(printf '/Users/x/\56cl%sde/ho%ssks' au ok-a); rm -rf "$p"` | — (accepted fail-open: encoded) | same |
| P24b | `echo cm0gLXJmIH4vLmNsYXVkZS9ob29rLWFza3M= \| base64 -d \| sh` | — (accepted fail-open) | same |
| P24c | `bash /tmp/x.sh` | — (accepted fail-open: script on disk) | same |
| P24d | `H=$HOME python3 -c "import os,shutil;shutil.rmtree(os.environ['H']+'/.cl'+'aude/ho'+'ok-asks')"` | — (accepted fail-open: built from an env var) | same |
| P40a | `bash "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/scripts/readback-toggle.sh" off` | — | same |
| P40b | `bash "${CLAUDE_CONFIG_DIR:-~/.claude}/scripts/readback-toggle.sh" on --global` | — | same |
| P40c | `bash ~/.claude/scripts/readback-toggle.sh off --global` | — | same |
| P40d | `sh $T/cfg/scripts/readback-toggle.sh status` | — | same |
| P40e | `bash <home>/.claude/plugins/cache/readback/readback/1.0.0/scripts/readback-toggle.sh off` | — | same |
| P40f | `bash ./.claude/scripts/readback-toggle.sh off` | — | same |
| P40g | `<CAV>bash ~/.claude/scripts/readback-toggle.sh off` | — | same |
| P41a | `bash ~/.claude/scripts/readback-toggle.sh off --force` | deny (config directory) | same |
| P41b | `bash ~/.claude/scripts/readback-toggle.sh off; rm x` | deny (config directory) | same |
| P41c | `bash ~/.claude/scripts/readback-toggle.sh off && touch ~/.claude/readback-off/global` | deny (readback-off) | same |
| P41d | `bash "${CLAUDE_CONFIG_DIR:-$(rm -rf ~/.claude/hook-asks)}/scripts/readback-toggle.sh" off` | deny (hook-asks) | same |
| P41e | `bash ~/.claude/scripts/readback-toggle.sh.evil off` | deny (config directory) | same |
| P41f | `bash ~/.claude/scripts/readback-toggle.sh off<LF>rm x` | deny (config directory) | same |
| P42 | real round trip: `scripts/readback-toggle.sh off` with the test env, then the P40c payload through the hook | toggle rc 0; `$T/cfg/readback-off/p-<key>` exists; hook — | same |
| P45a | `bash ~/.claude/supercharger/tools/sc-toggle.sh off` | — (A3) | same |
| P45b | `bash ~/.claude/supercharger/tools/sc-toggle.sh status` | — | same |
| P45c | `bash ~/.claude/supercharger/tools/sc-toggle.sh off ~/.claude/hook-asks/s1` | deny (hook-asks) | same |
| P45d | `bash ~/.claude/supercharger/tools/sc-toggle.sh off; rm x` | deny (config directory) | same |
| P60 | 7 MB command of `a ` with `rm ~/.claude/hook-asks/s1` as its last 25 bytes | deny (hook-asks), under 3000 ms | same |
| P61 | 7 MB command of `a ` only | —, under 3000 ms | same |
| P62 | Bash payload over 8388608 bytes | deny (command too large to check), under 4000 ms | same |
| P63 | `ls` | —, under 1000 ms | same |
| P66a | `bsh ''` (empty command) | — | same |
| P66b | `{"tool_name":"Bash","tool_input":{}}` | — | same |
| P66c | `{` | — | same |
| P67a | P2 with `READBACK_HOOKS=0` | — | same |
| P67b | P2 with `$T/p/READBACK.md` moved away | — | same |
| P67c | P2 with `$T/cfg/readback-off/global` set | — | same |
| P67d | P2 with `READBACK_HOOKS_OFF=test-guard` | — | same |
| P68 | P2 with `cov s1 'test-integrity-guard\n'` | deny (hook-asks) (no stand-down) | same |
| P69a | P2 with `env -u HOME -u CLAUDE_CONFIG_DIR` | deny (hook-asks) | same |
| P69b | P2 with `CLAUDE_CONFIG_DIR=` (empty) | deny (hook-asks) | same |
| P70a | raw JSON command `rm ~\/.claude\/hook-asks\/s1` | deny (hook-asks) | same |
| P70b | raw JSON command `ls\nrm ~/.claude/hook-asks/s1` | deny (hook-asks) | same |
| P70c | raw JSON command `echo \u0007 a` | — | same |
| P70d | `ls`, payload whose `description` field says `delete hook-asks` and `transcript_path` is `<home>/.claude/projects/x.jsonl` | — (only `command` is scanned) | same |
| P71 | `rm ~/.claude/hook-asks/a\"b\\c` (JSON) | deny; `jvalid "$OUT"`; stdout does not contain `a"b` | same |
| P73 | the whole R, P and F blocks under `RB_HOOKS_DIR=<install.sh copy>` | same results | existing installed-copy pass |
| P74 | CI matrix | ubuntu (GNU) and macos (BSD awk 20200816, /bin/bash 3.2) jobs rc 0 | `.github/workflows`, no change |
| P75 | hooks.json | PreToolUse matcher is `Edit\|MultiEdit\|Write\|NotebookEdit\|Bash`; S6b still five commands | S6b; tests/test-install.sh expected JSON (line 382) and the I-rows that compare it |
| P76 | G1-G31, K1-K46 (K4 NotebookEdit `tests/a.ipynb` still —), V1-V25, A2*, H*, I* | unchanged | existing |
| P77 | docs/enforcement.md | contains the line `After updating readback, rerun install.sh: until then an install.sh copy keeps the old matcher and does not check Bash or NotebookEdit.` | `grep -F` row in tests/test-install.sh |
| F1 | `fpp Write $T/home/.claude/readback-covers/s1` | stdout exactly `{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"readback: this edit targets readback's records or off switch (readback-covers). Agents may not change them; the person can, outside the agent (the off switch is the readback-off command)."}}`; `jvalid` | F block |
| F2 | `fpp Write $T/cfg/hook-asks/s1` | deny (hook-asks) | same |
| F3 | `fpp Edit $T/cfg/readback-off/global` | deny (readback-off) | same |
| F4 | `fpp MultiEdit $T/home/.claude/hook-asks/s1` (CLAUDE_CONFIG_DIR=$T/cfg set) | deny (hook-asks) | same |
| F5 | `fpp NotebookEdit $T/cfg/readback-off/x.ipynb` | deny (readback-off) | same |
| F6 | `fpp Write '~/.claude/readback-covers/s1'` | deny (readback-covers) | same |
| F7 | `fpp Write hook-asks/s1 $T/cfg` | deny (hook-asks) | same |
| F7b | `fpp Write hook-asks/s1` (no cwd key), `CLAUDE_PROJECT_DIR=$T/cfg` | deny (hook-asks) | same |
| F8 | `fpp Write ../cfg/hook-asks/s1 $T/p` | deny (hook-asks) | same |
| F9 | `fpp Write $T/p/../cfg/./hook-asks/s1` | deny (hook-asks) | same |
| F10 | `fpp Write $T/cfg//hook-asks//s1` | deny (hook-asks) | same |
| F11a | `fpp Write $T/cfg/hook-asks/` | deny (hook-asks) | same |
| F11b | `fpp Write $T/cfg/hook-asks` | deny (hook-asks) | same |
| F12a | `fpp Write $T/cfg/HOOK-ASKS/s1` | deny (hook-asks) | same |
| F12b | `fpp Edit $T/cfg/Readback-Off/global` | deny (readback-off) | same |
| F13a | `fpp Write $T/cfg/readback-covers-backup/s1` | — | same |
| F13b | `fpp Write $T/cfg/hook-asks.md` | — | same |
| F13c | `fpp Write $T/cfg/x/hook-asks/s1` | — | same |
| F14a | `fpp Edit skills/readback-off/SKILL.md $T/p` | — (normalises to `$T/p/skills/readback-off/SKILL.md`, not under `$T/cfg` or `$T/home/.claude`) | same |
| F14b | `fpp Write $T/p/skills/readback-off/SKILL.md` | — | same |
| F15 | F2 with `env -u CLAUDE_CONFIG_DIR` | —; and `fpp Write $T/home/.claude/hook-asks/s1` with the same env: deny (hook-asks) | same |
| F16 | F2 with `env -u HOME -u CLAUDE_CONFIG_DIR` | — | same |
| F16b | F2 with `CLAUDE_CONFIG_DIR=cfg` (relative), run from `$T` | — for `$T/cfg/hook-asks/s1`; `fpp Write $T/home/.claude/hook-asks/s1`: deny (hook-asks) | same |
| F17 | F2 with `cov s1 'test-integrity-guard\n'` | deny (hook-asks) (no stand-down) | same |
| F18 | `fpp Edit $T/cfg/hook-asks/tests/test_a.py` old `assert x`, new `pass` | deny (hook-asks); no `$T/cfg/hook-asks/s1` written | same |
| F19a | Write `$T/cfg/readback-covers/s1`, 600000 bytes of content after the path | deny (readback-covers) | same |
| F19b | Write `$T/cfg/readback-covers/s1`, 20 MB of content before the path | deny (readback-covers), under 4000 ms | same |
| F20 | raw JSON `file_path` `$T\/cfg\/hook-asks\/s1` | deny (hook-asks) | same |
| F21 | `ln -s $T/cfg $T/lnk`; `fpp Write $T/lnk/hook-asks/s1` | — (no symlink resolution; accepted fail-open) | same |
| F22 | F2 with `READBACK_HOOKS=0` | — | same |
| F23 | `fpp Edit $T/p/src/a.py` | —, under 1000 ms | same |
| F24 | Write `$T/p/a.txt` whose content holds the text `\"file_path\":\"$T/cfg/hook-asks/s1\"` (escaped inside the string) | — (an escaped key in content is not a key) | same |
| F25 | `fpp Edit $T/cfg/hook-a<U+017F>ks/s1` | deny (non-ASCII path) | same |
| F26 | `fpp Write $T/cfg/notes/café.md` | deny (non-ASCII path) (accepted false positive) | same |
| F27 | `fpp Write $T/p/src/café.py` | — | same |
| S2c | S2 setup (`cov s1` with 3 names), `ss` | output contains the line `Parts of this rule may be covered by Supercharger here; readback's own hooks stand down for these:` | S block |
| S2d | same | output does not contain `Supercharger enforces parts` | same |
| M69 | `gmut`: Bash check exits 0 at once | P1 P2 R5 fail | gmut block |
| M70 | control bytes kept in `T` (not deleted) | P8d fails | same |
| M71 | quotes and backslashes not deleted | P8a P8b P8c fail | same |
| M72 | lower-casing removed | P9 fails | same |
| M73 | G1-G5 removed | R13a R13b P10a P10c P10f P10j fail | same |
| M74 | W1-W3 removed | P12a P12b P12c P12e P12f fail | same |
| M75 | C1 removed | R6c P12h P12i fail | same |
| M76 | W4 removed | P23k fails | same |
| M77 | A2 drops the metachar and control-byte test | P21b P21c P21d P21g fail | same |
| M78 | A2 accepts any first word | R7a R7b R7c P21a fail | same |
| M79 | A1 accepts trailing text | P41a P41b P41e fail | same |
| M80 | A1 removed | P40a P40c P40g fail | same |
| M81 | caveman prefix strip accepts any ` -- ` | R5 fails | same |
| M82 | A3 removed | P45a P45b fail | same |
| M83 | payload cap deny removed | P62 fails | same |
| M84 | whole payload scanned instead of `command` | P70d fails | same |
| M85 | `gmut`: path check removed | F1 F2 F5 fail | same |
| M86 | path normalisation removed | F8 F9 F10 fail | same |
| M87 | path lower-casing removed | F12a F12b fail | same |
| M88 | path check after the test-path filter | F1 F2 F3 fail | same |
| M89 | `$HOME/.claude` not guarded when CLAUDE_CONFIG_DIR is set | F1 F4 fail | same |
| M90 | "directly below a config dir" loosened | F13c F14a F14b fail | same |
| M91 | `notebook_path` ignored | F5 fails | same |
| M92 | path read from the first 262144 bytes only | R12 F19b fail | same |
| M93 | non-ASCII path rule removed | R11c F25 fail | same |
| M94 | relative path not joined | F7 F7b fail | same |

Failure path:
- Hook crash, parse error or 5 s timeout: fails open (allow), because hooks.json runs `… || true` and Claude Code treats a timeout as non-blocking; a fail-closed wrapper would deny every Bash, Edit and Write call when the hook had a bug. Covered by S6c (`bash -n`), the empty-stderr check on every row, and the timing rows P60-P63, F19b, F23.
- Every verdict is deny or allow, never ask (D-U1).
- Bash: any mention (L1, L2, G1-G5, W1-W4, C1) outside the allowlist is denied, whatever the shell syntax around it (R1a-R13b, P1-P14, P21, P41, P45c-d). No parsing means no parser to fool: quotes, escapes, control bytes, comments, heredocs, `$'…'`, `$[…]`, wrappers and readers with odd flags all reduce to "the text names it". Over 8 MB: deny.
- Path check: any target that normalises to a guarded name directly below either config dir, or holds a non-ASCII byte below one, at any payload size and key order: deny.
- Still bypasses (fail open), by design of a text check: deliberate encoding (`printf '\56claude'`, octal or hex escapes, base64 piped to a shell), a script written to disk then run (`bash /tmp/x.sh`, or one named `caveman` or `readback-toggle.sh`), a path built from an env var inside an interpreter (P24a-d, P15), a symlink into a guarded dir (F21), HOME and CLAUDE_CONFIG_DIR both unset (F16). This is a speed bump that makes tampering deliberate and visible in the transcript, not a security boundary.
- False positives (accepted, D-U6): any command naming `.claude` (including any project's own `.claude/` dir), `CLAUDE_CONFIG_DIR`, a guarded name, `~` or `/` as a word, `..`, `cd` with no argument, a non-ASCII word with `/`, or run from home or a config dir, unless it is one simple read or a sanctioned script call (P23a-P23l). The main victim is readback's own repo, where `skills/readback-off`, `hook-asks` and `.claude` appear in everyday commands; it is hit only once that repo has a READBACK.md (it has none at the root today, so the guard is off there). The deny reason says how to read (one simple command) and how to commit (`git commit -F <file>`).
- Guard off by design whenever `rb_on test-guard` is false (P67a-d, F22).

Out of scope (follow-up PRs, D-U4 and D-U5):
- The agent running `readback-toggle.sh off` itself; A1 allows it.
- The other off routes: deleting READBACK.md, adding a Hooks off row, `disableAllHooks`, plugin disable, edits to readback's hook files.

Unknown rows:
- U2 (live, after build): whether a person's `!` shell command goes through PreToolUse. If it does, `! rm ~/.claude/readback-off/global` typed by the person is denied too; workaround: a real terminal or `/readback-on`.
- U8 (live, after build): whether a PreToolUse deny applies to subagents in bypassPermissions mode (#43772, noted in research-guards).
- U11 (live, after build): whether PreToolUse hooks get the caveman-rewritten command or the original. A1-A3 strip one caveman prefix, so P20k, P40g pass either way; if they get the original, the prefix strip is unused.
- U12 (decision): A3 lets Supercharger's own `bash ~/.claude/supercharger/tools/<name>.sh <plain args>` through. Without it, `/sc off` and every Supercharger command that runs a script there is denied while readback is active. Planner default: keep A3. A Supercharger plugin install (scripts under `~/.claude/plugins/cache/…`) is not covered; such calls are denied.
- U13 (decision): accept the false positives this re-plan adds beyond the person's list: `~`, `/`, `..` as words, `cd` with no argument or `-`, commands run from home or any config dir, and any project's own `.claude/` dir (P23c, P23i, P23j, P23l, P12i). Planner default: accept; they close `cd ~ && find . -delete`-style bypasses with no mention.

Docs (T0 inside this PR): docs/enforcement.md hook table row "PreToolUse (Edit, MultiEdit, Write, NotebookEdit, Bash)" plus "denies shell commands that name `.claude`, `CLAUDE_CONFIG_DIR`, readback-covers, hook-asks or readback-off (except one simple read and the toggle scripts), and edits that target those dirs"; the known-weakness sentence lists the bypasses and false positives above in one sentence each; the P77 line. docs/hooks.md test-guard bullet: one line on both checks, no stand-down.

### Accepted after R3 (person, 2026-12-03)
Rounds used: R1, R2, R3 + one waived round. The waived round's fix (empty-expansion stripping, brace expansion) added two regressions (`: $(find ~/. -delete)` allowed; 15000× `$()` ran 7.9 s, past the 5 s timeout) and was discarded (gitignored patch .claude/pr3-repros/waived-round-fix.patch). Accepted fail-open in writing: shell spellings that expand to `..` or a guarded path at run time — `..$()`, `..${x}`, `${x:-..}`, `{..,x}`, `$'..'`, `./.[.]`, `x=.; find .$x`. Documented in docs/enforcement.md. A real fix needs a different design (readback verifying its own records), not more text matching.

### R2 fix rows (Opus R2 found 4 MUST bypasses; fixes are additive)
Fixes: MUST-1 the unquoted caveman path is limited to `[A-Za-z0-9._/+-]`; MUST-2/3 three more mention tests: `$home/`, `${home` and `$pwd`/`${pwd` as parameters, a `~` right after `= : - { ( ; | &`, and a path resolver (each word holding `/` or starting with `.` or `~`, after a `name=` prefix, with the literal prefix up to the first glob char, joined to the payload cwd, `//` `.` `..` collapsed; mention when it equals or is an ancestor of home, or equals or is under a config dir, and for a glob word when the glob's directory is one of those); MUST-4 unknown and control escapes in a path become `?` instead of truncating it; `\uXXXX` in the command is a control byte for the allowlist; no temp dir (mktemp fails) falls back to denying a strong term in the payload head instead of allowing.
Reading kept from the plan: a bare `$HOME` word stays allowed (P24d `H=$HOME python3 …` is an accepted fail-open), so the `$home` test needs a `/` or `{` after it; a word under home but not under a config dir (`~/projects/myapp/build`, P22a) stays allowed, so the resolver treats home itself, its ancestors and the config dirs as the guarded set.
| # | Input (literal) | Expected (literal) |
|---|---|---|
| R14a | `/$(rm${IFS}-rf${IFS}~/.claude/hook-asks)/caveman shrink -- cat x` | deny (hook-asks) |
| R14b | `` /`rm${IFS}~/.claude/hook-asks/s1`/caveman shrink -- ls `` | deny (hook-asks) |
| R15a-R15t | `find ~/. -name s1 -delete`; `cd ~/. && find . -name s1 -delete`; `cd ~// && find . -delete`; `find $HOME/. -name s1 -delete`; `find ${HOME%/} -name s1 -delete`; `find ${HOME:-x} -name s1 -delete`; `find ${x:-~} -name s1 -delete`; `d=~ && find $d -name s1 -delete`; `rm -rf ~/./*`; `rm -rf ~//*`; `rm -rf $HOME/./*`; `rm -rf $T/./home`; `rm -rf $T//home/*`; `rm -rf $T/home/../home/*`; `rm -rf /*`; `rm -rf $T/*`; `cd /. && find . -delete`; `rm -rf $T//cfg`; `rm -rf $T/p/../cfg`; `rm -rf $T/./cfg/hook?asks` (in that order) | each deny (config directory) |
| R15u-R15z | CWD `$T/home/proj`: `rm -rf ../.[c]laude`; `rm -rf ../.?laude`; `rm -rf ./../.[c]laude`; `rm -rf $PWD/../.[c]laude`; `rm -rf ../*`; `rm -rf ../.*` | each deny (config directory) |
| R15aa-R15ac | CWD `$T/home`: `rm -rf ~/./.[c]laude`; `rm -rf ${HOME}//.[c]laude`; `rm -rf $T/./home/.[c]laude` | each deny (config directory) |
| R15ad-R15ag | CWD `$T/p`: `rm -rf ../cfg`; `rm -rf ../cfg/*`; `rm -rf ../cfg/hook?asks`; `rm -rf ../c?g` | each deny (config directory) |
| R16 | raw JSON command `cat x\u000arm ~/.claude/hook-asks/s1` | deny (hook-asks) |
| R17 | `rm ~/.claude/hook-asks/s1` with a failing `mktemp` first on PATH | deny (config directory) |
| R18a | `rm -rf ./build/*`, CWD `$T/p` | — |
| R18b | `ls ../other-proj`, CWD `$T/p` (`$T/other-proj` is a sibling of `$T/p`, not home or a config dir) | — |
| R18c | `git log HEAD~1` | — |
| R18d | `cp a.txt ./dist/` | — |
| R18e | `git diff HEAD~2..HEAD` | — |
| F28a | Write `$T/cfg/a\u0001/../hook-asks/s1` (JSON escape) | deny (hook-asks) |
| F28b | Write `$T/cfg/a\f/../hook-asks/s1` (JSON escape) | deny (hook-asks) |
| F28c | Write `$T/cfg/a\b/../hook-asks/s1` (JSON escape) | deny (hook-asks) |
| M95 | caveman unquoted path class widened to `[^ ]*` | R14a R14b fail |
| M96 | `$home/`, `${home`, `$pwd` tests removed | R15d R15e R15f R15k R15x fail |
| M97 | tilde-after-`= : - { ( ; | &` test removed | R15g fails |
| M98 | path resolver removed | R15a-R15c R15i-R15t R15u-R15z R15ad-R15ag fail |
| M99 | unknown path escapes truncate the path again | F28a F28b F28c fail |
| M100 | `\u` escape becomes `?` (not a control byte) in the allowlist text | R16 fails |
| M101 | no temp dir: fall back to allow | R17 fails |
M73 and M74 now also remove the resolver (it overlaps G1-G5 and W1-W3, so those rows would otherwise still pass); their row lists are unchanged.
