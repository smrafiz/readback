#!/usr/bin/env bash
# Tests for install.sh. Uses a temp HOME and CLAUDE_CONFIG_DIR; never touches the real ones.
set -u
ROOT=$(cd -- "$(dirname -- "$0")/.." && pwd -P)
T=$(mktemp -d "${TMPDIR:-/tmp}/readback-test.XXXXXX") || exit 1
trap 'chmod -R u+w "$T" 2>/dev/null; rm -rf "$T"' EXIT
PASS=0; FAIL=0
BASH_BIN=${BASH:-bash}

ok() { PASS=$((PASS+1)); echo "ok   $1"; }
bad() { FAIL=$((FAIL+1)); echo "FAIL $1"; }
check() { # check NAME CMD...
  name=$1; shift
  if "$@" >/dev/null 2>&1; then ok "$name"; else bad "$name"; fi
}
nocheck() { name=$1; shift; if "$@" >/dev/null 2>&1; then bad "$name"; else ok "$name"; fi; }
has() { # has NAME TEXT PATTERN
  case $2 in *"$3"*) ok "$1";; *) bad "$1";; esac
}
hasnot() {
  case $2 in *"$3"*) bad "$1";; *) ok "$1";; esac
}
same() { # same NAME FILE EXPECTED_CONTENT
  if [ -f "$2" ] && [ "$(cat "$2")" = "$3" ]; then ok "$1"; else bad "$1"; fi
}

run() { # run ARGS... (isolated HOME and config dir, interpreter = the one running this test)
  HOME=$T/home CLAUDE_CONFIG_DIR=$T/cfg "$BASH_BIN" "$ROOT/install.sh" "$@"
}
mkdir -p "$T/home" "$T/cfg" "$T/outside"
P=$T/proj; mkdir -p "$P"

# shipped copy of the template next to the skill matches the human-facing one
check "skill template copy matches templates/PROJECT.md" cmp -s "$ROOT/templates/PROJECT.md" "$ROOT/skills/readback-tier/PROJECT.md"
for f in "$ROOT"/skills/*/SKILL.md; do check "under 60 lines: ${f#"$ROOT"/}" test "$(wc -l < "$f")" -lt 60; done
check "rule: tests are not weakened" grep -q "never delete, skip, loosen or hard-code a test" "$ROOT/rules/readback.md"
check "rule: done cites an exit code" grep -q "cites the command and exit code" "$ROOT/rules/readback.md"
check "rule: loop breaker" grep -q "Two failed attempts at the same gate" "$ROOT/rules/readback.md"
check "probes: test-integrity list" grep -q "^Test-integrity probe list" "$ROOT/skills/readback-review/PROBES.md"
check "tier: test-integrity selector" grep -q "test-integrity: step 6 applies, or an existing test file loses lines" "$ROOT/skills/readback-tier/SKILL.md"
check "brief: request and callers lines" sh -c "grep -q '^Request: ' '$ROOT/skills/readback-review/SKILL.md' && grep -q '^Callers outside the diff: ' '$ROOT/skills/readback-review/SKILL.md'"
check "triage: PR summary" grep -q "^## PR summary" "$ROOT/skills/readback-triage/SKILL.md"
check "plan: saved to a file" grep -q "Save the plan to a file" "$ROOT/skills/readback-plan/SKILL.md"
check "init skill: never overwrite" grep -q "never overwrite" "$ROOT/skills/readback-init/SKILL.md"
check "init skill: confirm" grep -q "confirm" "$ROOT/skills/readback-init/SKILL.md"
check "template: new dependency row" grep -q "^| New dependency check |" "$ROOT/templates/PROJECT.md"
sel="git diff -U0 --diff-filter=MD <base> -- <test paths> | grep -E '^-([^-]|$)'"
check "tier: test-integrity selector command" grep -qF "$sel" "$ROOT/skills/readback-tier/SKILL.md"
S=$(mktemp -d "${TMPDIR:-/tmp}/readback-sel.XXXXXX")
sg() { git -C "$S" -c user.name=t -c user.email=t@t -c commit.gpgsign=false "$@"; }
sg init -q; mkdir "$S/tests"; printf 'assert x == 1\n' > "$S/tests/a.py"; sg add -A; sg commit -q -m base; base=$(sg rev-parse HEAD)
fires() { git -C "$S" diff -U0 --diff-filter=MD "$base" -- tests | grep -qE '^-([^-]|$)'; }
printf 'assert y\n' > "$S/tests/new.py"; sg add -A
nocheck "selector: new test file alone does not fire" fires
printf 'assert x\n' > "$S/tests/a.py"
check "selector: loosened assertion fires" fires
rm -rf "$S"

# dry run writes nothing
out=$(run --project "$P" --agents --dry-run 2>&1)
if [ -z "$(ls -A "$P")" ] && [ -z "$(ls -A "$T/cfg")" ]; then ok "dry-run writes nothing"; else bad "dry-run writes nothing"; fi
has "dry-run prints actions" "$out" "would copy"

# install
run --project "$P" >/dev/null 2>&1
check "install: rule" test -f "$P/.claude/rules/readback.md"
check "install: skill" test -f "$P/.claude/skills/readback-plan/SKILL.md"
check "install: init skill" test -f "$P/.claude/skills/readback-init/SKILL.md"
check "install: tier template copy" test -f "$P/.claude/skills/readback-tier/PROJECT.md"
check "install: review probe lists" test -f "$P/.claude/skills/readback-review/PROBES.md"
check "install: READBACK.md created" test -f "$P/READBACK.md"
check "install: manifest" test -f "$P/.claude/.readback-installed"
nocheck "install: no .agents without --agents" test -e "$P/.agents"
nocheck "install: real user config untouched (cfg empty)" test -e "$T/cfg/rules"
nocheck "install: no temp files left behind" sh -c "ls $P/.claude/rules/.readback.* "

# manifest holds relative paths only
mf=$(cat "$P/.claude/.readback-installed")
hasnot "manifest has no temp dir path" "$mf" "$T"
hasnot "manifest has no home path" "$mf" "$T/home"
nocheck "manifest has no absolute path" grep -q "$(printf '\t')/" "$P/.claude/.readback-installed"
has "manifest lists the rule" "$mf" "rules/readback.md"

# idempotent
out=$(run --project "$P" 2>&1)
hasnot "re-run copies nothing" "$out" "copied  "
has "re-run reports identical" "$out" "identical"
has "re-run keeps READBACK.md" "$out" "exists, kept"
dups=$(sort "$P/.claude/.readback-installed" | uniq -d | wc -l | tr -d ' ')
if [ "$dups" = 0 ]; then ok "manifest has no duplicates"; else bad "manifest has no duplicates"; fi

# READBACK.md is never overwritten
echo "mine" > "$P/READBACK.md"; run --project "$P" --force >/dev/null 2>&1
check "READBACK.md survives --force" grep -qx mine "$P/READBACK.md"

# edited file: skipped without --force
echo "local edit" >> "$P/.claude/rules/readback.md"
out=$(run --project "$P" 2>&1)
has "edited file reported skipped" "$out" "differs, skipped"
check "edited file kept without --force" grep -q "local edit" "$P/.claude/rules/readback.md"
nocheck "no backup without --force" sh -c "ls $P/.claude/rules/readback.md.bak.* "

# --force: backup and replace; a second backup in the same second does not collide
run --project "$P" --force >/dev/null 2>&1
check "--force replaces file" cmp -s "$ROOT/rules/readback.md" "$P/.claude/rules/readback.md"
check "--force leaves a backup with the edit" sh -c "grep -q 'local edit' $P/.claude/rules/readback.md.bak.*"
echo "second edit" >> "$P/.claude/rules/readback.md"
run --project "$P" --force >/dev/null 2>&1
nb=$(ls "$P"/.claude/rules/readback.md.bak.* | wc -l | tr -d ' ')
if [ "$nb" = 2 ]; then ok "two backups kept, none overwritten"; else bad "two backups kept, none overwritten ($nb)"; fi

# --agents
run --project "$P" --agents >/dev/null 2>&1
check "--agents copies skills to .agents/skills" test -f "$P/.agents/skills/readback-review/SKILL.md"

# uninstall keeps edited files
echo "keep me" >> "$P/.claude/skills/readback-plan/SKILL.md"
run --project "$P" --uninstall --dry-run >/dev/null 2>&1
check "uninstall dry-run removes nothing" test -f "$P/.claude/skills/readback-tier/SKILL.md"
run --project "$P" --uninstall >/dev/null 2>&1
nocheck "uninstall removes unedited rule" test -e "$P/.claude/rules/readback.md"
nocheck "uninstall removes unedited agents skill" test -e "$P/.agents/skills/readback-review/SKILL.md"
check "uninstall keeps edited file" grep -q "keep me" "$P/.claude/skills/readback-plan/SKILL.md"
check "uninstall keeps READBACK.md" test -f "$P/READBACK.md"
check "uninstall keeps a manifest for kept files" test -f "$P/.claude/.readback-installed"

# corrupt manifest: nothing outside the target is ever removed
P3=$T/proj3; mkdir -p "$P3"
run --project "$P3" >/dev/null 2>&1
echo victim > "$T/outside/victim.txt"; echo victim > "$P3/victim.txt"; echo victim > "$P3/.claude/victim.txt"
printf 'claude\t../../outside/victim.txt\nclaude\t../victim.txt\nclaude\t/%s\nclaude\tskills/readback-x/../../../victim.txt\nclaude\tvictim.txt\nclaude\tskills/other/SKILL.md\nagents\trules/readback.md\n%s\t%s\n' "${T#/}/outside/victim.txt" "$T/outside/victim.txt" "x" > "$P3/.claude/.readback-installed"
out=$(run --project "$P3" --uninstall 2>&1); rc=$?
check "corrupt manifest: .. entry spared" test -f "$T/outside/victim.txt"
check "corrupt manifest: ../ entry inside project spared" test -f "$P3/victim.txt"
check "corrupt manifest: non-readback entry spared" test -f "$P3/.claude/victim.txt"
check "corrupt manifest: rule kept (agents root rejects rules/)" test -f "$P3/.claude/rules/readback.md"
has "corrupt manifest: rejects reported" "$out" "rejected manifest entry"
if [ "$rc" -ne 0 ]; then ok "corrupt manifest: non-zero exit"; else bad "corrupt manifest: non-zero exit"; fi
# traversal that would pass the content check: the same bytes exist at both resolved paths
mkdir -p "$T/c/proj"; cp -R "$ROOT" "$T/c/readback"
echo same > "$T/c/victim.txt"; echo same > "$T/victim.txt"
HOME=$T/home CLAUDE_CONFIG_DIR=$T/cfg "$BASH_BIN" "$T/c/readback/install.sh" --project "$T/c/proj" >/dev/null 2>&1
printf 'claude\t../../victim.txt\n' > "$T/c/proj/.claude/.readback-installed"
HOME=$T/home CLAUDE_CONFIG_DIR=$T/cfg "$BASH_BIN" "$T/c/readback/install.sh" --project "$T/c/proj" --uninstall >/dev/null 2>&1
check "traversal entry with matching bytes: outside file survives" test -f "$T/c/victim.txt"

# legacy manifest with an absolute dst
printf '%s\tskills/readback-plan/SKILL.md\n' "$T/outside/victim.txt" > "$P3/.claude/.readback-installed"
run --project "$P3" --uninstall >/dev/null 2>&1
check "absolute dst in manifest: outside file survives" test -f "$T/outside/victim.txt"

# symlinks at the destination are never written through, even with --force
P4=$T/proj4; mkdir -p "$P4/.claude/rules" "$P4/.claude/skills"
ln -s "$T/outside/new.txt" "$P4/.claude/rules/readback.md"
out=$(run --project "$P4" --force 2>&1)
nocheck "dangling symlink: outside path not created" test -e "$T/outside/new.txt"
has "dangling symlink: reported" "$out" "ERROR: symlink"
echo precious > "$T/outside/exist.txt"
rm "$P4/.claude/rules/readback.md"; ln -s "$T/outside/exist.txt" "$P4/.claude/rules/readback.md"
run --project "$P4" --force >/dev/null 2>&1
same "symlink to existing file: untouched with --force" "$T/outside/exist.txt" precious
nocheck "symlink to existing file: no backup written outside" sh -c "ls $T/outside/exist.txt.bak.* "
mkdir -p "$T/outside/skdir"; rm -rf "$P4/.claude/skills"; ln -s "$T/outside/skdir" "$P4/.claude/skills"
run --project "$P4" --force >/dev/null 2>&1
if [ -z "$(ls -A "$T/outside/skdir")" ]; then ok "symlinked parent dir: nothing written through it"; else bad "symlinked parent dir: nothing written through it"; fi

# refuses own clone and anything inside it
nocheck "refuses the readback clone (--project)" run --project "$ROOT"
nocheck "refuses a directory inside the clone" run --project "$ROOT/skills"
out=$(cd "$ROOT" && HOME=$T/home CLAUDE_CONFIG_DIR=$T/cfg "$BASH_BIN" ./install.sh 2>&1)
has "refuses the readback clone (default PWD)" "$out" "refusing"
nocheck "refuses a user config dir inside the clone" env HOME="$T/home" CLAUDE_CONFIG_DIR="$ROOT/x" "$BASH_BIN" "$ROOT/install.sh" --user

# default project = PWD
P2=$T/proj2; mkdir -p "$P2"
(cd "$P2" && HOME=$T/home CLAUDE_CONFIG_DIR=$T/cfg "$BASH_BIN" "$ROOT/install.sh" >/dev/null 2>&1)
check "default project is PWD" test -f "$P2/.claude/rules/readback.md"

# target with spaces
P6="$T/dir with space"; mkdir -p "$P6"
run --project "$P6" --agents >/dev/null 2>&1
check "target with spaces: rule" test -f "$P6/.claude/rules/readback.md"
check "target with spaces: agents skill" test -f "$P6/.agents/skills/readback-tier/PROJECT.md"
run --project "$P6" --uninstall >/dev/null 2>&1
nocheck "target with spaces: uninstall" test -e "$P6/.claude/rules/readback.md"

# CDPATH must not redirect cd
mkdir -p "$T/cdp/sub" "$P2/sub"
(cd "$P2" && CDPATH=$T/cdp HOME=$T/home CLAUDE_CONFIG_DIR=$T/cfg "$BASH_BIN" "$ROOT/install.sh" --project sub >/dev/null 2>&1)
check "CDPATH: install lands in the real ./sub" test -f "$P2/sub/.claude/rules/readback.md"
nocheck "CDPATH: decoy dir untouched" test -e "$T/cdp/sub/.claude"

# invoked through a symlink
ln -s "$ROOT/install.sh" "$T/link-install"
P7=$T/proj7; mkdir -p "$P7"
HOME=$T/home CLAUDE_CONFIG_DIR=$T/cfg "$BASH_BIN" "$T/link-install" --project "$P7" >/dev/null 2>&1
check "symlinked install.sh finds the clone" test -f "$P7/.claude/skills/readback-plan/SKILL.md"

# user scope uses CLAUDE_CONFIG_DIR and ~/.agents
run --user --agents >/dev/null 2>&1
check "--user installs rule into CLAUDE_CONFIG_DIR" test -f "$T/cfg/rules/readback.md"
check "--user installs skills into CLAUDE_CONFIG_DIR" test -f "$T/cfg/skills/readback-triage/SKILL.md"
check "--user --agents uses HOME/.agents/skills" test -f "$T/home/.agents/skills/readback-triage/SKILL.md"
nocheck "--user writes no READBACK.md under HOME" test -e "$T/home/READBACK.md"
run --user --uninstall >/dev/null 2>&1
nocheck "--user uninstall removes the rule" test -e "$T/cfg/rules/readback.md"
nocheck "--user uninstall removes the agents skill" test -e "$T/home/.agents/skills/readback-triage/SKILL.md"

# uninstall exits non-zero when a removal fails, and keeps the entry
if [ "$(id -u)" != 0 ]; then
  P8=$T/proj8; mkdir -p "$P8"
  run --project "$P8" >/dev/null 2>&1
  chmod a-w "$P8/.claude/skills/readback-plan"
  run --project "$P8" --uninstall >/dev/null 2>&1; rc=$?
  chmod u+w "$P8/.claude/skills/readback-plan"
  if [ "$rc" -ne 0 ]; then ok "uninstall: failed rm gives non-zero exit"; else bad "uninstall: failed rm gives non-zero exit"; fi
  check "uninstall: failed entry stays in manifest" grep -q "readback-plan/SKILL.md" "$P8/.claude/.readback-installed"
fi

# --- clone-target checks: every spelling refuses, writes nothing, and uninstall deletes nothing
C=$T/c2; mkdir -p "$C"; cp -R "$ROOT" "$C/readback"
CI=$C/readback/install.sh
mkdir -p "$C/readback/x/rules"; cp "$C/readback/rules/readback.md" "$C/readback/x/rules/readback.md"
printf 'claude\trules/readback.md\n' > "$C/readback/x/.readback-installed"
ln -s "$C/readback" "$C/lnk"
spell_test() { # spell_test NAME CONFIGDIR [CWD]
  sn=$1; sd=$2; sw=${3:-$T}
  rm -rf "$C/readback/y"
  out=$(cd "$sw" && HOME=$T/home CLAUDE_CONFIG_DIR=$sd "$BASH_BIN" "$CI" --user 2>&1); src=$?
  if [ "$src" -ne 0 ]; then ok "$sn: install refused"; else bad "$sn: install refused"; fi
  has "$sn: says refusing" "$out" "refusing"
  nocheck "$sn: nothing written (y)" test -e "$C/readback/y"
  (cd "$sw" && HOME=$T/home CLAUDE_CONFIG_DIR=$sd "$BASH_BIN" "$CI" --user --uninstall >/dev/null 2>&1)
  check "$sn: uninstall deleted nothing" test -f "$C/readback/x/rules/readback.md"
}
spell_test "symlinked config dir pointing at the clone" "$C/lnk/x"
spell_test "trailing slash" "$C/readback/x/"
spell_test "relative config dir from inside the clone" "./x" "$C/readback"
spell_test "dot-dot spelling" "$C/readback/skills/../x"
spell_test "missing dir under the clone" "$C/readback/y"
case $C in
  /private/tmp/*) if [ -L /tmp ]; then spell_test "/tmp spelling of a /private/tmp path" "/tmp/${C#/private/tmp/}/readback/x"; fi ;;
esac
# a symlinked ~/.claude that resolves inside the clone is refused; one that resolves elsewhere is allowed
mkdir -p "$T/home2" "$T/dotfiles"; ln -s "$C/readback/x" "$T/home2/.claude"
out=$(HOME=$T/home2 "$BASH_BIN" "$CI" --user 2>&1)
has "HOME/.claude symlink into the clone is refused" "$out" "refusing"
rm "$T/home2/.claude"; ln -s "$T/dotfiles" "$T/home2/.claude"
HOME=$T/home2 "$BASH_BIN" "$CI" --user >/dev/null 2>&1
check "HOME/.claude symlink to elsewhere is allowed" test -f "$T/dotfiles/rules/readback.md"
# trailing slash on an allowed config dir is not a false refusal
mkdir -p "$T/cfg-ok"
HOME=$T/home CLAUDE_CONFIG_DIR="$T/cfg-ok/" "$BASH_BIN" "$ROOT/install.sh" --user >/dev/null 2>&1
check "trailing slash on a normal config dir installs" test -f "$T/cfg-ok/rules/readback.md"

# --- checks that only the check can satisfy: the bytes at the target match the shipped file
mkdir -p "$C/proj"
HOME=$T/home CLAUDE_CONFIG_DIR=$T/cfg "$BASH_BIN" "$CI" --project "$C/proj" >/dev/null 2>&1
cp "$C/readback/skills/readback-plan/SKILL.md" "$T/victim-a"; cp "$T/victim-a" "$C/victim-a"
printf 'claude\tskills/readback-plan/../../../../victim-a\n' > "$C/proj/.claude/.readback-installed"
HOME=$T/home CLAUDE_CONFIG_DIR=$T/cfg "$BASH_BIN" "$CI" --project "$C/proj" --uninstall >/dev/null 2>&1
check "dot-dot rel with matching bytes: outside file survives" test -f "$C/victim-a"
# (b) skill dir is a symlink to an outside dir holding an identical SKILL.md
P9=$T/proj9; mkdir -p "$P9"; run --project "$P9" >/dev/null 2>&1
mkdir -p "$T/outside/plandir"; cp "$ROOT/skills/readback-plan/SKILL.md" "$T/outside/plandir/SKILL.md"
rm -rf "$P9/.claude/skills/readback-plan"; ln -s "$T/outside/plandir" "$P9/.claude/skills/readback-plan"
out=$(run --project "$P9" --uninstall 2>&1)
check "symlinked skill dir at uninstall: outside file survives" test -f "$T/outside/plandir/SKILL.md"
has "symlinked skill dir at uninstall: reported" "$out" "symlink in path"
# (c) manifest is a symlink / a directory
P10=$T/proj10; mkdir -p "$P10"; run --project "$P10" >/dev/null 2>&1
printf 'claude\trules/readback.md\n' > "$T/outside/man.txt"; cp "$T/outside/man.txt" "$T/outside/man.orig"
rm "$P10/.claude/.readback-installed"; ln -s "$T/outside/man.txt" "$P10/.claude/.readback-installed"
run --project "$P10" --uninstall >/dev/null 2>&1; rc=$?
check "manifest symlink at uninstall: outside file unchanged" cmp -s "$T/outside/man.txt" "$T/outside/man.orig"
check "manifest symlink at uninstall: rule kept" test -f "$P10/.claude/rules/readback.md"
if [ "$rc" -ne 0 ]; then ok "manifest symlink at uninstall: non-zero"; else bad "manifest symlink at uninstall: non-zero"; fi
rm -rf "$P10/.claude/rules"
run --project "$P10" >/dev/null 2>&1; rc=$?
check "manifest symlink at install: outside file unchanged" cmp -s "$T/outside/man.txt" "$T/outside/man.orig"
nocheck "manifest symlink at install: nothing copied first" test -e "$P10/.claude/rules/readback.md"
if [ "$rc" -ne 0 ]; then ok "manifest symlink at install: non-zero"; else bad "manifest symlink at install: non-zero"; fi
P11=$T/proj11; mkdir -p "$P11/.claude/.readback-installed"
out=$(run --project "$P11" 2>&1); rc=$?
if [ "$rc" -ne 0 ]; then ok "manifest is a directory: install non-zero"; else bad "manifest is a directory: install non-zero"; fi
has "manifest is a directory: ERROR printed" "$out" "ERROR: manifest path is a directory"
nocheck "manifest is a directory: nothing copied" test -e "$P11/.claude/rules/readback.md"
run --project "$P11" --uninstall >/dev/null 2>&1; rc=$?
if [ "$rc" -ne 0 ]; then ok "manifest is a directory: uninstall non-zero"; else bad "manifest is a directory: uninstall non-zero"; fi

# --- manifest write failures exit non-zero (permission based, skipped as root)
if [ "$(id -u)" != 0 ]; then
  P12=$T/proj12; mkdir -p "$P12"; run --project "$P12" >/dev/null 2>&1
  mv "$P12/.claude/.readback-installed" "$T/man.saved"
  chmod a-w "$P12/.claude"
  run --project "$P12" >/dev/null 2>&1; rc=$?
  chmod u+w "$P12/.claude"
  if [ "$rc" -ne 0 ]; then ok "unwritable manifest at install: non-zero"; else bad "unwritable manifest at install: non-zero"; fi
  rm -f "$P12/.claude/.readback-installed"
  run --project "$P12" >/dev/null 2>&1
  echo edit >> "$P12/.claude/rules/readback.md"
  chmod a-w "$P12/.claude"
  run --project "$P12" --uninstall >/dev/null 2>&1; rc=$?
  chmod u+w "$P12/.claude"
  if [ "$rc" -ne 0 ]; then ok "unwritable manifest at uninstall rewrite: non-zero"; else bad "unwritable manifest at uninstall rewrite: non-zero"; fi
fi

# --- manifest is written per file, tolerates a missing final newline, rejects CR lines, prints them sanitized
P13=$T/proj13; mkdir -p "$P13"; run --project "$P13" >/dev/null 2>&1
n=$(wc -l < "$P13/.claude/.readback-installed" | tr -d ' ')
if [ "$n" -ge 6 ]; then ok "manifest lists every installed file"; else bad "manifest lists every installed file ($n)"; fi
printf 'claude\trules/readback.md' > "$P13/.claude/.readback-installed"
run --project "$P13" --uninstall >/dev/null 2>&1
nocheck "manifest without final newline: entry still processed" test -e "$P13/.claude/rules/readback.md"
run --project "$P13" >/dev/null 2>&1
printf 'claude\trules/readback.md\r\n' > "$P13/.claude/.readback-installed"
out=$(run --project "$P13" --uninstall 2>&1)
check "CR line in manifest: file kept" test -f "$P13/.claude/rules/readback.md"
has "CR line in manifest: rejected" "$out" "carriage return"
case $out in *"$(printf '\r')"*) bad "CR line in manifest: output is sanitized";; *) ok "CR line in manifest: output is sanitized";; esac

# --- a full uninstall removes the empty skills dir it created
P14=$T/proj14; mkdir -p "$P14"; run --project "$P14" >/dev/null 2>&1; run --project "$P14" --uninstall >/dev/null 2>&1
nocheck "full uninstall removes empty .claude/skills" test -d "$P14/.claude/skills"

# argument handling
nocheck "unknown option fails" run --bogus
nocheck "--project without DIR fails" run --project
nocheck "--project with empty value fails" run --project ""
nocheck "--project value starting with - fails" run --project -x
nocheck "--project and --user together fail" run --project "$P" --user
nocheck "--user and --project together fail" run --user --project "$P"
nocheck "--user without HOME fails" env -u HOME CLAUDE_CONFIG_DIR="$T/cfg" "$BASH_BIN" "$ROOT/install.sh" --user

echo "passed $PASS, failed $FAIL"
[ "$FAIL" -eq 0 ]
