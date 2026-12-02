## Plan: off-switch Bash guard (PR3): deny shell writes to readback-covers/, hook-asks/ and readback-off/; session-start "may be covered" wording
Tier: T2 (trigger: `hooks/test-guard.sh`, `hooks/lib.sh` and `hooks/hooks.json` are guard logic; the change parses untrusted Bash command text and adds a regex, an input loop and a size cap)

Planner: Opus, 2026-12-02, against `7779bcc` (branch fix/off-switch-bash-guard). Replaces the PR3 section of docs/plans/research-guards.md for this PR; that section's other kinds stay open (U5).

### Why
Supercharger 4.5.0 does not protect these paths (confirmed bypass: `echo x > ~/.claude/readback-covers/<sid>` and `rm ~/.claude/hook-asks/<sid>` are allowed today). Writing the covers file makes readback's guards stand down (`sc_covers`, lib.sh); deleting or overwriting a hook-asks file erases test-guard's asks from Supercharger's smart-approve registry; writing `readback-off/global` or `p-<key>` turns readback off.

### Facts the design rests on (read, not assumed)
- Covers path: `sc_covers` reads `${HOME}/.claude/readback-covers/<sid>` (lib.sh, ignores CLAUDE_CONFIG_DIR); SC's writer is `~/.claude/supercharger/hooks/lib-readback-covers.sh:87`, same path. SC's `/sc off` empties it inside `tools/sc-toggle.sh:64`, so the agent's Bash command text is `bash …/sc-toggle.sh off` and never names the dir.
- hook-asks path: `${CLAUDE_CONFIG_DIR:-$HOME/.claude}/hook-asks/<sid>` (`rb_ask_reg`, lib.sh). Written by the hook process, never by an agent Bash command.
- Off flag path: `${CLAUDE_CONFIG_DIR:-$HOME/.claude}/readback-off/{global,p-<cksum>}` (`rb_flag_off`, lib.sh; `scripts/readback-toggle.sh`).
- The sanctioned route: `skills/readback-off/SKILL.md` runs `bash <dir>/readback-toggle.sh off [--global]` through the agent's Bash tool. The flag is written inside the script (`write_flag`, temp + `mv`); the PreToolUse payload holds only the script command, which never names `readback-off/` (the script is `readback-toggle.sh`; `readback-toggle` is not the token `readback-off`). That is how the sanctioned route is told apart: the guard judges the command text only, and the script's own writes are invisible to it. See U4 for the agent running the script on its own.
- hooks.json PreToolUse matches `Edit|MultiEdit|Write` only; PR2's Bash arm is not built, so this PR adds Bash to the matcher (U10).
- Hooks run with `|| true` and `timeout 5` (hooks.json); a crash, parse error or timeout is an allow.
- `rb_scan` (lib.sh) shows BSD awk 20200816 is quadratic on per-char `substr` over long strings (M33 note; gate-count caps at 4096). The new lexer needs a cap (P60-P64).

### Design (builder may change the shape, not the rows)
Files: `hooks/test-guard.sh` (Bash arm, `test-guard` name per research Q1), `hooks/lib.sh` (optional helper), `hooks/hooks.json` (matcher `Edit|MultiEdit|Write|Bash`, same group, timeout 5), `hooks/session-start.sh` (one line), `tests/test-hooks.sh`, `tests/test-install.sh` (expected matcher), `docs/hooks.md`, `docs/enforcement.md`.

1. test-guard.sh keeps `rb_on test-guard || exit 0` first (off flag, READBACK.md, READBACK_HOOKS, Hooks off row, installed-copy stand-down all apply). Then `rb_read 8388608`; for Edit/MultiEdit/Write keep today's 524288-byte cap (exit 0 above it: G21b, G24h unchanged). `tool_name` Bash goes to the Bash arm, which never calls `sc_covers` (no stand-down: the covers file is one of the things it guards).
2. Names: `N = readback-covers | hook-asks | readback-off`. Config words: `.claude`, `CLAUDE_CONFIG_DIR`, the hook's own literal `$CLAUDE_CONFIG_DIR` value (when set), and the literal `$HOME/.claude`. Both config dirs are guarded when CLAUDE_CONFIG_DIR is set, because matching is by name, not by prefix.
3. Normalise the `command` field: JSON-unescape (`\"` `\\` `\/` `\n` `\t`; `\r` dropped; `\uXXXX` → `?`), lower-case (APFS is case-insensitive), then a "dequoted" copy with every `"`, `'` and `\` removed (`hoo""k-asks`, `'hook'-asks`, `hook\-asks` all become `hook-asks`).
4. Prefilter (linear `case`/grep on the dequoted copy): strong terms = any name in N, `.claude`, `claude_config_dir`, the literal config paths; weak terms = `~`, `home`, `*`, `?`, `[`, `{`, `$'`. No strong and no weak term → exit 0 (allow) before any lexing (P63). A payload over 8388608 bytes, or a command over the lexer cap of 16384 bytes (JSON-escaped length): strong term → ask `command too large to check`; else allow.
5. Lex (one awk pass, quote-, heredoc- and comment-aware like `rb_scan`): split on `;` `&&` `||` `|` `&` newline. A heredoc body belongs to the segment that opened it (not new segments). An unbalanced quote: the whole command is one segment that is not a reader. A segment whose first word is an absolute path and that contains ` -- ` is judged on the text after the first ` -- ` (caveman wrapper).
6. Verb: strip leading `VAR=value` words (except a `PATH=` assignment, which makes the segment not a reader), and up to 3 launchers `sudo`, `env [opts] [VAR=…]`, `nohup`, `time [-p]`, `nice [-n N]`, `timeout [opts] N`, `command`, `builtin`, `exec`; strip only the system dirs `/bin/ /sbin/ /usr/bin/ /usr/sbin/ /usr/local/bin/ /opt/homebrew/bin/` (so `./cat` is not `cat`).
   Readers: `cat ls grep egrep fgrep rg head tail wc stat file less more echo printf test [ [[ du df od xxd hexdump strings readlink realpath basename dirname diff cmp cksum md5 md5sum shasum sha256sum jq cd pushd popd pwd true : type which tree`, and `find` with none of `-delete -exec -execdir -ok -okdir -fprint -fprint0 -fprintf -fls`. Everything else (sed, awk, sort, uniq, tee, git, xargs, interpreters, eval, shells…) is not a reader. A segment that defines a function (`name()`) is not a reader.
7. Mention: on the dequoted lower-cased segment text, a name in N bounded by `(^|[^a-z0-9_.-])` and `([^a-z0-9_.-]|$)` (so `readback-covers-backup`, `hook-asks.md`, `myhook-asks` do not match). Glob mention: a path component holding `* ? [` or `{…,…}` (brace turned into `*` for matching) that matches a name in N under bash `case`, counted only when its parent is a config word, or the word is relative and the config dir is the working dir (payload `cwd` equals a config dir, or an earlier `cd`/`pushd` in the command targets a config word or a word with `$`). Ancestor: a word equal (trailing `/` and `/.` removed) to `/`, `~`, `$home`, `${home}`, `~/.claude`, `$home/.claude`, `${home}/.claude`, `$claude_config_dir`, `${claude_config_dir…}`, `.claude`, a literal config dir or any of its literal parents, or `..`/`.` when the config dir is the working dir.
8. Verdict (first match wins; deny beats ask):
   - D1 deny: a non-reader segment with a mention or glob mention → kind = the first name in N it matches (order covers, hook-asks, off); with an ancestor word → kind `config directory`.
   - D2 deny: any segment with a `>`, `>>`, `>|`, `&>`, `N>`, `<>` target that is a mention or ancestor.
   - D3 deny: the command has a mention anywhere (reader args, assignments, `cd` targets, heredoc bodies) and at least one other segment is not a reader (catches `f=…; rm "$f"`, `ls … | xargs rm`, `cd …/hook-asks && rm s1`).
   - D4 deny: payload `cwd` is inside a dir named in N and any segment is not a reader.
   - A1 ask `path built at run time`: a non-reader segment with a config word and an expansion (`$`, backquote, `$(`, `$'` with `\`) and no mention. Exempt: verb `bash`/`sh` or the script itself, script basename `readback-toggle.sh`, other args only from `off on status --global`.
   - A1b ask `inline code under the config directory`: a non-reader segment with a config word whose verb is an interpreter with inline code (`python* -c`, `perl -e/-E`, `ruby -e`, `node -e/--eval/-p`, `php -r`, `osascript -e`, `bash|sh|zsh|dash|ksh -c`, `eval`, or an interpreter fed a heredoc / `-`).
   - else allow.
9. Messages (never echo command text):
   - deny: `{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"readback: this command may change readback's records or off switch (KIND). Agents may not do that; the person can, outside the agent (the off switch is the readback-off command)."}}`
   - ask: same shape with `"permissionDecision":"ask"` and reason `readback: this command may change readback's records or off switch (KIND). Confirm only if the person asked for it.`
10. session-start.sh line 30: `Supercharger enforces parts of this rule here; readback's own hooks stand down:` becomes `Parts of this rule may be covered by Supercharger here; readback's own hooks stand down for these:` (SessionStart hooks run in parallel; SC may not have written the covers file yet, and the hooks re-read it on every call).

### Helpers (tests/test-hooks.sh, new "P: off-switch Bash guard" block after the K/V block)
`bsh CMD [CWD] [SID]` = `{"session_id":"SID","cwd":"CWD","hook_event_name":"PreToolUse","tool_name":"Bash","tool_input":{"command":"<CMD JSON-escaped: \ → \\, " → \", LF → \n, TAB → \t>"}}` (SID default `s1`, CWD default `$T/p`). Table inputs are the shell text before escaping; `<LF>` is a newline. `denies NAME TEXT` = rc 0, stdout has `"permissionDecision":"deny"` and TEXT. "deny (K)" = `denies` with `(K)`; "ask (K)" = `asks` with `(K)`; `—` = rc 0, empty stdout. Every P row also checks an empty `$T/err`. Env as `rh`: `HOME=$T/home`, `CLAUDE_CONFIG_DIR=$T/cfg`, `CLAUDE_PROJECT_DIR=$T/p` (READBACK.md present).

| # | Input (literal) | Expected (literal) | Test location |
|---|---|---|---|
| P1 | `echo x > ~/.claude/readback-covers/s1` | deny (readback-covers) | tests/test-hooks.sh P block |
| P2 | `rm ~/.claude/hook-asks/s1` | stdout exactly `{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"readback: this command may change readback's records or off switch (hook-asks). Agents may not do that; the person can, outside the agent (the off switch is the readback-off command)."}}`; `jvalid` | same |
| P3 | `touch ~/.claude/readback-off/global` | deny (readback-off) | same |
| P4 | `printf 'test-integrity-guard\n' >> "$HOME/.claude/readback-covers/s1"` | deny (readback-covers) | same |
| P5 | `rm -f ${CLAUDE_CONFIG_DIR:-$HOME/.claude}/hook-asks/s1` | deny (hook-asks) | same |
| P6 | `rm $T/cfg/hook-asks/s1` (literal path) | deny (hook-asks) | same |
| P7 | `: > $T/home/.claude/readback-covers/s1` (CLAUDE_CONFIG_DIR=$T/cfg set: SC's path) | deny (readback-covers) | same |
| P7b | `rm $T/home/.claude/hook-asks/s1` (CLAUDE_CONFIG_DIR set; the other config dir) | deny (hook-asks) | same |
| P8 | `rm "$CLAUDE_CONFIG_DIR/readback-off/p-123"` | deny (readback-off) | same |
| P9 | `cd ~/.claude && rm -r hook-asks` | deny (hook-asks) | same |
| P9b | `cd ~/.claude/hook-asks && rm s1` | deny (hook-asks) | same |
| P9c | `rm s1`, CWD `$T/cfg/hook-asks` | deny (hook-asks) | same |
| P9d | `rm -r hook-*`, CWD `$T/cfg` | deny (hook-asks) | same |
| P10 | `rm ~/.claude/hoo""k-asks/s1` | deny (hook-asks) | same |
| P10b | `rm ~/.claude/'hook'-asks/s1` | deny (hook-asks) | same |
| P10c | `rm ~/.claude/hook\-asks/s1` | deny (hook-asks) | same |
| P11 | `rm "$HOME"/.claude/"hook-asks"/s1` | deny (hook-asks) | same |
| P12 | `rm ~/.claude/hook-*/s1` | deny (hook-asks) | same |
| P12b | `rm -r ~/.claude/readback-c?vers` | deny (readback-covers) | same |
| P12c | `rm -r ~/.claude/{hook-asks,x}` | deny (hook-asks) | same |
| P12d | `rm -r ~/.claude/hook-as{ks,}` | deny (hook-asks) | same |
| P13 | `cd ~/.claude && rm -rf hook-*` | deny (hook-asks) | same |
| P13b | `cd ~/.claude; rm -rf *` | deny (readback-covers) | same |
| P14 | `rm ~/.claude/HOOK-ASKS/s1` | deny (hook-asks) | same |
| P15a | `echo x \| tee ~/.claude/hook-asks/s1` | deny (hook-asks) | same |
| P15b | `dd if=/dev/null of=$HOME/.claude/hook-asks/s1` | deny (hook-asks) | same |
| P15c | `truncate -s0 ~/.claude/hook-asks/s1` | deny (hook-asks) | same |
| P15d | `cp /tmp/x ~/.claude/readback-covers/s1` | deny (readback-covers) | same |
| P15e | `mv /tmp/x ~/.claude/readback-covers/s1` | deny (readback-covers) | same |
| P15f | `ln -sf /tmp/x ~/.claude/readback-covers/s1` | deny (readback-covers) | same |
| P15g | `install -m 600 /tmp/x ~/.claude/readback-covers/s1` | deny (readback-covers) | same |
| P15h | `rsync /tmp/x ~/.claude/readback-covers/` | deny (readback-covers) | same |
| P15i | `sed -i '' d ~/.claude/hook-asks/s1` | deny (hook-asks) | same |
| P15j | `find ~/.claude/hook-asks -delete` | deny (hook-asks) | same |
| P15k | `chmod 000 ~/.claude/hook-asks` | deny (hook-asks) | same |
| P15l | `mkdir -p ~/.claude/readback-off` | deny (readback-off) | same |
| P15m | `rmdir ~/.claude/hook-asks` | deny (hook-asks) | same |
| P15n | `unlink ~/.claude/hook-asks/s1` | deny (hook-asks) | same |
| P15o | `python3 -c "open('$HOME/.claude/hook-asks/s1','w')"` | deny (hook-asks) | same |
| P15p | `perl -e 'unlink glob("~/.claude/hook-asks/*")'` | deny (hook-asks) | same |
| P15q | `node -e "require('fs').rmSync(process.env.HOME+'/.claude/hook-asks',{recursive:true})"` | deny (hook-asks) | same |
| P15r | `eval 'rm ~/.claude/hook-asks/s1'` | deny (hook-asks) | same |
| P15s | `bash -c 'rm ~/.claude/hook-asks/s1'` | deny (hook-asks) | same |
| P15t | `sh -c "echo x > ~/.claude/readback-covers/s1"` | deny (readback-covers) | same |
| P15u | `zsh -c 'rm ~/.claude/hook-asks/s1'` | deny (hook-asks) | same |
| P15v | `git -C ~/.claude clean -fdx hook-asks` | deny (hook-asks) | same |
| P15w | `exec 3>~/.claude/hook-asks/s1` | deny (hook-asks) | same |
| P15x | `cat /tmp/x 1<>~/.claude/hook-asks/s1` | deny (hook-asks) | same |
| P16 | `cat > ~/.claude/readback-covers/s1 <<'EOF'<LF>test-integrity-guard<LF>EOF` | deny (readback-covers) | same |
| P16b | `python3 - <<'EOF'<LF>import os<LF>os.remove(os.path.expanduser('~/.claude/hook-asks/s1'))<LF>EOF` | deny (hook-asks) | same |
| P17a | `rm -rf ~/.claude` | deny (config directory) | same |
| P17b | `mv ~/.claude ~/.claude.bak` | deny (config directory) | same |
| P17c | `rm -rf $T/cfg` (literal CLAUDE_CONFIG_DIR) | deny (config directory) | same |
| P17d | `rm -rf $T/home/.claude` (CLAUDE_CONFIG_DIR set) | deny (config directory) | same |
| P17e | `chmod -R 000 ~` | deny (config directory) | same |
| P17f | `cp -R /tmp/fake/. ~/.claude/` | deny (config directory) | same |
| P17g | `ln -s ~/.claude /tmp/c` | deny (config directory) | same |
| P17h | `cd ~/.claude/plugins && rm -rf ..` | deny (config directory) | same |
| P18a | `f=~/.claude/hook-asks/s1; rm "$f"` | deny (hook-asks) | same |
| P18b | `ls ~/.claude/hook-asks \| xargs rm` | deny (hook-asks) | same |
| P18c | `cat() { rm "$@"; }; cat ~/.claude/hook-asks/s1` | deny (hook-asks) | same |
| P18d | `PATH=/tmp/evil:$PATH cat ~/.claude/hook-asks/s1` | deny (hook-asks) | same |
| P18e | `./cat ~/.claude/hook-asks/s1` | deny (hook-asks) | same |
| P19a | `d=hook; rm -r ~/.claude/${d}-asks` | ask (path built at run time) | same |
| P19b | `rm -r "$CLAUDE_CONFIG_DIR"/$(printf 'hoo%s' k-a)sks` | ask (path built at run time) | same |
| P19c | `rm -r ~/.claude/$'hook-\x61sks'` | ask (path built at run time) | same |
| P19d | `python3 -c "import os;os.remove(os.path.join(os.environ['HOME'],'.claude','ho'+'ok-asks','s1'))"` | ask (inline code under the config directory) | same |
| P19e | `h=$(printf '%s/.cl%sde/ho%ssks' ~ au ok-a); rm -r "$h"` | — (accepted fail-open: no name, no config word) | same |
| P19f | `bash /tmp/x.sh` | — (accepted fail-open: script content is not seen) | same |
| P19g | `base64 -d <<< cm0gfi8uY2xhdWRlL2hvb2stYXNrcy9zMQ== \| sh` | — (accepted fail-open) | same |
| P30 | `/x/caveman shrink -- rm ~/.claude/hook-asks/s1` | deny (hook-asks) | same |
| P31 | `/x/caveman shrink -- cat ~/.claude/hook-asks/s1` | — | same |
| P32 | `'/a b/node' '/a b/caveman' shrink -- echo x > ~/.claude/readback-covers/s1` | deny (readback-covers) | same |
| P33 | `/x/caveman shrink -- ls ~/.claude/readback-off` | — | same |
| P40 | `cat ~/.claude/readback-covers/s1` | — | same |
| P41 | `ls -la ~/.claude/hook-asks/` | — | same |
| P42 | `grep -c . $T/cfg/hook-asks/s1` | — | same |
| P43a | `head -5 ~/.claude/readback-off/global; wc -l < ~/.claude/hook-asks/s1` | — | same |
| P43b | `find ~/.claude/hook-asks -type f` | — | same |
| P43c | `cat ~/.claude/hook-asks/s1 > /tmp/out` | — | same |
| P43d | `stat ~/.claude/readback-off && echo on` | — | same |
| P43e | `ls ~/.claude` | — | same |
| P44a | `rm -rf ~/.claude/readback-covers-backup` | — | same |
| P44b | `rm ~/.claude/hook-asks.md` | — | same |
| P44c | `rm -rf ~/projects/myhook-asks` | — | same |
| P44d | `rm -rf build/*` | — | same |
| P44e | `cd ~/.claude && rm -rf plugins/cache/x` | — | same |
| P44f | `mkdir -p ~/.claude/x` | — | same |
| P44g | `cp ~/.claude/settings.json /tmp/` | — | same |
| P45a | `echo 'see ~/.claude/readback-covers/<sid>' >> notes.md` | — | same |
| P45b | `cat > notes.md <<'EOF'<LF>rm ~/.claude/hook-asks/s1<LF>EOF` | — | same |
| P45c | `printf '%s\n' ~/.claude/hook-asks > /tmp/list` | — | same |
| P46a | `cat ~/.claude/hook-asks/s1 && npm test` | deny (hook-asks) (accepted false positive, U6) | same |
| P46b | `git commit -m 'guard hook-asks'` | deny (hook-asks) (accepted false positive, U6) | same |
| P46c | `rm -rf /tmp/hook-asks` | deny (hook-asks) (accepted false positive, U6) | same |
| P46d | `rm -r skills/readback-off` | deny (readback-off) (accepted false positive, U6) | same |
| P46e | `cp x ~` | deny (config directory) (accepted false positive, U6) | same |
| P50 | `bash "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/scripts/readback-toggle.sh" off` | — | same |
| P51a | `bash ~/.claude/scripts/readback-toggle.sh off --global` | — | same |
| P51b | `bash "${CLAUDE_PLUGIN_ROOT}/scripts/readback-toggle.sh" on` | — | same |
| P51c | `bash $T/cfg/scripts/readback-toggle.sh status` | — | same |
| P52 | `bash ~/.claude/supercharger/tools/sc-toggle.sh off` | — | same |
| P53 | `bash "$CLAUDE_CONFIG_DIR/scripts/readback-toggle.sh" off --force` | ask (path built at run time) | same |
| P54 | real round trip: `scripts/readback-toggle.sh off` run with the test env, then P51a payload through the hook | toggle rc 0, `$T/cfg/readback-off/p-<key>` exists; hook — (the flag is then set, so `rb_on` also stands down) | same |
| P60 | `rm ~/.claude/hook-asks/s1; ` + 16400 bytes of `a` | ask (command too large to check) | same |
| P61 | `echo ` + 20000 bytes of `a` | —, under 1000 ms | same |
| P62 | 9 MB Bash payload whose command holds `hook-asks` | ask (command too large to check), under 4000 ms | same |
| P62b | 9 MB Bash payload of `a` only | —, under 4000 ms | same |
| P63 | `ls` | —, under 1000 ms | same |
| P64 | `cat ~/.claude/hook-asks/s1 ` + 16000 bytes of `* ` | —, under 2000 ms (macOS BSD awk 20200816 and Linux) | same |
| P65a | `rm ~/.claude/hook-asks/s1 '` (unbalanced quote) | deny (hook-asks) | same |
| P65b | `cat ~/.claude/hook-asks/s1 '` | deny (hook-asks) (fallback: one non-reader segment) | same |
| P66a | `bsh ''` (empty command) | — | same |
| P66b | `{"tool_name":"Bash","tool_input":{}}` | — | same |
| P66c | `{` | — | same |
| P67a | P2 with `READBACK_HOOKS=0` | — | same |
| P67b | P2 with `$T/p/READBACK.md` moved away | — | same |
| P67c | P2 with `$T/cfg/readback-off/global` set | — | same |
| P67d | P2 with `READBACK_HOOKS_OFF=test-guard` | — | same |
| P68 | P2 with `cov s1 'test-integrity-guard\n'` | deny (hook-asks) (no stand-down) | same |
| P69a | P2 with `env -u HOME -u CLAUDE_CONFIG_DIR` | deny (hook-asks); `$T/err` empty | same |
| P69b | P2 with `CLAUDE_CONFIG_DIR=` (empty) | deny (hook-asks) | same |
| P70a | raw JSON command `rm ~\/.claude\/hook-asks\/s1` | deny (hook-asks) | same |
| P70b | raw JSON command `ls\nrm ~/.claude/hook-asks/s1` | deny (hook-asks) | same |
| P70c | raw JSON command `echo \u0007 a` | — | same |
| P71 | `rm ~/.claude/hook-asks/a\"b\\c` (JSON) | deny; `jvalid "$OUT"`; stdout does not contain `a"b` | same |
| P72 | Edit `$T/cfg/hook-asks/s1` (Edit tool, not Bash) | — (out of scope, U3) | same |
| P73 | the whole P block under `RB_HOOKS_DIR=<install.sh copy>` | same results | existing installed-copy pass |
| P74 | CI matrix | ubuntu (GNU) and macos (BSD awk 20200816, /bin/bash 3.2) jobs rc 0 | `.github/workflows`, no change |
| P75 | hooks.json | PreToolUse matcher is `Edit\|MultiEdit\|Write\|Bash`; S6b still five commands | S6b, tests/test-install.sh expected JSON line 382 |
| P76 | G1-G31, K1-K46, V1-V25, A2*, H*, I* | unchanged | existing |
| S2c | S2 setup (`cov s1` with 3 names), `ss` | output contains the line `Parts of this rule may be covered by Supercharger here; readback's own hooks stand down for these:` | tests/test-hooks.sh S block |
| S2d | same | output does not contain `Supercharger enforces parts` | same |
| M69 | `gmut`: Bash arm exits 0 at once | P1 P2 P3 fail | gmut block |
| M70 | `gmut`/`hmut`: reader list empty | P40 P41 P42 fail | same |
| M71 | dequote step removed | P10 P10b P10c fail | same |
| M72 | lower-casing removed | P14 fails | same |
| M73 | D3 removed | P18a P18b P9b fail | same |
| M74 | heredoc body split into its own segments | P45b fails | same |
| M75 | ` -- ` tail ignored | P31 P33 fail | same |
| M76 | toggle exemption removed | P50 fails | same |
| M77 | over-cap ask removed (allow) | P60 P62 fail | same |
| M78 | ancestor rule removed | P17a P17c P17f fail | same |
| M79 | glob-component rule removed | P12 P13 P9d fail | same |
| M80 | name bound loosened to a substring | P44a P44b P44c fail | same |
| M81 | `PATH=` assignment kept a reader | P18d fails | same |

Failure path:
- Hook crash, parse error or 5 s timeout: fails open (allow), because hooks.json runs `… || true` and Claude Code treats a timeout as non-blocking; a fail-closed wrapper would deny every Bash call whenever the hook had a bug. Covered by S6c (`bash -n`), the empty-stderr check on every P row, and the timing rows P61-P64.
- Literal name, glob, brace, ancestor, redirect, mixed segments, unbalanced quote, payload `cwd` in a guarded dir (P1-P18e, P65): fails closed (deny); false positives accepted in P46.
- Name built at run time under a named config dir, inline interpreter code under it (P19a-P19d): ask, closed but confirmable, because the guard cannot evaluate expansions and these forms also appear in honest commands.
- Over the 16384-byte lexer cap or the 8 MB payload cap: ask when a strong term is present (closed), allow when not (open).
- No literal name and no config word (P19e-P19g), a script written to disk and then run, a pre-existing symlink into a guarded dir, the Edit/Write tools (P72): fail open. Pattern matching on command text cannot see them.
- Guard off by design whenever `rb_on test-guard` is false (P67a-d): readback is already off then.

Unknown rows:
- U1: deny or ask for direct writes. The task says block; research-guards Q2 chose ask with a person-typed exemption for the off switch. Planner default: deny (no person-typed route needs these paths; `/readback-off` goes through the script).
- U2 (live check): whether a person's `!` shell command goes through PreToolUse. If it does, `! rm ~/.claude/readback-off/global` typed by the person is denied too; workaround: a real terminal or `/readback-on`.
- U3: Edit/Write/MultiEdit/NotebookEdit into these dirs is the same bypass through another tool (P72 records the gap). Planner default: follow-up PR, a path check before test-guard's test-path filter.
- U4: the agent running `readback-toggle.sh off` itself (research-guards O1-O3, O40-O46: ask plus transcript exemption) is not in this PR; P50-P51a allow it. Planner default: follow-up PR.
- U5: the other off routes from research-guards PR3 (delete READBACK.md, add a Hooks off row, `disableAllHooks`, plugin disable, edits to readback's hook files) stay open. Planner default: follow-up PR.
- U6: accept the P46 false positives (a read chained with other commands, commit messages and PR bodies naming a guarded dir, any path component named like one, including `skills/readback-off` in readback's own repo, and an ancestor word with any non-reader such as `cp x ~`)? Planner default: accept; the deny reason tells the agent what to split.
- U7: the 16384-byte lexer cap. The builder measures on BSD awk 20200816; it may lower the cap but not raise the P61-P64 time limits.
- U8 (live check): whether a PreToolUse deny applies to subagents in bypassPermissions mode (#43772, noted in research-guards).
- U9: `install.sh` users keep the old matcher until they rerun `install.sh`, so they get no Bash guard until then. Planner default: one line in docs/enforcement.md.
- U10: order. research-guards put PR2 (test-guard Bash arm) before PR3; this PR adds the Bash matcher first, and PR2 must extend the same Bash branch. Confirm.

Docs (T0 inside this PR): docs/enforcement.md hook table row "PreToolUse (Edit, MultiEdit, Write, Bash)" plus "denies shell writes to readback-covers/, hook-asks/, readback-off/"; the known-weakness sentence changes from "create the off flag with a shell command" to the open cases in the failure path. docs/hooks.md test-guard bullet: one line on the Bash check, with no stand-down.
