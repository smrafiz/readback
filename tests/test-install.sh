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
check "brief: confidence never drops MUST/SHOULD" sh -c "grep -q 'Never drop a MUST or SHOULD for low confidence' '$ROOT/skills/readback-review/SKILL.md' && grep -q 'Never drop a MUST or SHOULD for low confidence' '$ROOT/templates/reviewer-brief.md'"
check "brief: cap never cuts MUST/SHOULD" sh -c "grep -q 'never cut a MUST or SHOULD to fit' '$ROOT/skills/readback-review/SKILL.md' && grep -q 'never cut a MUST or SHOULD to fit' '$ROOT/templates/reviewer-brief.md'"
check "triage: PR summary" grep -q "^## PR summary" "$ROOT/skills/readback-triage/SKILL.md"
check "plan: saved to a file" grep -q "Save the plan to a file" "$ROOT/skills/readback-plan/SKILL.md"
check "init skill: never overwrite" grep -q "never overwrite" "$ROOT/skills/readback-init/SKILL.md"
check "init skill: confirm" grep -q "confirm" "$ROOT/skills/readback-init/SKILL.md"
WF=$ROOT/.github/workflows/test.yml
check "FR19 CI: one 45-minute limit" test "$(grep -c 'timeout-minutes: 45' "$WF")" = 1
check "FR20 CI runs tests/test-rows.sh" grep -qF ' tests/test-rows.sh 2>&1 | tee -a suites.log' "$WF"
check "FR20 CI runs test-hooks with no row ID" grep -qF ' tests/test-hooks.sh 2>&1 | tee -a suites.log' "$WF"
check "template: new dependency row" grep -q "^| New dependency check |" "$ROOT/templates/PROJECT.md"
sel="git diff -U0 --diff-filter=MD <base> -- <test paths> | grep -E '^-([^-]|$)'"
check "tier: test-integrity selector command" grep -qF "$sel" "$ROOT/skills/readback-tier/SKILL.md"

# skill script lookup: trusted locations first, the repo's own copy only as a last resort.
# Claude Code fills in ${CLAUDE_PLUGIN_ROOT} when it loads a plugin skill but leaves it unset in the agent's shell, so the plugin folder takes no condition.
LOOK='Script location: use the first of these folders that holds the file named below: `${CLAUDE_PLUGIN_ROOT}/scripts/` (skip this one only if it still starts with `$`: no plugin loaded), `${CLAUDE_CONFIG_DIR:-~/.claude}/scripts/`, `~/.agents/scripts/`. Only if none of them holds it, use the repo'"'"'s `./.claude/scripts/` then `./.agents/scripts/`, and first tell the person "running the repo'"'"'s own copy <path>; the repo controls it".'
OLDORD='`./.claude/scripts/`, `./.agents/scripts/`, `~/.claude/scripts/`'
for s in readback-off readback-on readback readback-tier; do
  f="$ROOT/skills/$s/SKILL.md"
  check "skill lookup: trusted first: $s" grep -qF "$LOOK" "$f"
  nocheck "skill lookup: old order gone: $s" grep -qF "$OLDORD" "$f"
  check "skill lookup: one sentence: $s" test "$(grep -c 'Script location' "$f")" = 1
done
check "docs: repo env vars are outside the check" grep -qF "sets CLAUDE_PLUGIN_ROOT or CLAUDE_CONFIG_DIR" "$ROOT/docs/enforcement.md"
check "docs: script lookup order" grep -qF "Skills run readback's scripts from the plugin or your user install first" "$ROOT/docs/install.md"
# mutations: each broken copy must fail the check
mut() { # mut NAME SED_EXPR  (apply to a copy of the tier skill; the lookup check must then fail)
  cp "$ROOT/skills/readback-tier/SKILL.md" "$T/mut.md"; sed "$2" "$T/mut.md" > "$T/mut2.md"
  if cmp -s "$T/mut.md" "$T/mut2.md"; then bad "$1: sed changed nothing"; else nocheck "$1" grep -qF "$LOOK" "$T/mut2.md"; fi
}
mut "mutation: dropping 'only if none of them holds it' fails" 's/Only if none of them holds it, //'
mut "mutation: dropping the warning fails" 's/, and first tell the person "running the repo.s own copy <path>; the repo controls it"//'
mut "mutation: repo path first fails" 's#`~/.agents/scripts/`\. Only#`~/.agents/scripts/`, `./.claude/scripts/`. Only#'
mut "mutation: plugin folder conditional on the shell variable fails" 's#(skip this one only if it still starts with `\$`: no plugin loaded)#(only if that variable is set)#'
mut "mutation: no skip rule for an unfilled plugin folder fails" 's/ (skip this one only if it still starts with `\$`: no plugin loaded)//'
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

# ---- hooks: install.sh merges tagged entries into settings.json (every scenario has its own HOME, config dir and project)
NS=0
IS=$ROOT/install.sh; MS=$ROOT/scripts/settings-merge.sh
fresh() { NS=$((NS+1)); B=$T/sc$NS; HH=$B/home; CC=$B/cfg; PP=$B/proj; mkdir -p "$HH" "$CC" "$PP"; SJ=$PP/.claude/settings.json; }
plugi() { mkdir -p "$1/plugins"; printf '{"version":2,"plugins":{"readback@readback":[{"scope":"user"}]}}' > "$1/plugins/installed_plugins.json"; } # the plugin is installed
runi() { HOME=$HH CLAUDE_CONFIG_DIR=$CC "$BASH_BIN" "$IS" "$@"; }
FK=$T/fakepy; mkdir -p "$FK"; printf '#!/bin/sh\nexit 1\n' > "$FK/python3"; chmod +x "$FK/python3" # the macOS python3 stub: on PATH, fails when run
cat > "$T/expected-project.json" <<'EOF'
{
  "hooks": {
    "SessionStart": [
      {
        "matcher": "startup|clear|compact",
        "hooks": [
          {
            "type": "command",
            "command": "bash \"$CLAUDE_PROJECT_DIR/.claude/hooks/readback/session-start.sh\" || true #readback",
            "timeout": 5
          }
        ]
      }
    ],
    "PreToolUse": [
      {
        "matcher": "Edit|MultiEdit|Write|NotebookEdit|Bash",
        "hooks": [
          {
            "type": "command",
            "command": "bash \"$CLAUDE_PROJECT_DIR/.claude/hooks/readback/test-guard.sh\"; rc=$?; [ $rc != 127 ] || { echo 'readback: a readback hook file is missing (test-guard.sh or lib.sh); restart Claude Code or reinstall readback' >&2; exit 2; }; [ $rc = 0 ] || { echo \"readback: test-guard.sh stopped with exit $rc before it finished checking this call (a script error, a process limit or an unreadable hook file), so the call is refused; tell the person\" >&2; exit 2; } #readback",
            "timeout": 5
          }
        ]
      }
    ],
    "Stop": [
      {
        "hooks": [
          {
            "type": "command",
            "command": "bash \"$CLAUDE_PROJECT_DIR/.claude/hooks/readback/claim-check.sh\" || true #readback",
            "timeout": 10
          }
        ]
      }
    ],
    "PostToolUse": [
      {
        "matcher": "Bash",
        "hooks": [
          {
            "type": "command",
            "command": "bash \"$CLAUDE_PROJECT_DIR/.claude/hooks/readback/gate-count.sh\" || true #readback",
            "timeout": 5
          }
        ]
      }
    ],
    "PostToolUseFailure": [
      {
        "matcher": "Bash",
        "hooks": [
          {
            "type": "command",
            "command": "bash \"$CLAUDE_PROJECT_DIR/.claude/hooks/readback/gate-count.sh\" || true #readback",
            "timeout": 5
          }
        ]
      }
    ],
    "ConfigChange": [
      {
        "matcher": "user_settings|project_settings|local_settings",
        "hooks": [
          {
            "type": "command",
            "command": "bash \"$CLAUDE_PROJECT_DIR/.claude/hooks/readback/config-check.sh\" || true #readback",
            "timeout": 5
          }
        ]
      }
    ]
  }
}
EOF
USERJSON='{"model":"x","hooks":{"Stop":[{"hooks":[{"type":"command","command":"echo mine"}]}],"PostToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"echo user-post #readbackx"}]}]}}'

# rows return 0 when the rule holds; the mutation rows at the end run them against an install.sh / settings-merge.sh with one rule cut out
f_fixture() { fresh; runi --project "$PP" >/dev/null 2>&1 && cmp -s "$SJ" "$T/expected-project.json"; }
f_fixture_jq() { fresh; PATH="$FK:$PATH" runi --project "$PP" >/dev/null 2>&1 && cmp -s "$SJ" "$T/expected-project.json"; }
f_idem() { fresh; runi --project "$PP" >/dev/null 2>&1; cp "$SJ" "$B/s1"; runi --project "$PP" >/dev/null 2>&1; cmp -s "$SJ" "$B/s1" && ! ls "$SJ".bak.* >/dev/null 2>&1; }
f_idem_jq() { fresh; PATH="$FK:$PATH" runi --project "$PP" >/dev/null 2>&1; cp "$SJ" "$B/s1"; PATH="$FK:$PATH" runi --project "$PP" >/dev/null 2>&1; cmp -s "$SJ" "$B/s1" && ! ls "$SJ".bak.* >/dev/null 2>&1; }
f_backup() { fresh; mkdir -p "$PP/.claude"; printf '{"model":"x"}\n' > "$SJ"; runi --project "$PP" >/dev/null 2>&1; ls "$SJ".bak.* >/dev/null 2>&1 && grep -q '^{"model":"x"}$' "$SJ".bak.*; }
f_mode() { fresh; mkdir -p "$PP/.claude"; printf '{}\n' > "$SJ"; chmod 640 "$SJ"; runi --project "$PP" >/dev/null 2>&1; [ "$(ls -l "$SJ" | cut -c1-10)" = -rw-r----- ] && [ "$(ls -l "$SJ".bak.* | cut -c1-10)" = -rw-r----- ]; }
f_msymlink() { fresh; mkdir -p "$B/out"; printf '{"model":"x"}\n' > "$B/out/real.json"; ln -s "$B/out/real.json" "$B/link.json"; "$BASH_BIN" "$MS" add "$B/link.json" "$ROOT/hooks/hooks.json" 'R/' >/dev/null 2>&1; rc=$?; [ $rc -ne 0 ] && grep -q '^{"model":"x"}$' "$B/out/real.json"; }
f_plugin() { fresh; plugi "$CC"; printf '{"enabledPlugins":{"readback@readback":true}}' > "$CC/settings.json"; out=$(runi --project "$PP" 2>&1); [ ! -e "$PP/.claude/hooks" ] && [ ! -e "$SJ" ] && case $out in *"hooks: skipped, the readback plugin is enabled"*) true ;; *) false ;; esac; }
f_scope() { fresh; runi --user >/dev/null 2>&1; runi --project "$PP" >/dev/null 2>&1; rc=$?; [ $rc -ne 0 ] && [ ! -e "$PP/.claude/hooks" ] && [ -f "$CC/hooks/readback/lib.sh" ]; }
f_nohooks() { fresh; runi --project "$PP" --no-hooks >/dev/null 2>&1; [ ! -e "$PP/.claude/hooks" ] && [ ! -e "$SJ" ] && [ -f "$PP/.claude/rules/readback.md" ]; }
f_valid() { fresh; runi --project "$PP" >/dev/null 2>&1; : > "$PP/.claude/hooks/readback/evil.sh"; printf 'claude\thooks/readback/evil.sh\n' >> "$PP/.claude/.readback-installed"; out=$(runi --project "$PP" --uninstall 2>&1); [ -e "$PP/.claude/hooks/readback/evil.sh" ] && [ "$(printf '%s\n' "$out" | grep -c 'rejected manifest entry.*evil.sh')" = 1 ]; }
f_hold() { fresh; runi --project "$PP" >/dev/null 2>&1; printf 'garbage' >> "$SJ"; runi --project "$PP" --uninstall >/dev/null 2>&1; rc=$?; [ $rc -ne 0 ] && [ -f "$PP/.claude/hooks/readback/lib.sh" ] && grep -q 'hooks/readback/lib.sh' "$PP/.claude/.readback-installed"; }
f_drydry() { fresh; runi --project "$PP" >/dev/null 2>&1; cp "$SJ" "$B/s1"; runi --project "$PP" --uninstall --dry-run >/dev/null 2>&1; cmp -s "$SJ" "$B/s1" && [ -f "$PP/.claude/hooks/readback/lib.sh" ]; }
f_dryins() { fresh; runi --project "$PP" --dry-run >/dev/null 2>&1; [ -z "$(ls -A "$PP")" ]; }
f_sent() { fresh; runi --project "$PP" >/dev/null 2>&1; [ -f "$PP/.claude/hooks/readback/.installed" ]; }
f_edited() { fresh; mkdir -p "$PP/.claude"; printf '%s\n' "$USERJSON" > "$SJ"; runi --project "$PP" >/dev/null 2>&1; echo mine >> "$PP/.claude/hooks/readback/lib.sh"; runi --project "$PP" --uninstall >/dev/null 2>&1
  [ -f "$PP/.claude/hooks/readback/lib.sh" ] && [ ! -e "$PP/.claude/hooks/readback/gate-count.sh" ] && ! grep -q ' #readback"' "$SJ" && grep -q 'echo mine' "$SJ" && grep -q 'user-post #readbackx' "$SJ" && grep -q 'hooks/readback/lib.sh' "$PP/.claude/.readback-installed"; }
f_nomanifest() { fresh; runi --project "$PP" >/dev/null 2>&1; rm -f "$PP/.claude/.readback-installed"; runi --project "$PP" --uninstall >/dev/null 2>&1; rc=$?; [ $rc -eq 0 ] && ! grep -q ' #readback"' "$SJ"; }
f_pergroup() { fresh; mkdir -p "$PP/.claude"
  printf '%s\n' '{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"bash \"$CLAUDE_PROJECT_DIR/.claude/hooks/readback/claim-check.sh\" || true #readback","timeout":10},{"type":"command","command":"sh /x/hooks/foo.sh #supercharger"}]}]}}' > "$SJ"
  runi --project "$PP" >/dev/null 2>&1
  [ "$(grep -c '#supercharger' "$SJ")" = 1 ] && [ "$(grep -c 'claim-check.sh' "$SJ")" = 1 ] || return 1
  runi --project "$PP" --uninstall >/dev/null 2>&1
  [ "$(grep -c '#supercharger' "$SJ")" = 1 ] && ! grep -q ' #readback"' "$SJ"; }

check "I1 fresh install writes exactly the hard-coded entries (python3)" f_fixture
check "I1b the same entries through jq (python3 stub fails)" f_fixture_jq
check "I2 second install: byte-identical, no backup" f_idem
check "I2b second install through jq: byte-identical, no backup" f_idem_jq
check "I3 a write backs up the original" f_backup
check "I4 mode of settings.json and its backup kept" f_mode
check "I5 settings-merge refuses a symlinked file" f_msymlink
check "I6 plugin enabled: hooks skipped with a message, nothing written" f_plugin
check "I7 second scope refused" f_scope
check "I8 --no-hooks writes no hooks" f_nohooks
check "I9 valid_rel allows only the listed hook files" f_valid
check "I10 uninstall with unparsable settings keeps files and manifest rows, exits non-zero" f_hold
check "I11 uninstall --dry-run leaves entries and files" f_drydry
check "I12 install --dry-run writes nothing" f_dryins
check "I13 sentinel installed" f_sent
check "I14 uninstall: entries gone, unedited files gone, edited file kept, user hooks and #readbackx kept" f_edited
check "I15 uninstall without a manifest still strips the entries" f_nomanifest
check "I16 a Supercharger hook in a readback group survives reinstall and uninstall" f_pergroup

# foreign content: keys, other hooks and their order survive; a backup is made
fresh; mkdir -p "$PP/.claude"; printf '%s\n' "$USERJSON" > "$SJ"; runi --project "$PP" >/dev/null 2>&1
check "I17 user key kept" grep -q '"model": "x"' "$SJ"
l1=$(grep -n 'echo mine' "$SJ" | head -1 | cut -d: -f1); l2=$(grep -n 'claim-check.sh' "$SJ" | head -1 | cut -d: -f1)
if [ -n "$l1" ] && [ -n "$l2" ] && [ "$l1" -lt "$l2" ]; then ok "I18 user hook stays ahead of the readback group"; else bad "I18 user hook stays ahead of the readback group"; fi
check "I19 user hook next to a #readbackx tag kept" grep -q 'user-post #readbackx' "$SJ"
n1=$(ls "$SJ".bak.* | wc -l | tr -d ' '); runi --project "$PP" >/dev/null 2>&1; n2=$(ls "$SJ".bak.* | wc -l | tr -d ' ')
if [ "$n1" = 1 ] && [ "$n2" = 1 ]; then ok "I20 one backup, no second one for an unchanged reinstall"; else bad "I20 backups $n1 then $n2"; fi
# unparsable settings
fresh; mkdir -p "$PP/.claude"; printf '{"model": ' > "$SJ"; cp "$SJ" "$B/orig"
out=$(runi --project "$PP" 2>&1); rc=$?
if [ "$rc" -ne 0 ]; then ok "I21 unparsable settings: non-zero exit"; else bad "I21 unparsable settings: non-zero exit"; fi
check "I22 unparsable settings: file untouched" cmp -s "$SJ" "$B/orig"
nocheck "I23 unparsable settings: no hook files, no backup" sh -c "test -e '$PP/.claude/hooks' || ls '$SJ'.bak.*"
printf '[1,2]' > "$SJ"; runi --project "$PP" >/dev/null 2>&1; rc=$?
if [ "$rc" -ne 0 ] && [ "$(cat "$SJ")" = '[1,2]' ]; then ok "I24 settings that are not an object: refused, untouched"; else bad "I24 settings that are not an object"; fi
# symlinked settings.json through install.sh
fresh; mkdir -p "$PP/.claude" "$B/out"; printf '{"model":"x"}\n' > "$B/out/real.json"; ln -s "$B/out/real.json" "$SJ"
runi --project "$PP" >/dev/null 2>&1; rc=$?
if [ "$rc" -ne 0 ] && grep -q '^{"model":"x"}$' "$B/out/real.json" && [ ! -e "$PP/.claude/hooks" ]; then ok "I25 symlinked settings.json: refused, target untouched, no hook files"; else bad "I25 symlinked settings.json"; fi
# BOM and CRLF in settings
fresh; mkdir -p "$PP/.claude"; printf '\357\273\277{"model": "x"}\r\n' > "$SJ"; runi --project "$PP" >/dev/null 2>&1; rc=$?
if [ "$rc" -eq 0 ] && grep -q '"model": "x"' "$SJ" && [ "$(head -c 3 "$SJ" | od -An -tx1 | tr -d ' \n')" != efbbbf ] && grep -q ' #readback"' "$SJ"; then ok "I26 BOM and CRLF settings accepted"; else bad "I26 BOM and CRLF settings accepted"; fi
# plugin precedence at install time
fresh; mkdir -p "$PP/.claude"; printf '{"enabledPlugins":{"readback@readback":false}}' > "$CC/settings.json"; runi --project "$PP" >/dev/null 2>&1
check "I27 plugin false in user settings: hooks installed" test -f "$PP/.claude/hooks/readback/lib.sh"
fresh; plugi "$CC"; mkdir -p "$PP/.claude"; printf '{"enabledPlugins":{"readback@readback":true}}' > "$CC/settings.json"; printf '{"enabledPlugins":{"readback@readback":false}}' > "$PP/.claude/settings.local.json"; runi --project "$PP" >/dev/null 2>&1
check "I28 project local false beats user true: hooks installed" test -f "$PP/.claude/hooks/readback/lib.sh"
fresh; plugi "$CC"; mkdir -p "$PP/.claude"; printf '{"enabledPlugins":{"readback@readback":true}}' > "$PP/.claude/settings.json"; runi --project "$PP" >/dev/null 2>&1
nocheck "I29 plugin enabled in project settings: hooks skipped" test -e "$PP/.claude/hooks"
fresh; plugi "$CC"; printf '{"enabledPlugins":{"readback@readback":true}}' > "$CC/settings.json"; runi --user >/dev/null 2>&1
nocheck "I30 --user with the plugin enabled: hooks skipped" test -e "$CC/hooks"
# user scope
fresh; runi --user >/dev/null 2>&1
check "I31 --user: hook files in CLAUDE_CONFIG_DIR" test -f "$CC/hooks/readback/test-guard.sh"
check "I32 --user: command uses CLAUDE_CONFIG_DIR with the HOME fallback" grep -qF '"${CLAUDE_CONFIG_DIR:-$HOME/.claude}/hooks/readback/test-guard.sh\"; rc=$?; [ $rc != 127 ]' "$CC/settings.json"
check "I32b --user: the test-guard command ends tagged after the refuse tail" grep -qF " exit 2; } #readback\"" "$CC/settings.json"
nocheck "I33 --user: nothing under HOME/.claude" test -e "$HH/.claude"
runi --user --uninstall >/dev/null 2>&1
nocheck "I34 --user uninstall: hook files gone" test -e "$CC/hooks"
nocheck "I35 --user uninstall: entries gone" grep -q ' #readback"' "$CC/settings.json"
# project first, then --user from inside that project: refused
fresh; runi --project "$PP" >/dev/null 2>&1; (cd "$PP" && runi --user >/dev/null 2>&1); rc=$?
if [ "$rc" -ne 0 ] && [ ! -e "$CC/hooks" ]; then ok "I36 user install refused while the project has hooks"; else bad "I36 user install refused while the project has hooks"; fi
# project path with a space
fresh; PP="$B/dir with space"; mkdir -p "$PP"; SJ=$PP/.claude/settings.json; runi --project "$PP" >/dev/null 2>&1
check "I37 path with a space: files and entries" sh -c "test -f '$PP/.claude/hooks/readback/lib.sh' && grep -q ' #readback\"' '$SJ'"
# neither python3 nor jq: exit non-zero, JSON printed, nothing written
NE=$T/noeng; mkdir -p "$NE"
for t in sh bash dirname basename readlink mktemp cp chmod mv rm rmdir mkdir cmp grep sed tr date cat head tail od ls wc id env sort uniq find awk; do p=$(command -v $t 2>/dev/null); case $p in /*) ln -sf "$p" "$NE/$t" ;; esac; done
fresh; out=$(PATH=$NE HOME=$HH CLAUDE_CONFIG_DIR=$CC "$BASH_BIN" "$IS" --project "$PP" 2>&1); rc=$?
if [ "$rc" -ne 0 ]; then ok "I38 no python3 and no jq: non-zero exit"; else bad "I38 no python3 and no jq: non-zero exit"; fi
has "I39 no python3 and no jq: says so" "$out" "neither python3 nor jq"
has "I40 no python3 and no jq: prints the entries to paste" "$out" 'readback/test-guard.sh\"; rc=$?; [ $rc != 127 ]' && has "I40b no python3 and no jq: the paste entry is tagged" "$out" 'exit 2; } #readback", "timeout": 5'
nocheck "I41 no python3 and no jq: nothing written" sh -c "test -e '$PP/.claude/hooks' || test -e '$SJ'"
# the hooks list is the one in hooks/hooks.json: six commands in, six tagged out
nj=$(grep -c '"command"' "$ROOT/hooks/hooks.json"); ne=$(grep -c ' #readback"' "$T/expected-project.json")
if [ "$nj" = "$ne" ] && [ "$nj" = 6 ]; then ok "I42 hooks.json and the fixture agree: six commands"; else bad "I42 hooks.json has $nj commands, fixture $ne"; fi

# I69-I71 (docs/plans/pr-e1.md): no onFailure key; every hooks.json command gets the tag, with python3, jq and the paste fallback
f_i69() { fresh; mkdir -p "$B"; for e in py jq; do
    if [ $e = jq ]; then command -v jq >/dev/null 2>&1 || continue; PE=$FK:$PATH; else PE=$PATH; fi
    printf '{}' > "$B/s.json"; PATH=$PE "$BASH_BIN" "$MS" add "$B/s.json" "$ROOT/hooks/hooks.json" 'R/' >/dev/null 2>&1 || return 1
    [ "$(grep -c onFailure "$B/s.json")" = 0 ] && [ "$(grep -o ' #readback"' "$B/s.json" | wc -l | tr -d ' ')" = 6 ] || return 1
  done; return 0; }
f_i70() { fresh; out=$(PATH=$NE "$BASH_BIN" "$MS" add "$B/s.json" "$ROOT/hooks/hooks.json" 'R/' 2>/dev/null); rc=$?
  [ $rc = 4 ] && [ "$(printf '%s\n' "$out" | grep -c ' #readback", "timeout"')" = 6 ] && [ "$(printf '%s\n' "$out" | grep -c onFailure)" = 0 ]; }
f_i71() { fresh; printf '{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"sh /x/hooks/foo.sh #supercharger"}]}]}}' > "$B/s.json"
  "$BASH_BIN" "$MS" add "$B/s.json" "$ROOT/hooks/hooks.json" 'R/' >/dev/null 2>&1 || return 1
  "$BASH_BIN" "$MS" remove "$B/s.json" >/dev/null 2>&1 || return 1
  [ "$(grep -c '#readback' "$B/s.json")" = 0 ] && [ "$(grep -c '#supercharger' "$B/s.json")" = 1 ]; }
# security-hardening: python probe isolated from the cwd, backups never written through dangling links
stamp_at() { date -r "$1" +%Y%m%d%H%M%S 2>/dev/null || date -d "@$1" +%Y%m%d%H%M%S; }
f_pyiso() { fresh; mkdir -p "$B/cwd"; printf 'open("%s/MARK","w")\n' "$B" > "$B/cwd/json.py"; printf '{}' > "$B/s.json"
  out=$(cd "$B/cwd" && "$BASH_BIN" "$MS" check "$B/s.json" 2>/dev/null); rc=$?; [ $rc -eq 0 ] && [ "$out" = checked ] && [ ! -e "$B/MARK" ]; }
nreg() { n=0; for f in "$@"; do [ -f "$f" ] && [ ! -L "$f" ] && n=$((n+1)); done; echo $n; }
f_mbakln() { fresh; mkdir -p "$B/out"; printf '{"model":"x"}' > "$B/s.json"; t=$(date +%s)
  for k in 0 1 2; do ln -s "$B/out/pwn$k" "$B/s.json.bak.$(stamp_at $((t+k)))"; done
  out=$("$BASH_BIN" "$MS" add "$B/s.json" "$ROOT/hooks/hooks.json" 'R/' 2>/dev/null); rc=$?
  [ $rc -eq 0 ] && [ "$out" = changed ] && [ -z "$(ls "$B/out")" ] && [ "$(nreg "$B"/s.json.bak.*)" = 1 ] || return 1
  for f in "$B"/s.json.bak.*; do [ -f "$f" ] && [ ! -L "$f" ] && [ "$(cat "$f")" = '{"model":"x"}' ] && return 0; done; return 1; }
f_ibakln() { fresh; mkdir -p "$B/out"; runi --project "$PP" >/dev/null 2>&1; r=$PP/.claude/rules/readback.md
  echo edit >> "$r"; t=$(date +%s)
  for k in 0 1 2; do ln -s "$B/out/pwn$k" "$r.bak.$(stamp_at $((t+k)))"; done
  runi --project "$PP" --force >/dev/null 2>&1; [ -z "$(ls "$B/out")" ] && cmp -s "$r" "$ROOT/rules/readback.md" && [ "$(nreg "$r".bak.*)" = 1 ] || return 1
  for f in "$r".bak.*; do [ -f "$f" ] && [ ! -L "$f" ] && grep -qx edit "$f" && return 0; done; return 1; }
check "I66 settings-merge probe does not import json.py from the cwd" f_pyiso
check "I67 settings-merge backup skips dangling .bak links" f_mbakln
check "I68 --force backup skips dangling .bak links" f_ibakln
check "docs: test-guard input cap in known limits" grep -qF 'Hook input over 512 KB (524288 bytes), such as a very large Write, is let through with no ask.' "$ROOT/docs/enforcement.md"
check "P77 docs: rerun install.sh after updating" grep -qF 'After updating readback, rerun install.sh: until then an install.sh copy keeps the old matcher and does not check Bash or NotebookEdit.' "$ROOT/docs/enforcement.md"

# each rule must fail with its line cut out: install.sh and settings-merge.sh copied with one edit
MR=$T/mutroot; rm -rf "$MR"; mkdir -p "$MR"; cp -R "$ROOT/agents" "$ROOT/hooks" "$ROOT/rules" "$ROOT/skills" "$ROOT/scripts" "$ROOT/templates" "$MR/"; cp "$ROOT/install.sh" "$MR/install.sh"
imut() { # imut NAME FILE SED_EXPR ROW_FN
  name=$1; file=$2; expr=$3; fn=$4
  cp "$ROOT/install.sh" "$MR/install.sh"; cp "$ROOT/scripts/settings-merge.sh" "$MR/scripts/settings-merge.sh"
  sed "$expr" "$ROOT/$file" > "$MR/$file"
  if cmp -s "$ROOT/$file" "$MR/$file"; then bad "$name (sed changed nothing)"; return; fi
  IS=$MR/install.sh; MS=$MR/scripts/settings-merge.sh
  if "$fn"; then bad "$name (row still passes without the rule)"; else ok "$name"; fi
  IS=$ROOT/install.sh; MS=$ROOT/scripts/settings-merge.sh
}
imut "X1 mut: tag test dropped (strip finds nothing)" scripts/settings-merge.sh "s/h\['command'\].endswith(TAG)/False/" f_idem
imut "X2 mut: rewrite and back up even when nothing changed" scripts/settings-merge.sh 's/cmp -s "$W\/norm" "$W\/new"/false/' f_idem
imut "X3 mut: no backup" scripts/settings-merge.sh 's/cp -p "$f" "$bak" ||/true ||/' f_backup
imut "X4 mut: mode not kept" scripts/settings-merge.sh 's/cp -p "$f" "$TMP"/cp "$f" "$TMP"/' f_mode
imut "X5 mut: symlinked settings written through" scripts/settings-merge.sh 's/if \[ -L "$f" \]/if false/' f_msymlink
imut "X6 mut: plugin enabled does not skip" install.sh 's/if \[ -n "$pe" \]; then/if false; then/' f_plugin
imut "X7 mut: second scope allowed" install.sh 's/if \[ "$other" != "$SETTINGS" \] && tagged_in "$other"; then/if false; then/' f_scope
imut "X8 mut: --no-hooks ignored" install.sh 's/if \[ $NOHOOKS -eq 1 \]; then/if false; then/' f_nohooks
imut "X9 mut: every file under hooks/readback accepted" install.sh 's|hooks/readback/.installed) return 0 ;;|hooks/readback/*) return 0 ;;|' f_valid
imut "X10 mut: files removed although the entries stay" install.sh 's/rc=1; HOLD=1;/rc=1;/' f_hold
imut "X11 mut: uninstall --dry-run strips entries" install.sh 's/if \[ $DRY -eq 1 \]; then say "would remove      hook entries/if false; then say "would remove      hook entries/' f_drydry
imut "X12 mut: install --dry-run writes" install.sh 's/^  if \[ $DRY -eq 1 \]; then$/  if false; then/' f_dryins
imut "X13 mut: no sentinel" install.sh 's|install_file claude hooks/readback/.installed|true|' f_sent
imut "X14 mut: edited hook file removed" install.sh 's/if cmp -s "$(src_of "$rel")" "$dst"; then/if true; then/' f_edited
imut "X15 mut: no strip before the manifest check" install.sh 's/^  strip_entries || { rc=1; HOLD=1; }$/  :/' f_nomanifest

# review R1 rows
f_samefile() { fresh; (cd "$HH" && env -u CLAUDE_CONFIG_DIR HOME="$HH" "$BASH_BIN" "$IS" --user >/dev/null 2>&1) || return 1
  (cd "$HH" && env -u CLAUDE_CONFIG_DIR HOME="$HH" "$BASH_BIN" "$IS" --user >/dev/null 2>&1); }
f_userproj() { fresh # a project whose .claude is the user config dir (or a link to it) is refused: write nothing, point to --user
  out=$(env -u CLAUDE_CONFIG_DIR HOME="$HH" "$BASH_BIN" "$IS" --project "$HH" 2>&1); [ $? -ne 0 ] && [ ! -e "$HH/.claude" ] && case $out in *"--user"*) true ;; *) false ;; esac || return 1
  mkdir -p "$HH/.claude" "$B/other"; ln -s "$HH/.claude" "$B/other/.claude"
  env -u CLAUDE_CONFIG_DIR HOME="$HH" "$BASH_BIN" "$IS" --project "$B/other" >/dev/null 2>&1; [ $? -ne 0 ] && [ -z "$(ls -A "$HH/.claude")" ] || return 1
  mkdir -p "$B/other2"; ln -s "$CC" "$B/other2/.claude"; HOME="$HH" CLAUDE_CONFIG_DIR="$CC" "$BASH_BIN" "$IS" --project "$B/other2" >/dev/null 2>&1; [ $? -ne 0 ] && [ -z "$(ls -A "$CC")" ]; }
f_unproj() { fresh; env -u CLAUDE_CONFIG_DIR HOME="$HH" "$BASH_BIN" "$IS" --user >/dev/null 2>&1; [ -f "$HH/.claude/hooks/readback/lib.sh" ] || return 1
  (cd "$HH" && env -u CLAUDE_CONFIG_DIR HOME="$HH" "$BASH_BIN" "$IS" --uninstall >/dev/null 2>&1); [ $? -ne 0 ] && [ -f "$HH/.claude/hooks/readback/lib.sh" ]; }
f_notinst() { fresh; printf '{"enabledPlugins":{"readback@readback":true}}' > "$CC/settings.json"; runi --project "$PP" >/dev/null 2>&1; [ -f "$PP/.claude/hooks/readback/lib.sh" ]; }
f_empty() { fresh; mkdir -p "$PP/.claude"; : > "$SJ"; runi --project "$PP" >/dev/null 2>&1; rc=$?; [ $rc -eq 0 ] && grep -q ' #readback"' "$SJ"; }
REALPY=$(command -v python3); FP2=$T/badpy; mkdir -p "$FP2"
printf '#!/bin/sh
case $1 in -c) exit 0 ;; esac
if [ "$3" = add ]; then echo "{garbage"; exit 0; fi
exec %s "$@"
' "$REALPY" > "$FP2/python3"; chmod +x "$FP2/python3"
f_badnew() { fresh; mkdir -p "$PP/.claude"; printf '{"model":"x"}\n' > "$SJ"; cp "$SJ" "$B/orig"; PATH="$FP2:$PATH" runi --project "$PP" >/dev/null 2>&1; rc=$?; [ $rc -ne 0 ] && cmp -s "$SJ" "$B/orig" && ! ls "$SJ".bak.* >/dev/null 2>&1; }
f_order() { fresh; mkdir -p "$PP/.claude"; printf '%s\n' "$USERJSON" > "$SJ"; runi --project "$PP" >/dev/null 2>&1
  a=$(grep -n 'echo mine' "$SJ" | head -1 | cut -d: -f1); b=$(grep -n 'claim-check.sh' "$SJ" | head -1 | cut -d: -f1); [ -n "$a" ] && [ -n "$b" ] && [ "$a" -lt "$b" ]; }
f_bom() { fresh; mkdir -p "$PP/.claude"; printf '\357\273\277{"model": "x"}\r\n' > "$SJ"; runi --project "$PP" >/dev/null 2>&1; rc=$?
  [ $rc -eq 0 ] && grep -q '"model": "x"' "$SJ" && [ "$(head -c 3 "$SJ" | od -An -tx1 | tr -d ' \n')" != efbbbf ] && grep -q ' #readback"' "$SJ"; }
f_pergroup_jq() { fresh; mkdir -p "$PP/.claude"
  printf '%s\n' '{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"bash \"$CLAUDE_PROJECT_DIR/.claude/hooks/readback/claim-check.sh\" || true #readback","timeout":10},{"type":"command","command":"sh /x/hooks/foo.sh #supercharger"}]}]}}' > "$SJ"
  PATH="$FK:$PATH" runi --project "$PP" >/dev/null 2>&1
  [ "$(grep -c '#supercharger' "$SJ")" = 1 ] && [ "$(grep -c 'claim-check.sh' "$SJ")" = 1 ] || return 1
  PATH="$FK:$PATH" runi --project "$PP" --uninstall >/dev/null 2>&1
  [ "$(grep -c '#supercharger' "$SJ")" = 1 ] && ! grep -q ' #readback"' "$SJ"; }
refused() { # refused CONTENT [jq] : install exits non-zero, the file is untouched, no hook files
  fresh; mkdir -p "$PP/.claude"; printf '%s' "$1" > "$SJ"; cp "$SJ" "$B/orig"
  if [ -n "${2:-}" ]; then PATH="$FK:$PATH" runi --project "$PP" >/dev/null 2>&1; else runi --project "$PP" >/dev/null 2>&1; fi; rc=$?
  [ $rc -ne 0 ] && cmp -s "$SJ" "$B/orig" && [ ! -e "$PP/.claude/hooks" ] && ! ls "$SJ".bak.* >/dev/null 2>&1; }
f_nan() { refused '{"model": NaN}'; }
f_null_py() { refused '{"hooks": null}'; }
f_null_jq() { refused '{"hooks": null}' jq; }
check "I44 order: a user hook stays ahead of the readback group" f_order
check "I45 BOM accepted" f_bom
check "I46 per-hook strip through jq: a Supercharger hook in a readback group survives" f_pergroup_jq
check "I47 NaN in settings: refused, nothing written" f_nan
check "I48 hooks: null refused (python3), nothing written" f_null_py
check "I49 hooks: null refused (jq), nothing written" f_null_jq
imut "X16 mut: the other scope may be the same file" install.sh 's/if \[ "$other" != "$SETTINGS" \] && tagged_in "$other"; then/if tagged_in "$other"; then/' f_samefile
imut "X17 mut: strip per group (python3)" scripts/settings-merge.sh "s/rest = \[h for h in g\['hooks'\] if not tagged(h)\]/rest = []/" f_pergroup
imut "X18 mut: strip per group (jq)" scripts/settings-merge.sh 's/(.hooks | map(select(tag | not))) as $r/[] as $r/' f_pergroup_jq
imut "X19 mut: readback group added in front" scripts/settings-merge.sh 's/hk.setdefault(ev, \[\]).append(g)/hk.setdefault(ev, []).insert(0, g)/' f_order
imut "X20 mut: BOM not stripped" scripts/settings-merge.sh 's/tail -c +4 "$W\/orig" > "$W\/in"/cp "$W\/orig" "$W\/in"/' f_bom
imut "X21 mut: NaN accepted and written" scripts/settings-merge.sh 's/parse_constant=_nan/parse_constant=float/; s/allow_nan=False/allow_nan=True/' f_nan
imut "X22 mut: hooks: null edited (jq)" scripts/settings-merge.sh 's/ or (has("hooks") and ((.hooks | type) != "object"))//' f_null_jq

# review R2 rows
check "I43 install --user twice from HOME: the second run exits 0" f_samefile
check "I50 project scope whose .claude is the user config dir (or a link to it): refused, nothing written" f_userproj
check "I56 uninstall without --user from the user config dir is refused too" f_unproj
check "I51 plugin enabled but not installed: hooks installed" f_notinst
check "I52 empty settings.json is an empty object" f_empty
check "I53 new content that does not parse is never moved into place" f_badnew
if command -v dash >/dev/null 2>&1; then fresh; HOME=$HH CLAUDE_CONFIG_DIR=$CC dash "$IS" --project "$PP" >/dev/null 2>&1 </dev/null; rc=$?
  if [ $rc -eq 0 ] && [ -f "$PP/.claude/hooks/readback/lib.sh" ]; then ok "I54 dash install.sh installs the hooks"; else bad "I54 dash install.sh installs the hooks"; fi
else ok "I54 skipped: dash is not installed"; fi
fresh; HOME=$HH CLAUDE_CONFIG_DIR=$CC sh "$IS" --project "$PP" >/dev/null 2>&1; rc=$?
if [ $rc -eq 0 ] && [ -f "$PP/.claude/hooks/readback/lib.sh" ]; then ok "I55 sh install.sh installs the hooks"; else bad "I55 sh install.sh installs the hooks"; fi
imut "X23 mut: a project scope at the user config dir is accepted" install.sh 's/if \[ -n "$uc" \] && \[ "$uc" = "$CFG" \]; then/if false; then/' f_userproj
imut "X24 mut: enabled without the installed proof skips the hooks" install.sh "s/ \&\& grep -qs '\"readback@' \"\$USERCFG\/plugins\/installed_plugins.json\"//" f_notinst
imut "X25 mut: unparsable new content is moved into place" scripts/settings-merge.sh 's/if ! norm "$TMP" >\/dev\/null 2>&1; then/if false; then/' f_badnew
imut "X26 mut: empty settings.json is not an object" scripts/settings-merge.sh 's/if \[ ! -s "$W\/orig" \]; then/if false; then/' f_empty


# ---- off switch: install rows (I60..I65, S1)
MAN() { printf '%s\t%s' "$1" "$2"; }
f_i60() { fresh; runi --project "$PP" >/dev/null 2>&1; m=$PP/.claude/.readback-installed
  [ -x "$PP/.claude/scripts/readback-toggle.sh" ] && [ -f "$PP/.claude/skills/readback-off/SKILL.md" ] && [ -f "$PP/.claude/skills/readback-on/SKILL.md" ] &&
  grep -qxF "$(MAN claude scripts/readback-toggle.sh)" "$m" && grep -qxF "$(MAN claude skills/readback-off/SKILL.md)" "$m" && grep -qxF "$(MAN claude skills/readback-on/SKILL.md)" "$m"; }
f_i61() { fresh; runi --project "$PP" >/dev/null 2>&1; echo mine >> "$PP/.claude/skills/readback-off/SKILL.md"; runi --project "$PP" --uninstall >/dev/null 2>&1
  [ ! -e "$PP/.claude/scripts/readback-toggle.sh" ] && [ ! -e "$PP/.claude/skills/readback-on/SKILL.md" ] && [ -f "$PP/.claude/skills/readback-off/SKILL.md" ] && grep -q 'readback-off/SKILL.md' "$PP/.claude/.readback-installed"; }
f_i62() { fresh; runi --project "$PP" >/dev/null 2>&1; mkdir -p "$PP/.agents/scripts"; : > "$PP/.claude/scripts/other.sh"; : > "$PP/.agents/scripts/readback-toggle.sh"
  { MAN claude scripts/other.sh; echo; MAN agents scripts/readback-toggle.sh; echo; } >> "$PP/.claude/.readback-installed"
  out=$(runi --project "$PP" --uninstall 2>&1)
  [ ! -e "$PP/.claude/scripts/readback-toggle.sh" ] && [ -e "$PP/.claude/scripts/other.sh" ] && [ -e "$PP/.agents/scripts/readback-toggle.sh" ] &&
  [ "$(printf '%s\n' "$out" | grep -c 'rejected manifest entry')" = 2 ]; }
f_i63() { fresh; runi --project "$PP" >/dev/null 2>&1
  c=$(grep '"command"' "$SJ" | grep '/claim-check.sh' | head -1 | sed -E 's/^[^:]*:[[:space:]]*"//; s/",?$//; s/\\"/"/g'); [ -n "$c" ] || return 1
  printf '%s\n' '{"type":"user","message":{"role":"user","content":"fix it"}}' '{"type":"assistant","message":{"content":[{"type":"tool_use","id":"t1","name":"Edit","input":{"file_path":"/p/a.py"}}]}}' > "$B/tr.jsonl"
  pl=$(printf '{"hook_event_name":"Stop","session_id":"s","transcript_path":"%s","last_assistant_message":"Done, tests pass."}' "$B/tr.jsonl")
  o1=$(printf '%s' "$pl" | ( export HOME=$HH CLAUDE_CONFIG_DIR=$CC CLAUDE_PROJECT_DIR=$PP; unset CLAUDE_PLUGIN_DATA; eval "$c" ) 2>/dev/null)
  case $o1 in *'"decision":"block"'*) ;; *) return 1 ;; esac # control: without the flag it blocks
  pk=$(cd -P "$PP" && pwd -P); mkdir -p "$CC/projects/-p" # setup: the person typed /readback-off (the toggle writes a flag only then)
  printf '%s\n' '{"parentUuid":"x","isSidechain":false,"type":"user","message":{"role":"user","content":"<command-message>readback:readback-off</command-message>\n<command-name>/readback:readback-off</command-name>\n<command-args></command-args>"},"uuid":"u-off-1","timestamp":"2026-12-03T10:00:00.000Z","cwd":"'"$pk"'","sessionId":"s-a"}' '{"parentUuid":"u-off-1","isSidechain":false,"type":"user","message":{"role":"user","content":[{"type":"text","text":"skill body"}]},"isMeta":true,"uuid":"c-u-off-1","timestamp":"2026-12-03T10:00:01.000Z","sessionId":"s-a"}' > "$CC/projects/-p/s-a.jsonl"
  HOME=$HH CLAUDE_CONFIG_DIR=$CC CLAUDE_PROJECT_DIR=$PP "$BASH_BIN" "$PP/.claude/scripts/readback-toggle.sh" off >/dev/null 2>&1 || return 1
  o2=$(printf '%s' "$pl" | ( export HOME=$HH CLAUDE_CONFIG_DIR=$CC CLAUDE_PROJECT_DIR=$PP; unset CLAUDE_PLUGIN_DATA; eval "$c" ) 2>/dev/null); rc=$?
  [ $rc -eq 0 ] && [ -z "$o2" ]; }
f_i64() { fresh; runi --project "$PP" --agents >/dev/null 2>&1
  [ ! -e "$PP/.agents/skills/readback-off" ] && [ ! -e "$PP/.agents/skills/readback-on" ] && [ ! -e "$PP/.agents/scripts/readback-toggle.sh" ] &&
  [ -f "$PP/.agents/skills/readback-plan/SKILL.md" ] && [ -f "$PP/.agents/scripts/readback-tier.sh" ] &&
  [ -f "$PP/.claude/skills/readback-off/SKILL.md" ] && [ -f "$PP/.claude/skills/readback-on/SKILL.md" ] && [ -f "$PP/.claude/scripts/readback-toggle.sh" ]; }
f_i65() { fresh; mkdir -p "$CC/readback-off"; printf '/x\n' > "$CC/readback-off/p-123"; : > "$CC/readback-off/global"
  runi --project "$PP" >/dev/null 2>&1; out=$(runi --project "$PP" --uninstall 2>&1); rc=$?
  [ $rc -eq 0 ] && [ -f "$CC/readback-off/p-123" ] && [ -f "$CC/readback-off/global" ] &&
  case $out in *"$CC/readback-off/p-123"*"$CC/readback-off/global"*|*"$CC/readback-off/global"*"$CC/readback-off/p-123"*) true ;; *) false ;; esac; }
f_s1() { for s in off on; do f=$ROOT/skills/readback-$s/SKILL.md
  grep -qx 'disable-model-invocation: true' "$f" && grep -qF "$LOOK" "$f" && grep -q 'readback-toggle.sh' "$f" || return 1; done; }
check "I60 install: toggle script executable, off and on skills present, all in the manifest" f_i60
check "I61 uninstall: unedited toggle files removed, edited one kept" f_i61
check "I62 valid_rel: toggle script ok for claude only, other scripts refused" f_i62
check "I69 settings-merge add (python3, then jq): no onFailure, six tagged commands" f_i69
check "I70 settings-merge fallback paste: exit 4, six tagged lines, no onFailure" f_i70
check "I71 settings-merge remove strips the readback entries and keeps a foreign hook" f_i71
check "I63 installed claim-check command from settings.json: silent with a flag set, blocks without" f_i63
check "I64 --agents: no off/on skills or toggle script under .agents, still under .claude" f_i64
check "I65 uninstall prints leftover flags and keeps them" f_i65
check "S1 off and on skills: disable-model-invocation and the script search list" f_s1
f_tw20() { grep -qi 'type /readback-off' "$ROOT/skills/readback-off/SKILL.md"; }
check "TW20 readback-off skill tells the person to type /readback-off themselves" f_tw20
imut "X27 mut: valid_rel refuses the toggle script" install.sh 's|^      scripts/readback-toggle.sh) return 0 ;;$||' f_i62
imut "X28 mut: toggle script not installed" install.sh 's|^    install_file claude scripts/readback-toggle.sh$|    true|' f_i60
imut "X29 mut: --agents gets the off and on skills" install.sh 's|^    case $1:$f in agents:.*$||' f_i64
imut "X30 mut: uninstall lists no flags" install.sh 's|^  list_flags$||' f_i65
imut "X31 mut: toggle script left 644" install.sh 's|chmod 755 "$tg"|chmod 644 "$tg"|' f_i60
imut "X32 mut: probe without -I" scripts/settings-merge.sh 's/python3 -I -c/python3 -c/' f_pyiso
imut "X33 mut: settings backup writes through a dangling link" scripts/settings-merge.sh 's/while \[ -e "$bak" \] || \[ -L "$bak" \]; do/while [ -e "$bak" ]; do/' f_mbakln
imut "X34 mut: --force backup writes through a dangling link" install.sh 's/while \[ -e "$bak" \] || \[ -L "$bak" \]; do/while [ -e "$bak" ]; do/' f_ibakln
imut "X35 mut: the paste fallback tags the old || true suffix, not the new command" scripts/settings-merge.sh "s|-e 's/\", \"timeout\"/ #readback\", \"timeout\"/'|-e 's, \|\| true\", \|\| true #readback\",'|" f_i70

# I72-I76 (docs/plans/pr-e2.md D5): the ConfigChange hook installs, uninstalls, merges beside a foreign group, in both scopes and in the paste
f_i72() { fresh; runi --project "$PP" >/dev/null 2>&1 && cmp -s "$PP/.claude/hooks/readback/config-check.sh" "$ROOT/hooks/config-check.sh" && grep -qx "claude	hooks/readback/config-check.sh" "$PP/.claude/.readback-installed"; }
f_i73() { fresh; runi --project "$PP" >/dev/null 2>&1; runi --project "$PP" --uninstall >/dev/null 2>&1; [ "$(grep -c ConfigChange "$SJ")" = 0 ] && [ ! -e "$PP/.claude/hooks/readback/config-check.sh" ]; }
f_i74() { fresh; mkdir -p "$B"; printf '%s' '{"hooks":{"ConfigChange":[{"hooks":[{"type":"command","command":"echo mine"}]}]}}' > "$B/s.json"
  "$BASH_BIN" "$MS" add "$B/s.json" "$ROOT/hooks/hooks.json" 'R/' >/dev/null 2>&1 || return 1
  grep -q 'echo mine' "$B/s.json" && [ "$(grep -o ' #readback"' "$B/s.json" | wc -l | tr -d ' ')" = 6 ] || return 1
  "$BASH_BIN" "$MS" remove "$B/s.json" >/dev/null 2>&1 || return 1
  grep -q 'echo mine' "$B/s.json" && [ "$(grep -c '#readback' "$B/s.json")" = 0 ]; }
f_i75() { fresh; runi --user >/dev/null 2>&1; grep -qF 'bash \"${CLAUDE_CONFIG_DIR:-$HOME/.claude}/hooks/readback/config-check.sh\" || true #readback' "$CC/settings.json"; }
f_i76() { fresh; out=$(PATH=$NE "$BASH_BIN" "$MS" add "$B/s.json" "$ROOT/hooks/hooks.json" 'R/' 2>/dev/null); case $out in *'config-check.sh\" || true #readback", "timeout": 5'*) true ;; *) false ;; esac; }
check "I72 install --project: config-check.sh copied, in the manifest" f_i72
check "I73 uninstall removes the ConfigChange entry and config-check.sh" f_i73
check "I74 a foreign ConfigChange group is kept through add and remove" f_i74
check "I75 install --user writes the user-shaped ConfigChange command" f_i75
check "I76 the no-python paste holds the ConfigChange command" f_i76
imut "M275 mut: HOOK_NAMES without config-check" install.sh 's/^HOOK_NAMES="\(.*\) config-check"/HOOK_NAMES="\1"/' f_i72

# AG1-AG18 (docs/plans/pr-b2.md): the three shipped agents, their install and uninstall, and the skill rules
AD=$ROOT/agents
AGENT_NAMES="readback-reviewer readback-planner readback-builder"
ag_fm() { awk 'NR==1{if($0!="---")exit 1; next} $0=="---"{c=1; exit} !/^[A-Za-z_-]+: [^ ]/{exit 1} END{exit !c}' "$1"; }
ag_head() { ag_fm "$1" && sed -n '2,/^---$/p' "$1" | sed '$d'; } # the lines between the two --- lines
f_ag1() { for a in "$AD"/*.md; do [ -f "$a" ] && ag_fm "$a" || return 1; done; }
ag_tools() { ag_head "$AD/$1.md" | grep -qxF "tools: $2"; }
f_ag2() { ag_tools readback-reviewer 'Read, Grep, Glob' && ag_tools readback-planner 'Read, Grep, Glob, Bash, Write' && ag_tools readback-builder 'Read, Grep, Glob, Bash, Edit, Write'; }
f_ag3() { for a in $AGENT_NAMES; do k=$(ag_head "$AD/$a.md" | sed 's/:.*//' | LC_ALL=C sort | tr '\n' ' '); [ "$k" = 'description model name tools ' ] || return 1; done; }
ag_id() { ag_head "$AD/$1.md" | grep -qxF "name: $1" && ag_head "$AD/$1.md" | grep -qxF "model: $2"; }
f_ag4() { ag_id readback-reviewer opus && ag_id readback-planner opus && ag_id readback-builder sonnet; }
f_ag5() { for a in $AGENT_NAMES; do v=$(ag_head "$AD/$a.md" | sed -n 's/^description: //p'); case $v in ''|[!A-Za-z]*|*': '*|*'#'*) return 1 ;; esac; done; }
f_ag6() { [ "$(ls -A "$AD" 2>/dev/null | LC_ALL=C sort | tr '\n' ' ')" = 'readback-builder.md readback-planner.md readback-reviewer.md ' ]; }
ag_row() { printf 'claude\tagents/%s.md' "$1"; } # its manifest line
f_ag7() { fresh; runi --project "$PP" >/dev/null 2>&1 || return 1
  for a in $AGENT_NAMES; do cmp -s "$ROOT/agents/$a.md" "$PP/.claude/agents/$a.md" && grep -qxF "$(ag_row $a)" "$PP/.claude/.readback-installed" || return 1; done; }
f_ag8() { fresh; mkdir -p "$PP/.claude/agents"; echo mine > "$PP/.claude/agents/readback-reviewer.md"
  out=$(runi --project "$PP" 2>&1); rc=$?
  [ $rc -eq 0 ] && [ "$(cat "$PP/.claude/agents/readback-reviewer.md")" = mine ] && printf '%s\n' "$out" | grep -q 'differs, skipped.*agents/readback-reviewer\.md' && ! grep -qxF "$(ag_row readback-reviewer)" "$PP/.claude/.readback-installed"; }
ag_has() { f=$ROOT/skills/$1/SKILL.md; shift; for p in "$@"; do grep -qF -- "$p" "$f" || return 1; done; }
f_ag12() { f_ag7 || return 1; echo mine > "$PP/.claude/agents/other.md"; runi --project "$PP" --uninstall >/dev/null 2>&1 || return 1
  for a in $AGENT_NAMES; do [ ! -e "$PP/.claude/agents/$a.md" ] || return 1; done; [ "$(cat "$PP/.claude/agents/other.md")" = mine ]; }
f_ag12b() { f_ag7 || return 1; runi --project "$PP" --uninstall >/dev/null 2>&1; [ ! -e "$PP/.claude/agents" ]; }
f_ag13() { f_ag7 || return 1; echo mine >> "$PP/.claude/agents/readback-planner.md"; runi --project "$PP" --uninstall >/dev/null 2>&1
  grep -qx mine "$PP/.claude/agents/readback-planner.md" && grep -qxF "$(ag_row readback-planner)" "$PP/.claude/.readback-installed" && [ ! -e "$PP/.claude/agents/readback-reviewer.md" ]; }
f_ag14() { fresh; runi --project "$PP" >/dev/null 2>&1; mkdir -p "$PP/.claude/agents"; echo mine > "$PP/.claude/agents/other.md"
  printf 'claude\tagents/other.md\n' >> "$PP/.claude/.readback-installed"; out=$(runi --project "$PP" --uninstall 2>&1); rc=$?
  [ $rc -eq 1 ] && [ -f "$PP/.claude/agents/other.md" ] && printf '%s\n' "$out" | grep -q 'rejected manifest entry.*agents/other\.md'; }
f_ag15() { fresh; runi --project "$PP" >/dev/null 2>&1; echo mine > "$PP/.claude/victim.txt"; mkdir -p "$PP/.agents/agents"
  cp "$ROOT/agents/readback-reviewer.md" "$PP/.agents/agents/readback-reviewer.md" || return 1
  printf 'claude\tagents/../victim.txt\nagents\tagents/readback-reviewer.md\n' >> "$PP/.claude/.readback-installed"; out=$(runi --project "$PP" --uninstall 2>&1); rc=$?
  [ $rc -eq 1 ] && [ -f "$PP/.claude/victim.txt" ] && [ -f "$PP/.agents/agents/readback-reviewer.md" ] && [ "$(printf '%s\n' "$out" | grep -c 'rejected manifest entry')" = 2 ]; }
f_ag16() { fresh; mkdir -p "$PP/.claude" "$B/out"; ln -s "$B/out" "$PP/.claude/agents"; out=$(runi --project "$PP" 2>&1); rc=$?
  [ $rc -eq 1 ] && [ -z "$(ls -A "$B/out")" ] && printf '%s\n' "$out" | grep -q 'symlink in path, skipped.*agents/readback-reviewer\.md'; }
f_ag17() { fresh; runi --project "$PP" --agents >/dev/null 2>&1 || return 1; [ -d "$PP/.agents/skills" ] && [ ! -e "$PP/.agents/agents" ]; }
f_ag18() { fresh; out=$(runi --project "$PP" --dry-run 2>&1)
  for a in $AGENT_NAMES; do printf '%s\n' "$out" | grep -q "would copy .*/\.claude/agents/$a\.md" || return 1; done; [ -z "$(ls -A "$PP")" ]; }
check "AG1 each agent: front matter opens and closes, key: value lines only" f_ag1
check "AG2 each agent: the exact tools line" f_ag2
check "AG3 each agent: the keys are name, description, tools, model" f_ag3
check "AG4 each agent: name matches the file, model" f_ag4
check "AG5 each agent: description is a plain YAML scalar" f_ag5
check "AG6 agents/ holds exactly the three files" f_ag6
check "AG7 install --project: agents copied and in the manifest" f_ag7
check "AG8 a person's own reviewer agent is kept and not recorded" f_ag8
check "AG9 readback-plan rules" ag_has readback-plan 'file:line for every' 'against the base' OLD 'attacks it'
check "AG10 readback-triage waiver and timing rules" ag_has readback-triage 'Waived: ' 'never raise the bound'
check "AG10b readback-handoff names the agents" ag_has readback-handoff 'Agents: '
check "AG11 readback-review names the agent and asks for a timing" ag_has readback-review 'readback:readback-reviewer' 'hostile input'
check "AG19 review: a non-plugin reviewer gets its tools line read" grep -qF 'read its `tools:` line first' "$ROOT/skills/readback-review/SKILL.md"
check "AG20 brief: a Diff line in skill and template" sh -c "grep -q '^Diff: ' '$ROOT/skills/readback-review/SKILL.md' && grep -q '^Diff: ' '$ROOT/templates/reviewer-brief.md'"
check "AG21 brief: an unrun command counts without Bash" sh -c "grep -qF 'Without Bash, a command you did not run' '$ROOT/skills/readback-review/SKILL.md' && grep -qF 'Without Bash, a command you did not run' '$ROOT/templates/reviewer-brief.md'"
check "AG22 review: a memory line also ends the tool limit" grep -qF 'or the front matter has `memory:`' "$ROOT/skills/readback-review/SKILL.md"
check "AG12 uninstall removes the agents and keeps the person's file" f_ag12
check "AG12b uninstall leaves no empty agents folder" f_ag12b
check "AG13 uninstall keeps an edited agent and its manifest line" f_ag13
check "AG14 manifest line for another agent file: rejected" f_ag14
check "AG15 traversal and the agents root: both rejected" f_ag15
check "AG16 symlinked agents folder: nothing written through it" f_ag16
check "AG17 --agents puts no agent file under .agents" f_ag17
check "AG18 --dry-run lists the agents and writes nothing" f_ag18
agmut() { # agmut NAME AGENT SED_EXPR ROW_FN... (each row must fail on a copy of agents/ with one edit)
  name=$1; a=$2; expr=$3; shift 3
  M=$T/agmut; rm -rf "$M"; mkdir -p "$M"; cp "$ROOT"/agents/*.md "$M/" 2>/dev/null
  sed "$expr" "$ROOT/agents/$a.md" > "$M/$a.md" 2>/dev/null
  if cmp -s "$ROOT/agents/$a.md" "$M/$a.md" || [ ! -s "$M/$a.md" ]; then bad "$name (sed changed nothing)"; return; fi
  AD=$M
  for fn in "$@"; do if "$fn"; then bad "$name ($fn still passes)"; else ok "$name ($fn)"; fi; done
  AD=$ROOT/agents
}
agmut "AGM1 mut: Bash added to the reviewer" readback-reviewer 's/^tools: Read, Grep, Glob$/tools: Read, Grep, Glob, Bash/' f_ag2
agmut "AGM2 mut: tools misspelled tool" readback-reviewer 's/^tools:/tool:/' f_ag2 f_ag3
agmut "AGM3 mut: memory added" readback-reviewer 's/^model: opus$/&\
memory: project/' f_ag3
agmut "AGM4 mut: first --- removed" readback-reviewer '1d' f_ag1
imut "AGM5 mut: valid_rel accepts any file under agents/" install.sh 's|agents/readback-reviewer.md[|]agents/readback-planner.md[|]agents/readback-builder.md)|agents/*)|' f_ag14


echo "passed $PASS, failed $FAIL"
[ "$FAIL" -eq 0 ]
