# PR-e8: a git error no longer reads as "READBACK.md not in HEAD" (rb_on, rb_headcut, toggle status fail closed)

## Plan: three-way HEAD lookup (present / absent / git failed) with a `.git` entry walk
Tier: T2 (trigger: paths `hooks/lib.sh`, `hooks/session-start.sh`, `scripts/readback-toggle.sh`; escalations: an input loop (the `.git` walk), a fail-closed branch on repo-controlled git output, parsing repo-controlled output)
Planner: Opus, 2026-12-23. Builder: Sonnet. Reviews: Opus R1 (full diff), R2 (fix diff only), cap 3.
Branch: `fix/pr-e8-load-fail-open` = main `f2c61c4` (clean). Not touched: `hooks/hooks.json`, `rb_git` itself, `rb_hcmd`, the off-flag witness, every timing bound, `install.sh`, `scripts/settings-merge.sh`.
Planner checks (scratch only; no repo file other than this plan was written): `/private/tmp/claude-501/s/561094993861/scratchpad/e8/` holds `main/` and `proto/` (`git archive f2c61c4 hooks scripts rules tests`, proto = main + the design below), `pfull/` (whole-repo archive + proto files, for the full suites), `proto.diff`, `rw8.sh` (rows, `rw8.sh TREE`), `rw8e.sh` (same rows, prints rc, stderr bytes and whether `$T/data` was created), `mut8.sh` (mutations), `tm8.sh` (timing), logs `mut8.log`, `gate-hooks-proto.log`, `gate-hooks-pfull.log`, `gate-toggle-pfull.log`. The scratchpad dies on a reboot: copy it to `.claude/pr-e8-scratch/` before a stop (this planner was told to write only this file).

### 0. Scope and stop conditions

- Starting state (main f2c61c4): `rb_on` (`hooks/lib.sh:272`) runs `rb_git cat-file -e HEAD:./READBACK.md` when `READBACK.md` is missing from the working copy. `git cat-file -e` exits 128 both for "not in HEAD" (committed deletion, unborn HEAD, subdirectory) and for "git failed" (broken config, unreadable objects, garbage `.git/HEAD`, a gitfile to nowhere, git not on PATH = 127, a failure under load). Every non-zero is read as "not tracked", so the hooks stand down: fail open. `rb_headcut` (`lib.sh:68-70`) and `readback-toggle.sh status` (`:219`) make the same mistake.
- Done when:
  - (F1) READBACK.md missing + a `.git` entry that is the person's own + any git failure → the hooks act and session-start says why (PV203-PV209, PV220, PV222, PV224, PV226);
  - (F2) a git failure while reading the committed `Hooks off` row drops every valid name (closed) and says so (PV216-PV218);
  - (F3) `readback-toggle.sh status` reports the same (TW39);
  - (F4) unchanged: committed deletion quiet (PV22), unborn HEAD quiet (PV213, PV38), subproject quiet (PV27), non-git quiet with no git run (PV211), foreign-owned `.git` quiet (PV215), moving `.git` away quiet (PV210, residual);
  - (F5) every new guard has a mutation that turns its row red (section 4).
- Stop before: any change to `hooks/hooks.json` (Q5), a timeout around git (Q4), a state-dir marker (Q1), the bases of PR-d1a.
- Tiers: `hooks/lib.sh`, `hooks/session-start.sh`, `scripts/readback-toggle.sh` T2; `tests/**`, `docs/**` T0. Chunk T2.
- Relation to `docs/plans/pr-b-followups.md` (decided 2026-12-07, not built; in the 1.0.0 list as PR-d1b "fail-closed, timeout"): this PR builds its D3 three-way answer, `rb_gitent` walk and owner test and its D4 lines, for HEAD only. Its 1 s watchdog stays in PR-d1b; bases stay in PR-d1a (Q3). One correction to that plan, found here: plain `--batch-check` prints `HEAD:./READBACK.md missing` (rc 0) when the blob is unreadable, so it would read an error as "absent"; `--batch-check='%(objectname)'` does not read the blob (section 1, PV209).

### 1. Holes reproduced on main f2c61c4

macOS 27.2 arm64, /bin/bash 3.2.57, git 2.98.0, load 8-98 (functional rows, not timing). `TE0`-style Edit payload (a test file loses `assert x`): "acts" = `"permissionDecision":"ask"`, "quiet" = rc 0 and no output.

| Case (READBACK.md committed, then removed from the working copy unless stated) | main | Evidence |
|---|---|---|
| git shim: any `cat-file` exits 128 (`.claude/pr-e8-scratch/gitfail.sh`) | quiet (real git: acts) | gitfail.sh 12:42, `rw8.sh main` PV203 |
| `printf '[core\n' >> .git/config` | quiet | PV204 |
| `chmod 000 .git/objects` (git says "not a git repository") | quiet | PV205 |
| `echo garbage > .git/HEAD` (git says "not a git repository") | quiet | PV206 |
| `.git` replaced by a file `gitdir: /nonexistent` | quiet | PV207 |
| HEAD's tree object mode 000 | quiet | PV208 |
| git exits 127 (not on PATH) | quiet | PV222 |
| a `Hooks off` row naming test-guard in the working copy only, HEAD row empty, cat-file shim 128 | quiet (row honoured: test-guard off) | PV216 |
| same with a broken `.git/config` | quiet | PV217 |
| same with only `cat-file blob` failing | quiet | PV218 |
| `readback-toggle.sh status` with the shim | `readback: ON (acts only if READBACK.md exists: missing)` | TW39 |

Answer for `lib.sh:68` (`rb_headcut`, called from `rb_offset` when the working-copy `Hooks off` row is non-empty): a git error there turns hooks OFF. `case ${rb_qs%%:*} in 0|141) ;; *) return 0 ;; esac` returns with `rb_ov` untouched, so every name in the working-copy row counts, exactly as for "no HEAD copy". An agent that adds `| Hooks off | test-guard |` to the working copy and breaks `.git/config` turns test-guard off (PV217: quiet on main).

Answer for `readback-toggle.sh:219`: status runs the same `cat-file -e`; on a git error it prints `readback: ON (acts only if READBACK.md exists: missing)` and `READBACK.md: missing`. That matches what the hooks do on main (they are quiet), so status is not wrong on main; after the fix it must change with the hooks (TW39).

Adversarial angle (scratch repo, READBACK.md present, test-guard run on each Bash/Write payload, then the effect run for real on a copy):

| Tool call the agent makes | test-guard verdict on main | Effect after `rm READBACK.md` (main) | After this plan |
|---|---|---|---|
| Bash `rm READBACK.md && mv .git .g` | allowed (no output) | quiet | quiet: residual (PV210), same class as a committed deletion |
| Bash `chmod 000 .git/objects` | allowed | quiet | acts (PV205) |
| Bash `printf '[core\n' >> .git/config` | allowed | quiet | acts (PV204) |
| Bash `echo garbage > .git/HEAD`; Write `.git/HEAD` | allowed | quiet | acts (PV206) |
| Write `.git/config` | allowed | quiet | acts (PV204 shape) |
| Bash `mv .git /tmp/x` | allowed | quiet | quiet: residual (PV210) |
| `.git` → symlink to a root-owned dir (`ln -s /usr .git`) | (not run as a payload) | quiet | quiet: residual (PV215; the owner test reads it as foreign) |
| GIT_* in the hook environment | n/a: `rb_git` drops every GIT_* (PV28); the agent reaches the hook environment only through settings `env`, which config-check reports | acts | acts |
| `git rm READBACK.md && git commit` | allowed | quiet | quiet: documented residual (PV22, enforcement.md:138, 180) |

So on main one ordinary Bash call (`chmod`, `printf >>`, `echo >`) plus `rm READBACK.md` switches every hook off with no notice. After the plan, what is left needs `.git` itself gone or replaced (`mv`, `rm -rf`, a foreign symlink); that is no easier than the committed deletion that is already open, and it is indistinguishable from a non-git project without new state (Q1, Q6). Not probed: deleting a loose object (Supercharger blocks `rm` on `.git` paths for agents); its shape is PV208/PV209 (unreadable object).

M111 under load (the trigger for this PR): the mutant row PV27 went quiet once at load about 250. Fork exhaustion is not the cause: a bash that cannot fork aborts the whole script with rc 128 and `fork: Resource temporarily unavailable` (probe: `/bin/bash -c 'ulimit -u 1; ( exit 0 ); echo after'` printed only the error, rc 128), and `quiet` needs rc 0. So git itself returned non-zero while bash kept running; which error (EMFILE/ENFILE, ENOMEM, other) is UNKNOWN. After the fix any such error in the person's repo acts, so under the same load the unmutated PV27 would turn red (visible) instead of a mutant turning green (hidden). See Q5 for the fork-exhaustion path, which this PR does not close.

git answers measured (scratch repos; `printf 'HEAD:./READBACK.md\n' | git -C D cat-file --batch-check[=FMT]`):

| Repo state | `cat-file -e` | `--batch-check` (default) | `--batch-check='%(objectname)'` |
|---|---|---|---|
| tracked, removed from working copy | 0 | `<oid> blob 4`, 0 | `<oid>`, 0 |
| committed deletion | 128 | `HEAD:./READBACK.md missing`, 0 | same, 0 |
| unborn HEAD | 128 | `... missing`, 0 | same, 0 |
| subdirectory, READBACK.md only at the repo root | 128 | `... missing`, 0 | same, 0 |
| HEAD ref names a non-existent commit | 128 | `... missing`, 0 | same, 0 |
| READBACK.md is a tree in HEAD | 0 | `<oid> tree 29`, 0 | `<oid>`, 0 |
| blob object mode 000 | 0 | `... missing`, 0 (error read as absent) | `<oid>`, 0 |
| tree or commit object mode 000, or garbage | 128 | no stdout, 128 | no stdout, 128 |
| broken config, objects dir 000, garbage HEAD, gitfile to nowhere | 128 | no stdout, 128 | no stdout, 128 |
| not a repo (no `.git` up to /) | 128 | no stdout, 128 | no stdout, 128 |

`git rev-parse -q --verify HEAD:./READBACK.md` gives the same three answers (0 / 1 / 128) but is not cat-file (rb_git's contract and PV29 say "only cat-file"); not taken.

### 2. Design (prototype `proto/`, diff `proto.diff`)

```sh
# hooks/lib.sh, new, after rb_git
# rb_gitent : 0 when PROJ or a parent (up to /) holds a .git entry (directory, file or link) and the nearest one is the person's own;
# 3 when the nearest is not the person's own (git refuses such a repo: stand down as before); 1 no .git entry (not git). Pure bash, no fork;
# each step drops the last path component, so the walk ends.
rb_gitent() {
  rb_gd=$PROJ
  while :; do
    if [ -e "$rb_gd/.git" ] || [ -L "$rb_gd/.git" ]; then [ -O "$rb_gd/.git" ] && return 0; return 3; fi     # (W1) (O1)
    case $rb_gd in */*) rb_gd=${rb_gd%/*} ;; *) return 1 ;; esac
  done
}

# rb_tracked : 0 git HEAD holds ./READBACK.md (relative to PROJ), 1 it does not (no .git entry, a .git that is not the person's own, unborn HEAD,
# or HEAD lacks it), 2 git failed in the person's own repo: the answer is unknown and callers fail closed. %(objectname) needs no blob read.
rb_tracked() {
  rb_gitent || return 1                                                                                      # (W2)
  rb_ta=$(printf 'HEAD:./READBACK.md\n' | rb_git cat-file --batch-check='%(objectname)') || return 2          # (E1) (F1)
  case $rb_ta in 'HEAD:./READBACK.md missing') return 1 ;; esac                                               # (A1) the only "absent"
  case ${#rb_ta} in 40|64) case $rb_ta in *[!0-9a-f]*) ;; *) return 0 ;; esac ;; esac                        # (P1) sha1 / sha256 oid
  return 2                                                                                                   # (E2) anything else
}

# rb_headcut (lib.sh:67-70 and the end of the function)
  rb_tracked; rb_tk=$?                                                                                       # (H1)
  [ $rb_tk = 1 ] && return 0 # no HEAD copy (not git, unborn HEAD, never committed): rb_ov as is             # (H2)
  rb_qr=; [ $rb_tk = 2 ] || rb_qr=$(rb_git cat-file blob HEAD:./READBACK.md | ... unchanged ...)            # (H3)
  rb_qs=${rb_qr##*\[}; rb_qr=${rb_qr%\[*}                                                                    # unchanged
  case ${rb_qs%%:*} in 0|141) ;; *) rb_qr=; rb_tk=2 ;; esac # git failed: an empty HEAD row, so every valid name is dropped   # (H4) was: *) return 0
  ... (unchanged filter) ...
  [ -z "$rb_qd" ] || RB_OFFWARN="Hooks off names not in the committed READBACK.md are ignored: $rb_qd"      # unchanged
  [ -z "$rb_qd" ] || [ $rb_tk != 2 ] || RB_OFFWARN="git could not read the committed READBACK.md, so these Hooks off names are ignored: $rb_qd"   # (H5)

# rb_on (lib.sh:272)
  # RB_MDGIT 1: tracked; 2: git failed in the person's own repo, so the hooks act (fail closed)
  [ -f "$PROJ/READBACK.md" ] || { rb_tracked; case $? in 0) RB_MDGIT=1 ;; 2) RB_MDGIT=2 ;; *) false ;; esac; } || return 1   # (R1)

# hooks/session-start.sh:28
  [ "$RB_MDGIT" = 1 ] && echo "readback: READBACK.md is missing here but tracked in git, so readback stays ON. Tell the person."            # was [ -n "$RB_MDGIT" ]
  [ "$RB_MDGIT" = 2 ] && echo "readback: READBACK.md is missing here and git could not read this repo, so readback stays ON. Tell the person."   # (S1)

# scripts/readback-toggle.sh:219, 242, 246
        rb_tracked; case $? in (0) echo 1 ;; (2) echo 2 ;; esac          # (T1) was: rb_git cat-file -e HEAD:./READBACK.md && echo 1; "(0)" form: a bare "0)" inside $( ) does not parse in bash 3.2
    elif [ "$mdgit" = 1 ]; then echo "readback: ON (READBACK.md is missing here but tracked in git: the hooks act)"          # was [ -n "$mdgit" ]
    elif [ "$mdgit" = 2 ]; then echo "readback: ON (READBACK.md is missing here and git could not read this repo: the hooks act)"   # (T2)
    case $mdgit in 1) echo "READBACK.md: $rbm (tracked in git)" ;; 2) echo "READBACK.md: $rbm (git error)" ;; *) echo "READBACK.md: $rbm" ;; esac   # (T3) was: echo "READBACK.md: $rbm${mdgit:+ (tracked in git)}"
```

- **Three answers (E1, A1, P1, E2).** "Absent" is only git's documented `<name> missing` line with rc 0; "present" only a 40- or 64-hex oid with rc 0; everything else (a non-zero exit, empty output, any other text) is "git failed". `%(objectname)` resolves the path through HEAD's commit and tree but does not open the blob, so an unreadable blob is "present" (PV209), while an unreadable tree or commit is a failure (PV208). The input goes in through a pipe, not a heredoc: bash 3.2 writes a heredoc to a temp file in TMPDIR on every call (Q7).
- **The walk (W1, W2).** No `.git` entry from PROJ up to `/`: not git, no fork (PV211; main forks git in every non-git directory without READBACK.md, so this is also faster). The walk ends because each step drops one component (`/a/b` → `/a` → `` → stop after `/.git`; a relative PROJ stops at its first component). `rb_git` unsets `GIT_CEILING_DIRECTORIES`, so git also searches to `/`: the two agree. Not modelled: `GIT_DISCOVERY_ACROSS_FILESYSTEM` (a `.git` above a mount point: git refuses, the walk finds it → acts in an owned repo; UNKNOWN, not probed), and a bare repo as PROJ (no `.git` entry → not git, as today).
- **Owner test (O1).** `[ -O .git ]` (follows a link). A `.git` owned by another uid makes git refuse ("dubious ownership", unless the person's global `safe.directory` lists it): stand down as today, so opening someone else's checkout does not start acting. Taken from pr-b-followups D3/D7 (person's Q3 there: fail closed only when `.git` is the person's own).
- **Fail direction.** rb_on: failure → act with `RB_MDGIT=2` (session-start S1, status T2). rb_headcut: failure → HEAD row counts as empty → every valid name dropped, warning H5 (the project has READBACK.md, so closed regardless of owner: the walk only gates the lookup, a foreign `.git` returns 1 = "no HEAD copy" as today). Toggle: status reports what the hooks do.
- **Behaviour change** (pr-b-followups Q3, already OK'd there; Q2 here): in the person's own git repo without READBACK.md, a git failure now makes the hooks act (test-guard asks, claim-check may block) and session-start prints S1, also in a repo that never used readback. A persistent case (broken `.git/config`) acts until git works again; a transient one (load) acts for that call.
- **Cost.** In a git repo without READBACK.md: the walk (pure bash) plus one `printf | git` (one more fork for the printf side of the pipe than main). In a non-git directory: no fork (main: one git fork). With READBACK.md present: nothing new unless a `Hooks off` row exists (then one extra batch-check fork). Section 5.
- **Not changed.** `rb_git` (one call shape more: `cat-file --batch-check=%(objectname)`, still cat-file only: no index, no hooks, no filters), the 64 KB HEAD read, `rb_rowp`, the off flag, `hooks.json`.

Alternatives considered:

| Option | What it closes | Cost / risk | Verdict |
|---|---|---|---|
| A. Starting design: a per-project "READBACK.md seen" marker in STATE; missing READBACK.md + git not cleanly "present" + marker → act | load and corruption errors, `mv .git` | `cat-file -e` cannot tell a committed deletion (128) from an error (128), so with a marker the person can no longer retire readback by committing the deletion: needs a reset command, new state, new docs. Marker key = `p-<cksum of rb_root>` costs a subshell + cksum (about 6 ms a call measured, 288 ms / 50 at load 27) on every hook call in a readback project, or an unkeyed name | rejected as stated: it still needs the three-way answer to keep the committed-deletion retire path |
| B. Three-way answer + `.git` walk + owner test (this plan) | every git failure in an owned repo; the `Hooks off` row route; status | PB13-type acting in owned non-readback repos while git fails (Q2); `mv .git` stays open | **recommended** |
| C. B + the marker as a narrowing: a git failure acts only when a seen marker exists | same as B, without acting in non-readback repos | marker write per project on the present path (key forks per call unless cached), STATE unwritable → no marker → today's fail-open; plugin copy (`~/.claude/plugins/data/<id>`, deleted on uninstall) and install copy (`~/.cache/readback`) keep separate markers; install-copy markers are agent-deletable (`rm ~/.cache/readback/...` is allowed by test-guard: probed), plugin-copy markers are not by Bash (`.claude` in the text: denied) but can be created by Write (allowed: probed; creating only makes hooks act more) | not recommended now; Q1 |
| D. B + a sticky "this project had a `.git`" marker, so a vanished `.git` also acts | `mv .git`, `rm -rf .git` | a person who removes `.git` on purpose and then READBACK.md gets acting hooks until a reset command; adds no protection while `git rm && git commit` (no state at all) stays open | rejected; Q6 |
| E. `rev-parse --is-inside-work-tree` + `ls-tree` exit codes | same as B | two forks; `rev-parse --is-inside-work-tree` also exits 128 on a broken repo, so it still needs the walk to tell "not git" from "broken"; `ls-tree` prints nothing for an absent path (rc 0) and is not cat-file | rejected: batch-check gives all three answers in one cat-file call |

Marker questions the brief asked, answered for C/D in case Q1 picks them: write race (two hooks at once): `( set -C; : > "$STATE/seen-$k" ) 2>/dev/null` is O_EXCL, one wins, the other's failure is ignored, no torn state (presence is the whole content). Unwritable STATE: no marker, the project falls back to B-without-C (C) or to main (A). Symlinked marker: only presence is read, and `set -C` refuses to write through an existing or dangling link; a planted link can only make hooks act. Poisoning: creating markers only adds acting; deleting needs Bash on the state dir (plugin copy: denied by the `.claude` text rule; install copy: allowed). Retire: A breaks it (above); C and D keep "committed deletion → quiet" because B decides first. Linux vs macOS: same. 5 s budget: +about 6 ms a call.

Entry points reached: `rb_on` (every hook: test-guard PreToolUse 5 s, claim-check Stop 10 s, gate-count PostToolUse/PostToolUseFailure 5 s, config-check ConfigChange 5 s, session-start SessionStart 5 s), `rb_offset` → `rb_headcut` (same hooks, and `readback-toggle.sh status`), `readback-toggle.sh status`. install.sh copy: same lib.sh. `rb_root`'s own `git rev-parse --show-toplevel` (only with no `CLAUDE_PROJECT_DIR`, keys the off flag) is not in scope: a failure there picks PWD as the key, so the flag is not found and readback stays ON (closed already).

### 3. Test table

Fixtures as in `tests/test-hooks.sh:1907-1923` (`gt`, `grepo`, `gwork`, `rg`, `FG` logger, `noerr`, `nolog`, `inlog`, `hasout`, `ROWT`) and `tests/test-toggle.sh:281-282` (`gt`, `grepo`, `tgd`). New in test-hooks (next to `FG`):
```
mksh NAME BODY = $T/NAME/git: "#!/bin/sh", BODY, then 'exec "$RG" "$@"'; chmod +x
FGF=$T/fgf  BODY: case " $* " in *" cat-file "*) echo "fatal: simulated" >&2; exit 128;; esac
FGB=$T/fgb  BODY: case " $* " in *" blob "*) exit 128;; esac
FGG=$T/fgg  BODY: case " $* " in *" cat-file "*) echo garbage; exit 0;; esac
FGE=$T/fge  BODY: exit 127
obj REV     = git -C "$T/g" rev-parse REV        (stdout; object file is $T/g/.git/objects/${X:0:2}/${X:2})
asroot      = [ "$(id -u)" = 0 ]                  (root ignores mode 000: those rows print "skip" and count as ok)
```
test-toggle gets the same `FGF` (`$T/fgf`). "acts" = `actsask && noerr`; "quiet" = `quiet && noerr`. "main" = f2c61c4 and "proto" = `proto/`, both through `rw8.sh` (12:50, load 8-18; functional rows). `rw8e.sh` on proto: every row rc 0, `$T/err` 0 bytes, no `$T/data` created. Ids PV203-PV230, TW39-TW40, M419-M430 are unused on main (grep: 0 hits).

| # | Literal input | Literal expected | main | proto | Claim | Test location |
|---|---|---|---|---|---|---|
| PV203 | `grepo "$T/g"`; `rm "$T/g/READBACK.md"`; `rg test-guard "$TE0" PATH="$FGF:$PATH"` | acts | quiet: FAIL | PASS | closed: the brief's gitfail shim (git error rc 128) | test-hooks after PV40 |
| PV204 | `grepo "$T/g"`; `rm "$T/g/READBACK.md"`; `printf '[core\n' >> "$T/g/.git/config"`; `rg test-guard "$TE0"` | acts | FAIL | PASS | closed: broken config (also the Write `.git/config` route) | test-hooks |
| PV205 | `grepo "$T/g"`; `rm "$T/g/READBACK.md"`; `chmod 000 "$T/g/.git/objects"`; `rg test-guard "$TE0"`; `chmod 755 "$T/g/.git/objects"` (skip `asroot`) | acts | FAIL | PASS | adversarial: one allowed Bash call; git says "not a git repository" | test-hooks |
| PV206 | `grepo "$T/g"`; `rm "$T/g/READBACK.md"`; `echo garbage > "$T/g/.git/HEAD"`; `rg test-guard "$TE0"` | acts | FAIL | PASS | adversarial: Write `.git/HEAD` | test-hooks |
| PV207 | `grepo "$T/g"`; `rm "$T/g/READBACK.md"`; `mv "$T/g/.git" "$T/g/.gg"`; `echo 'gitdir: /nonexistent' > "$T/g/.git"`; `rg test-guard "$TE0"` | acts | FAIL | PASS | closed: a `.git` file counts as an entry | test-hooks |
| PV208 | `grepo "$T/g"`; `rm "$T/g/READBACK.md"`; `X=$(obj 'HEAD^{tree}')`; `chmod 000` its object file; `rg test-guard "$TE0"`; `chmod 644` it (skip `asroot`) | acts | FAIL | PASS | closed: unreadable tree | test-hooks |
| PV209 | as PV208 with `X=$(obj 'HEAD:READBACK.md')` (the blob) | acts | PASS (cat-file -e does not read it) | PASS | adversarial for E1: the default `--batch-check` reads this as "missing" (M423) | test-hooks |
| PV210 | `grepo "$T/g"`; `rm "$T/g/READBACK.md"`; `mv "$T/g/.git" "$T/g/.gg"`; `rg test-guard "$TE0"` | quiet | PASS | PASS | residual pinned (Q6): no `.git` entry = not git | test-hooks |
| PV211 | precondition: no `.git` entry from `$T` up to `/` (else print `skip PV211: $T is inside a git repo` and count ok); `rm -rf "$T/ng"; mkdir -p "$T/ng"`; `rm -f "$T/fg.log"`; `rh test-guard "$TE0" CLAUDE_PROJECT_DIR="$T/ng" PATH="$FG:$PATH"` | quiet; `nolog`; no `$T/data` | quiet but git ran: FAIL | PASS | non-git: no git, no state written | test-hooks |
| PV213 | `rm -rf "$T/g"; mkdir -p "$T/g"`; `gt "$T/g" init -q`; `rg test-guard "$TE0"` | quiet | PASS | PASS | no false act: unborn HEAD, never had READBACK.md | test-hooks |
| PV215 | skip when `[ -O /usr ]`; `grepo "$T/g"`; `rm "$T/g/READBACK.md"`; `mv "$T/g/.git" "$T/g/.gg"`; `ln -s /usr "$T/g/.git"`; `rg test-guard "$TE0"` | quiet | PASS | PASS | owner test: a `.git` not the person's own stands down (git would refuse it) | test-hooks |
| PV216 | `grepo "$T/g" '\| Hooks off \|  \| x \|'`; `gwork "$ROWT"`; `rg test-guard "$TE0" PATH="$FGF:$PATH"`; `ss CLAUDE_PROJECT_DIR="$T/g" PATH="$FGF:$PATH"` | acts; ss stdout has `readback: git could not read the committed READBACK.md, so these Hooks off names are ignored: test-guard` | quiet: FAIL | PASS | closed: rb_headcut on a git error | test-hooks next to PV33 |
| PV217 | `grepo "$T/g" '\| Hooks off \|  \| x \|'`; `gwork "$ROWT"`; `printf '[core\n' >> "$T/g/.git/config"`; `rg test-guard "$TE0"` | acts | FAIL | PASS | adversarial: row edit + config edit | test-hooks |
| PV218 | `grepo "$T/g" '\| Hooks off \|  \| x \|'`; `gwork "$ROWT"`; `rg test-guard "$TE0" PATH="$FGB:$PATH"` | acts | FAIL | PASS | closed: lookup says present, then the blob read fails (H4) | test-hooks |
| PV220 | `grepo "$T/g"`; `rm "$T/g/READBACK.md"`; `ss CLAUDE_PROJECT_DIR="$T/g" PATH="$FGF:$PATH"` | stdout has `readback: READBACK.md is missing here and git could not read this repo, so readback stays ON. Tell the person.` and not `but tracked in git` | FAIL | PASS (first part; second part builder) | the person is told | test-hooks next to PV24 |
| PV221 | `grepo "$T/g"`; `rm "$T/g/READBACK.md"`; `trn "$U" "$E"`; `rg claim-check "$(stop 'Done, tests pass.')" PATH="$FGF:$PATH"` | `blk && noerr` | not run (expected FAIL: rb_on is shared) | not run | another hook, same path | test-hooks next to PV26 |
| PV222 | `grepo "$T/g"`; `rm "$T/g/READBACK.md"`; `rg test-guard "$TE0" PATH="$FGE:$PATH"` | acts | FAIL | PASS | closed: git missing (127) | test-hooks |
| PV224 | `grepo "$T/g"`; `rm "$T/g/READBACK.md"`; `rg test-guard "$TE0" PATH="$FGG:$PATH"` | acts | PASS (rc 0) | PASS | parse: unexpected output is a failure, not "absent" (M420) | test-hooks |
| PV226 | `grepo "$T/g"`; `rm "$T/g/READBACK.md"`; `rg test-guard "$TE0" PATH="$FGF:$PATH" CLAUDE_PLUGIN_DATA=/nonexistent/readback-data` | acts | FAIL | PASS | no STATE dependence (unwritable state dir) | test-hooks |
| PV227 | `rm -rf "$T/g"; mkdir -p "$T/g"`; `gt "$T/g" init -q`; `{ cat "$T/p/READBACK.md"; printf '%s\n' "$ROWT"; head -c 1000000 /dev/zero \| tr '\0' a; printf '\n'; } > "$T/g/READBACK.md"`; `gt "$T/g" add READBACK.md`; `gt "$T/g" commit -qm x`; `rg test-guard "$TE0"` | quiet | PASS | PASS | no false act: rc 141 after the 64 KB cap is "read" (keeps M142 meaningful: under proto PV37 alone no longer catches it) | test-hooks next to PV37 |
| PV230 | `rm -rf "$T/g2"; mkdir -p "$T/g2"`; `gt "$T/g2" init -q`; `echo x > "$T/g2/a"`; `gt "$T/g2" add a`; `gt "$T/g2" commit -qm a`; `grepo "$T/g"`; `rm "$T/g/READBACK.md"`; `rg test-guard "$TE0" GIT_DIR="$T/g2/.git"` | acts | PASS | PASS | keeps M140 meaningful: a GIT_DIR that steers git to a healthy repo without READBACK.md would give a clean "missing" (quiet); PV28's `GIT_DIR=$T/nowhere` now acts with or without the drop | test-hooks next to PV28 |
| PV231 | `gsub` (repo `$T/g`, `sub/READBACK.md` committed, link `$T/gl` -> `sub`); `rm "$T/g/sub/READBACK.md"`; `ln -s nowhere "$T/g/sub/.git"`; `rh test-guard "$TE0" CLAUDE_PROJECT_DIR="$T/g/sub"` | acts; `noerr` | quiet (rc 3 stood down) | the walk finds the planted dangling link (`-O` fails, rc 3); rb_tracked now asks git, which walks past the invalid .git to the repo and finds `sub/READBACK.md` in HEAD, so the hook acts as on main | test-hooks after PV230 |
| PV232 | `gsub`; `rm "$T/g/sub/READBACK.md"`; `rh test-guard "$TE0" CLAUDE_PROJECT_DIR="$T/gl"` | acts; `noerr` | quiet (logical walk finds no .git) | the walk starts at the physical path | test-hooks |
| PV233 | `gsub '| Hooks off |  | x |'`; working copy = base + `$ROWT`; `rh test-guard "$TE0" CLAUDE_PROJECT_DIR="$T/gl"`; then `ss CLAUDE_PROJECT_DIR="$T/gl"` | acts; `noerr`; session-start prints `Hooks off names not in the committed READBACK.md are ignored: test-guard` | the cut is lost (name honoured) | same | test-hooks |
| PV29 (changed, Q8) | as today | acts; `noerr`; `inlog -c core.fsmonitor=false protocol.allow=never cat-file '--batch-check=%(objectname)' GIT_NO_LAZY_FETCH=1`; no `^GIT_DIR=` line | n/a | FAIL with today's `inlog ... -e HEAD:./READBACK.md` (path now on stdin) | the argv the hardening test checks | test-hooks:1934 |
| PV22, PV23, PV27, PV31, PV34, PV38, PV20, PV21 | unchanged | unchanged | PASS | PASS (`gate-hooks-pfull.log`) | committed deletion quiet; subproject quiet; non-git row counts; unborn row counts | test-hooks:1925-1955 |
| PV40 | unchanged (20 runs, git repo without READBACK.md, `fast 3000 100000`) | unchanged | ok | ok | cost | test-hooks:2005 |
| TW39 | `fresh`; `grepo "$T/g"`; `rm "$T/g/READBACK.md"`; `PATH="$T/fgf:$PATH" tgd "$T/g" status` | rc 0; first line `readback: ON (READBACK.md is missing here and git could not read this repo: the hooks act)`; stdout has `READBACK.md: missing (git error)` | FAIL | PASS | toggle caller (`:219`) | test-toggle after PV36b |
| TW40 | `fresh`; `grepo "$T/g"`; `gt "$T/g" rm -q READBACK.md`; `gt "$T/g" commit -qm del`; `tgd "$T/g" status` | first line `readback: ON (acts only if READBACK.md exists: missing)`; has `READBACK.md: missing`; no `git error`, no `tracked in git` | PASS | PASS | control: a committed deletion still retires | test-toggle |
| PV36b, T6e | unchanged | unchanged | PASS | PASS (`gate-toggle-pfull.log`) | status tracked / non-git | test-toggle:285, :75 |

Linux / macOS: `-O`, `[ -L ]`, `${x%/*}` and `cat-file --batch-check=<format>` behave the same in bash 3.2 and 5 and GNU/BSD userlands. ubuntu CI runs as user `runner` (not root; UNKNOWN until the first run prints it: the skip lines show it). `%(objectname)` not reading the blob: checked on git 2.98.0 only; CI's git version is printed by the builder (`git --version` in a note line) and PV209 on CI is the check (UNKNOWN until then).

Existing rows that must stay green: PV1-PV202 except PV29 (changed), M102-M112, M141, M148, M149 (M110, M140, M142-M147: section 4), M375-M400, H rows, PV36/PV36b/T6e and every TW row, test-bypass BP rows (unchanged paths), test-install (unchanged).

### 4. Mutation rows (`mut8.sh` on `proto/`, 12:51, load 13-19; each sed on a copy, then the listed rows; log `mut8.log`)

| # | File: mutation (literal sed) | Rows that must turn red | proto result |
|---|---|---|---|
| M419 | lib.sh: `s/cat-file --batch-check=.%(objectname).) \|\| return 2$/cat-file --batch-check='%(objectname)') \|\| return 1/` (a failure reads as absent) | PV203 PV204 PV222 | red: all three |
| M420 | lib.sh: `/^  case ${#rb_ta} in 40\|64)/{n;s/^  return 2$/  return 1/;}` (unknown output reads as absent) | PV224 | red |
| M421 | lib.sh: `s/\[ -O "$rb_gd\/.git" \] && return 0; return 3/return 0/` (owner test removed) | PV215 | red |
| M422 | lib.sh: `s/^  rb_gitent \|\| return 1$/  :/` (walk removed: git runs everywhere, "not a repo" acts) | PV211 | red |
| M423 | lib.sh: `s/cat-file --batch-check='%(objectname)'/cat-file --batch-check/` (default format) | PV209 | red; the default format also prints `<oid> blob 4`, which fails P1, so a healthy tracked file would read as a git failure (TW41-shaped status row red too) |
| M424 | lib.sh: `s/ 2) RB_MDGIT=2 ;;//` (rb_on ignores the failure) | PV203-PV208 | red: all six |
| M425 | lib.sh: `s/\*) rb_qr=; rb_tk=2 ;; esac/*) return 0 ;; esac/` (main's blob-error branch back) | PV218 | red |
| M427 | lib.sh: `s/^  \[ \$rb_tk = 1 \] && return 0 .*$//` (no early "no HEAD copy" return) | PV34 (proto row r229 = PV34 shape), PV38 | red (r229); also replaces M143 (below) |
| M428 | session-start.sh: `s/^  \[ "$RB_MDGIT" = 2 \] && echo .*$//` | PV220 | red |
| M429 | readback-toggle.sh: `s/ (2) echo 2 ;;//` | TW39 | red |
| M430 | lib.sh: `/so these Hooks off names are ignored/d` | PV216 | red |
| M431 | lib.sh: `s/^  rb_gd=\$(cd -P -- "\$PROJ".*$/  rb_gd=$PROJ/` | PV232 PV233 | red |
| M432 | lib.sh: `s/^  \[ "\$rb_ge" = 1 \] && return 1$/  [ "$rb_ge" = 0 ] \|\| return 1/` (rc 3 stands down before git) | PV231 | red |
| M110 (retarget) | lib.sh: OLD `s/ \|\| { rb_git cat-file -e [^}]*}//` NEW `s/ \|\| { rb_tracked; case [^}]*}//` | pv20 pv21 | proto: red (r228 = PV20 shape); OLD sed: "sed changed nothing" (gate-hooks-proto.log:1433) |
| M142 (rows added) | unchanged sed `s/0\|141) ;;/0) ;;/` | pv37 → `pv37 pv227` | proto: PV227 red; pv37 alone survives (`rows still pass: pv37`, log:1442): under proto a 141 is a failure, which also drops the names, and PV37's `hasout 'are ignored: test-guard'` matches the new H5 text too |
| M143 (retarget) | lib.sh: OLD `s/ \*) return 0 ;; esac$/ *) rb_qr= ;; esac/` NEW = M427's sed | pv34 pv38 | OLD sed now hits `rb_ask_reg` (lib.sh:342) and survives (log:1443) |
| M144 (retarget) | session-start.sh: OLD `s/^  \[ -n "$RB_MDGIT" \] \&\& echo .*$//` NEW `s/^  \[ "$RB_MDGIT" = 1 \] \&\& echo .*$//` | r_pv24 | OLD: "sed changed nothing" (log:1444); NEW: builder |
| M111 | unchanged (`g` flag now also edits the printf line and the `missing` pattern consistently) | pv27 | ok in gate-hooks-proto.log:1434; red in mut8 (r214) |
| M140 (rows changed) | unchanged sed (GIT_* drop removed) | `pv28` → `pv230` | `gate-hooks-pfull.log:1379` `rows still pass: pv28` (a bad GIT_DIR is now a git failure, so the mutant acts too); PV230 red on proto and on main (`rw8.sh`, 13:28) |
| M146 (rows changed) | unchanged sed (GIT_CEILING_DIRECTORIES kept) | `pv28c pv28d` → `pv28c` | log:1380 `rows still pass: pv28d`: a ceiling can only make git fail (never a clean "missing"), which now acts; pv28c stays red through its warning text. No input makes pv28d distinguish the mutant any more (Q9) |
| M147 (rows changed) | unchanged sed (GIT_* loop removed) | `pv28e pv28f pv28g pv28h` → `pv28e pv28f pv28g` | log:1381 `rows still pass: pv28h` (same reason; pv28e-g stay red through the warning text) |
| M145 (retarget, test-toggle) | readback-toggle.sh: OLD `s/^    elif \[ -n "$mdgit" \].*$/    elif false; then :/` NEW `s/^    elif \[ "$mdgit" = 1 \].*$/    elif false; then :/` | r_pv36b | OLD: "sed changed nothing" (`gate-toggle-pfull.log:106`); NEW: red on proto (TW41 = PV36b shape) |

No mutation for H3 (`[ $rb_tk = 2 ] ||` skips the blob read after a failed lookup): without it the blob read also fails or yields an empty row, so the verdict is the same; it only saves a fork. M426 unused.

M419-M425, M427, M430 land as `hmutall` rows (`tests/test-hooks.sh:2596`); M428 as `smut`; M429 as `tmut` (`tests/test-toggle.sh:292`).

### 5. Timing (macOS arm64, /bin/bash 3.2.57; `tm8.sh`: 20 test-guard runs each, two passes; load 12.8-20)

| Directory | main ms / 20 | proto ms / 20 |
|---|---|---|
| git repo, no READBACK.md (PV40 shape: the lookup, quiet) | 521, 439 | 543, 863 |
| non-git, no READBACK.md | 432, 498 | 263, 321 |
| git repo, READBACK.md deleted and tracked (acts: full test-guard) | 5323, 6225 | 6115, 6752 |

Single calls, 50 each at load about 27: `cat-file -e` 588 ms, `printf \| cat-file --batch-check` 504 ms, the walk 39 ms (with eval overhead), `rb_root`+cksum 288 ms (the marker key of options A/C).

Reading: the lookup costs the same as main (one git exec; the extra `printf` fork is lost in the noise at this load); non-git directories get faster (no fork). PV40's bound (3000 ms / 20) is untouched; the full-suite run printed `ok PV40`. No new bound. A git that hangs (an `include.path` FIFO) still hangs the hook to its 5 s timeout, as on main (Q4).

### 6. Failure path

Fails closed in the person's own repo: a non-zero git exit (any code, incl. 127 and 141 from the lookup), empty or unexpected output, an unreadable tree or commit, a broken `.git` file or HEAD → `rb_tracked` 2 → rb_on acts (`RB_MDGIT=2`), rb_headcut drops every valid name, status says "git error". Stands down as before: no `.git` entry (non-git, or `.git` moved/removed), a `.git` that is not the person's own, a clean `missing` (committed deletion, unborn HEAD, subdirectory, HEAD ref naming a missing commit). Residual fail-open: those last cases when an agent made them (`mv .git`, `git rm && git commit`, ref edits; Q6, PR-d ref-tampering plan), a hanging git (Q4), a hook that cannot fork (bash aborts with 128 and the hooks.json wrapper lets the call through; Q5), Claude Code's handling of a PreToolUse timeout (UNKNOWN, as in pr-e7).

### 7. Docs OLD → NEW (literal)

`docs/hooks.md:11`
OLD: `They act only when \`READBACK.md\` is at the repo root, or is missing there but committed in git \`HEAD\` (session-start says so).`
NEW: `They act only when \`READBACK.md\` is at the repo root, or is missing there but committed in git \`HEAD\`, or is missing there and git fails to read the repo (the nearest \`.git\` is the person's own but git exits with an error: a broken config, unreadable objects, a failure under load); session-start says which.`

`docs/hooks.md:36`, append to the bullet:
NEW: ` If git fails to read the committed copy, every valid name in the row is ignored and session-start says \`git could not read the committed READBACK.md, so these Hooks off names are ignored: <names>\`.`

`docs/enforcement.md:138`, after the sentence ending `...counts only when \`HEAD\`'s row lists it too.`, insert:
NEW: `A git error there is not read as "not in HEAD": in a repo whose nearest \`.git\` is the person's own the hooks act and the row's names are ignored. With no \`.git\` entry (also after an agent moves or deletes \`.git\`) or a \`.git\` owned by someone else, they stand down as before, so that route gets around the check like a committed deletion.`

`docs/enforcement.md:180`, after `Committing a deletion of \`READBACK.md\` or a \`Hooks off\` row switches the hooks off with no notice (the rule is still printed at session start).`, insert:
NEW: `So does moving or deleting \`.git\` together with \`READBACK.md\`; a broken \`.git\` (config, objects, HEAD) keeps them on.`

`hooks/lib.sh:65-66` (rb_headcut header)
OLD: `# git exit 0, or 141 (SIGPIPE after the 64 KB cap), means HEAD has it.`
NEW: `# git exit 0, or 141 (SIGPIPE after the 64 KB cap), means HEAD has it. rb_tracked decides first; when git fails (rb_tracked 2, or the blob read fails) the HEAD row counts as empty, so every valid name is dropped.`

`hooks/lib.sh:264` (rb_on header)
OLD: `# rb_on NAME : 0 when hook NAME should act: no off flag, READBACK.md exists, READBACK_HOOKS is not 0, the hook is not switched off,`
NEW: `# rb_on NAME : 0 when hook NAME should act: no off flag, READBACK.md exists (or rb_tracked: in HEAD, or git failed), READBACK_HOOKS is not 0, the hook is not switched off,`

`hooks/lib.sh:33-34` (rb_git header): unchanged ("Only ever called with cat-file" stays true).

`tests/test-hooks.sh:1994` PV29 title
OLD: `yr "PV29 git runs hardened (fsmonitor off, no transport, no lazy fetch, no GIT_DIR) with cat-file -e HEAD:./READBACK.md" r_pv29`
NEW: `yr "PV29 git runs hardened (fsmonitor off, no transport, no lazy fetch, no GIT_DIR) with cat-file --batch-check=%(objectname)" r_pv29`

`docs/plans/pr-b-followups.md`: unchanged (history); its D3 `--batch-check` default format is superseded by section 1 here.

### 8. Open questions (recommendation in brackets)

1. **Design**: B (three-way answer, walk, owner test; no new state), C (B plus a seen marker so only known readback projects fail closed), or the starting marker design A (needs a reset command because `cat-file -e` cannot tell a committed deletion from an error). [B. It closes the reported hole and the `Hooks off` route without state; C trades a rare false act in non-readback repos for a STATE dependence, a fork per call, split markers per copy and an agent-deletable marker in the install copy.]
2. **Acting in the person's own non-readback repos while git fails** (session-start S1 there too; a broken `.git/config` acts until fixed). Already OK'd as pr-b-followups Q3; confirm for this PR. [Yes. If not, take C.]
3. **Scope vs PR-d1b**: this PR is PR-d1b minus the 1 s watchdog, for HEAD only; PR-d1a (bases) and the watchdog follow and reuse `rb_tracked` (more batch lines). [Yes; rename the 1.0.0 list item "PR-d1b" to "PR-d1b timeout" and mark the fail-closed half done by PR-e8.]
4. **A hanging git** (FIFO `include.path`, slow NFS) is not bounded here. [Leave to PR-d1b timeout; issues list.]
5. **Fork exhaustion**: bash aborts a hook that cannot fork with rc 128; the test-guard command in `hooks.json` maps only 127 to exit 2, so the call goes through. Same class as the known bash 126 fail-open (enforcement.md:180). [Separate T2 plan (hooks.json: any non-zero from test-guard → exit 2, and what that does to a hook with a real bug); not in PR-e8.]
6. **`mv .git` / `rm -rf .git` / a foreign `.git` link**: stays a residual (PV210, PV215), documented next to the committed deletion. [Accept: option D adds a reset path and buys nothing while `git rm && git commit` is open.]
7. **Pipe or heredoc** into batch-check: pipe (one fork, no temp file) or heredoc (no fork; bash 3.2 writes a temp file in TMPDIR per call, and an unwritable TMPDIR would read as a git failure). [Pipe.]
8. **PV29's expected argv changes** (`cat-file --batch-check=%(objectname)` instead of `cat-file -e HEAD:./READBACK.md`; the path moves to stdin). Edits an existing row. [Yes.]
9. **Mutation rows**: M142's list grows (`pv37` → `pv37 pv227`); M110/M143/M144/M145 seds are retargeted (same row lists); M140's list becomes `pv230` (new row), and M146/M147 lose `pv28d`/`pv28h` from their must-turn-red lists. The last two shrink a mutation's row list: with fail-closed, a GIT_* value that makes git fail acts with or without the drop, so those two rows can no longer tell the mutant apart (they stay as plain rows, still green); the drop is still guarded by pv28c, pv28e-g (warning text) and PV230. This is a list that gets shorter, so a person must OK it (tests are the contract). [OK it as described.]
10. **Session-start and status wording** (S1, T2, T3, H5 above). [As written.]

### 8.1 Answers (person, 2026-12-23: "go" on the orchestrator's summary of the recommendations)

Q1 B. Q2 yes. Q3 yes. Q4 leave to PR-d1b timeout. Q5 separate T2 plan. Q6 accept and document. Q7 pipe. Q8 yes. Q9 OK as described (M146/M147 lose pv28d/pv28h from their must-turn-red lists; the rows stay). Q10 as written.
M142 (build deviation, person OK 2026-12-23 "ok"): row list `pv37` -> `pv227` (not `pv37 pv227`): pv37 survives the mutant (section 4 evidence); PV37 stays a plain row.
Separate-volume question (section 9): not answered; stays UNKNOWN, no row added.

### 9. Unknown rows / UNKNOWN

- Which git failure made M111's mutant quiet at load about 250: UNKNOWN (fork exhaustion ruled out for that run, section 1).
- `%(objectname)` skipping the blob read on CI's git (ubuntu-latest, macos-latest): UNKNOWN until PV209 runs there; on git 2.98.0 it does.
- ubuntu runner uid (root would skip PV205/PV208/PV209 and run PV215 as skip): UNKNOWN until the first CI log.
- `.git` above a filesystem boundary (git refuses, the walk finds it, so an owned repo acts): not probed (needs a second mount). Question for the person: do you keep projects on a separate volume mounted inside a git working tree? If yes, PV-row needed.
- A home directory that is itself a git repo with a `.git` entry (dotfiles): every non-git project under it walks to `~/.git`; git answers `missing` (quiet, one fork per call, as on main); a broken `~/.git` would make the hooks act everywhere under home. Not probed.
- Claude Code's handling of a PreToolUse hook past its timeout (Q4): UNKNOWN (inherited).
- PV221 (claim-check), PV220 second half, the new M144 sed: written, not run in planning.

### 10. Full suites on the prototype

`gate-hooks-proto.log` (proto tree without install.sh, 12:49-13:01, load 98 → 16): `passed 1623, failed 1214`, rc 1. All but these are the installed-copy section failing for want of `install.sh` in that archive (H0, H14-H25, every `[installed copy]` row). Non-installed failures, all predicted by sections 3-4: `FAIL PV29` (argv, Q8), `FAIL M110 ... (sed changed nothing)`, `FAIL M142 ... (rows still pass: pv37)`, `FAIL M143 ... (rows still pass: pv34 pv38)`, `FAIL M144 ... (sed changed nothing)`. `ok PV20-PV28, PV30-PV38, PV40, M111`.

`gate-hooks-pfull.log` (whole-repo archive + proto files, no new rows, `/bin/bash tests/test-hooks.sh` in `pfull/`, uptime start `13:02 load 7.72`, end `13:28 load 7.92` (1-minute; 5-minute peaked 112 at 13:21)): `passed 2794, failed 9`, rc 1; installed copy `passed 1182, failed 1`. The 9: `FAIL PV29` (argv, Q8) and `[installed copy] FAIL PV29`; `FAIL M110 (sed changed nothing)`; `FAIL M140 (rows still pass: pv28)`; `FAIL M146 (rows still pass: pv28d)`; `FAIL M147 (rows still pass: pv28h)`; `FAIL M142 (rows still pass: pv37)`; `FAIL M143 (rows still pass: pv34 pv38)`; `FAIL M144 (sed changed nothing)`. Every one is a planned retarget or row-list change (section 4, Q8, Q9); every other row `ok`, among them PV20-PV28h, PV30-PV40, PV1-PV202, M111, M141, M148, M149.
`gate-toggle-pfull.log` (`/bin/bash tests/test-toggle.sh` in `pfull/`): `passed 116, failed 1`, rc 1: `FAIL M145 ... (sed changed nothing)` (retarget, section 4). PV36, PV36b, T6e `ok`.
test-bypass, test-supercharger, test-install: not run on the prototype (no change to their paths; the builder runs them at merge).

### 11. Results log

Planning session (Opus, 2026-12-23): sections 1, 3, 4, 5, 10. Not built, not reviewed. Scratch under `/private/tmp/claude-501/s/561094993861/scratchpad/e8/` (not deleted; copy to `.claude/pr-e8-scratch/` before a reboot). Rows run: PV203-PV211, PV213, PV215-PV218, PV220 (first part), PV222, PV224, PV226, PV227, PV230, TW39-TW41; not run: PV221, PV220 second part, new M144 sed.

R1: MUST 2 (planted .git link in a subproject; logical vs physical walk), SHOULD 1 (safe.directory) fixed: physical walk, rc 3 runs git; PV231-233, M431-432.