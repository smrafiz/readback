#!/usr/bin/env bash
# ConfigChange (user, project, local settings): detect a settings change that switches readback off, and leave a marker.
# It never blocks and prints nothing at ConfigChange (Claude Code shows nothing from this event). test-guard (PreToolUse) and claim-check (Stop)
# find the marker, run `config-check.sh --note`, which re-derives the notice from the settings on disk, and show it once (cfgnote in lib.sh).
# Modes: no argument = ConfigChange (reads the hook input, writes the marker); --note = print the notice lines, no marker access.
# Plan: docs/plans/pr-e2.md.
set -u
exec 2>/dev/null # nothing this hook says is shown at ConfigChange; keep a stray lib.sh redirect error out of the output too
. "$(dirname "$0")/lib.sh" || exit 0
rb_on config-check || exit 0

# phys DIR : physical path of DIR, empty if it does not exist
phys() { (cd -P "$1" 2>/dev/null && pwd -P); }

CFG=${CLAUDE_CONFIG_DIR:-${HOME:-/nonexistent}/.claude}

# file_of SRC : the allow-listed settings file for a ConfigChange source (the input file_path is never used)
file_of() {
  case $1 in
    user_settings) printf '%s' "$CFG/settings.json" ;;
    project_settings) printf '%s' "$PROJ/.claude/settings.json" ;;
    local_settings) printf '%s' "$PROJ/.claude/settings.local.json" ;;
    *) return 1 ;;
  esac
}

# plugin_off : rule (a). Prints the settings file the notice names when the plugin copy (under <cfg>/plugins/) is disabled: the narrowest scope
# that names readback, else the user settings. shortcut: only under <cfg>/plugins/, since a --plugin-dir load is never in enabledPlugins.
plugin_off() {
  [ -f "$RB_LIBDIR/.installed" ] && return 1
  pa=$(phys "$RB_LIBDIR/..") || return 1; pc=$(phys "$CFG")
  [ -n "$pa" ] && [ -n "$pc" ] || return 1
  case $pa in "$pc"/plugins/*) ;; *) return 1 ;; esac
  rb_plugin_on; rc=$?; [ $rc = 2 ] && return 2; [ $rc = 1 ] || return 1 # 2: a settings file is too big to read, unknown: print nothing, the caller still leaves a marker
  for pf in "$PROJ/.claude/settings.local.json" "$PROJ/.claude/settings.json"; do
    [ -f "$pf" ] && grep -q '"readback@' "$pf" 2>/dev/null && { printf '%s' "$pf"; return 0; }
  done
  printf '%s' "$CFG/settings.json"
}

# cks SRC FILE : text rules (b), (c), (d), escape, size, validity on FILE. Prints two lines: the OFF kinds, then the CHK kinds (comma-joined).
cks() {
  ck_b=; ck_chk=; ck_src=/dev/null
  # (b) only for an install copy, on the file that holds its entries
  if [ -f "$RB_LIBDIR/.installed" ]; then
    ck_me=$(phys "$RB_LIBDIR")
    case $1 in
      user_settings) [ -n "$ck_me" ] && [ "$ck_me" = "$(phys "$CFG/hooks/readback")" ] && ck_b=1 ;;
      project_settings) [ -n "$ck_me" ] && [ "$ck_me" = "$(phys "$PROJ/.claude/hooks/readback")" ] && ck_b=1 ;;
    esac
  fi
  if [ -e "$2" ]; then
    if [ -f "$2" ] && [ -r "$2" ]; then ck_src=$2
    else printf '\nunreadable\n'; return 0; fi
  elif [ -z "$ck_b" ]; then printf '\n\n'; return 0   # absent: only (b) can fire
  fi
  ck_n=$(head -c 262145 "$ck_src" 2>/dev/null | wc -c | tr -d ' ')
  if [ "${ck_n:-0}" -gt 262144 ]; then printf '\nover 262144 bytes\n'; return 0; fi
  head -c 262145 "$ck_src" 2>/dev/null | tr '\000\002\n' '\001\001\002' | awk -v B="$ck_b" '
    # scan(s): one linear walk over the string tokens of s (split on quotes; an odd run of backslashes before a quote keeps it inside the string).
    # NESC counts keys holding an ASCII-range \u escape, NESCE those inside an "env" block, ND env keys that are a settings-off-routes D3 term.
    # An env block starts at a key "env" (not a value) followed by : and {, and ends at its matching } outside strings; nothing inside it can end it early.
    function scan(s,   n, p, i, seg, inq, buf, k, envd, pend, isk, j, m, q, tmp, c, pos, cur, bs) {
      NESC = 0; NESCE = 0; ND = 0; n = split(s, p, "\""); inq = 0; envd = 0; pend = 0; pos = 1
      for (i = 1; i <= n; i++) {
        seg = p[i]; cur = pos; pos = pos + length(seg) + 1 # cur: offset of this piece in s; pos: of the next one
        if (!inq) {
          if (pend) { pend = 0; if (match(seg, /^[ \t\r\n\002]*:[ \t\r\n\002]*\{/)) { envd = 1; seg = substr(seg, RLENGTH + 1) } }
          if (envd > 0) { # depth of braces in this outside-string stretch, piece by piece (no per-character loop)
            m = split(seg, q, "}")
            for (j = 1; j <= m && envd > 0; j++) { c = split(q[j], tmp, "{"); if (c > 0) envd += c - 1; if (j < m) envd-- }
          }
          if (i < n) { inq = 1; bs = pos }
          continue
        }
        if (i < n && ("x" seg) ~ /[^\\](\\\\)*\\$/) continue # the trailing run of backslashes is odd: the quote is escaped
        inq = 0; if (bs == cur) buf = seg; else buf = substr(s, bs, cur + length(seg) - bs) # the string body, taken once (no per-piece concatenation: that is quadratic) (one piece, no escaped quote: seg is the body; macOS awk substr re-measures s per call)
        isk = (i < n && p[i + 1] ~ /^[ \t\r\n\002]*:/)
        if (isk) {
          k = tolower(buf)
          if (k ~ /\\u00[0-7][0-9a-f]/) { NESC++; if (envd > 0) NESCE++ }
          if (envd > 0 && (k == "path" || k == "home" || k == "bash_env" || k == "claude_config_dir" || k == "claude_project_dir" ||
              index(k, "readback_hooks") == 1 || index(k, "git_") == 1 || index(k, "bash_func_") == 1 || index(k, "claude_plugin_") == 1 ||
              index(k, "\\u") > 0)) ND++
          if (buf == "env" && p[i + 1] ~ /^[ \t\r\n\002]*:[ \t\r\n\002]*\{/) pend = 1
        }
      }
    }
    # cnt(s, nm): how many "hooks/readback/NM.sh ... #readback\"" entries s holds (non-overlapping). Split once on the path, then match each piece anchored: linear.
    function cnt(s, nm,   n, a, i, c, re) {
      re = "^([^\"\\\\]|\\\\.)* #readback\""; c = 0
      n = split(s, a, "hooks/readback/" nm "\\.sh")
      for (i = 2; i <= n; i++) if (match(a[i], re)) c++
      return c
    }
    { t = $0 } # one record: LF was mapped to \002 above (a raw \002 and NUL both became \001, invalid), so there is no per-line concatenation
    END {
      if (substr(t, 1, 3) == "\357\273\277") t = substr(t, 4)
      off = ""; chk = ""
      # first and last non-space byte without gsub (gsub is slow with 262000 matches); \002 stands for LF
      f = match(t, /[^ \t\r\n\002]/); fc = (f > 0) ? substr(t, f, 1) : ""
      l = match(t, /[^ \t\r\n\002][ \t\r\n\002]*$/); lc = (l > 0) ? substr(t, l, 1) : ""
      if (fc != "" && (fc != "{" || lc != "}")) chk = "not valid JSON"
      else if (t ~ /[\001\003-\010\013\014\016-\037]/) chk = "not valid JSON"
      if (B != "") {
        n = split("session-start test-guard claim-check gate-count config-check", nm, " "); split("1 1 1 2 1", need, " "); miss = ""
        for (i = 1; i <= n; i++) if (cnt(t, nm[i]) < need[i]) miss = miss (miss == "" ? "" : ", ") nm[i]
        if (miss != "") off = "hook entries removed: " miss
      }
      if (t ~ /"disableAllHooks"[ \t\r\n\002]*:[ \t\r\n\002]*true/) off = off (off == "" ? "" : ", ") "disableAllHooks"
      if (t ~ /"allowManagedHooksOnly"[ \t\r\n\002]*:[ \t\r\n\002]*true/) off = off (off == "" ? "" : ", ") "allowManagedHooksOnly"
      # (d) and escape: one walk; env keys count only inside an env block
      scan(t)
      if (ND > 0) off = off (off == "" ? "" : ", ") "hook settings env"
      if (NESC > NESCE) off = off (off == "" ? "" : ", ") "escaped key"
      print off; print chk
    }'
}

# kinds_of SRC : "<off>\n<chk>" for SRC's file, rule (a) not included
kinds_of() { local f; f=$(file_of "$1") || return 1; cks "$1" "$f"; }

# msg KIND LIST FILE : one notice line (literal text, plan D4)
msg() {
  if [ "$1" = OFF ]; then
    printf 'readback: a settings change switches readback off (%s) in %s. The change is already saved: a plugin disable applies within seconds, other settings when Claude Code restarts; readback cannot stop it. If you did not mean it: undo it in %s (for a disabled plugin run /plugin and enable readback, or reinstall readback), then restart Claude Code. If you meant it: restart Claude Code.\n' "$2" "$3" "$3"
  else
    printf 'readback: could not check a settings change (%s) in %s. If Claude Code cannot read the file either, readback may be off after a restart. Check the file, then restart Claude Code.\n' "$2" "$3"
  fi
}

if [ "${1:-}" = --note ]; then
  af=$(plugin_off); seen=
  for src in user_settings project_settings local_settings; do
    f=$(file_of "$src"); r=$(cks "$src" "$f"); off=$(printf '%s\n' "$r" | sed -n 1p); chk=$(printf '%s\n' "$r" | sed -n 2p)
    if [ -n "$af" ] && [ "$af" = "$f" ]; then off="plugin disabled${off:+, $off}"; af=; fi
    for k in OFF CHK; do
      if [ $k = OFF ]; then l=$off; else l=$chk; fi
      [ -n "$l" ] || continue
      line=$(msg $k "$l" "$f")
      case "$seen" in *"
$line
"*) ;; *) seen="$seen
$line
"; printf '%s\n' "$line" ;; esac
    done
  done
  # (a) naming a file that is not one of the three sources cannot happen: plugin_off returns one of them
  exit 0
fi

# ConfigChange
rb_read 65536 || exit 0
src=$(rb_field source)
file_of "$src" >/dev/null || exit 0
sid=$(rb_field session_id | tr -cd 'A-Za-z0-9-'); [ -n "$sid" ] || exit 0
hit=$(plugin_off); hr=$?; r=$(kinds_of "$src")
[ -n "$hit" ] || [ "$hr" = 2 ] || [ -n "$(printf '%s' "$r" | tr -d '\n')" ] || exit 0
mkdir -p "$STATE" 2>/dev/null
( set -C; : > "$STATE/cfgnote-$sid" ) 2>/dev/null
: # last command, so rc 0 (and a syntax error after it is reached: the hooks.json tail || true maps it to 0)
