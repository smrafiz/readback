# Row filter for tests/test-hooks.sh: `bash tests/test-hooks.sh [ID...]`, ID = the first word of a row's name (docs/plans/pr-b1.md).
# Sourced. The suite sets PASS, FAIL, BASH_BIN, T and HD, and calls rows_init "$@" before its first row and rows_end last.
# Pass 1 runs the selected table rows and mutations; hook runners do nothing elsewhere. Pass 2 runs the inline rows for IDs pass 1 did not report.
# Arguments only, never an environment variable: one left in a shell would silently shrink a full run.

rows_has() { case $ROWS_LIST in *" $1 "*) return 0 ;; esac; return 1; }

# rows_init "$@" : ROWS_N = number of IDs (0 = full run). Internal form, used by the suite's own child runs: --rb-child FILE PASS DONE ID...
# DONE (may be empty): IDs the parent reported from table rows or mutations only, so the child needs no pass 2 for them.
rows_init() {
  ROWS_OUT=; ROWS_PASS=1; ROWS_WANT=; ROWS_DONE=
  if [ "${1:-}" = --rb-child ]; then ROWS_OUT=$2; ROWS_PASS=$3; ROWS_DONE=$4; shift 4; fi
  ROWS_N=$#; ROWS_LIST=' '; ROWS_SEEN=' '; ROWS_ELSE=' '; ROWS_INLINE=' '
  [ "$ROWS_N" = 0 ] && return 0
  ROWS_IDS=("$@")
  rows_re='^([A-Za-z]*[0-9]+)'; rows_refused=0
  for rows_i in "$@"; do
    case $rows_i in
      ''|[!A-Za-z0-9]*|*[!A-Za-z0-9._-]*) rows_stem= ;;
      *) if [[ $rows_i =~ $rows_re ]]; then rows_stem=${BASH_REMATCH[1]}; else rows_stem=${rows_i%%[!A-Za-z0-9]*}; fi ;;
    esac
    if [ -n "$rows_stem" ] && grep -qE "(^|[^A-Za-z0-9])$rows_stem([^0-9]|\$)" "$0"; then ROWS_LIST="$ROWS_LIST$rows_i "
    else echo "FAIL ${rows_i:-(empty)} no such row"; rows_refused=1; fi
  done
  if [ "$rows_refused" = 1 ]; then exit 2; fi
}

# rows_row NAME : true when a table row or mutation of this name must run. ROWS_WANT then holds its ID; the caller declares it first
# (local ROWS_WANT=$ROWS_WANT), so it lasts as long as the row, and a helper nested in a selected row keeps the outer ID.
rows_row() {
  { [ "$ROWS_N" = 0 ] || [ -n "$ROWS_WANT" ]; } && return 0
  [ "$ROWS_PASS" = 1 ] && rows_has "${1%% *}" || return 1
  ROWS_WANT=${1%% *}
}
# rows_live : true when a hook may run here; else the caller gets empty results
rows_live() { [ "$ROWS_N" = 0 ] || [ -n "$ROWS_WANT" ] || [ "$ROWS_PASS" = 2 ] || { OUT=; RC=0; el=0; cpu=0; : > "$T/err"; return 1; }; }
# rows_rep NAME : true when this result counts. Inside a selected row every result counts, whatever its first word, under the row's ID.
# A pass 1 result outside one is not a result (its hooks did not run): the ID goes to pass 2.
rows_rep() {
  [ "$ROWS_N" = 0 ] && return 0
  if [ -n "$ROWS_WANT" ]; then ROWS_SEEN="$ROWS_SEEN$ROWS_WANT "; return 0; fi
  rows_id=${1%% *}; rows_has "$rows_id" || return 1
  if [ "$ROWS_PASS" = 1 ]; then ROWS_INLINE="$ROWS_INLINE$rows_id "; return 1; fi
  ROWS_SEEN="$ROWS_SEEN$rows_id "
}
ok() { rows_rep "$1" || return 0; PASS=$((PASS+1)); echo "ok   $1"; }
bad() { # an unasked-for row that fails while pass 2 runs the inline rows is noted, not counted: it may be why a later row fails
  if rows_rep "$1"; then FAIL=$((FAIL+1)); echo "FAIL $1"; elif [ "$ROWS_PASS" = 2 ]; then echo "note: unselected row failed: $1"; fi
}

rrun() { "r_$1"; }
grun() { "gr_$1"; }
# rows_ctl NAME DIR RUNNER ROW... : a filtered mutation first runs its rows on unmodified code (hooks copy DIR); a full run has the rows themselves
rows_ctl() {
  [ "$ROWS_N" = 0 ] && return 0
  rows_cn=${1%% *}; rows_cd=$HD; HD=$2; rows_cr=$3; shift 3
  for rows_r in "$@"; do
    if ! "$rows_cr" "$rows_r"; then HD=$rows_cd; bad "$rows_cn (control: $rows_r fails on unmodified code)"; return 1; fi
  done
  HD=$rows_cd
}

# rows_merge FILE LABEL : add a child run's counts and seen IDs
rows_merge() {
  rows_got=
  if [ -f "$1" ]; then
    while read -r rows_k rows_a rows_b; do
      case $rows_k in
        seen) ROWS_ELSE="$ROWS_ELSE$rows_a " ;;
        count) PASS=$((PASS+rows_a)); FAIL=$((FAIL+rows_b)); rows_got=1; rows_p=$rows_a; rows_f=$rows_b ;;
      esac
    done < "$1"
  fi
  if [ -z "$rows_got" ]; then FAIL=$((FAIL+1)); echo "FAIL $2: suite did not report totals"; return 1; fi
}

# rows_half LABEL DIR : a filtered run's installed-copy half
rows_half() {
  { [ "$ROWS_N" = 0 ] || [ "$ROWS_PASS" != 1 ]; } && return 0 # pass 2 of the first half runs no second half
  rm -f "$T/rows.half"
  rows_done=' ' # every table row and mutation call precedes rows_half, so ROWS_SEEN is complete here
  for rows_i in "${ROWS_IDS[@]}"; do
    case $ROWS_INLINE in *" $rows_i "*) continue ;; esac
    case $ROWS_SEEN in *" $rows_i "*) rows_done="$rows_done$rows_i " ;; esac
  done
  rows_io=$(RB_HOOKS_DIR=$2 "$BASH_BIN" "$0" --rb-child "$T/rows.half" 1 "$rows_done" "${ROWS_IDS[@]}" 2>&1)
  printf '%s\n' "$rows_io" | grep -E '^(FAIL|note:)' | sed "s/^/[$1] /"
  rows_merge "$T/rows.half" "$1" && echo "$1: ran $((rows_p+rows_f)) rows, failed $rows_f"
}

# rows_end : the suite's last command; its status is the suite's exit code
rows_end() {
  if [ "$ROWS_N" = 0 ]; then echo "passed $PASS, failed $FAIL"; [ "$FAIL" -eq 0 ]; return; fi
  if [ "$ROWS_PASS" = 1 ]; then
    rows_need=
    for rows_i in "${ROWS_IDS[@]}"; do
      case $ROWS_INLINE in *" $rows_i "*) rows_need="$rows_need $rows_i"; continue ;; esac
      case $ROWS_SEEN in *" $rows_i "*) continue ;; esac
      case $ROWS_DONE in *" $rows_i "*) continue ;; esac # outer-only
      rows_need="$rows_need $rows_i"
    done
    if [ -n "$rows_need" ]; then
      echo "note: inline rows, slower:$rows_need"
      rm -f "$T/rows.pass2"
      "$BASH_BIN" "$0" --rb-child "$T/rows.pass2" 2 '' $rows_need # IDs hold no space or glob character (rows_init)
      rows_merge "$T/rows.pass2" "pass 2"
    fi
  fi
  if [ -n "$ROWS_OUT" ]; then
    { for rows_i in $ROWS_SEEN $ROWS_ELSE; do echo "seen $rows_i"; done; echo "count $PASS $FAIL"; } > "$ROWS_OUT"
    return 0
  fi
  rows_ran=$((PASS+FAIL)); rows_missing=0
  for rows_i in "${ROWS_IDS[@]}"; do
    case "$ROWS_SEEN$ROWS_ELSE" in *" $rows_i "*) ;; *) echo "FAIL $rows_i no such row"; FAIL=$((FAIL+1)); rows_missing=1 ;; esac
  done
  echo "partial: ran $rows_ran rows of ${ROWS_IDS[*]}, failed $FAIL"
  if [ "$rows_missing" = 1 ]; then exit 2; fi
  [ "$FAIL" -eq 0 ]
}
