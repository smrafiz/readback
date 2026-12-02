#!/usr/bin/env bash
# Tests for scripts/readback-toggle.sh. Temp HOME, config dir and projects; never touches the real ones.
set -u
ROOT=$(cd -- "$(dirname -- "$0")/.." && pwd -P)
T=$(mktemp -d "${TMPDIR:-/tmp}/readback-tg.XXXXXX") || exit 1
trap 'chmod -R u+w "$T" 2>/dev/null; rm -rf "$T"' EXIT
PASS=0; FAIL=0
BASH_BIN=${BASH:-bash}
TG=$ROOT/scripts/readback-toggle.sh
HM=$T/home; CF=$T/cfg
mkdir -p "$HM" "$CF"

ok() { PASS=$((PASS+1)); echo "ok   $1"; }
bad() { FAIL=$((FAIL+1)); echo "FAIL $1"; }
yr() { if "$2"; then ok "$1"; else bad "$1"; fi; }
mkproj() { mkdir -p "$1"; : > "$1/READBACK.md"; }
phys() { (cd -P "$1" && pwd -P); }
fkey() { k=$(printf '%s' "$1" | cksum); printf '%s' "${k%% *}"; }
mkproj "$T/p"; mkdir -p "$T/p/sub"; P=$(phys "$T/p")
CWD=$P
# tg ARGS : the script from CWD, no CLAUDE_PROJECT_DIR; sets OUT and RC. tgd DIR ARGS : with CLAUDE_PROJECT_DIR=DIR
tg() { OUT=$(cd "$CWD" && env -u CLAUDE_PROJECT_DIR $XE HOME="$HM" CLAUDE_CONFIG_DIR="$CF" "$BASH_BIN" "$TG" "$@" 2>&1); RC=$?; }
tgd() { d=$1; shift; OUT=$(cd "$CWD" && env CLAUDE_PROJECT_DIR="$d" HOME="$HM" CLAUDE_CONFIG_DIR="$CF" "$BASH_BIN" "$TG" "$@" 2>&1); RC=$?; }
XE=
fresh() { rm -rf "$CF"; mkdir -p "$CF"; chmod 755 "$HM"; CWD=$P; XE=; }
nflags() { n=0; for f in "$CF"/readback-off/p-*; do [ -e "$f" ] || [ -L "$f" ] && n=$((n+1)); done; echo $n; }
firstline() { IFS= read -r l < "$1"; printf '%s' "$l"; }
# hook DIR : the test-guard hook for project DIR on a test-weakening edit; prints its output
PL='{"tool_name":"Edit","tool_input":{"file_path":"/x/tests/test_a.py","old_string":"assert x","new_string":"pass"}}'
hook() { printf '%s' "$PL" | env HOME="$HM" CLAUDE_CONFIG_DIR="$CF" CLAUDE_PROJECT_DIR="$1" CLAUDE_PLUGIN_DATA="$T/data" $HE "$BASH_BIN" "$ROOT/hooks/test-guard.sh" 2>/dev/null; }
HE=
acts() { case $(hook "$1") in *'"permissionDecision":"ask"'*) return 0 ;; esac; return 1; }
has() { case $OUT in *"$1"*) return 0 ;; esac; return 1; }
find_n() { find "$1" 2>/dev/null | wc -l | tr -d ' '; }

r_t1() { fresh; before=$(find_n "$P"); tg off; [ $RC = 0 ] && f=$CF/readback-off/p-$(fkey "$P") && [ -f "$f" ] && [ "$(wc -l < "$f" | tr -d ' ')" = 1 ] && [ "$(firstline "$f")" = "$P" ] && [ "$(find_n "$P")" = "$before" ]; }
r_t2() { fresh; tg off; r1=$RC; tg off; [ $r1 = 0 ] && [ $RC = 0 ] && [ "$(nflags)" = 1 ] && has "readback: already OFF (this project)"; }
r_t3() { fresh; tg off; tg on; r1=$RC; o1=$OUT; n1=$(nflags); tg on; [ $r1 = 0 ] && [ "$n1" = 0 ] && [ $RC = 0 ] && has "readback: already ON (this project)"; }
r_t4() { fresh; tg off --global; [ $RC = 0 ] && [ -f "$CF/readback-off/global" ] && [ "$(nflags)" = 0 ]; }
r_t5() { fresh; tg off; tg off --global; tg on --global; [ $RC = 0 ] && [ ! -e "$CF/readback-off/global" ] && [ "$(nflags)" = 1 ]; }
r_t6a() { fresh; tg status; [ $RC = 0 ] && [ "$(printf '%s\n' "$OUT" | head -1)" = "readback: ON" ] && has "READBACK.md: present"; }
r_t6b() { fresh; tg off; tg status; [ $RC = 0 ] && has "readback: OFF (this project)" && ! has "OFF (all projects)"; }
r_t6c() { fresh; tg off --global; tg status; [ $RC = 0 ] && has "readback: OFF (all projects)" && ! has "OFF (this project)"; }
r_t6d() { fresh; tg off; tg off --global; tg status; [ $RC = 0 ] && has "readback: OFF (this project)" && has "readback: OFF (all projects)"; }
r_t6e() { fresh; mkdir -p "$T/q"; CWD=$T/q; tg status; [ $RC = 0 ] && has "readback: ON (acts only if READBACK.md exists: missing)" && has "READBACK.md: missing"; }
r_t7a() { fresh; XE=READBACK_HOOKS=0; tg status; [ $RC = 0 ] && has "READBACK_HOOKS=0: hooks off" && [ "$(printf '%s\n' "$OUT" | head -1)" != "readback: ON" ]; }
r_t7b() { fresh; mkdir -p "$T/p7"; printf '| Item | v | e |\n|---|---|---|\n| Hooks off | claim-check | x |\n' > "$T/p7/READBACK.md"; CWD=$(phys "$T/p7"); tg status
  [ $RC = 0 ] && has "Hooks off row: claim-check" && ! has "READBACK_HOOKS=0" && [ "$(printf '%s\n' "$OUT" | head -1)" != "readback: ON" ]; }
r_t7c() { fresh; mkdir -p "$T/p7"; printf '| Item | v | e |\n|---|---|---|\n| Hooks off | claim-check | x |\n' > "$T/p7/READBACK.md"; CWD=$(phys "$T/p7"); XE=READBACK_HOOKS=0; tg status
  [ $RC = 0 ] && has "READBACK_HOOKS=0: hooks off" && has "Hooks off row: claim-check"; }
r_t8() { fresh; ok8=1
  for a in "" "sideways" "off --bogus" "status --global --bogus"; do tg $a; { [ $RC = 2 ] && has "usage"; } || ok8=0; done
  [ $ok8 = 1 ] && [ ! -e "$CF/readback-off" ]; }
r_t9() { [ "$(id -u)" = 0 ] && return 0; fresh; chmod 555 "$CF"; tg off; r=$RC; o=$OUT; chmod 755 "$CF"; [ $r = 1 ] && case $o in *"$CF"*) true ;; *) false ;; esac && [ ! -e "$CF/readback-off" ]; }
r_t10() { good=1
  for name in "a b" 'a"b'; do fresh; mkproj "$T/$name"; pp=$(phys "$T/$name"); CWD=$pp
    acts "$pp" || good=0; tg off; [ $RC = 0 ] || good=0; acts "$pp" && good=0
    tg on; acts "$pp" || good=0
  done; [ $good = 1 ]; }
r_t11() { fresh; mkdir -p "$T/elsewhere"; rm -rf "$T/elsewhere"/*; ln -s "$T/elsewhere" "$CF/readback-off"; tg off; r1=$RC; tg off --global; r2=$RC; tg on; r3=$RC
  [ $r1 = 1 ] && [ $r2 = 1 ] && [ $r3 = 1 ] && [ -z "$(ls -A "$T/elsewhere")" ]; }
r_t12() { fresh; OUT=$(cd "$P" && env -u HOME -u CLAUDE_CONFIG_DIR -u CLAUDE_PROJECT_DIR "$BASH_BIN" "$TG" off 2>&1); RC=$?; [ $RC = 1 ] && has "no config dir"; }
r_t13() { fresh; mkproj "$T/p2"; p2=$(phys "$T/p2"); tg off; acts "$p2" && ! acts "$P"; }
r_t14() { fresh; CWD=$P/sub; tg off; [ $RC = 0 ] && [ -f "$CF/readback-off/p-$(fkey "$P")" ] && [ "$(nflags)" = 1 ] && ! acts "$P"; }
r_t15() { fresh; ln -sfn "$P" "$T/L"; CWD=$P; tg off; CWD=$T/L; tg off; r1=$OUT; n1=$(nflags); CWD=$P; tgd "$P/" off; r2=$OUT; n2=$(nflags)
  [ "$n1" = 1 ] && [ "$n2" = 1 ] && case $r1$r2 in *"already OFF"*"already OFF"*) true ;; *) false ;; esac; }
r_t16() { fresh; tg off; CWD=$P/sub; tg on; r=$RC; CWD=$P; [ $r = 0 ] && [ "$(nflags)" = 0 ] && acts "$P"; }
NK=$T/nocks; mkdir -p "$NK"
nock() { ! ( PATH=$NK; command -v cksum >/dev/null 2>&1 ); }
for t in awk basename cat cut date dirname env find git grep head id ls mkdir mktemp mv rm sed sleep sort tail tr uniq wc; do p=$(command -v $t) && ln -sf "$p" "$NK/$t"; done
r_t17() { nock || return 1; fresh; XE=PATH=$NK; tg off; r=$RC; o=$OUT; XE=
  [ $r = 1 ] && case $o in *cksum*) true ;; *) false ;; esac && [ "$(nflags)" = 0 ] && [ ! -e "$CF/readback-off/global" ] &&
  { tg off; HE=PATH=$NK; acts "$P"; r2=$?; HE=; [ $r2 = 0 ]; }; }
r_t18() { fresh; CFS=$CF; CF="$T/c fg"; rm -rf "$CF"; mkdir -p "$CF"; tg off; r1=$RC; tg status; r2=$RC; s=$OUT; tg on; r3=$RC; n=$(nflags); CF=$CFS
  [ $r1 = 0 ] && [ $r2 = 0 ] && [ $r3 = 0 ] && [ "$n" = 0 ] && case $s in *"readback: OFF (this project)"*) true ;; *) false ;; esac; }
r_t19() { fresh; mkdir -p "$CF/readback-off/p-$(fkey "$P")"; tg off; r1=$RC; tg status; s=$OUT; tg on; r3=$RC
  [ $r1 = 1 ] && [ $r3 = 1 ] && acts "$P" && case $s in *"flag is not a regular file"*) true ;; *) false ;; esac; }
r_t20() { fresh; i=0
  while [ $i -lt 20 ]; do
    if [ $((i % 2)) = 0 ]; then ( cd "$P" && env -u CLAUDE_PROJECT_DIR HOME="$HM" CLAUDE_CONFIG_DIR="$CF" "$BASH_BIN" "$TG" off >/dev/null 2>&1 ) &
    else ( cd "$P" && env -u CLAUDE_PROJECT_DIR HOME="$HM" CLAUDE_CONFIG_DIR="$CF" "$BASH_BIN" "$TG" on >/dev/null 2>&1 ) & fi
    i=$((i+1))
  done; wait
  n=$(find_n "$CF/readback-off"); f=$CF/readback-off/p-$(fkey "$P")
  if [ -f "$f" ]; then [ "$n" = 2 ] && [ "$(firstline "$f")" = "$P" ]; else [ "$n" = 1 ]; fi; }
r_t20b() { grep -q 'mktemp "\$D/.tmp' "$TG" && grep -q 'mv -f "\$tmp"' "$TG"; }
r_t21() { fresh; tg off --global; [ $RC = 0 ] && has "this also silences sessions that are already running"; }
r_t22() { fresh; tg off; [ "$(ls -l "$TG" | cut -c1-4)" = "-rwx" ] && [ ! -e "$P/.claude" ] && [ "$(ls -A "$P")" = "READBACK.md
sub" ]; }
r_t23() { fresh; mkproj "$T/p3"; p3=$(phys "$T/p3"); mkdir -p "$p3/in/deep"; mkdir -p "$CF/readback-off"; printf '%s\n' "$p3/in" > "$CF/readback-off/p-1"; CWD=$p3/in/deep; tg on; [ $RC = 0 ] && [ ! -e "$CF/readback-off/p-1" ]; }
r_t24() { command -v dash >/dev/null 2>&1 || return 0; fresh; OUT=$(cd "$P" && env -u CLAUDE_PROJECT_DIR HOME="$HM" CLAUDE_CONFIG_DIR="$CF" dash "$TG" status 2>&1); [ $? = 0 ] && has "readback:"; }
r_s1a() { fresh; tg off --global; tg on; o=$OUT; r=$RC; tg status; [ $r = 0 ] && [ "$o" = "readback: still OFF (all projects flag is set): run /readback-on --global" ] && has "readback: OFF (all projects)" && [ -f "$CF/readback-off/global" ]; }
r_s1b() { fresh; tg off; tg off --global; tg on --global; [ $RC = 0 ] && [ "$OUT" = "readback: still OFF (this project flag is set): run /readback-on" ] && [ "$(nflags)" = 1 ] && [ ! -e "$CF/readback-off/global" ]; }
r_s2a() { fresh; mkproj "$P/pkg"; pk=$(phys "$P/pkg"); CWD=$pk; tg off; r=$RC; o=$OUT; rm -rf "$P/pkg"
  [ $r = 0 ] && case $o in *"project: $pk"*"warning: $P also has READBACK.md. If Claude Code was started there, run /readback-off from $P."*) true ;; *) false ;; esac; }
r_s2b() { fresh; tg off; [ $RC = 0 ] && has "project: $P" && ! has "warning:"; }
# T25: a copy of the toggle with no hooks beside it (plugin / --no-hooks layout); the project ships its own lib.sh
r_t25() { fresh; mkdir -p "$CF/scripts"; cp "$TG" "$CF/scripts/readback-toggle.sh"; rm -f "$T/mark25"
  p25=$T/p25; rm -rf "$p25"; mkproj "$p25"; mkdir -p "$p25/.claude/hooks/readback"; printf ': > "%s/mark25"\n' "$T" > "$p25/.claude/hooks/readback/lib.sh"
  OUT=$(cd "$p25" && env -u CLAUDE_PROJECT_DIR HOME="$HM" CLAUDE_CONFIG_DIR="$CF" "$BASH_BIN" "$CF/scripts/readback-toggle.sh" status 2>&1); RC=$?
  [ $RC = 0 ] && [ ! -e "$T/mark25" ] && has "hooks: not found"; }
# T26: project install, toggle in .claude/scripts and hooks in .claude/hooks/readback: status still finds them
r_t26() { fresh; p26=$T/p26; rm -rf "$p26"; mkproj "$p26"; p26=$(phys "$p26"); mkdir -p "$p26/.claude/scripts" "$p26/.claude/hooks/readback"
  cp "$TG" "$p26/.claude/scripts/readback-toggle.sh"; cp "$ROOT/hooks/lib.sh" "$p26/.claude/hooks/readback/lib.sh"
  OUT=$(cd "$p26" && env -u CLAUDE_PROJECT_DIR HOME="$HM" CLAUDE_CONFIG_DIR="$CF" "$BASH_BIN" "$p26/.claude/scripts/readback-toggle.sh" status 2>&1); RC=$?
  [ $RC = 0 ] && has "hooks: $p26/.claude/scripts/../hooks/readback/lib.sh"; }

yr "T1 off: one flag file with the project path, nothing created in the project" r_t1
yr "T2 off twice: already OFF, one file" r_t2
yr "T3 on after off, then on again: file gone, already ON" r_t3
yr "T4 off --global: global flag only" r_t4
yr "T5 on --global leaves the project flag" r_t5
yr "T6a status, no flag: ON and READBACK.md present" r_t6a
yr "T6b status, project flag: OFF (this project)" r_t6b
yr "T6c status, global flag: OFF (all projects)" r_t6c
yr "T6d status, both flags: both lines" r_t6d
yr "T6e status, no READBACK.md: ON (acts only if READBACK.md exists: missing)" r_t6e
yr "T7a status with READBACK_HOOKS=0 names the env var" r_t7a
yr "T7b status with a Hooks off row names the row" r_t7b
yr "T7c env var and row are separate reasons" r_t7c
r_v22() { fresh; printf '{"hooks":{"x":"/x/hooks/test-integrity-guard.sh #supercharger"}}' > "$CF/settings.json"; tg status; [ $RC = 0 ] && has "readback: ON" && ! has "Supercharger covers:"; }
yr "V22 status prints no Supercharger covers line, even with a registered guard" r_v22
yr "T8 no arg, a bad command, a bad option: exit 2 with usage, nothing written" r_t8
yr "T9 read-only config dir: exit 1, message names it, no flag" r_t9
yr "T10 project paths with a space and a double quote" r_t10
yr "T11 readback-off is a symlink: exit 1, nothing written through it" r_t11
yr "T12 no HOME and no CLAUDE_CONFIG_DIR: exit 1, no config dir" r_t12
yr "T13 flag for one project, the hook acts in another" r_t13
yr "T14 off from a subdirectory: the same key as from the root, the hook stands down" r_t14
yr "T15 a symlink to the project and a trailing slash give the same flag file" r_t15
yr "T16 on from a subdirectory removes the flag, the hook acts again" r_t16
yr "T17 no cksum on PATH: off exits 1 naming cksum, nothing written; the hook ignores the project flag" r_t17
yr "T18 config path with a space: off, status, on" r_t18
yr "T19 project flag is a directory: off and on exit 1, the hook acts, status says so" r_t19
yr "T20 concurrent off and on: one clean state, no partial file" r_t20
yr "T20b writes go through a temp file and mv" r_t20b
yr "T21 off --global warns about running sessions" r_t21
yr "T22 the script is executable and writes nothing in the project" r_t22
yr "T23 on removes a flag stored for a parent of the current directory" r_t23
yr "T24 status runs under dash without crashing (skipped when dash is missing)" r_t24
yr "S1a global off, project on: still OFF (all projects) line, status still OFF, flag kept" r_s1a
yr "S1b project off + global off, on --global: still OFF (this project) line, project flag kept" r_s1b
yr "S2a nested READBACK.md: off prints project: and warns naming the parent" r_s2a
yr "S2b off without a parent READBACK.md: project line, no warning" r_s2b
yr "T25 status does not source lib.sh from the cwd" r_t25
yr "T26 project install: status still finds its hooks" r_t26

# each rule must fail with its line cut out: a copy of scripts/ and hooks/ with one edit
MR=$T/mut; rm -rf "$MR"; mkdir -p "$MR"; cp -R "$ROOT/scripts" "$ROOT/hooks" "$MR/"
tmut() { # tmut NAME SED_EXPR ROW_FN
  name=$1; expr=$2; fn=$3
  sed "$expr" "$ROOT/scripts/readback-toggle.sh" > "$MR/scripts/readback-toggle.sh"
  if cmp -s "$ROOT/scripts/readback-toggle.sh" "$MR/scripts/readback-toggle.sh"; then bad "$name (sed changed nothing)"; return; fi
  TG=$MR/scripts/readback-toggle.sh
  if "$fn"; then bad "$name (row still passes without the rule)"; else ok "$name"; fi
  TG=$ROOT/scripts/readback-toggle.sh
}
tmut "X1 mut: a symlinked flag directory is used" 's/^not_through_link() .*$/not_through_link() { :; }/' r_t11
tmut "X2 mut: an empty key is written" 's/^      \[ -n "$KEY" \] || die .*$//' r_t17
tmut "X3 mut: a directory in the flag path is not refused" 's/^      not_odd "$F"$//' r_t19
tmut "X4 mut: on removes nothing" 's/rm -f "$f" 2>\/dev\/null || die/: || die/' r_t3
tmut "X5 mut: the project root is not physical" 's/(cd -P "$rb_d" 2>\/dev\/null && pwd -P)/(cd "$rb_d" 2>\/dev\/null && pwd)/' r_t15
tmut "X6 mut: already OFF is not detected" 's/if plain "$F" && \[ "$(first_line "$F")" = "$ROOT" \]; then/if false; then/' r_t2
tmut "X7 mut: global warning dropped" 's/^      echo "this also silences.*$//' r_t21
tmut "X8 mut: no parent scan" 's/case "$PWD\/" in "$p"\/\*) ;; \*) continue ;; esac/continue/' r_t23
[ "$(id -u)" = 0 ] || tmut "X9 mut: no config dir not refused" 's/^\[ -n "$CFG" \] || die .*$//' r_t12
tmut "X10 mut: on ignores the global flag" 's/^    if plain "$G"; then echo "readback: still OFF.*$/    if false; then :/' r_s1a
tmut "X11 mut: on --global ignores the project flag" 's/^      if \[ -n "$KEY" \] && plain "$F" && .*$/      if false; then/' r_s1b
tmut "X12 mut: no parent warning" 's/^    if \[ -f "$pp\/READBACK.md" \]; then$/    if false; then/' r_s2a
tmut "X13 mut: no project line" 's/^  echo "project: $ROOT"$/  :/' r_s2b
tmut "X14 mut: cwd lib.sh candidate back" 's|"$CFG/hooks/readback/lib.sh"; do|"$CFG/hooks/readback/lib.sh" ./.claude/hooks/readback/lib.sh; do|' r_t25

echo "passed $PASS, failed $FAIL"
[ "$FAIL" -eq 0 ]
