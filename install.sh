#!/usr/bin/env bash
# readback installer: copies the rule and skills from this clone into a project or user config.
# No network, no sudo, never edits CLAUDE.md or AGENTS.md.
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

usage() {
  cat <<'USAGE'
Usage: install.sh [--project DIR | --user] [--agents] [--dry-run] [--uninstall] [--force]

  --project DIR  install into DIR/.claude (default: current directory)
  --user         install into ${CLAUDE_CONFIG_DIR:-$HOME/.claude}
  --agents       also copy the skills to .agents/skills (Codex, Cursor, Gemini CLI)
  --dry-run      print the actions, change nothing
  --uninstall    remove the files listed in the manifest that still match the shipped copy
  --force        replace a file that differs, after saving it as <file>.bak.<timestamp>
USAGE
}

SCOPE=
DIR=
AGENTS=0
DRY=0
UNINSTALL=0
FORCE=0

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
  if [ -n "${CLAUDE_CONFIG_DIR:-}" ]; then CFG=$CLAUDE_CONFIG_DIR; else CFG=$HOME/.claude; fi
  AGENTS_ROOT=$HOME/.agents
  case $CFG/ in "$ROOT"/*) echo "install.sh: refusing a target inside the readback clone ($CFG)." >&2; exit 1 ;; esac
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
  CFG=$DIR/.claude
  AGENTS_ROOT=$DIR/.agents
fi

MANIFEST=$CFG/.readback-installed
STAMP=$(date +%Y%m%d%H%M%S)
NEWLINES=
FAILED=0

say() { printf '%s\n' "$*"; }

# root_dir NAME : directory a manifest root name stands for
root_dir() { case $1 in claude) printf '%s' "$CFG" ;; agents) printf '%s' "$AGENTS_ROOT" ;; *) return 1 ;; esac; }

# valid_rel NAME REL : only the shipped rule and readback skill files are acceptable
valid_rel() {
  case $2 in /*|*..*) return 1 ;; esac
  if [ "$1" = claude ] && [ "$2" = rules/readback.md ]; then return 0; fi
  case $2 in skills/readback-*/?*) return 0 ;; esac
  return 1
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

# atomic_copy SRC DST : copy to a temp file in the same directory, then rename
atomic_copy() {
  tmp=$2.tmp.$$
  if cp "$1" "$tmp" && mv -f "$tmp" "$2"; then return 0; fi
  rm -f "$tmp"
  return 1
}

# install_file ROOTNAME REL : copy ROOT/REL to the root's REL by state (absent / identical / different)
install_file() {
  rn=$1; rel=$2; src=$ROOT/$rel
  base=$(root_dir "$rn"); dst=$base/$rel
  entry="$rn$TAB$rel
"
  if linked_path "$dst" "$base"; then
    say "ERROR: symlink in path, skipped $dst"; FAILED=1; return 1
  fi
  if [ ! -e "$dst" ]; then
    if [ $DRY -eq 1 ]; then say "would copy        $dst"; NEWLINES="$NEWLINES$entry"; return 0; fi
    do_mkdir "$(dirname -- "$dst")" || return 1
    if atomic_copy "$src" "$dst"; then say "copied           $dst"; NEWLINES="$NEWLINES$entry"
    else say "ERROR: copy failed $dst"; FAILED=1; fi
  elif cmp -s "$src" "$dst"; then
    say "identical        $dst"
    NEWLINES="$NEWLINES$entry"
  elif [ $FORCE -eq 1 ]; then
    if [ $DRY -eq 1 ]; then say "would back up and replace  $dst"; NEWLINES="$NEWLINES$entry"; return 0; fi
    bak=$dst.bak.$STAMP; n=0
    while [ -e "$bak" ]; do n=$((n+1)); bak=$dst.bak.$STAMP.$n; done
    if cp "$dst" "$bak" && atomic_copy "$src" "$dst"; then
      say "replaced         $dst (backup: $bak)"
      NEWLINES="$NEWLINES$entry"
    else say "ERROR: replace failed $dst"; FAILED=1; fi
  else
    say "differs, skipped $dst (use --force to replace; a backup is kept)"
  fi
}

# install_skills ROOTNAME : every skill file goes to the same relative path
install_skills() {
  for f in "$ROOT"/skills/readback-*/*; do
    [ -f "$f" ] || continue
    install_file "$1" "skills/${f#"$ROOT"/skills/}"
  done
}

do_uninstall() {
  if [ ! -f "$MANIFEST" ]; then say "no manifest at $MANIFEST; nothing to remove"; return 0; fi
  if linked_path "$MANIFEST" "$CFG"; then say "ERROR: manifest is a symlink, nothing removed"; return 1; fi
  KEEP=; rc=0
  while IFS="$TAB" read -r rn rel; do
    [ -n "$rn" ] || continue
    base=$(root_dir "$rn")
    if [ -z "$base" ] || ! valid_rel "$rn" "$rel"; then
      say "rejected manifest entry (not a readback file): $rn $rel"; rc=1; continue
    fi
    dst=$base/$rel
    if linked_path "$dst" "$base"; then
      say "ERROR: symlink in path, kept $dst"; KEEP="$KEEP$rn$TAB$rel
"; rc=1; continue
    fi
    if [ ! -e "$dst" ]; then say "already gone     $dst"; continue; fi
    if cmp -s "$ROOT/$rel" "$dst"; then
      if [ $DRY -eq 1 ]; then say "would remove      $dst"
      elif rm "$dst"; then
        say "removed          $dst"
        rmdir "$(dirname -- "$dst")" 2>/dev/null
      else
        say "ERROR: cannot remove $dst"; KEEP="$KEEP$rn$TAB$rel
"; rc=1
      fi
    else
      say "edited, kept     $dst"
      KEEP="$KEEP$rn$TAB$rel
"
    fi
  done < "$MANIFEST"
  if [ $DRY -eq 1 ]; then return $rc; fi
  if [ -z "$KEEP" ]; then rm -f "$MANIFEST" && say "removed          $MANIFEST"
  else printf '%s' "$KEEP" > "$MANIFEST"; say "manifest kept with the remaining files: $MANIFEST"; fi
  return $rc
}

[ $DRY -eq 1 ] && say "dry run: nothing will be changed"

if [ $UNINSTALL -eq 1 ]; then
  do_uninstall
  exit $?
fi

say "scope: $SCOPE  target: $CFG"

install_file claude rules/readback.md
install_skills claude
if [ $AGENTS -eq 1 ]; then install_skills agents; fi

if [ "$SCOPE" = project ]; then
  if [ -e "$DIR/READBACK.md" ]; then say "exists, kept     $DIR/READBACK.md"
  elif [ $DRY -eq 1 ]; then say "would copy        $DIR/READBACK.md (from templates/PROJECT.md)"
  elif atomic_copy "$ROOT/templates/PROJECT.md" "$DIR/READBACK.md"; then say "copied           $DIR/READBACK.md (fill in the tier map)"
  else say "ERROR: cannot write $DIR/READBACK.md"; FAILED=1; fi
else
  say "user scope: create READBACK.md in each project from $ROOT/templates/PROJECT.md"
fi

if [ $DRY -eq 0 ] && [ -n "$NEWLINES" ]; then
  if linked_path "$MANIFEST" "$CFG"; then say "ERROR: manifest is a symlink, not written"; FAILED=1
  else
    do_mkdir "$CFG"
    # keep earlier entries that this run did not list again
    OLD=
    if [ -f "$MANIFEST" ]; then
      while IFS="$TAB" read -r rn rel; do
        [ -n "$rn" ] || continue
        case "
$NEWLINES" in *"
$rn$TAB$rel
"*) ;; *) OLD="$OLD$rn$TAB$rel
" ;; esac
      done < "$MANIFEST"
    fi
    printf '%s%s' "$OLD" "$NEWLINES" > "$MANIFEST.tmp.$$" && mv -f "$MANIFEST.tmp.$$" "$MANIFEST" && say "manifest         $MANIFEST"
  fi
fi

say ""
say "CLAUDE.md and AGENTS.md were not touched."
if [ $AGENTS -eq 1 ]; then
  say "Other agents: paste $ROOT/rules/readback.md into your AGENTS.md (or the tool's persistent instructions)."
fi
say "Use one route only: do not also install the Claude Code plugin (rule and skills would load twice)."
[ $FAILED -eq 0 ] || exit 1
exit 0
