#!/usr/bin/env bash
# readback installer: copies the rule, skills, Claude Code agents and hooks from this clone into a project or user config.
# No network, no sudo, never edits CLAUDE.md or AGENTS.md. Hook entries go into <CFG>/settings.json through
# scripts/settings-merge.sh (python3 or jq).
set -u
unset CDPATH

# Resolve symlinks in $0 (readlink without -f, for bash 3.2 and macOS).
SELF=$0
while [ -L "$SELF" ]; do
  sdir=$(cd -- "$(dirname -- "$SELF")" && pwd -P) || exit 1
  link=$(readlink "$SELF") || exit 1
  case $link in /*) SELF=$link ;; *) SELF=$sdir/$link ;; esac
done
ROOT=$(cd -- "$(dirname -- "$SELF")" && pwd -P) || exit 1
TAB=$(printf '\t')
CR=$(printf '\r')
CUR_TMP=
SENT=
trap 'if [ -n "$CUR_TMP" ]; then rm -f -- "$CUR_TMP"; fi; if [ -n "$SENT" ]; then rm -f -- "$SENT"; fi' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# canon PATH : physical absolute path; a missing tail is appended to its deepest existing ancestor
canon() {
  p=$1
  case $p in /*) ;; *) p=$PWD/$p ;; esac
  while [ "${#p}" -gt 1 ] && [ "${p%/}" != "$p" ]; do p=${p%/}; done
  rest=; q=$p
  while [ ! -d "$q" ] && [ "$q" != / ]; do
    rest=/$(basename -- "$q")$rest; q=$(dirname -- "$q")
  done
  case $rest in */..|*/../*|*/.|*/./*) return 1 ;; esac
  phys=$(cd -P -- "$q" && pwd -P) || return 1
  if [ "$phys" = / ]; then phys=; fi
  printf '%s' "$phys$rest"
}

# refuse_inside_clone PATH : a target under the readback clone is never written
refuse_inside_clone() {
  case $1/ in
    "$ROOT"/*)
      echo "install.sh: refusing a target inside the readback clone ($1 is inside $ROOT)." >&2
      exit 1 ;;
  esac
}

usage() {
  cat <<'USAGE'
Usage: install.sh [--project DIR | --user] [--agents] [--no-hooks] [--dry-run] [--uninstall] [--force]

  --project DIR  install into DIR/.claude (default: current directory)
  --user         install into ${CLAUDE_CONFIG_DIR:-$HOME/.claude}
  --agents       also copy the skills to .agents/skills (Codex, Cursor, Gemini CLI)
  --no-hooks     do not install the hooks (default: copy them to <config>/hooks/readback and add
                 entries tagged #readback to <config>/settings.json; needs python3 or jq;
                 skipped when the readback plugin is enabled and installed)
  --dry-run      print the actions, change nothing
  --uninstall    remove the hook entries and the files listed in the manifest that still match the shipped copy
  --force        replace a file that differs, after saving it as <file>.bak.<timestamp>
USAGE
}

SCOPE=
DIR=
AGENTS=0
DRY=0
UNINSTALL=0
FORCE=0
NOHOOKS=0

while [ $# -gt 0 ]; do
  case $1 in
    --project)
      if [ $# -lt 2 ] || [ -z "$2" ]; then echo "install.sh: --project needs a directory" >&2; exit 2; fi
      case $2 in -*) echo "install.sh: --project value must not start with '-': $2" >&2; exit 2 ;; esac
      if [ "$SCOPE" = user ]; then echo "install.sh: use --project or --user, not both" >&2; exit 2; fi
      SCOPE=project; DIR=$2; shift 2 ;;
    --user)
      if [ "$SCOPE" = project ]; then echo "install.sh: use --project or --user, not both" >&2; exit 2; fi
      SCOPE=user; shift ;;
    --agents) AGENTS=1; shift ;;
    --no-hooks) NOHOOKS=1; shift ;;
    --dry-run) DRY=1; shift ;;
    --uninstall) UNINSTALL=1; shift ;;
    --force) FORCE=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "install.sh: unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done
[ -n "$SCOPE" ] || SCOPE=project

if [ "$SCOPE" = user ]; then
  if [ -z "${HOME:-}" ]; then echo "install.sh: HOME is not set" >&2; exit 1; fi
  CFG=$(canon "${CLAUDE_CONFIG_DIR:-$HOME/.claude}") || { echo "install.sh: cannot resolve the config directory" >&2; exit 1; }
  AGENTS_ROOT=$(canon "$HOME/.agents") || { echo "install.sh: cannot resolve $HOME/.agents" >&2; exit 1; }
  refuse_inside_clone "$CFG"
  refuse_inside_clone "$AGENTS_ROOT"
else
  [ -n "$DIR" ] || DIR=$PWD
  if [ ! -d "$DIR" ]; then echo "install.sh: not a directory: $DIR" >&2; exit 1; fi
  DIR=$(cd -- "$DIR" && pwd -P) || exit 1
  case $DIR/ in
    "$ROOT"/*)
      echo "install.sh: refusing to install into the readback clone ($DIR is inside $ROOT)." >&2
      echo "Run it from your project, or pass --project DIR." >&2
      exit 1 ;;
  esac
  CFG=$(canon "$DIR/.claude") || { echo "install.sh: cannot resolve $DIR/.claude" >&2; exit 1; }
  AGENTS_ROOT=$(canon "$DIR/.agents") || { echo "install.sh: cannot resolve $DIR/.agents" >&2; exit 1; }
  refuse_inside_clone "$CFG"
  refuse_inside_clone "$AGENTS_ROOT"
fi

MANIFEST=$CFG/.readback-installed
STAMP=$(date +%Y%m%d%H%M%S)
FAILED=0

say() { printf '%s\n' "$*"; }

# root_dir NAME : directory a manifest root name stands for
root_dir() { case $1 in claude) printf '%s' "$CFG" ;; agents) printf '%s' "$AGENTS_ROOT" ;; *) return 1 ;; esac; }

HOOK_NAMES="lib test-guard claim-check gate-count session-start config-check"
SENT_TEXT="installed by readback install.sh; the hooks here stand down when the readback plugin is enabled"

# valid_rel NAME REL : only the shipped rule, readback skill files, the tier script, and (claude root only) the toggle script, the three agent files and the hook files are acceptable
valid_rel() {
  case $2 in /*|*..*) return 1 ;; esac
  if [ "$1" = claude ] && [ "$2" = rules/readback.md ]; then return 0; fi
  if [ "$1" = claude ]; then
    case $2 in
      hooks/readback/.installed) return 0 ;;
      hooks/readback/lib.sh|hooks/readback/test-guard.sh|hooks/readback/claim-check.sh|hooks/readback/gate-count.sh|hooks/readback/session-start.sh|hooks/readback/config-check.sh) return 0 ;;
      scripts/readback-toggle.sh) return 0 ;;
      agents/readback-reviewer.md|agents/readback-planner.md|agents/readback-builder.md) return 0 ;;
    esac
  fi
  case $2 in skills/readback-*/?*|skills/readback/?*|scripts/readback-tier.sh) return 0 ;; esac
  return 1
}

# src_of REL : the shipped file behind an installed path (hooks/readback/X.sh comes from hooks/X.sh)
src_of() {
  case $1 in
    hooks/readback/.installed) printf '%s' "$SENT" ;;
    hooks/readback/*) printf '%s' "$ROOT/hooks/${1#hooks/readback/}" ;;
    *) printf '%s' "$ROOT/$1" ;;
  esac
}

# linked_path DST BASE : succeed if DST or a parent below BASE is a symlink
linked_path() {
  p=$1
  while [ -n "$p" ] && [ "$p" != "$2" ] && [ "$p" != / ] && [ "$p" != . ]; do
    [ -L "$p" ] && return 0
    p=$(dirname -- "$p")
  done
  return 1
}

do_mkdir() {
  [ -d "$1" ] && return 0
  if [ $DRY -eq 1 ]; then say "would create dir  $1"; return 0; fi
  mkdir -p "$1" || { say "ERROR: cannot create $1"; FAILED=1; return 1; }
}

# atomic_copy SRC DST : copy to an unpredictable temp file in the same directory, then rename
atomic_copy() {
  CUR_TMP=$(mktemp "$(dirname -- "$2")/.readback.XXXXXX") || { CUR_TMP=; return 1; }
  if [ -L "$CUR_TMP" ]; then rm -f -- "$CUR_TMP"; CUR_TMP=; return 1; fi
  if cp "$1" "$CUR_TMP" && chmod 644 "$CUR_TMP" && mv -f "$CUR_TMP" "$2"; then CUR_TMP=; return 0; fi
  rm -f -- "$CUR_TMP"; CUR_TMP=
  return 1
}

# manifest_ok : the manifest path must be a plain file path, not a directory or a symlink
manifest_ok() {
  if [ -d "$MANIFEST" ]; then say "ERROR: manifest path is a directory: $MANIFEST"; return 1; fi
  if linked_path "$MANIFEST" "$CFG"; then say "ERROR: manifest is a symlink or sits behind one: $MANIFEST"; return 1; fi
  return 0
}

# record ROOTNAME REL : add the entry to the manifest right after the file is in place
record() {
  if [ $DRY -eq 1 ]; then return 0; fi
  line=$1$TAB$2
  if [ -f "$MANIFEST" ] && grep -qxF -- "$line" "$MANIFEST"; then return 0; fi
  if [ ! -d "$CFG" ]; then mkdir -p "$CFG" || { say "ERROR: cannot create $CFG"; FAILED=1; return 1; }; fi
  if ! printf '%s\n' "$line" >> "$MANIFEST"; then say "ERROR: cannot write manifest $MANIFEST"; FAILED=1; fi
}

# install_file ROOTNAME REL : copy ROOT/REL to the root's REL by state (absent / identical / different)
install_file() {
  rn=$1; rel=$2; src=$(src_of "$rel")
  base=$(root_dir "$rn"); dst=$base/$rel
  if linked_path "$dst" "$base"; then
    say "ERROR: symlink in path, skipped $dst"; FAILED=1; return 1
  fi
  if [ ! -e "$dst" ]; then
    if [ $DRY -eq 1 ]; then say "would copy        $dst"; return 0; fi
    do_mkdir "$(dirname -- "$dst")" || return 1
    if atomic_copy "$src" "$dst"; then say "copied           $dst"; record "$rn" "$rel"
    else say "ERROR: copy failed $dst"; FAILED=1; fi
  elif cmp -s "$src" "$dst"; then
    say "identical        $dst"
    record "$rn" "$rel"
  elif [ $FORCE -eq 1 ]; then
    if [ $DRY -eq 1 ]; then say "would back up and replace  $dst"; return 0; fi
    bak=$dst.bak.$STAMP; n=0
    while [ -e "$bak" ] || [ -L "$bak" ]; do n=$((n+1)); bak=$dst.bak.$STAMP.$n; done
    if cp "$dst" "$bak" && atomic_copy "$src" "$dst"; then
      say "replaced         $dst (backup: $bak)"
      record "$rn" "$rel"
    else say "ERROR: replace failed $dst"; FAILED=1; fi
  else
    say "differs, skipped $dst (use --force to replace; a backup is kept)"
  fi
}

# install_skills ROOTNAME : every skill file goes to the same relative path; the off and on skills and their script are Claude Code only
install_skills() {
  for f in "$ROOT"/skills/readback/* "$ROOT"/skills/readback-*/*; do
    [ -f "$f" ] || continue
    case $1:$f in agents:*/skills/readback-off/*|agents:*/skills/readback-on/*) continue ;; esac
    install_file "$1" "skills/${f#"$ROOT"/skills/}"
  done
  install_file "$1" scripts/readback-tier.sh # the /readback skill runs it from <root>/scripts
  if [ "$1" = claude ]; then # readback-off and readback-on run it from <root>/scripts
    install_file claude scripts/readback-toggle.sh
    tg=$CFG/scripts/readback-toggle.sh
    if [ $DRY -eq 0 ] && ! linked_path "$tg" "$CFG" && cmp -s "$ROOT/scripts/readback-toggle.sh" "$tg"; then chmod 755 "$tg" 2>/dev/null; fi
  fi
}

# install_subagents : the Claude Code agent files, into <config>/agents (claude root only; not the .agents root of --agents)
install_subagents() {
  for sa in reviewer planner builder; do install_file claude "agents/readback-$sa.md"; done
}

# list_flags : readback-off flags are state in the user config, not installed files: print them, never delete them
list_flags() {
  for fl in "${CLAUDE_CONFIG_DIR:-${HOME:-/nonexistent}/.claude}"/readback-off/*; do
    [ -e "$fl" ] || [ -L "$fl" ] || continue
    say "leftover off flag, kept: $fl (run scripts/readback-toggle.sh on to remove)"
  done
}

MERGE=$ROOT/scripts/settings-merge.sh
SETTINGS=$CFG/settings.json
if [ "$SCOPE" = user ]; then USERCFG=$CFG; else USERCFG=${CLAUDE_CONFIG_DIR:-${HOME:-/nonexistent}/.claude}; fi

# plugin_file FILE... : print the file that enables the readback plugin; the first file naming it decides, false does not count
plugin_file() {
  for pf in "$@"; do
    [ -f "$pf" ] || continue
    pv=$(tr -d '\r' < "$pf" 2>/dev/null | grep -oE '"readback@[^"]*"[[:space:]]*:[[:space:]]*(true|false)' | head -1 | grep -oE '(true|false)$')
    [ -n "$pv" ] || continue
    # enabled counts only with proof the plugin is installed
    if [ "$pv" = true ] && grep -qs '"readback@' "$USERCFG/plugins/installed_plugins.json"; then printf '%s' "$pf"; return 0; fi
    return 1
  done
  return 1
}

# tagged_in FILE : the file holds a hook entry tagged #readback
tagged_in() { [ -f "$1" ] && grep -q ' #readback"' "$1" 2>/dev/null; }

# install_hooks : the hook files and their settings.json entries, installed or skipped as a unit
install_hooks() {
  if [ $NOHOOKS -eq 1 ]; then say "hooks: skipped (--no-hooks)"; return 0; fi
  if [ "$SCOPE" = project ]; then pe=$(plugin_file "$DIR/.claude/settings.local.json" "$DIR/.claude/settings.json" "$USERCFG/settings.json")
  else pe=$(plugin_file "$USERCFG/settings.json"); fi
  if [ -n "$pe" ]; then say "hooks: skipped, the readback plugin is enabled in $pe (it brings the same hooks)"; return 0; fi
  if [ "$SCOPE" = project ]; then other=$USERCFG/settings.json; else other=$PWD/.claude/settings.json; fi
  od=$(canon "$(dirname -- "$other")") && other=$od/settings.json
  if [ "$other" != "$SETTINGS" ] && tagged_in "$other"; then
    say "ERROR: hooks are already installed through $other; two scopes would run every hook twice. Uninstall there first, or pass --no-hooks."
    FAILED=1; return 1
  fi
  if [ ! -f "$ROOT/hooks/hooks.json" ] || [ ! -f "$MERGE" ]; then say "ERROR: hooks/hooks.json or scripts/settings-merge.sh is missing from the clone"; FAILED=1; return 1; fi
  if linked_path "$SETTINGS" "$CFG"; then say "ERROR: symlink in path, hooks not installed: $SETTINGS"; FAILED=1; return 1; fi
  if [ "$SCOPE" = project ]; then cr='$CLAUDE_PROJECT_DIR/.claude/hooks/readback/'; else cr='${CLAUDE_CONFIG_DIR:-$HOME/.claude}/hooks/readback/'; fi
  mo=$("${BASH:-bash}" "$MERGE" check "$SETTINGS" 2>&1); mrc=$?
  if [ $mrc -eq 4 ]; then mo=$("${BASH:-bash}" "$MERGE" add "$SETTINGS" "$ROOT/hooks/hooks.json" "$cr" 2>&1); fi # no JSON tool: print what to paste
  if [ $mrc -ne 0 ]; then say "ERROR: hooks not installed, $SETTINGS cannot be edited:"; say "$mo"; FAILED=1; return 1; fi
  if [ $DRY -eq 1 ]; then
    say "would copy        $CFG/hooks/readback/ (hook files)"
    say "would add         hook entries tagged #readback to $SETTINGS"
    return 0
  fi
  before=$FAILED
  for h in $HOOK_NAMES; do install_file claude "hooks/readback/$h.sh"; done
  install_file claude hooks/readback/.installed
  if [ $FAILED -ne $before ]; then say "ERROR: hook files were not all copied; settings.json left alone"; return 1; fi
  mo=$("${BASH:-bash}" "$MERGE" add "$SETTINGS" "$ROOT/hooks/hooks.json" "$cr" 2>&1); mrc=$?
  if [ $mrc -eq 0 ]; then say "hooks: $mo $SETTINGS"
  else say "ERROR: hook entries not added to $SETTINGS:"; say "$mo"; FAILED=1; return 1; fi
  HOOKS_DONE=1
}

# strip_entries : remove every #readback entry from settings.json; non-zero when that failed (files must then stay)
strip_entries() {
  tagged_in "$SETTINGS" || [ -L "$SETTINGS" ] || return 0
  if [ $DRY -eq 1 ]; then say "would remove      hook entries tagged #readback from $SETTINGS"; return 0; fi
  mo=$("${BASH:-bash}" "$MERGE" remove "$SETTINGS" 2>&1); mrc=$?
  if [ $mrc -eq 0 ]; then say "hooks: $mo $SETTINGS"; return 0; fi
  say "ERROR: hook entries stay in $SETTINGS:"; say "$mo"; return 1
}

# printable TEXT : strip control characters before echoing manifest content
printable() { printf '%s' "$1" | LC_ALL=C tr -c '[:print:]' '?'; }

do_uninstall() {
  manifest_ok || return 1
  KEEP=; rc=0; HOLD=0
  strip_entries || { rc=1; HOLD=1; }
  if [ ! -f "$MANIFEST" ]; then say "no manifest at $MANIFEST; nothing more to remove"; return $rc; fi
  while IFS= read -r line || [ -n "$line" ]; do
    [ -n "$line" ] || continue
    case $line in
      *"$CR"*) say "rejected manifest entry (carriage return): $(printable "$line")"; rc=1; continue ;;
      *"$TAB"*) ;;
      *) say "rejected manifest entry (no tab): $(printable "$line")"; rc=1; continue ;;
    esac
    rn=${line%%"$TAB"*}; rel=${line#*"$TAB"}
    base=$(root_dir "$rn")
    if [ -z "$base" ] || ! valid_rel "$rn" "$rel"; then
      say "rejected manifest entry (not a readback file): $(printable "$line")"; rc=1; continue
    fi
    dst=$base/$rel
    case $rel in hooks/readback/*)
      if [ $HOLD -eq 1 ]; then say "kept (entries remain) $dst"; KEEP="$KEEP$line
"; continue; fi ;;
    esac
    if linked_path "$dst" "$base"; then
      say "ERROR: symlink in path, kept $dst"; KEEP="$KEEP$line
"; rc=1; continue
    fi
    if [ ! -e "$dst" ]; then say "already gone     $dst"; continue; fi
    if cmp -s "$(src_of "$rel")" "$dst"; then
      if [ $DRY -eq 1 ]; then say "would remove      $dst"
      elif rm "$dst"; then
        say "removed          $dst"
        rmdir "$(dirname -- "$dst")" 2>/dev/null
      else
        say "ERROR: cannot remove $dst"; KEEP="$KEEP$line
"; rc=1
      fi
    else
      say "edited, kept     $dst"
      KEEP="$KEEP$line
"
    fi
  done < "$MANIFEST"
  if [ $DRY -eq 1 ]; then return $rc; fi
  rmdir "$CFG/hooks" 2>/dev/null
  if [ -z "$KEEP" ]; then
    if rm -f "$MANIFEST"; then say "removed          $MANIFEST"
      rmdir "$CFG/skills" "$AGENTS_ROOT/skills" 2>/dev/null
    else say "ERROR: cannot remove $MANIFEST"; rc=1; fi
  else
    if CUR_TMP=$(mktemp "$CFG/.readback.XXXXXX") && printf '%s' "$KEEP" > "$CUR_TMP" && mv -f "$CUR_TMP" "$MANIFEST"; then
      CUR_TMP=; say "manifest kept with the remaining files: $MANIFEST"
    else
      if [ -n "$CUR_TMP" ]; then rm -f -- "$CUR_TMP"; fi; CUR_TMP=
      say "ERROR: cannot rewrite manifest $MANIFEST"; rc=1
    fi
  fi
  return $rc
}

if [ $DRY -eq 1 ]; then say "dry run: nothing will be changed"; fi
SENT=$(mktemp "${TMPDIR:-/tmp}/readback-sent.XXXXXX") || { SENT=; echo "install.sh: cannot create a temp file" >&2; exit 1; }
printf '%s\n' "$SENT_TEXT" > "$SENT"
HOOKS_DONE=0

if [ "$SCOPE" = project ]; then
  # the project's .claude is the user config dir (or a link to it): project-shaped hook entries there would make every project copy stand down
  uc=$(canon "${CLAUDE_CONFIG_DIR:-${HOME:-/nonexistent}/.claude}") || uc=
  if [ -n "$uc" ] && [ "$uc" = "$CFG" ]; then
    echo "install.sh: $DIR/.claude is your user config directory ($CFG). Run install.sh --user to install there." >&2
    exit 1
  fi
fi
if [ $UNINSTALL -eq 1 ]; then
  do_uninstall; rc=$?
  list_flags
  exit $rc
fi

manifest_ok || exit 1
say "scope: $SCOPE  target: $CFG"

install_file claude rules/readback.md
install_skills claude
install_subagents
if [ $AGENTS -eq 1 ]; then install_skills agents; fi
install_hooks

if [ "$SCOPE" = project ]; then
  if [ -e "$DIR/READBACK.md" ]; then say "exists, kept     $DIR/READBACK.md"
  elif [ $DRY -eq 1 ]; then say "would copy        $DIR/READBACK.md (from templates/PROJECT.md)"
  elif atomic_copy "$ROOT/templates/PROJECT.md" "$DIR/READBACK.md"; then say "copied           $DIR/READBACK.md (fill in the tier map, or run /readback-init)"
  else say "ERROR: cannot write $DIR/READBACK.md"; FAILED=1; fi
else
  say "user scope: create READBACK.md in each project from $ROOT/templates/PROJECT.md"
fi

say ""
say "CLAUDE.md and AGENTS.md were not touched."
if [ $AGENTS -eq 1 ]; then
  say "Other agents: paste $ROOT/rules/readback.md into your AGENTS.md (or the tool's persistent instructions)."
fi
if [ $HOOKS_DONE -eq 1 ]; then
  say "Hooks load at startup: restart Claude Code or open /hooks."
  if [ "$SCOPE" = project ]; then say "Commit .claude/hooks/readback/ with .claude/settings.json so the hooks work for everyone."; fi
  say "To turn one off, set READBACK_HOOKS_OFF or the Hooks off row in READBACK.md; a reinstall re-adds an entry you deleted by hand."
fi
say "Use one route only: do not also install the Claude Code plugin (rule, skills and agents would load twice)."
[ $FAILED -eq 0 ] || exit 1
exit 0
