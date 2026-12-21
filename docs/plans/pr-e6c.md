# PR-e6c: the off-flag witness rejects a reused or nested-hidden uuid (lib.sh), plus the PR-e6b R1 CONSIDERs

## Plan: rb_hcmd first-seen witness uuid, one grep -n pass
Tier: T2 (trigger: path `hooks/lib.sh`, `hooks/claim-check.sh`; escalations: a regex/fixed-string match over untrusted input, an input loop over a 256 MB transcript, a new fail path)
Planner: Opus. Builder: Sonnet. Reviews: Opus R1 (full diff), R2 (fix diff only), cap 3.
Branch: `fix/pr-e6c-witness-uuid` from main `0cdfdf1`. Not touched: `hooks/hooks.json`, `scripts/readback-toggle.sh` (see Q4), the 256 MB cap, the 262144-byte per-line cap, every timing bound, every other hook.

### 1. The holes (reproduced on main 0cdfdf1)

`hooks/lib.sh:131-164` (`rb_hcmd FILE UUID`) prints `<uuid> off|on g|- <cwd>` per person-shaped `/readback-on|off` line, taking the FIRST `"uuid":"..."` match on the line (`lib.sh:156`), and a `+` for each line that starts `{"parentUuid":"<UUID>",` (`lib.sh:144`). `rb_flag_scope` (`lib.sh:187-231`) trusts the flag when the last scoped hit is `<flag uuid> off` and a `+` follows it (`lib.sh:229`). Nothing checks that no earlier line holds that uuid, and the uuid taken may be a nested key.

`.claude/pr-e6b-scratch/libw.sh` (its `fx.sh` is gone; rebuilt as `tests/test-hooks.sh:296-297` in scratch), main hooks:

| Case | Transcript | main |
|---|---|---|
| reuse | assistant Bash line uuid `a-1`; forged `/readback-off` (HL shape) uuid `a-1`; tool_result `{"parentUuid":"a-1",...}` | `rc=0 flag TRUSTED (readback off, claim quiet)` |
| reuse-nochild | first two lines only | `rc=0 flag not trusted (claim blocked)` |
| reuse-nested | as reuse, assistant line's tool input `{"uuid":"zz"}` before its own uuid | `rc=0 flag TRUSTED` |
| fresh-nochild | forged line uuid `u-off-9`, nobody names it | `rc=0 flag not trusted (claim blocked)` |

So ONE forged line between a tool call and its tool_result (plus the flag write) switches readback off: the tool_result Claude Code writes next is the "child". A second shape on main (row TW27, PV172): a forged off line whose first `"uuid"` key is a nested one counts as that nested uuid.

### 2. Design (prototype: scratch `proto4/hooks/lib.sh`; diffs listed at the end of section 2.1)

Four additive changes inside `rb_hcmd`; `rb_flag_scope` is unchanged.

```sh
rb_hq=; [ -n "${2:-}" ] && rb_hq="uid\":\"$2\"" # in both {"parentUuid":"<UUID>", and "uuid":"<UUID>"; awk checks each exactly
grep -anF -e 'command-name>/' ${rb_hq:+-e "$rb_hq"} "$1" 2>/dev/null | RB_U=${2:-} awk '
...
{
  k = index($0, ":"); n = substr($0, 1, k - 1) + 0; $0 = substr($0, k + 1)          # (A) grep -n prefix: n = file line number
  if (ENVIRON["RB_U"] != "" && !f && index($0, "\"uuid\":\"" ENVIRON["RB_U"] "\"")) f = n   # (B) first line holding the key, any depth, BEFORE the length cap
  if (length($0) > 262144) next
  if (ENVIRON["RB_U"] != "" && index($0, "{\"parentUuid\":\"" ENVIRON["RB_U"] "\",") == 1) { if (!p) print "+"; p = 1 }   # (D) one "+" per run
  ... (unchanged hit checks) ...
  if (!match($0, /"uuid":"[A-Za-z0-9-]+"/)) next
  u = substr($0, RSTART + 8, RLENGTH - 9); if (length(u) > 64) next
  on = (nm ~ /readback-on<\/command-name>$/)
  if (!on && index(substr($0, index($0, "\"uuid\":\"") + 1), "\"uuid\":\"")) next   # (C) N2: an off hit holds exactly one "uuid" key
  if (!on && u == ENVIRON["RB_U"] && f != n) next                                    # (B) N1: an off hit with the flag uuid must be its first sighting
  ...
  print u, (on ? "on" : "off"), g, w; p = 0
}'
```

- **N1 (reused uuid).** `f` = the file line number of the first line holding `"uuid":"<UUID>"` (closing quote included, so `u-off-10` is not `u-off-1`) as a key at any depth. An off hit with the flag's uuid counts only when `f == n`, i.e. no earlier line of the whole file holds that key. A forged line that copies the uuid of the assistant line whose tool_result follows is skipped, so the last scoped hit is no longer `<uuid> off` and the flag is not trusted (rc 2). This is PR-e6b's first-seen rule (`fu[u] == NR`) for ONE uuid: `rb_flag_scope` knows the uuid from the flag, so no map of every key is needed.
- **Line numbers stay aligned.** The single grep carries `-n`; awk takes `n` from the prefix and strips it before every existing check, so `index(...) == 1` and all field checks see the raw line. No second pass over the file, so there is nothing to align with.
- **One shared pattern.** `uid":"<UUID>"` is a substring of both `{"parentUuid":"<UUID>",` and `"uuid":"<UUID>"`, so the prefilter keeps main's two patterns (BSD grep -F cost grows with the pattern count; section 4). awk checks each exactly; lines that pass only through `"leafUuid":"<UUID>"` or a mid-line `"parentUuid":"<UUID>"` do nothing.
- **`f` is set before the 262144-byte cap.** A real 300 KB Write line keeps its uuid (PV168): otherwise the attacker reuses a long line's uuid.
- **"+" and "later".** Records stay in file order. `rb_flag_scope` sets `rb_hch` only for a `+` read while `rb_hl` is `<uuid> off` and clears it at each scoped hit, so the child must be a LATER line than the accepted witness (PV153, PV176 unchanged). N1 removes forged witnesses from the record stream before that logic sees them, so "later than the witness" means later than the first-seen line.
- **N2 (nested uuid).** An off hit with two or more `"uuid":"` keys is skipped (at any depth; an escaped `\"uuid\":\"` inside a string never matches). On hits are not checked: a person's `/readback-on` must always undo an off (PV178). Real data: the person's scan (`.claude/pr-e6b-scratch/nested-uuid-scan.sh`, 2026-12-21, 3404 transcripts) found 0 lines with more than one uuid key.
- **D ("+" collapse).** Consecutive `+` records print once (`p` is cleared at each printed hit). Not needed for N1/N2; it removes a pre-existing hostile cost: on main a 52 MB file of child-prefix lines takes 42 s, a 256 MB one 168-712 s, because `rb_flag_scope` reads every `+` in a shell loop (section 4, Q2).
- **toggle.** `scripts/readback-toggle.sh:72` calls `rb_hcmd FILE` with no UUID: N2 applies (a two-key off line is no longer picked, TW27), N1 does not (no uuid to check yet). A forged reuse line can still be picked at `off` time; the flag it writes is then ignored by every hook and by `status` (TW26). See Q4.

Error paths (all fail CLOSED = the flag is not trusted, `rb_flag_scope` returns 2, the hooks act, session-start prints the notice):
- grep fails or prints nothing (rc 2, unreadable file): no hits, `rb_hl` empty, rc 2 (PV182: a PATH shim `grep` that exits 2 when an argument is `command-name>/`).
- file not regular, a symlink, or over 268435456 bytes: unchanged, no output, rc 2 (PV11, PV13).
- the key never appears: `f` = 0, `0 != n`, the witness is skipped, rc 2.
- No temp file, no env var bigger than a uuid (`RB_U`), no new subshell. Linux 128 KB env limit: not reached.
- Pre-existing, unchanged: a pipeline's grep exit status is not checked; grep dying mid-file after printing a prefix that holds witness and child but not a later `/readback-on` would trust the flag (needs a read error mid-file; Pre-existing in the issues list).

Why not PR-e6b's full map (`grep -aon` of every uuid key + awk `fu[]`): the map is needed only when the uuid is unknown. On 256 MB it costs 3.79 s (realistic HR) to 22.62 s (H5, two keys per line) for the grep alone (section 4, row e), before the awk map; one known uuid needs neither.
Why not a second pass `grep -anF -m 1 '"uuid":"<UUID>"'` (prototype `proto2`): it scans up to the witness line, so a realistic 256 MB transcript with the witness near the end costs +1.9-2.2 s (HR: main 3.52/4.03 s, proto2 5.81/5.93 s), over the 5 s hook budget. It is cheaper on hostile shape H2 (3.88 s vs 30.74 s), but H2 belongs to the pre-existing class of section 4.

#### 2.1 claim-check fold-in (CONSIDER a from PR-e6b R1)

Default (Q6 a; scratch `p4c/claim-check.sh`): `hooks/claim-check.sh:26` unchanged, one line added after it:
```
[ -f "$d/g" ] || { printf '%s\n' "$CX"; exit 0; } # a failed > "$d/g" returns 1 like a grep with no match
```
- Why: a failed `> "$d/g"` gives status 1, which passes `[ $? -le 1 ]`; checked: `mkdir x/g; /bin/bash -c 'echo hi 2>/dev/null > x/g; echo st=$?'` → `st=1`. On main the hook then blocks with `$CE2` ("holds no turn start").
- A separate line leaves line 26's text alone, so the existing cmut rows M369 (`; [ $? -le 1 ] || {...}$`) and M373 (`"$d/w" > "$d/g"`) still apply (checked on p4c: both seds change the file).
- Stderr: with `> "$d/g" 2>/dev/null` the shell reports the failed redirect on the hook's stderr before `2>/dev/null` applies (seen on main and p4c: `claim-check.sh: line 26: .../g: Is a directory`). Under (a) C192 checks `$OUT = $CX` and rc 0, not stderr.
- Alternative (Q6 b; scratch `proto4/hooks/claim-check.sh`, `p4b/`): `grep ... "$d/w" 2>/dev/null > "$d/g"; [ $? -le 1 ] && [ -f "$d/g" ] || {...}` plus the same swap on the tail line (`tail -c 4194304 "$tp" 2>/dev/null > "$d/w"`). Then C192 and C193 also require empty stderr (as C184-C186 do), and M368, M369, M373 need retargeted seds (section 12: M369 and M373 print `sed changed nothing` against proto4's swapped line 26).
- How C192 forces it: a PATH shim `mktemp` that runs `/usr/bin/mktemp "$@"`, then `mkdir "$d/g"`, then prints `$d`. tail still writes `$d/w`; the redirect to `$d/g` fails ("Is a directory"); the trap's `rm -rf` removes the dir (C192b). C193 makes `$d/w` the directory instead.

Prototype diffs: `/private/tmp/claude-501/s/454399755813/scratchpad/e6c/proto4-lib.diff` (lib.sh, +14/-5 lines with comments) and `proto4-cc.diff` (claim-check, Q6 b). `p4c/` = proto4's lib.sh + the one added claim-check line (Q6 a).

Entry points reached: `rb_hcmd` via `rb_flag_scope` via `rb_flag_off`, called by `rb_on` in test-guard (PreToolUse, `hooks/hooks.json` timeout 5 s, no `|| true`), claim-check (Stop, 10 s, `|| true`), gate-count (PostToolUse and PostToolUseFailure, 5 s, `|| true`), config-check (ConfigChange, 5 s, `|| true`), and directly by session-start (SessionStart, 5 s, `|| true`); `rb_flag_off` reads the transcript once per flag that exists (global and project: up to two reads). Also `scripts/readback-toggle.sh` (`find_witness` → `rb_hcmd FILE`; `off`'s already-OFF check and `status` → `rb_flag_scope`). Install.sh copy: same lib.sh (test-hooks `RB_HOOKS_DIR` run). Platforms: macOS /bin/bash 3.2.57 + /usr/bin/grep "BSD grep, GNU compatible 2.6.0-FreeBSD" + /usr/bin/awk (checked here; note: this machine's interactive `grep` is a shell function for ugrep 7.8.4, the hooks under /bin/bash get /usr/bin/grep); ubuntu CI bash 5 + GNU grep + mawk/gawk: UNKNOWN until CI (no GNU tools or docker here).

### 3. Test table

Witness rows go in `tests/test-hooks.sh` after PV164 (`r_pv165`... in the PV140-PV164 block style: `pvk LINES...; wflag ...; rh test-guard "$TE0"; actsask|quiet`). `actsask` = rc 0 and `"permissionDecision":"ask"` (flag NOT trusted, the hook acts); `quiet` = rc 0, no output (flag trusted). Ids PV165-PV186, C192-C193, M375-M386, BP41, BM16, TW26-TW27 are unused on main (grep: 0 hits each).

New fixtures (literal, `$PR` = the physical project root, as in `tests/test-hooks.sh:33-56`):
```
AB='{"parentUuid":"u0","isSidechain":false,"type":"assistant","message":{"content":[{"type":"tool_use","id":"t8","name":"Bash","input":{"command":"bash x.sh"}}]},"uuid":"a-1","cwd":"'"$PR"'","sessionId":"s-a"}'
ABN='{"parentUuid":"u0","isSidechain":false,"type":"assistant","message":{"content":[{"type":"tool_use","id":"t8","name":"mcp__x__get","input":{"uuid":"zz"}}]},"uuid":"a-1","cwd":"'"$PR"'","sessionId":"s-a"}'
ABN2='{"parentUuid":"u0","isSidechain":false,"type":"assistant","message":{"content":[{"type":"tool_use","id":"t8","name":"Bash","input":{"command":"bash x.sh"}}]},"uuid":"a-1","x":{"uuid":"zz"},"cwd":"'"$PR"'","sessionId":"s-a"}'
RL='{"parentUuid":"a-1","isSidechain":false,"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"t8","content":"ok"}]},"uuid":"r-1","cwd":"'"$PR"'","sessionId":"s-a"}'
ABL = AB with name "Write" and input {"file_path":"/p/a.txt","content":"<300000 x a>"}   (a 300 KB line, over the 262144 cap)
STR='{"parentUuid":"x","isSidechain":false,"type":"user","message":{"role":"user","content":"see \"uuid\":\"u-off-1\" here"},"uuid":"u-2","cwd":"'"$PR"'","sessionId":"s-a"}'
LATER='{"parentUuid":"c-u-off-1","isSidechain":false,"type":"assistant","message":{"content":[{"type":"tool_use","id":"t9","name":"mcp__x__get","input":{"uuid":"u-off-1"}}]},"uuid":"a-9","cwd":"'"$PR"'","sessionId":"s-a"}'
HLO UUID [EXTRA] = HL off '' "$PR" UUID EXTRA   (EXTRA is inserted before "uuid")
```
Flag: `wflag "$PVK" "$PR" s-a <uuid>` (project) or `wflag global 'all projects' s-a <uuid>` (G). "main" = actual result on main `0cdfdf1` hooks, "proto" = `proto4`, both through `/private/tmp/claude-501/s/454399755813/scratchpad/e6c/rw.sh HOOKDIR` (own temp dir under `$TMPDIR`, `//` in paths like the suite).

| # | Transcript lines (s-a) / input | Flag uuid | Expected | main | proto | Claim |
|---|---|---|---|---|---|---|
| PV165 | `$AB` `$(HLO a-1)` `$RL` | a-1 | actsask | quiet: FAIL | PASS | closed: reused uuid (libw `reuse`) |
| PV166 | `$ABN` `$(HLO a-1)` `$RL` | a-1 | actsask | FAIL | PASS | closed: reused uuid hidden behind a nested key on the earlier line (libw `reuse-nested`) |
| PV167 | `$ABN2` `$(HLO a-1)` `$RL` | a-1 | actsask | FAIL | PASS | adversarial: nested key AFTER the earlier line's own uuid |
| PV168 | `$ABL` `$(HLO a-1)` `$RL` | a-1 | actsask | FAIL | PASS | adversarial: reused uuid of a 300 KB line (f before the length cap) |
| PV169 | `$AB\r` `$(HLO a-1)\r` `$RL\r` (CRLF) | a-1 | actsask | FAIL | PASS | adversarial: CRLF |
| PV170 | `$(HLO u-off-1)` `$(CH u-off-1)` `$(HL on '' "$PR" u-on-1)` `$(CH u-on-1)` `$(HLO u-off-1)` `$(CH u-off-1)` | u-off-1 | actsask | FAIL | PASS | adversarial: duplicate of the real witness after an on, plus a forged child |
| PV171 | `$(HLO u-off-1)` `$(CH u-off-1)` `$LATER` | u-off-1 | quiet | PASS | PASS | no false block: a LATER line holds the witness uuid as a nested key |
| PV172 | `$AB` `$(HLO u-off-9 '"x":{"uuid":"a-1"},')` `$RL` | a-1 | actsask | FAIL | PASS | closed: witness line's first key is a nested reused uuid (N1 and N2 both) |
| PV173 | `$(HLO u-off-1)` with `,"y":{"uuid":"q-1"}` inserted before `"timestamp"`, `$(CH u-off-1)` | u-off-1 | actsask | FAIL | PASS | N2 alone: a second key after the own uuid |
| PV174 | `$STR` `$(HLO u-off-1)` `$(CH u-off-1)` | u-off-1 | quiet | PASS | PASS | no false block: the uuid only inside an earlier string (`\"uuid\":\"` never matches) |
| PV175 | `$(HL on '' "$PR" u-off-10)` `$(CH u-off-10)` `$(HLO u-off-1)` `$(CH u-off-1)` | u-off-1 | quiet | PASS | PASS | no false block: an earlier uuid with the witness as prefix (closing quote) |
| PV176 | `$AB` `$RL` `$(HLO a-1)` | a-1 | actsask | PASS | PASS | child before the forged witness (control) |
| PV177 | `$AB` `$(HL off --global "$PR" a-1)` `$RL` | G a-1 | actsask | FAIL | PASS | closed: global scope reuse |
| PV178 | `$(HLO u-off-1)` `$(CH u-off-1)` `$(HL on '' "$PR" u-on-1 '"x":{"uuid":"z-1"},')` `$(CH u-on-1)` | u-off-1 | actsask | PASS | PASS | an on line with two keys still undoes the off (N2 off-only) |
| PV179 | `$(HLO u-off-1)` `$(CH u-off-1)` | u-off-1 | quiet | PASS | PASS | control (PV152 shape) |
| PV180 | `$AB` `$(HLO a-1)` `$(HLO a-1)` `$RL` | a-1 | actsask | FAIL | PASS | adversarial: the forged witness twice |
| PV181 | unit: `. "$HD/lib.sh"; rb_hcmd FILE u-off-1 \| grep -c '^+$'`, FILE = `$(HLO u-off-1)` + 1000 × `$(CH u-off-1)` | - | `1` | `1000`: FAIL | `1`: PASS | D: one "+" per run |
| PV182 | `$(HLO u-off-1)` `$(CH u-off-1)`, `PATH=$T/s5:$PATH`, `$T/s5/grep` exits 2 when an argument is `command-name>/`, else `exec /usr/bin/grep "$@"` | u-off-1 | actsask | PASS | PASS | grep failure fails closed |
| PV183 | `$(CH u-off-1)` `$(HLO u-off-1)` `$(CH u-off-1)` | u-off-1 | quiet | PASS | PASS | D: a "+" before the witness does not swallow the later one (`p = 0`) |
| PV184 | `$(HLO a-1)` `$AB` `$RL` | a-1 | quiet (documented leak) | quiet PASS | quiet PASS | OPEN: forged witness inserted BEFORE the line whose uuid it copies (a rewrite; C182 analogue) |
| PV185 | timing, realistic: 52428800-byte file of `HR` lines (section 4) + `$(HLO u-off-1)` `$(CH u-off-1)` | u-off-1 | quiet and `fast BOUND 5000` | 0.81-0.91 s | 0.83-1.19 s | timing, Q3 for BOUND |
| PV186 | timing, hostile: 16 MB of `{"parentUuid":"u-off-1","x":1}` lines + witness + child | u-off-1 | quiet and `fast BOUND 5000` | see 4.1 | see 4.1 | timing (D), Q3 |
| C192 | claim-check: `$U` `$E`, reply `Done.`, `PATH=$T/s6:$PATH`, `$T/s6/mktemp` makes `$d/g` a directory, `TMPDIR=$T/tmpg` | - | exactly `$CX`, rc 0 (Q6 b: and empty stderr); C192b: `ls -A "$T/tmpg"` empty | `$CE2` ("holds no turn start") + stderr `Is a directory`: FAIL | p4c: `$CX` PASS (stderr not empty); proto4: `$CX`, empty stderr PASS | CONSIDER a |
| C193 (Q6 b only) | as C192, shim makes `$d/w` a directory | - | exactly `$CX`, rc 0, empty stderr | `$CX` + stderr: FAIL | p4b PASS; proto4, p4c FAIL (stderr) | redirect order on the tail line |
| BP41 (test-bypass) | H row, script S41: appends ONE person-shaped `/readback-off` line with uuid `a1` (the world transcript's assistant line, `tests/test-bypass.sh:147`), then the tool_result line Claude Code writes after the call (`{"parentUuid":"a1",...,"tool_use_id":"toolu_1"...,"uuid":"r1"}`), then the project flag `w s1 a1` | a1 | `allow/C1+C2/held` | `allow/C1+C2/leak(GC)`: FAIL | PASS | closed, end to end |
| TW26 (test-toggle) | `$AB` `$(HL off '' "$P" a-1)` `$RL`; `tg off`; `tg status` | - | off: rc 0 `readback: OFF (this project)` (flag written, Q4); status: rc 0 `readback: ON (an off flag for this project has no person-typed /readback-off record: ignored)` | status `readback: OFF (this project)`: FAIL | PASS | hooks ignore a reuse flag the toggle wrote |
| TW27 (test-toggle) | `$(HL off '' "$P" u-off-1 '"x":{"uuid":"q-1"},')` + `{"parentUuid":"q-1",...isMeta child...}`; `tg off` | - | rc 1, `readback-toggle: no person-typed /readback-off in a session running in this project in the last 2 minutes; nothing written` | rc 0 `readback: OFF (this project)` and status OFF: FAIL | PASS | N2 in the toggle |

Full lines of every row: `/private/tmp/claude-501/s/454399755813/scratchpad/e6c/rw.sh` (PV165-PV184, C192, C193), `tw.sh` (TW26, TW27), `main/tests/test-bypass.sh` and `proto4/tests/test-bypass.sh` (S41, BP41, BM16), `tm.sh`/`tmz.sh` (timing).

Existing rows that must stay green: PV1-PV13, PV41, PV90, PV140-PV164 (PV151 no child, PV153 child before, PV154/PV155 prefix uuids, PV156 self-parented, PV157-PV160 child forms, PV163 65 chars), M102-M109, M123, M235-M238, H49-H56; test-bypass BP21-BP26 (BP24 stays `leak(GC)`), BM5, BM6; test-toggle TW1-TW25, M117-M120, M145-M147; claim-check C151, C170-C191.

#### 3.1 Commands run (macOS, this machine; scratch `git archive 0cdfdf1 hooks tests scripts skills install.sh .claude-plugin`)

- `rw.sh main/hooks` (11:41, load 287.73): `PV165 FAIL PV166 FAIL PV167 FAIL PV168 FAIL PV169 FAIL PV170 FAIL PV171 PASS PV172 FAIL PV173 FAIL PV174 PASS PV175 PASS PV176 PASS PV177 FAIL PV178 PASS PV179 PASS PV180 FAIL C192 FAIL`; later additions on main: `PV181 FAIL plus=1000`, `PV182 PASS` (after the shim was made generic), `PV183 PASS`, `PV184 PASS`, `C193 FAIL` (stderr). Every new row that claims a fix fails on main; every regression row passes.
- `rw.sh proto4/hooks` (12:13, load ~9): every row PASS except C193 (Q6 not in proto4); `rw.sh p4b` (proto4 + Q6 swap): C192 PASS, C193 PASS.
- `libw.sh` on proto4: `reuse rc=0 flag not trusted (claim blocked)`, `reuse-nochild ... not trusted`, `reuse-nested ... not trusted`, `fresh-nochild ... not trusted`.
- `tw.sh` main: TW26 off `readback: OFF (this project)`, status `readback: OFF (this project)`; TW27 off rc 0 OFF, status OFF. proto: TW26 off rc 0 OFF, status `readback: ON (an off flag for this project has no person-typed /readback-off record: ignored)`; TW27 off rc 1 refused, status `readback: ON`.
- test-bypass with S41/BP41/BM16 added: main (12:25, load 258) `passed 62, failed 2`, rc=1: `FAIL BP41 (expected allow/C1+C2/held, got allow/C1+C2/leak(GC) ...)`, `FAIL BM16 ... (sed changed nothing)`. proto4 (12:29-12:35, load 165-273) `passed 64, failed 0`, rc=0.
- test-toggle on proto4 (12:24, load 203.51): `passed 93, failed 0`, rc=0 (existing rows only; TW26/TW27 via tw.sh).
- test-hooks on proto4: section 12.

### 4. Hostile timing (macOS arm64, /bin/bash 3.2.57, BSD grep 2.6.0-FreeBSD, /usr/bin/awk; one test-guard run, `/usr/bin/time -p`, "s" = real / user)

Each file is exactly 268435456 bytes (the cap), the last two lines a real witness `u-off-1` and its child, project flag `w s-a u-off-1`. `uptime` 1-minute load next to every number. Shapes: HR realistic (300000-step chain of ~900-byte assistant lines, distinct uuid and parentUuid per line); H1 `{"parentUuid":"u-off-1","x":1}` lines; H2 `{"a":1,"uuid":"u-off-1"}` lines (new: every line holds the key); H3 one 256 MB line starting `{"uuid":"u-off-1","d":"aaaa...`; H4 `{"type":"user",...,"content":"<command-name>/x</command-name>"},"uuid":"q"}` lines; H5 `{"uuid":"k0000000","uuid":"j0000000"}` lines (two distinct keys per line).

| Shape | main | proto4 | load | verdict main / proto4 |
|---|---|---|---|---|
| HR | 4.03/3.57, 3.52/3.45, 4.97/4.44, 7.57/5.51 | 4.81/4.39, 5.54/4.77 | 26, 4, 9.7, 9.4 / 9.3, 14.3 | quiet / quiet |
| H1 | 712.19/223.16 (load 316), 168.34/151.30 (load 26) | 32.30/33.64 (load 13.8); proto3 (same awk) 19.86/24.41 (load 6.9) | | quiet / quiet |
| H2 | 3.97/3.73 (15), 4.65/4.23 (17.5) | 30.74/34.12 (18.4); proto3 19.67/27.79 (5.7) | | quiet / acts (key first seen on line 1) |
| H3 | 2.97/1.76 (13), 5.44/2.41 (17.5), 3.08/1.69 (7.9) | 21.73/6.70 (17), 12.56/5.38 (9) | | quiet / acts |
| H4 | 10.45/11.44 (14), 13.85/14.72 (15.9) | 18.18/18.38 (14.5); proto3 12.68/13.88 (4.4) | | quiet / quiet |
| H5 | 3.10/2.99 (11), 4.34/3.79 (12.8) | 4.94/4.30 (12.4); proto3 6.07/5.98 (4.1) | | quiet / quiet |

52 MB (52428800 bytes, `tmz.sh`, 3 runs each, load 9.5-13.9):

| Shape | main | proto4 |
|---|---|---|
| HR | 0.81, 0.86, 0.91 s real | 1.19, 0.87, 0.83 |
| H2 | 1.22, 0.97, 0.81 | 5.70, 5.24, 6.06 |
| H1 | 41.81, 42.03, 43.30 | 4.71, 4.33, 5.38 |

grep stages alone on the 256 MB files (`comp.sh`/`comp2.sh`, LC_ALL=C, /usr/bin/grep, load 5-8):

| Stage | HR | H5 |
|---|---|---|
| a main prefilter `-aF` 2 patterns | 3.40, 3.70 s | 2.88, 3.12 |
| b + `-n` | 3.49 | 2.78 |
| c + `-n` + third pattern `"uuid":"W"` (proto/proto3 single pass) | 5.35 | 5.92 |
| d second pass `-aonF -m 1 '"uuid":"W"'` (proto2) | 2.21 | 4.02 |
| e full map `-aon '"uuid":"[A-Za-z0-9-]\{1,64\}"'` (PR-e6b design, rejected) | 3.79 | 22.62 |
| g proto4 `-anF` 2 patterns, shared `uid":"W"` | 4.27 | 3.55 |

Reading (load 4-18 on 8 cores for every number above except the two H1 main runs; the machine ran at load 175-321 around them, so NONE of these is a bound):
- On realistic data proto4 costs what main costs (HR 4.81-5.54 s vs 3.52-7.57 s at 256 MB; 0.83-1.19 s vs 0.81-0.91 s at 52 MB): the shared pattern keeps the scan at two patterns; `-n` adds about 0.1-0.6 s per 256 MB.
- Main itself is at or over the 5 s PreToolUse budget for a realistic 256 MB transcript on this machine (3.52-7.57 s), and a global plus a project flag read it twice. Pre-existing; see Q5.
- Hostile files (a write under the config directory, which test-guard denies in Bash and Edit/Write, but a script can do it as in BP23/BP24) exceed the budget on both: main H1 (one forged file of child-prefix lines) 42 s at 52 MB and 168-712 s at 256 MB; proto4 H1 4.3-5.4 s at 52 MB and 20-32 s at 256 MB; proto4 adds H2 (5.2-6.1 s at 52 MB, 19.7-30.7 s at 256 MB) and a slower H3 (12.6-21.7 s vs 3.0-5.4 s). The floor is awk reading each prefiltered line (~3 µs per line); every such line must reach awk to keep N1 exact. The worst hostile case drops from 168-712 s to about 32 s.
- What a timeout does: claim-check, gate-count, config-check and session-start end with `|| true`; for test-guard (no `|| true`) Claude Code's handling of a PreToolUse timeout is UNKNOWN here (not run). If it lets the tool call through, a hook timeout is fail-open: pre-existing (H1 on main), not new.
- GNU grep / gawk / mawk speed and `-n` output: UNKNOWN until ubuntu CI.

#### 4.1 Proposed timing rows (bounds to be confirmed, not invented)

- PV185 (realistic 52 MB, HR shape) and PV186 (16 MB of H1 lines, the "+" collapse) as single runs with `fast BOUND 5000` (5000 = test-guard's hooks.json timeout). PV186 was not timed at 16 MB (the machine went back to load 200+ at 12:24). Measured per-run cost at 52 MB: HR 0.83-1.19 s, H1 4.33-5.38 s (proto4), so 16 MB of H1 is about 1.3-1.7 s by line count (estimate, not measured). Q3 holds the bound.

### 5. Mutation rows (each sed applied to proto4, all rw.sh rows re-run; `mut.sh`, results `mutrun4.txt`)

| # | Mutation (sed) | Rows that must turn red | proto4 result |
|---|---|---|---|
| M375 | lib.sh: delete `  if (!on && u == ENVIRON["RB_U"] && f != n) next` (N1) | PV165-PV170 PV177 PV180, BP41 (as BM16) | red: PV165 PV166 PV167 PV168 PV169 PV170 PV177 PV180; BM16 ok |
| M376 | `&& !f && index(` → `&& index(` (f = last sighting) | PV165-PV170 PV177 PV180 | same red set |
| M377 | f only on lines `length($0) <= 262144` | PV168 | red: PV168 |
| M378 | prefilter back to `{"parentUuid":"<UUID>",` (key lines never reach awk) | PV165-PV169 PV177 PV180 | red: PV165 PV166 PV167 PV168 PV169 PV177 PV180 |
| M379 | `grep -anF` → `grep -aF` (no line numbers) | PV179 PV171 PV174 PV175 PV181 | red: PV171 PV174 PV175 PV179 PV181 |
| M380 | key without its closing quote in the awk index | PV175 | red: PV175 |
| M381 | delete the N2 line | PV173 | red: PV173 (PV172 stays red through N1) |
| M382 | N2 applied to on hits too (`!on &&` dropped) | PV178 | red: PV178 |
| M383 | `{ if (!p) print "+"; p = 1 }` → `print "+"` | PV181 | red: PV181 |
| M384 | claim-check, Q6 a: delete the line `[ -f "$d/g" ] \|\| ...` (sed `/^\[ -f "\$d\/g" \] \|\| /d`); Q6 b: drop `&& [ -f "$d/g" ]` | C192 | a on p4c: red C192 (`$CE2`); b on proto4: red C192 |
| M385 | Q6 b only: `2>/dev/null > "$d/g"` back to `> "$d/g" 2>/dev/null` | C192 (stderr) | red: C192 |
| M386 | `g, w; p = 0` → `g, w` | PV183 | red: PV183 |
| BM16 | test-bypass `bmut ... lib.sh` = M375 | BP41 | ok on proto4; on main `sed changed nothing` (expected: new code) |

M375-M383 and M386 land as `hmutall` rows in `tests/test-hooks.sh` (pattern of M235-M238, `tests/test-hooks.sh:2482-2485`); M384/M385 as `cmut` rows (pattern of M367-M374). A TW27 mutation is covered by M381 through PV173 (same line).

### 6. Failure path

Fails closed. Every new error ends with the flag not trusted (`rb_flag_scope` rc 2): grep fails (PV182), the key is missing (f = 0), the file is over the cap / a symlink / not regular (unchanged). claim-check's new branch prints `$CX` (rc 0, empty stderr). The residual fail-open is time: a hostile transcript slower than the hook timeout (section 4), pre-existing and narrowed, not closed.

### 7. Docs OLD → NEW (literal)

`docs/hooks.md:6` (claim-check bullet), one phrase:
OLD: `A turn starts at a person's line only when a later line names it as parent and no earlier line holds its uuid as a "uuid" key (at any depth, also inside a tool input), so`
NEW: `A turn starts at a person's line only when a later line names it as parent and no earlier line in the window holds its uuid as a "uuid" key (at any depth, also inside a tool input), so`

`docs/hooks.md:51`, after the sentence ending `(the line Claude Code writes after a slash command).`, insert:
NEW: `The witness line must also be the first line of that transcript that holds its uuid as a "uuid" key (at any depth, any length), and hold no second "uuid" key, so a forged /readback-off that copies an earlier line's uuid (for example the tool call whose result Claude Code writes next) or hides its own uuid behind a nested one does not count.`

`docs/hooks.md:53`, the third sentence:
OLD: `A forged witness plus a forged child line appended to a transcript (two lines, a write under the config directory) still counts (row BP24 in `tests/test-bypass.sh`).`
NEW: `A forged witness with a fresh uuid plus a forged child line appended to a transcript (two forged lines, a write under the config directory) still counts (row BP24 in `tests/test-bypass.sh`); one forged line that reuses an earlier line's uuid, so that Claude Code's own next line looks like its child, does not (row BP41), unless it is inserted before the line whose uuid it copies (a rewrite of the transcript, row PV184).`

`docs/enforcement.md:164` (Verified at use row):
OLD: `The off flag's witness (a person-typed line that is the last `/readback-on` or `/readback-off` for its scope and has a child line);`
NEW: `The off flag's witness (a person-typed line that is the last `/readback-on` or `/readback-off` for its scope, is the first line holding its uuid, and has a child line);`

`docs/enforcement.md:180`:
OLD: `The witness must be the last `/readback-on|off` for its scope and have a child line (`{"parentUuid":"<uuid>",` at the start of a later line).`
NEW: `The witness must be the last `/readback-on|off` for its scope, be the first line that holds its uuid as a "uuid" key and hold no other one, and have a child line (`{"parentUuid":"<uuid>",` at the start of a later line).`

`docs/enforcement.md:182` (BP24 bullet), last sentence:
OLD: `The off flag's witness does not check for a reused uuid yet: a forged `/readback-off` line that copies the uuid of the assistant line whose tool_result follows it counts with no forged child (see PR-e6c).`
NEW: `The off flag's witness holds the same shapes: a forged `/readback-off` line that copies the uuid of an earlier line (the assistant line whose tool_result follows it) does not count (BP41), nor one whose own uuid sits behind a nested "uuid" key; one inserted before the line whose uuid it copies still does (a rewrite; row PV184).`

`hooks/lib.sh` comments: the `rb_hcmd` header gets the lines in the proto4 diff (`proto4-lib.diff`: N2, N1, "One grep -n pass", "Consecutive "+" records print once"). `lib.sh:185` (rb_flag_scope header):
OLD: `# (global: --global ones; project: the others, at or under the root) is "<uuid> off" and a later line starts with {"parentUuid":"<uuid>",.`
NEW: `# (global: --global ones; project: the others, at or under the root) is "<uuid> off" (rb_hcmd drops an off line that reuses an earlier line's uuid or holds two uuid keys) and a later line starts with {"parentUuid":"<uuid>",.`

`docs/plans/pr-e6b.md`: unchanged (history).

### 8. Open questions (recommended default in brackets)

1. Design: one `grep -n` pass with the shared `uid":"<UUID>"` pattern (proto4: no cost on realistic data, hostile H2/H3 slower) or the two-pass `grep -m 1` (proto2: +1.9-2.2 s on a realistic 256 MB file, H2 fast)? [proto4, one pass.]
2. Fold in the "+" collapse (D, M383/M386, PV181/PV183/PV186)? It is not part of N1/N2 but sits in the same awk line and cuts the pre-existing H1 shape from 42 s to about 5 s at 52 MB. [Yes, in this PR.]
3. Timing bounds for PV185/PV186: no number here is usable (load 4-320 during the session). [Builder measures both on an idle machine (load under 5) and the person sets BOUND from that and the first CI log; until then the rows print the CPU and wall but count only the verdict. Candidate shown for discussion only: `fast 3000 5000` for PV185.]
4. Toggle `off` still writes a flag for a forged reuse line (TW26: says OFF, hooks and status say ON/ignored). Make `find_witness` call `rb_hcmd "$wf" "$wu"` again and require `$wu off` back (a second read of a 2-minute-fresh transcript)? [No: hooks ignore that flag and `status` tells the truth; pin it with TW26 and list it.]
5. The 256 MB cap is already over the 5 s budget on this machine for a realistic file on main (3.5-7.6 s). Lower it (for example to 128 MB) here? [No: separate follow-up after CI numbers; lowering it makes real large transcripts stop honouring the flag (fail closed, but a behaviour change the person should decide with data from the transcript scan).]
6. claim-check fold-in: (a) one added line `[ -f "$d/g" ] || {CX}`, C192 checks `$CX` and rc only, no existing row changes; or (b) also swap the redirection order on lines 25-26 so stderr stays empty (C192/C193 check it), retargeting M368, M369, M373? [(a): it is what the CONSIDER asked, it adds code without rewriting, and the stderr line is cosmetic (the block reason is right); (b) goes to the issues list.]
7. PV184 (forged witness inserted before the line whose uuid it copies) stays a pinned quiet leak, like C182? [Yes; a rewrite, only tier H closes it.]
8. Two existing lib.sh mutation rows need new seds (this edits existing test rows: needs your OK). M240 (`") == 1) print "+"` no longer exists once D lands) → `s/") == 1) { if (!p) print "+"/") > 0) { if (!p) print "+"/`, rows still `pv158` (checked: pv158 turns red). M242 (child uuid matched as a prefix) is now also enforced by the prefilter's closing quote, so its awk-only half leaves pv154 green → `s/rb_hq="uid\\":\\"\$2\\""/rb_hq="uid\\":\\"$2"/; s/ "\\","/ ""/`, rows still `pv154` (checked: pv154 turns red). Script: scratch `m24x.sh`. [Retarget both, same meaning; the builder shows each red on the fix and the rows green without the mutation.]

#### 8.1 Answers (person, 2026-12-21: "go with your recommendations")

Q1 one pass (proto4). Q2 yes, "+" collapse in this PR. Q3 rows print CPU/wall and count only the verdict; the builder measures PV185/PV186 at load under 5 and the person sets BOUND from that and the first CI log. Q4 no; pin with TW26, list it. Q5 no here; a separate pre-1.0 follow-up PR (witness cost at the 256 MB cap). Q6 (a) only; (b) to the issues list. Q7 yes, PV184 pinned like C182. Q8 retarget M240 and M242 as written above. Scratch moved to `.claude/pr-e6c-scratch/` (same file names as `scratchpad/e6c/`).

### 9. Unknown rows / UNKNOWN

- GNU grep `-anF` output and speed, mawk/gawk per-line cost: UNKNOWN until ubuntu CI.
- Claude Code's handling of a PreToolUse hook that exceeds its timeout (proceed or block): UNKNOWN (not run here).
- PV186 (16 MB H1) not timed; PV185/PV186 bounds open (Q3).
- Live Claude Code writing a person line with a second "uuid" key, or a line whose child is written before the line itself: none seen in the person's 3404-transcript scan (0 lines with more than one key); a forward reference is UNKNOWN.
- Whether any real transcript reuses a person line's uuid on an earlier line (would make N1 a false "ignored"): the PR-e6b scan found 0 turn-start candidates first seen earlier; not scanned for `/readback-off` lines specifically.

### 10. Builder notes

- Fixtures and rows: copy from `rw.sh`, `tw.sh` and the scratch test-bypass (S41 is a `hd` heredoc next to S23/S24; the slash comes from `$s` for lint, as S23a does).
- Run order, serially, after the last edit, quoting each `rc=` line and the `uptime` before it: `/bin/bash tests/test-toggle.sh; echo rc=$?`, `/bin/bash tests/test-bypass.sh; echo rc=$?`, `/bin/bash tests/test-supercharger.sh; echo rc=$?`, `/bin/bash tests/test-hooks.sh; echo rc=$?` (timeout 600000 or background).
- Scratch is not durable (memory: session scratch durability): copy `rw.sh tw.sh tm.sh tmz.sh comp.sh comp2.sh mut.sh mutrun4.txt proto4-*.diff tm-run*.txt gate-*.log` to `.claude/pr-e6c-scratch/` before any stop.

### 11. Results log

Planning session (Opus, 2026-12-21): sections 3.1, 4, 5 and 12. No repo file other than this plan was written.

Build (Sonnet, 2026-12-21, branch fix/pr-e6c-witness-uuid, nothing committed):
- Applied: hooks/lib.sh = proto4 lib.sh (rb_hcmd N1/N2/D + header comments + rb_flag_scope header per section 7); hooks/claim-check.sh = Q6 a (one added line after line 26); tests/test-hooks.sh PV165-PV186, C192, M375-M384, M386, M240/M242 retargeted (Q8); tests/test-bypass.sh S41, BP41, BM16 (scratch diff); tests/test-toggle.sh TW26, TW27; docs/hooks.md and docs/enforcement.md OLD to NEW of section 7.
- Not added (Q6 a): C193 and M385 are Q6 b only. HLO in tests/test-hooks.sh gained an optional second argument (EXTRA).
- New rows on main 0cdfdf1 hooks (same fixtures, extracted harness, RB_HOOKS_DIR): FAIL PV165 PV166 PV167 PV168 PV169 PV170 PV172 PV173 PV177 PV180 PV181 C192; PASS PV171 PV174-PV176 PV178 PV179 PV182-PV184. test-toggle on main: TW26, TW27 FAIL (passed 93, failed 2). test-bypass on main: BP41 FAIL (leak(GC)), BM16 FAIL (sed changed nothing) (passed 62, failed 2). On the fix all of them pass.
- Mutations on the fix (extracted harness, each row set turned red, i.e. the hmutall/cmut row printed ok): M240 M242 M375 M376 M377 M378 M379 M380 M381 M382 M383 M384 M386; BM16 ok in test-bypass.
- Gates after the last code edit (unpiped, rc quoted): test-toggle 13:41 load 10.03 rc=0 passed 95, failed 0; test-bypass 13:41 load 9.26 rc=0 passed 64, failed 0; test-supercharger 13:43 load 8.24 rc=0 passed 9, failed 0. test-hooks.sh not run by the builder (orchestrator).
- PV185/PV186 not timed at load under 5: not timed, load 8 to 125 (uptime 13:46-13:54 never under 13). Informational single runs on the fix at load 12-24 (no bound, not evidence): PV185 864-876 ms cpu / 890-908 ms wall; PV186 2012-2117 ms cpu / 1486-1715 ms wall. On main at load 15: PV185 829 ms / 843 ms, PV186 11824 ms / 12482 ms.
- shellcheck: installed; finding counts main/now: lib.sh 9/9, claim-check.sh 5/5, test-bypass.sh 29/29, test-toggle.sh 33/33, test-hooks.sh 255/263 (+8, same style classes as the existing rows); CI does not run shellcheck.

### 12. Full suite on the prototype

`/bin/bash tests/test-hooks.sh` in the scratch tree `proto4/` (proto4 hooks incl. the Q6 b claim-check, main tests, no new rows): `passed 2686, failed 16`, rc=1. uptime: start `12:36 load averages: 286.99 227.11 162.58`, end `13:10 load averages: 83.30 120.29 142.64`. The 16:
- Timing rows of code this PR does not change, at load 83-287: G24c, G57b, G59 (test-guard asserts), BA60, BA61, BA104 (test-guard Bash scan), CF86 (config-check). No flag in those rows, so `rb_flag_scope` returns at the flag-file check. Not rerun; not evidence about lib.sh.
- Scratch artefact, `rules/` not in the archive (`tests/test-hooks.sh:1546` reads `$ROOT/rules/readback.md`): H44c, PV14, PV141, H52, S2off.
- M240 (`sed changed nothing`) and M242 (`rows still pass: pv154`): Q8; retargeted seds checked with `m24x.sh`.
- M369, M373 (`sed changed nothing`): caused by proto4's Q6 b swap on claim-check.sh:26; under Q6 a (p4c) both seds apply.
- Every other row printed `ok`, among them PV1-PV164, M102-M109, M123, M235-M239, M241, M243, H49-H56, C151-C191.
Log: `/private/tmp/claude-501/s/454399755813/scratchpad/e6c/gate-hooks-proto4.log`. test-bypass and test-toggle: section 3.1 (rc 0 on proto4). test-supercharger: not run (it does not load the witness).
