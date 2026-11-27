#!/usr/bin/env bash
# PostToolUse / PostToolUseFailure on Bash: after the same gate command fails twice, tell the agent to hand off.
set -u
. "$(dirname "$0")/lib.sh" || exit 0
rb_on gate-count || exit 0
rb_read || exit 0
sc_covers failure-tracker && exit 0
[ "$(rb_field tool_name)" = Bash ] || exit 0
cmd=$(rb_field command); [ -n "$cmd" ] && [ "${#cmd}" -le 4096 ] || exit 0 # the segment split is quadratic on huge commands
cmd=$(printf '%s' "$cmd" | sed -e 's/\\"/"/g' -e 's/\\\\/\\/g') # undo JSON escaping (text only, never run)
# One segment per command; leading env assignments dropped, then a copy with the launcher dropped too.
LA='((npx|bunx|pnpm( exec)?|yarn|uv run|poetry run|python3? -m|bundle exec|time) )?'
segs=$(printf '%s' "$cmd" | awk '{ gsub(/&&|;|\|\||\\n/, "\n"); print }' | sed -E 's/^ *([A-Z_][A-Z0-9_]*=[^ ]* )*//')
segs=$(printf '%s\n%s\n' "$segs" "$(printf '%s\n' "$segs" | sed -E "s/^$LA//")")
# Hooks see commands rewritten by other hooks (e.g. `wrapper shrink -- npm test`): also try the text after the first " -- ".
# Only a segment whose first word is an absolute path (how rewriting hooks emit wrappers): `grep -- pytest f` is not one.
w=$(printf '%s\n' "$segs" | awk '/^["\047]?\// { i = index($0, " -- "); if (i) print substr($0, i + 4) }' | sed -E 's/^ *([A-Z_][A-Z0-9_]*=[^ ]* )*//')
w=$(printf '%s\n%s\n' "$w" "$(printf '%s\n' "$w" | sed -E "s/^$LA//")") # kept apart: needs a word end (`-- jest.config.js` is not jest)
gates=$(rb_gates); hit=
if [ -n "$gates" ]; then
  while IFS= read -r p; do
    { printf '%s\n' "$segs" | P=$p awk 'index($0, ENVIRON["P"]) == 1 { f = 1 } END { exit !f }' ||
      printf '%s\n' "$w" | P=$p awk 'index($0 " ", ENVIRON["P"] " ") == 1 { f = 1 } END { exit !f }'; } && { hit=1; break; }
  done <<EOG
$gates
EOG
else
  RX='^(\./)?(vendor/bin/|node_modules/\.bin/)?((npm|pnpm|yarn|bun) (run )?test|pytest|cargo test|go test|jest|vitest|phpunit|rspec|mvn test|gradle test|make test)'
  { printf '%s\n' "$segs" | grep -qE "$RX" || printf '%s\n' "$w" | grep -qE "$RX( |\$)"; } && hit=1
fi
[ -n "$hit" ] || exit 0
ev=$(rb_field hook_event_name | tr -cd 'A-Za-z'); [ -n "$ev" ] || ev=PostToolUse
fail=
[ "$ev" = PostToolUseFailure ] && fail=1
case $IN in *'"interrupted":true'*) fail=1 ;; esac
sid=$(rb_field session_id | tr -cd 'A-Za-z0-9-'); [ -n "$sid" ] || sid=none
f=$STATE/fails-$sid
key=$(printf '%s' "$cmd" | cksum | awk '{print $1}')
mkdir -p "$STATE" 2>/dev/null || exit 0
# shortcut: parallel gate runs can lose one count; upgrade if parallel gates become common
cur=$(awk -v k="$key" '$1==k {print $2}' "$f" 2>/dev/null); cur=${cur:-0}
n=$((cur+1))
tmp=$f.tmp.$$
if [ -n "$fail" ]; then add="$key $n"; else add=""; fi
{ awk -v k="$key" '$1!=k' "$f" 2>/dev/null; [ -n "$add" ] && echo "$add"; true; } > "$tmp" 2>/dev/null || { rm -f "$tmp" 2>/dev/null; exit 0; }
mv -f "$tmp" "$f" 2>/dev/null || { rm -f "$tmp" 2>/dev/null; exit 0; }
[ -n "$fail" ] && [ "$n" -ge 2 ] || exit 0
printf '{"hookSpecificOutput":{"hookEventName":"%s","additionalContext":"readback: the same gate command has failed %s times this session. Stop patching: write readback-handoff now and continue in a fresh session."}}\n' "$ev" "$n"
exit 0
