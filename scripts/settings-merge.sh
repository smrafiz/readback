#!/usr/bin/env bash
# settings-merge: add or remove readback's hook entries in a Claude Code settings.json.
# Usage: settings-merge.sh add SETTINGS HOOKS_JSON CMDROOT | remove SETTINGS | check SETTINGS
# A readback hook is one whose command ends with exactly " #readback". Entries are stripped per hook (never
# a whole group that holds foreign hooks) and added as new groups. Needs python3 or jq for the JSON;
# with neither, `add` prints the JSON to paste and exits 4. Exit: 0 done (stdout: changed|unchanged),
# 3 refused (symlink, not a JSON object), 4 no JSON tool, 1 failure. Needs bash 3.2.
set -u
unset CDPATH
mode=${1:-}; f=${2:-}; src=${3:-}; cr=${4:-}
case $mode in
  add) [ $# -eq 4 ] || { echo "usage: settings-merge.sh add SETTINGS HOOKS_JSON CMDROOT" >&2; exit 1; } ;;
  remove|check) [ $# -eq 2 ] || { echo "usage: settings-merge.sh $mode SETTINGS" >&2; exit 1; } ;;
  *) echo "usage: settings-merge.sh add SETTINGS HOOKS_JSON CMDROOT | remove SETTINGS | check SETTINGS" >&2; exit 1 ;;
esac
[ -n "$f" ] || exit 1

ENG=
# probe by running it: the macOS python3 stub exists on PATH and fails
if command -v python3 >/dev/null 2>&1 && python3 -I -c 'import json' >/dev/null 2>&1; then ENG=py
elif command -v jq >/dev/null 2>&1 && jq -n . >/dev/null 2>&1; then ENG=jq; fi

if [ -z "$ENG" ]; then
  echo "settings-merge: neither python3 nor jq works; $f was not changed." >&2
  if [ "$mode" = add ]; then
    echo "Merge this into the \"hooks\" of $f yourself (add each group to the list of the same event):" >&2
    sed -e "s|\${CLAUDE_PLUGIN_ROOT}/hooks/|$cr|" -e 's/", "timeout"/ #readback", "timeout"/' "$src"
  else
    echo "Delete by hand every hook whose command ends with ' #readback'." >&2
  fi
  exit 4
fi

W=$(mktemp -d "${TMPDIR:-/tmp}/readback-merge.XXXXXX") || exit 1
TMP=
trap 'rm -rf "$W"; if [ -n "$TMP" ]; then rm -f -- "$TMP"; fi' EXIT

PYSRC=$W/m.py
cat > "$PYSRC" <<'PY'
import json, sys
mode, inp, src, cr = sys.argv[1:5]
TAG = ' #readback'
def tagged(h):
    return isinstance(h, dict) and isinstance(h.get('command'), str) and h['command'].endswith(TAG)
def has_tag(g):
    return isinstance(g, dict) and isinstance(g.get('hooks'), list) and any(tagged(h) for h in g['hooks'])
def _nan(c):
    raise ValueError(c)
with open(inp, encoding='utf-8') as fh:
    d = json.load(fh, parse_constant=_nan)
if not isinstance(d, dict):
    sys.exit(3)
if 'hooks' in d and not isinstance(d['hooks'], dict):
    sys.exit(3)
hk = d.get('hooks')
if mode in ('add', 'remove') and isinstance(hk, dict):
    changed = False
    for ev in list(hk):
        lst = hk[ev]
        if not (isinstance(lst, list) and any(has_tag(g) for g in lst)):
            continue
        new = []
        for g in lst:
            if has_tag(g):
                rest = [h for h in g['hooks'] if not tagged(h)]
                if not rest:
                    continue
                g = dict(g); g['hooks'] = rest
            new.append(g)
        changed = True
        if new or mode == 'add': hk[ev] = new  # add keeps the event key so the order is stable
        else: del hk[ev]
    if changed and not hk and mode == 'remove':
        del d['hooks']
if mode == 'add':
    with open(src, encoding='utf-8') as fh:
        s = json.load(fh)['hooks']
    hk = d.setdefault('hooks', {})
    for ev, groups in s.items():
        for g in groups:
            g = json.loads(json.dumps(g))
            for h in g['hooks']:
                h['command'] = h['command'].replace('${CLAUDE_PLUGIN_ROOT}/hooks/', cr) + TAG
            hk.setdefault(ev, []).append(g)
json.dump(d, sys.stdout, indent=2, ensure_ascii=False, allow_nan=False)
sys.stdout.write('\n')
PY

JQF=
read -r -d '' JQF <<'JQ'
def tag: (type == "object") and ((.command | type) == "string") and (.command | endswith(" #readback"));
def gtag: (type == "object") and ((.hooks | type) == "array") and (.hooks | any(tag));
def evtag: (type == "array") and any(gtag);
def strip:
  if ((.hooks | type) == "object") and (.hooks | to_entries | any(.value | evtag)) then
    .hooks |= with_entries(
      if (.value | evtag) then
        (.value | map(if gtag then ((.hooks | map(select(tag | not))) as $r | if ($r | length) == 0 then empty else .hooks = $r end) else . end)) as $n
        | if ($n | length) == 0 and $mode == "remove" then empty else .value = $n end
      else . end)
    | if (.hooks | length) == 0 and $mode == "remove" then del(.hooks) else . end
  else . end;
def addh:
  reduce ($src[0].hooks | to_entries[]) as $e (.;
    reduce $e.value[] as $g (.;
      .hooks[$e.key] = ((.hooks[$e.key] // []) + [$g | .hooks |= map(.command |= ((split("${CLAUDE_PLUGIN_ROOT}/hooks/") | join($cr)) + " #readback"))])));
if type != "object" or (has("hooks") and ((.hooks | type) != "object")) then error("not a settings object")
elif $mode == "check" then .
elif $mode == "remove" then strip
else strip | addh end
JQ

# eng MODE IN : the transformed JSON on stdout ("norm" only reformats)
eng() {
  if [ "$ENG" = py ]; then python3 -I "$PYSRC" "$1" "$2" "$src" "$cr"
  else
    if [ "$1" = add ] || [ "$1" = remove ]; then m=$1; else m=check; fi
    if [ "$m" = add ]; then jq --indent 2 --arg mode "$m" --arg cr "$cr" --slurpfile src "$src" "$JQF" "$2"
    else jq --indent 2 --arg mode "$m" --arg cr "$cr" --argjson src null "$JQF" "$2" 2>/dev/null || return 1; fi
  fi
}
# jq compares the "check" transform to itself for norm, so norm and check share the identity branch
norm() { if [ "$ENG" = py ]; then eng norm "$1"; else eng check "$1"; fi; }

if [ -L "$f" ]; then echo "settings-merge: $f is a symlink; refusing to write through it." >&2; exit 3; fi
exists=0
if [ -e "$f" ]; then
  [ -f "$f" ] && [ -r "$f" ] || { echo "settings-merge: cannot read $f" >&2; exit 3; }
  exists=1
fi

read_in() { # copy the file to $W/in without a UTF-8 BOM, or {} when absent
  if [ $exists -eq 0 ]; then printf '{}\n' > "$W/in"; return; fi
  cp "$f" "$W/orig" || return 1
  if [ ! -s "$W/orig" ]; then printf '{}\n' > "$W/in"; return; fi # an empty file is an empty object
  if [ "$(head -c 3 "$W/orig" | od -An -tx1 | tr -d ' \n')" = efbbbf ]; then tail -c +4 "$W/orig" > "$W/in"; else cp "$W/orig" "$W/in"; fi
}

attempt=0
while :; do
  attempt=$((attempt+1))
  read_in || exit 1
  if ! norm "$W/in" > "$W/norm" 2>"$W/err"; then
    echo "settings-merge: $f is not a JSON object I can edit; nothing written." >&2; exit 3
  fi
  [ "$mode" = check ] && { echo checked; exit 0; }
  if [ "$mode" = remove ] && [ $exists -eq 0 ]; then echo unchanged; exit 0; fi
  if ! eng "$mode" "$W/in" > "$W/new" 2>"$W/err"; then echo "settings-merge: could not edit $f; nothing written." >&2; exit 1; fi
  if [ $exists -eq 1 ] && cmp -s "$W/norm" "$W/new"; then echo unchanged; exit 0; fi
  dir=$(dirname -- "$f")
  mkdir -p "$dir" || exit 1
  TMP=$(mktemp "$dir/.readback.XXXXXX") || { TMP=; exit 1; }
  if [ $exists -eq 1 ]; then cp -p "$f" "$TMP" || exit 1; else chmod 644 "$TMP"; fi # the copy carries the mode
  cat "$W/new" > "$TMP" || exit 1
  if ! norm "$TMP" >/dev/null 2>&1; then echo "settings-merge: the new content does not parse; $f left alone." >&2; exit 1; fi
  if [ $exists -eq 1 ] && ! cmp -s "$f" "$W/orig"; then # changed while we worked: once more
    rm -f -- "$TMP"; TMP=
    [ $attempt -lt 2 ] && continue
    echo "settings-merge: $f keeps changing; nothing written." >&2; exit 1
  fi
  if [ $exists -eq 1 ]; then
    bak=$f.bak.$(date +%Y%m%d%H%M%S); n=0
    while [ -e "$bak" ] || [ -L "$bak" ]; do n=$((n+1)); bak=$f.bak.$(date +%Y%m%d%H%M%S).$n; done
    cp -p "$f" "$bak" || { echo "settings-merge: cannot back up $f" >&2; exit 1; }
  fi
  mv -f "$TMP" "$f" || exit 1
  TMP=
  echo changed
  exit 0
done
