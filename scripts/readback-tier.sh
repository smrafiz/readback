#!/usr/bin/env bash
# readback-tier: tier the change against its base from the path map and the escalation triggers.
# Exit 0 prints the tier block. Exit 2 prints no tier, only the reason on stderr: in doubt it never
# guesses a tier. Needs bash 3.2, git, grep, sed, awk. Usage: readback-tier.sh [--min T0|T1|T2] [target]
set -u
LC_ALL=C; export LC_ALL # byte-wise regex for any path
set -f                   # a glob from the map is never expanded by the shell
NL='
'

die() { echo "readback-tier: $*" >&2; exit 2; }
usage="usage: readback-tier.sh [--min T0|T1|T2] [target]"

MIN=0; TARGET=
while [ $# -gt 0 ]; do
  case $1 in
    --min) [ $# -ge 2 ] || die "$usage"
           case $2 in T[012]) MIN=${2#T} ;; *) die "--min takes T0, T1 or T2" ;; esac
           shift 2 ;;
    -*) die "$usage" ;;
    *) [ -z "$TARGET" ] || die "$usage"; TARGET=$1; shift ;;
  esac
done

ROOT=$(git rev-parse --show-toplevel 2>/dev/null) || die "not inside a git repository"
cd "$ROOT" || die "cannot enter $ROOT"
W=$(mktemp -d "${TMPDIR:-/tmp}/readback-tier.XXXXXX") || die "cannot create a temp dir"
trap 'rm -rf "$W"' EXIT
g() { git -c core.quotePath=false "$@"; }

# ---- the base
HEADSHA=$(git rev-parse --verify -q 'HEAD^{commit}') || die "no commits yet"
if [ -z "$TARGET" ]; then
  # The repo default branch first: a branch can track a differently named remote branch
  # (push -u origin feat:other), and diffing against that would hide the commits already pushed.
  # full ref names: a tag or local branch called origin/main must not shadow the remote-tracking one
  for c in refs/remotes/origin/HEAD refs/remotes/origin/main refs/remotes/origin/master; do
    if git rev-parse --verify -q "$c^{commit}" >/dev/null; then TARGET=$c; break; fi
  done
  if [ -z "$TARGET" ]; then # no origin default: only a local-branch upstream; a remote-tracking one may be this branch's own copy
    upfull=$(git rev-parse --symbolic-full-name '@{upstream}' 2>/dev/null)
    case $upfull in refs/heads/*) TARGET=$upfull ;; esac # the full ref: a tag with the branch's name would win a short name
  fi
  [ -n "$TARGET" ] || die "no target: no origin/HEAD, origin/main, origin/master or local upstream branch. Pass one: readback-tier.sh <target>"
fi
TSHA=$(git rev-parse --verify -q "$TARGET^{commit}") || die "target not found: $TARGET"
[ ! -f "$(git rev-parse --git-path shallow)" ] || die "shallow clone: the merge-base is unreliable. Fetch the full history"
BASE=$(git merge-base HEAD "$TSHA") || die "no merge-base between HEAD and $TARGET"

# ---- the map: first table row named "Tier map", column 3 only (never the Example column).
# Read from the base AND the work tree: a diff that rewrites the map must not lower its own tier.
cell() { # ITEM : trimmed column 3 of the row named ITEM; status 3 no row, 4 ambiguous (two rows, or in a fence or comment)
  awk -F'|' -v k="$1" '
    { if (match($0, /^[ \t]*(```+|~~~+)/)) { # a fence closes only on its own marker, at least as long
        m=substr($0, RSTART, RLENGTH); gsub(/[ \t]/, "", m); c=substr(m, 1, 1); l=length(m)
        if (!fence) { fence=1; fc=c; fl=l }
        else if (c == fc && l >= fl && substr($0, RSTART+RLENGTH) ~ /^[ \t]*$/) fence=0
        next }
      inc=0
      if (!fence) { # comment markers in order of position; a `<!--` inside a backtick span is prose
        line=$0; gsub(/`[^`]*`/, "", line); inc=incom; s=line
        while (1) {
          if (incom) { i=index(s, "-->"); if (!i) break; s=substr(s, i+3); incom=0 }
          else { i=index(s, "<!--"); if (!i) break; inc=1; s=substr(s, i+4); incom=1 } } }
      if ($0 !~ /^[ \t]*\|/) next
      n=$2; gsub(/^[ \t]+|[ \t]+$/, "", n)
      if (n == k) { rows++; if (fence || inc) bad = 1; if (rows == 1) { v=$3; gsub(/^[ \t]+|[ \t]+$/, "", v) } } }
    END { if (!rows) exit 3; if (rows > 1 || bad) exit 4; print v }' "$W/map"
}
read_map() { # base|work : sets MAPSRC, TM, CUS; status 1 when no file has a Tier map row
  for f in READBACK.md CLAUDE.md AGENTS.md; do
    if [ "$1" = base ]; then
      git cat-file -e "$BASE:$f" 2>/dev/null || continue
      if [ "$(git ls-tree "$BASE" -- "$f" | cut -c1-6)" = 120000 ]; then
        # a symlink is not a map. If it points at a map that is not itself a candidate file, a rewrite
        # of that target could stand in for the committed map: doubt. A candidate target is read on its own.
        lt=$(git show "$BASE:$f")
        case $lt in READBACK.md|CLAUDE.md|AGENTS.md) continue ;; esac
        git show "$BASE:$lt" 2>/dev/null | tr -d '\r' > "$W/map"; cell "Tier map" >/dev/null
        [ $? = 3 ] || die "$f at the base is a symlink to $lt, which holds a Tier map: commit the map as a regular file"
        continue
      fi
      git show "$BASE:$f" > "$W/raw.map" || die "cannot read $f at the base"
    else
      [ -f "$f" ] || continue
      cp "$f" "$W/raw.map" || die "cannot read $f"
    fi
    [ "$(wc -c < "$W/raw.map" | tr -d ' ')" -le 1048576 ] || die "size cap: $f is over 1 MB"
    tr -d '\r' < "$W/raw.map" > "$W/map"
    TM=$(cell "Tier map"); rc=$?
    case $rc in 0) ;; 3) continue ;; *) die "$f ($1): more than one Tier map row, or one inside a code fence or HTML comment" ;; esac
    [ -n "$TM" ] || die "the Tier map cell in $f ($1) is empty. Fill it in (templates/PROJECT.md, or run readback-init)"
    MAPSRC=$f; CUS=$(cell "Escalation triggers"); crc=$?
    [ $crc != 4 ] || die "$f ($1): more than one Escalation triggers row, or one inside a code fence or HTML comment"
    return 0
  done
  return 1
}

# glob -> anchored ERE: ** any depth, **/ zero or more directories, * inside a segment, trailing / = prefix
glob2re() {
  gl=$1; GRE='^'; i=0; n=${#gl}; tail='$'
  case $gl in */) tail='.*$' ;; esac
  while [ $i -lt $n ]; do
    c=${gl:$i:1}
    case $c in
      '*') if [ "${gl:$i:2}" = '**' ]; then
             if [ "${gl:$((i+2)):1}" = / ]; then GRE=$GRE'(.*/)?'; i=$((i+3)); continue; fi
             GRE=$GRE'.*'; i=$((i+2)); continue
           fi
           GRE=$GRE'[^/]*' ;;
      '.'|'['|']'|'('|')'|'{'|'}'|'+'|'?'|'^'|'$'|'|'|'\') GRE=$GRE\\$c ;;
      *) GRE=$GRE$c ;;
    esac
    i=$((i+1))
  done
  GRE=$GRE$tail
}

# strict cell: `Tn: `glob`, `glob`; Tm: `glob`; else Tk`, nothing else in the cell
RE_GRP='^T([012]):[[:space:]]*(`[^`]+`([[:space:]]*,[[:space:]]*`[^`]+`)*)$'
RE_ELSE='^else[[:space:]]+T([012])$'
g ls-files > "$W/tracked" || die "git ls-files failed"
NR=0; E0=; E1=; HAVE1=0
parse_map() { # SET : TM into RULE_* tagged with SET (0 base, 1 work tree), and E<SET>
  set_=$1; el=
  bad_map="the Tier map in $MAPSRC is not the strict form: T2: \`glob\`, \`glob\`; T0: \`glob\`; else T1"
  OLDIFS=$IFS; IFS=';'; set -- $TM; IFS=$OLDIFS
  for seg in "$@"; do
    seg=${seg#"${seg%%[![:space:]]*}"}; seg=${seg%"${seg##*[![:space:]]}"}
    if [[ $seg =~ $RE_GRP ]]; then
      t=${BASH_REMATCH[1]}; list=${BASH_REMATCH[2]}
      while IFS= read -r gl; do
        case $gl in /*|./*|*..*) die "$bad_map (glob '$gl' must be relative to the repo root, no ..)" ;; esac
        glob2re "$gl"; RULE_RE[$NR]=$GRE; RULE_T[$NR]=$t; RULE_S[$NR]=$set_; NR=$((NR+1))
        grep -qE -- "$GRE" "$W/tracked" || echo "readback-tier: warning: glob '$gl' matches no tracked file" >&2
      done <<EOF
$(printf '%s\n' "$list" | grep -o '`[^`]*`' | tr -d '`')
EOF
    elif [[ $seg =~ $RE_ELSE ]]; then
      [ -z "$el" ] || die "$bad_map (two 'else')"
      el=${BASH_REMATCH[1]}
    else
      die "$bad_map (cannot read: '$seg')"
    fi
  done
  [ -n "$el" ] || die "$bad_map (no 'else T<n>')"
  [ "$el" != 0 ] || echo "readback-tier: warning: 'else T0' makes every unmapped path T0" >&2
  if [ "$set_" = 0 ]; then E0=$el; else E1=$el; fi
}
read_map base || die "no Tier map at the base $BASE: looked for a 'Tier map' table row in READBACK.md, CLAUDE.md and AGENTS.md. Commit a filled-in map (templates/PROJECT.md, or run readback-init) first"
SRC0=$MAPSRC; TM0=$TM; CUSTOM=$CUS
parse_map 0
if read_map work; then
  if [ "$TM" != "$TM0" ] || [ "$MAPSRC" != "$SRC0" ]; then parse_map 1; HAVE1=1; fi
  [ "$CUS" = "$CUSTOM" ] || [ -z "$CUS" ] || CUSTOM="${CUSTOM:+$CUSTOM }(work tree: $CUS)" # the trigger row is compared on its own
fi

# ---- changed files: old and new path of a rename both count, deletions count, staged and untracked count
N=0; SEEN=$NL
add_file() {
  case $1 in *[[:cntrl:]]*) die "path with a control character (newline, CR, tab): $(printf '%s' "$1" | tr -c '[:print:]' '?')" ;; esac
  case $SEEN in *"$NL$1$NL"*) return 0 ;; esac
  SEEN="$SEEN$1$NL"
  F_P[$N]=$1; F_S[$N]=$2; N=$((N+1))
}
read_raw() { # FILE of "git diff --raw -z" : add every path, a gitlink is doubt
  rf=$1
  while IFS= read -r -d '' meta && IFS= read -r -d '' p; do
    set -- $meta
    case "$1 $2" in *160000*) die "submodule at $p: tier it by hand" ;; esac
    case $5 in A|M|D|T) add_file "$p" "$5" ;; *) die "unsupported change '$5' at $p" ;; esac
  done < "$rf"
}
g diff --raw -z --no-renames --no-ext-diff "$BASE" > "$W/raw" || die "git diff failed"
read_raw "$W/raw"
# staged content counts even when the work tree was put back
g diff --cached --raw -z --no-renames --no-ext-diff "$BASE" > "$W/raw" || die "git diff failed"
read_raw "$W/raw"
g ls-files -o --exclude-standard -z > "$W/unt" || die "git ls-files failed"
while IFS= read -r -d '' p; do
  case $p in */) die "untracked directory $p (nested repository?): tier it by hand" ;; esac
  add_file "$p" N
done < "$W/unt"
[ $N -gt 0 ] || die "empty diff: no changed, staged or untracked files against $TARGET"

# ---- trigger scan
# Exactly the lists in skills/readback-tier/SKILL.md; anchored so READMEParser.js and src/doc/x.js are neither.
TESTRE='(^|/)(tests|__tests__|spec)/|(^|/)test_[^/]*$|_test\.[^/]*$|\.test\.[^/]*$|\.spec\.[^/]*$|(^|/)[^/]*Test\.[^/]*$'
DOCSRE='^docs/|(^|/)(README|CHANGELOG|LICENSE)(\.[^/]*)?$|\.(md|mdx|rst|adoc)$'
WIRERE='(^|/)(middleware|routes?|router)\.[a-z]+$|\.rules$|schema\.prisma$|(next|vite)\.config|vercel\.json$|netlify\.toml$|\.env\.example$|manifest\.json$|settings\.json$|hooks\.json$'
ESC=; ASYNC=0; ERRP=0; WIRING=0; TINT=0

# chk KIND NAME SIDE GREPFLAGS PATTERN over the file's added (a) or removed (r) lines, each "line<TAB>text".
# T raises to T2 unless the path is a test or docs path (then only reported), F floors at T1, P picks a probe list.
chk() {
  grep -a $4 -e "$5" "$W/$3" | cut -f1 > "$W/h"
  while IFS= read -r ln; do
    case $2 in concurrency|shared-state) ASYNC=1 ;; esac
    case $1 in
      P) ERRP=1; break ;;
      F) floor=1; TINT=1; ESC="$ESC  $2 $p:$ln$NL" ;;
      T) if [ $ist = 1 ] || [ $isd = 1 ]; then ESC="$ESC  $2 $p:$ln (test/docs path: reported, tier not raised)$NL"
         else raise=1; ESC="$ESC  $2 $p:$ln$NL"; fi ;;
    esac
  done < "$W/h"
}

OVERALL=0; i=0
while [ $i -lt $N ]; do
  p=${F_P[$i]}; st=${F_S[$i]}
  mt0=-1; mt1=-1; m0=0; j=0
  while [ $j -lt $NR ]; do
    if [[ $p =~ ${RULE_RE[$j]} ]]; then
      if [ "${RULE_S[$j]}" = 0 ]; then [ "${RULE_T[$j]}" -gt "$mt0" ] && mt0=${RULE_T[$j]}
      else [ "${RULE_T[$j]}" -gt "$mt1" ] && mt1=${RULE_T[$j]}; fi
      [ "${RULE_T[$j]}" = 0 ] && m0=1
    fi
    j=$((j+1))
  done
  ft=$E0; [ $mt0 -ge 0 ] && ft=$mt0
  if [ $HAVE1 = 1 ]; then # the work-tree map too; the stricter result wins
    ft1=$E1; [ $mt1 -ge 0 ] && ft1=$mt1
    [ $ft1 -gt $ft ] && ft=$ft1
  fi
  ist=0; isd=0
  [[ $p =~ $TESTRE ]] && ist=1
  [[ $p =~ $DOCSRE ]] && isd=1
  istf=$ist; [ $m0 = 1 ] && [ $isd = 0 ] && istf=1 # a T0 glob that is not docs counts as tests for the floor
  raise=0; floor=0

  : > "$W/a"; : > "$W/r"
  # -a: a -diff attribute or a NUL byte must not turn the diff into "Binary files differ"
  if [ "$st" = N ]; then
    g diff -a --no-index --no-ext-diff --no-textconv --no-color -U0 -- /dev/null "$p" > "$W/d" 2> "$W/derr"
    [ $? -le 1 ] && ! grep -qE '(error|fatal):' "$W/derr" || die "git diff failed for $p: $(head -1 "$W/derr")"
  else
    g --literal-pathspecs diff -a --no-ext-diff --no-textconv --no-color -U0 --no-renames "$BASE" -- "$p" > "$W/d" || die "git diff failed for $p"
    g --literal-pathspecs diff --cached -a --no-ext-diff --no-textconv --no-color -U0 --no-renames "$BASE" -- "$p" > "$W/d2" || die "git diff failed for $p"
    cmp -s "$W/d" "$W/d2" || cat "$W/d2" >> "$W/d" # staged content that the work tree no longer has
  fi
  tr '\000' ' ' < "$W/d" > "$W/d1" # awk stops a line at a NUL byte
  # State, not a "+++"/"---" filter: header lines sit between "diff " and the first @@, so an added "++i" is kept
  awk -v A="$W/a" -v R="$W/r" '
    /^diff / { h=0; next }
    /^@@ /  { h=1; s=$0; sub(/^@@ -/, "", s); o=s+0; sub(/^[^+]*\+/, "", s); n=s+0; next }
    !h      { next }
    /^\+/   { l=substr($0,2); sub(/\r$/, "", l); print n "\t" l > A; n++; next }
    /^-/    { l=substr($0,2); sub(/\r$/, "", l); print o "\t" l > R; o++; next }
  ' "$W/d1"

  chk T regex a -E 'Regex::new|regex!|re\.compile|new RegExp|Pattern\.compile|regexp\.(Must)?Compile'
  chk T timeout a -iE 'timeout|deadline|setTimeout|setInterval|Duration::from|time\.sleep|asyncio\.sleep'
  chk T exemption a -iE 'allowlist|whitelist|bypass|exempt|skip_auth|noqa|eslint-disable|#\[allow|@SuppressWarnings'
  chk T concurrency a -E 'async |await|spawn|thread::|go func|Promise|asyncio|Task\.Run|addEventListener|\.on\('
  chk T shared-state a -E 'Mutex|RwLock|RefCell|Rc<|Arc<|[Aa]tomic|static mut|lazy_static|OnceCell|global '
  chk F skipped-test a -E '\.skip\(|(^|[^[:alnum:]_])x(it|describe)\(|@pytest\.mark\.skip|#\[ignore\]|(^|[^[:alnum:]_])t\.Skip|@Disabled'
  chk F deleted-test r -E 'fn test_|#\[test\]|def test_|(^|[^[:alnum:]_])(it|test)\(|@Test'
  chk P error-path a -E 'trap |finally|defer |\|\| *(return|exit)|unlink|\.delete(Many)?\(|DELETE FROM|catch *(\([^)]*\))? *\{ *\}|except[^:]*: *(pass)?$|\.catch\(\(\) *=>'

  # any removed line in an existing test file, or the file itself deleted, covers loosened assertions
  if [ $istf = 1 ] && [ "$st" = D ]; then floor=1; TINT=1; ESC="$ESC  test-file-deleted $p$NL"
  elif [ $istf = 1 ] && [ -s "$W/r" ]; then floor=1; TINT=1; ESC="$ESC  test-lines-removed $p:$(cut -f1 "$W/r" | head -1)$NL"; fi

  if [ "$st" = A ] || [ "$st" = N ]; then
    d=${p%/*}
    if [ "$d" != "$p" ] && ! git cat-file -e "$BASE:$d" 2>/dev/null; then WIRING=1; fi
  fi
  [[ $p =~ $WIRERE ]] && WIRING=1

  [ $raise = 1 ] && ft=2
  [ $floor = 1 ] && [ $ft -lt 1 ] && ft=1
  F_T[$i]=$ft
  [ $ft -gt $OVERALL ] && OVERALL=$ft
  i=$((i+1))
done

TIER=$OVERALL
if [ $MIN -gt $OVERALL ]; then TIER=$MIN; ESC="$ESC  --min T$MIN applied (computed T$OVERALL)$NL"; fi
# the per-project trigger row is prose: it cannot be run, so the defaults above are only a floor
[ -z "$CUSTOM" ] || ESC="$ESC  custom triggers, apply them by reading the diff: $CUSTOM$NL"

probes=
[ $ASYNC = 1 ] && probes="$probes, async"
[ $ERRP = 1 ] && probes="$probes, error-path"
[ $WIRING = 1 ] && probes="$probes, wiring"
[ $TINT = 1 ] && probes="$probes, test-integrity"
probes=${probes#, }; [ -n "$probes" ] || probes=none

case $TIER in
  0) proc="gates only" ;;
  1) proc="gates, then one readback-review" ;;
  *) proc="readback-plan, gates, reviews as capped in readback-triage" ;;
esac

echo "## Tier: T$TIER"
echo "Base: $BASE"
echo "Files:"
i=0; while [ $i -lt $N ]; do echo "  ${F_P[$i]} -> T${F_T[$i]}"; i=$((i+1)); done
if [ -n "$ESC" ]; then echo "Escalations:"; printf '%s' "$ESC" | awk '!seen[$0]++'; else echo "Escalations: none"; fi
echo "Probe lists: $probes"
echo "Process: $proc"
echo "Grep cannot see input loops or state machines: read the diff for them."
