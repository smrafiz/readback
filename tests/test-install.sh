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

# dry run writes nothing
out=$(run --project "$P" --agents --dry-run 2>&1)
if [ -z "$(ls -A "$P")" ] && [ -z "$(ls -A "$T/cfg")" ]; then ok "dry-run writes nothing"; else bad "dry-run writes nothing"; fi
has "dry-run prints actions" "$out" "would copy"

# install
run --project "$P" >/dev/null 2>&1
check "install: rule" test -f "$P/.claude/rules/readback.md"
check "install: skill" test -f "$P/.claude/skills/readback-plan/SKILL.md"
check "install: tier template copy" test -f "$P/.claude/skills/readback-tier/PROJECT.md"
check "install: READBACK.md created" test -f "$P/READBACK.md"
check "install: manifest" test -f "$P/.claude/.readback-installed"
nocheck "install: no .agents without --agents" test -e "$P/.agents"
nocheck "install: real user config untouched (cfg empty)" test -e "$T/cfg/rules"
nocheck "install: no temp files left behind" sh -c "ls $P/.claude/rules/*.tmp.* "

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
