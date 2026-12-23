#!/usr/bin/env bash
# readback-toggle.sh off|on|status [--global]
# Turns the readback hooks off or on by a flag file outside the repo: <config>/readback-off/p-<cksum of the project root>
# (one project) or <config>/readback-off/global (all projects). <config> is CLAUDE_CONFIG_DIR or $HOME/.claude.
# `off` writes the flag only when a person typed /readback-off in a session transcript in the last 2 minutes (line 2 of the flag names it).
# Exit 0 ok, 1 cannot read or write the state, 2 usage. Plain bash, no jq or python.
set -u
LC_ALL=C; export LC_ALL

usage() {
  echo "usage: readback-toggle.sh off|on|status [--global]" >&2
  exit 2
}
die() { printf 'readback-toggle: %s\n' "$1" >&2; exit 1; }

# keep equal to rb_root in hooks/lib.sh: the hook and this script must compute the same root
rb_root() {
  rb_d=${CLAUDE_PROJECT_DIR:-}
  if [ -z "$rb_d" ]; then
    rb_d=$PWD
    while [ ! -f "$rb_d/READBACK.md" ]; do [ -n "$rb_d" ] || break; rb_d=${rb_d%/*}; done
    [ -n "$rb_d" ] || rb_d=$(git rev-parse --show-toplevel 2>/dev/null) || rb_d=
    [ -n "$rb_d" ] || rb_d=$PWD
  fi
  (cd -P "$rb_d" 2>/dev/null && pwd -P) || printf '%s\n' "$rb_d"
}

cmd=${1:-}
[ $# -gt 0 ] && shift
case $cmd in off|on|status) ;; *) usage ;; esac
glob=0
for a in "$@"; do
  case $a in --global) glob=1 ;; *) usage ;; esac
done

CFG=${CLAUDE_CONFIG_DIR:-}
[ -n "$CFG" ] || { [ -n "${HOME:-}" ] && CFG=$HOME/.claude; }
[ -n "$CFG" ] || die "no config dir: set HOME or CLAUDE_CONFIG_DIR"
D=$CFG/readback-off
ROOT=$(rb_root)
KEY=$(printf '%s' "$ROOT" | cksum 2>/dev/null); KEY=${KEY%% *}
case $KEY in ''|*[!0-9]*) KEY= ;; esac
F=$D/p-$KEY
G=$D/global

# first_line FILE : first line of a readable plain file
first_line() { fl=; IFS= read -r fl 2>/dev/null < "$1"; printf '%s' "$fl"; }
# plain FILE : a regular file, not a symlink
plain() { [ -f "$1" ] && [ ! -L "$1" ]; }
# write_flag FILE FIRSTLINE SECONDLINE : temp file in the same directory, then rename, so a reader never sees a partial file
write_flag() {
  [ ! -d "$D" ] && { mkdir -p "$D" 2>/dev/null || die "cannot write $CFG (cannot create $D)"; }
  tmp=$(mktemp "$D/.tmp.XXXXXX" 2>/dev/null) || die "cannot write $CFG (no temp file in $D)"
  printf '%s\n%s\n' "$2" "$3" > "$tmp" 2>/dev/null && mv -f "$tmp" "$1" 2>/dev/null ||
    { rm -f "$tmp" 2>/dev/null; die "cannot write $CFG (cannot write $1)"; }
}
# not_through_link : never write or remove through a symlinked flag directory
not_through_link() { [ ! -L "$D" ] || die "$D is a symlink: refusing to use it"; }
# hooks/lib.sh: the same candidates for off (needs rb_hcmd) and status
lib=
for l in "$(dirname "$0")/lib.sh" "$(dirname "$0")/../hooks/lib.sh" "$(dirname "$0")/../hooks/readback/lib.sh" \
         "$CFG/hooks/readback/lib.sh"; do
  [ -f "$l" ] && { lib=$l; break; }
done
# find_witness global|project : sets WSID and WUUID from the newest session transcript (<config>/projects/<slug>/<sid>.jsonl, written in the last
# 2 minutes) whose LAST person-typed /readback-on|off line is an off for this scope: project = cwd at or under the root, global = typed with --global
# and that line is still the last such hit when the transcript is read again with its uuid (rb_hcmd drops a line that reuses an earlier uuid); a failed read skips the transcript
find_witness() {
  WSID=; WUUID=; WCUT=
  [ -d "$CFG/projects" ] || return 1
  while IFS= read -r wf; do
    [ -n "$wf" ] || continue
    [ "$(wc -c < "$wf" 2>/dev/null | tr -d ' ')" -le 134217728 ] 2>/dev/null || { WCUT=1; continue; } # over the 128 MB file cap: rb_hcmd would return nothing
    wh=$(rb_hcmd "$wf") || { WCUT=1; continue; }
    wl=$(printf '%s\n' "$wh" | if [ "$1" = global ]; then cat; else awk '$3 != "g"'; fi | tail -n 1) # a project flag needs a non --global witness, as rb_flag_scope project does
    [ -n "$wl" ] || continue
    IFS=' ' read -r wu wk wg wc <<EOL
$wl
EOL
    [ "$wk" = off ] || continue
    if [ "$1" = global ]; then
      [ "$wg" = g ] || continue
    else
      case $wc in /*) ;; *) continue ;; esac
      wp=$(cd -P "$wc" 2>/dev/null && pwd -P) || continue
      case $wp/ in "$ROOT"/*) ;; *) continue ;; esac
    fi
    wv=$(rb_hcmd "$wf" "$wu") || { WCUT=1; continue; }
    [ "$(printf '%s\n' "$wv" | grep -v '^+$' | if [ "$1" = global ]; then cat; else awk '$3 != "g"'; fi | tail -n 1)" = "$wl" ] || continue # with its uuid the line must still be the last hit (not a reused uuid)
    wb=${wf##*/}; wb=${wb%.jsonl}
    case $wb in ''|*[!A-Za-z0-9-]*) continue ;; esac
    WSID=$wb; WUUID=$wu
    return 0
  done <<EOL
$(find "$CFG/projects" -mindepth 2 -maxdepth 2 -type f -name '*.jsonl' -mmin -2 -exec ls -t {} + 2>/dev/null)
EOL
  return 1
}
# no_witness global|project : the refusal; nothing was written
no_witness() {
  if [ "$1" = global ]; then echo "readback-toggle: no person-typed /readback-off --global in the last 2 minutes; nothing written"
  else echo "readback-toggle: no person-typed /readback-off in a session running in this project in the last 2 minutes; nothing written"; fi
  [ -z "${WCUT:-}" ] || echo "readback-toggle: a session transcript here was too large to check (over 128 MB, or over 16 MB of command lines), so a /readback-off typed in it cannot be seen"
  echo "readback stays ON. Type /readback-off yourself to switch it off."
  exit 1
}
# proj_info : the root the flag is keyed to, and the nearest parent that also has READBACK.md (hooks started there check that parent)
proj_info() {
  echo "project: $ROOT"
  pp=${ROOT%/*}
  while [ -n "$pp" ]; do
    if [ -f "$pp/READBACK.md" ]; then
      echo "warning: $pp also has READBACK.md. If Claude Code was started there, run /readback-off from $pp."
      break
    fi
    pp=${pp%/*}
  done
}
# not_odd FILE : a flag path that exists must be a plain file
not_odd() { [ ! -e "$1" ] && [ ! -L "$1" ] || plain "$1" || die "flag is not a regular file: $1"; }

case $cmd in
  off)
    not_through_link
    [ -n "${lib:-}" ] && [ -n "${BASH_VERSION:-}" ] && { . "$lib" 2>/dev/null || lib=; } || lib=
    [ -n "${lib:-}" ] || die "cannot verify the person's /readback-off: hooks/lib.sh not found"
    if [ $glob = 1 ]; then
      not_odd "$G"
      if plain "$G" && rb_flag_scope global; then echo "readback: already OFF (all projects)"; exit 0; fi
      find_witness global || no_witness global
      write_flag "$G" "all projects" "w $WSID $WUUID"
      echo "readback: OFF (all projects)"
      echo "this also silences sessions that are already running"
    else
      [ -n "$KEY" ] || die "cannot compute the project key: cksum not found or printed nothing; nothing written"
      not_odd "$F"
      if plain "$F" && rb_flag_scope project; then echo "readback: already OFF (this project)"; proj_info; exit 0; fi
      find_witness project || no_witness project
      write_flag "$F" "$ROOT" "w $WSID $WUUID"
      echo "readback: OFF (this project)"
      proj_info
    fi
    echo "state: $D"
    ;;
  on)
    not_through_link
    if [ $glob = 1 ]; then
      not_odd "$G"
      if plain "$G"; then rm -f "$G" 2>/dev/null || die "cannot remove $G"; msg="readback: ON (all projects)"
      else msg="readback: already ON (all projects)"; fi
      if [ -n "$KEY" ] && plain "$F" && [ "$(first_line "$F")" = "$ROOT" ]; then
        echo "readback: still OFF (this project flag is set): run /readback-on"
      else echo "$msg"; fi
      exit 0
    fi
    [ -z "$KEY" ] || not_odd "$F"
    # remove this project's flag, and any flag whose path is the root or a parent of the current directory
    n=0
    for f in "$D"/p-*; do
      plain "$f" || continue
      p=$(first_line "$f")
      [ -n "$p" ] || continue
      case "$ROOT" in "$p") ;; *) case "$PWD/" in "$p"/*) ;; *) continue ;; esac ;; esac
      rm -f "$f" 2>/dev/null || die "cannot remove $f"
      n=$((n+1))
    done
    if plain "$G"; then echo "readback: still OFF (all projects flag is set): run /readback-on --global"
    elif [ $n -gt 0 ]; then echo "readback: ON (this project)"; else echo "readback: already ON (this project)"; fi
    ;;
  status)
    st_proj=; st_glob=; notes=
    if [ -L "$D" ]; then notes="flag directory is a symlink: ignored ($D)"
    elif [ -d "$D" ]; then
      if [ -e "$G" ] || [ -L "$G" ]; then
        if plain "$G" && [ -r "$G" ]; then st_glob=1; else notes="flag is not a regular file or not readable: $G"; fi
      fi
      if [ -z "$KEY" ]; then notes="${notes:+$notes
}project flag not checked: cksum not found"
      elif [ -e "$F" ] || [ -L "$F" ]; then
        if plain "$F" && [ -r "$F" ]; then
          if [ "$(first_line "$F")" = "$ROOT" ]; then st_proj=1
          else notes="${notes:+$notes
}flag $F names another path: ignored"; fi
        else notes="${notes:+$notes
}flag is not a regular file or not readable: $F"; fi
      fi
    fi
    # the hooks' own view: sourced in a subshell, so a lib.sh that does not parse cannot stop this script
    reasons=; hookline="hooks: not found"
    if [ -n "${lib:-}" ]; then
      if [ -z "${BASH_VERSION:-}" ]; then hookline="hooks: $lib (not read: this shell is not bash)"
      else
        hookline="hooks: $lib"
        [ -f "$(dirname "$lib")/.installed" ] && hookline="$hookline (installed copy)"
        reasons=$(
          . "$lib" 2>/dev/null || { echo "could not read $lib"; exit 0; }
          PROJ=$ROOT
          [ "${READBACK_HOOKS:-1}" = 0 ] && echo "READBACK_HOOKS=0: hooks off"
          rb_offset
          set -- $RB_OFF
          if [ "${READBACK_HOOKS_OFF+x}" ]; then [ $# -gt 0 ] && echo "READBACK_HOOKS_OFF: $*"
          else [ $# -gt 0 ] && echo "Hooks off row: $*"; fi
          [ -n "$RB_OFFWARN" ] && echo "Hooks off warning: $RB_OFFWARN"
          if [ -f "$RB_LIBDIR/.installed" ]; then
            rb_plugin_on && echo "installed copy stands down: the readback plugin is enabled and installed"
            rb_plugin_on || { rb_dup_user session-start && echo "installed copy stands down: the user scope has its own copy"; }
          fi
          exit 0
        )
      fi
    fi
    if [ -f "$ROOT/READBACK.md" ]; then rbm=present; else rbm=missing; fi
    # missing from the working copy but tracked in git HEAD: the hooks act (rb_on)
    mdgit=
    if [ $rbm = missing ] && [ -n "${lib:-}" ] && [ -n "${BASH_VERSION:-}" ]; then
      mdgit=$(
        . "$lib" 2>/dev/null || exit 0
        PROJ=$ROOT
        rb_tracked; case $? in (0) echo 1 ;; (2) echo 2 ;; esac
        exit 0
      )
    fi
    # a flag counts only with a person-typed /readback-off behind it (the hooks' own check); no lib.sh to ask: as before
    bad_proj=; bad_glob=
    if [ -n "$st_proj$st_glob" ] && [ -n "${lib:-}" ] && [ -n "${BASH_VERSION:-}" ]; then
      vt=$(
        . "$lib" 2>/dev/null || exit 0
        PROJ=$ROOT
        [ -z "$st_glob" ] || { rb_flag_scope global && echo g; }
        [ -z "$st_proj" ] || { rb_flag_scope project && echo p; }
        exit 0
      )
      case $vt in *g*) ;; *) [ -z "$st_glob" ] || { st_glob=; bad_glob=1; } ;; esac
      case $vt in *p*) ;; *) [ -z "$st_proj" ] || { st_proj=; bad_proj=1; } ;; esac
    fi
    if [ -n "$st_proj$st_glob" ]; then
      [ -n "$st_proj" ] && echo "readback: OFF (this project)"
      [ -n "$st_glob" ] && echo "readback: OFF (all projects)"
    elif [ -n "$bad_proj$bad_glob" ]; then
      echo "readback: ON (an off flag for ${bad_proj:+this project}${bad_proj:+${bad_glob:+ and }}${bad_glob:+all projects} has no person-typed /readback-off record: ignored)"
    elif [ -n "$reasons" ]; then echo "readback: ON (some hooks are quiet, see below)"
    elif [ "$mdgit" = 1 ]; then echo "readback: ON (READBACK.md is missing here but tracked in git: the hooks act)"
    elif [ "$mdgit" = 2 ]; then echo "readback: ON (READBACK.md is missing here and git could not read this repo: the hooks act)"
    elif [ $rbm = missing ]; then echo "readback: ON (acts only if READBACK.md exists: missing)"
    else echo "readback: ON"; fi
    echo "project: $ROOT"
    case $mdgit in 1) echo "READBACK.md: $rbm (tracked in git)" ;; 2) echo "READBACK.md: $rbm (git error)" ;; *) echo "READBACK.md: $rbm" ;; esac
    [ -n "$notes" ] && printf '%s\n' "$notes"
    [ -n "$reasons" ] && printf '%s\n' "$reasons"
    echo "$hookline"
    ;;
esac
exit 0
