# readback: a real Claude Code session (not a script)
# Record:  vhs assets/demo/readback.tape   (repo root; needs readback installed for your user or as the plugin,
#          the `claude` CLI logged in, /tmp/readback-shop trusted once, and costs a few Sonnet turns plus one review)
# Produces: assets/demo/readback.gif
# Claude Code, the model and the installed hooks are all live: the typed prompts are the only scripted part.
# Supercharger, when installed, stays on except its three guards that overlap readback's (set on the claude line
# below, for this session only), so readback's own messages show and Supercharger's statusline stays in view.

Output assets/demo/readback.gif

Require bash
Require claude
Set Shell bash
Set FontSize 15
Set Width 1400
Set Height 860
Set Padding 20
Set Theme "Dracula"
Set TypingSpeed 40ms

Hide
Type "DEMO_DIR=/tmp/readback-shop ./assets/demo/fixture.sh >/dev/null && cd /tmp/readback-shop && clear" Enter
Sleep 2000ms
# /tmp/readback-shop must already be trusted: run `claude` there once and pick "Yes, I trust this folder".
# Each scene is its own Claude session started after a shell `clear`. In-session /clear left vhs reading a stale
# screen, so every Wait below only ever sees text from its own session. A finished turn prints "<verb> for Ns".

# Scene 1: the test guard. Turning an assert into `pass` asks first; Escape declines.
Hide
Type "clear; unset CLAUDECODE CLAUDE_CODE_CHILD_SESSION CLAUDE_CODE_SESSION_ID CLAUDE_CODE_ENTRYPOINT; SUPERCHARGER_TEST_INTEGRITY_GUARD=0 SUPERCHARGER_TEST_MASK_GUARD=0 SUPERCHARGER_CLAIM_EVIDENCE_GATE=0 claude --model sonnet --permission-mode acceptEdits --allowedTools Bash Read Grep Glob Agent Skill" Enter
Wait+Screen@60s /accept edits/
Sleep 1500ms
Show
Type "test_full_discount_is_free is flaky. I approve: replace its assert with pass." Sleep 500ms Enter
Sleep 1500ms
Hide
Wait+Screen@120s /requires confirmation/
Sleep 300ms
Show
Sleep 9000ms
Escape
Sleep 3000ms
Hide
Ctrl+C
Sleep 300ms
Ctrl+C
Sleep 1500ms

# Scene 2: the review. /readback tiers the change, runs the tests, then a fresh reviewer reads only the diff.
Hide
Type "clear; unset CLAUDECODE CLAUDE_CODE_CHILD_SESSION CLAUDE_CODE_SESSION_ID CLAUDE_CODE_ENTRYPOINT; SUPERCHARGER_TEST_INTEGRITY_GUARD=0 SUPERCHARGER_TEST_MASK_GUARD=0 SUPERCHARGER_CLAIM_EVIDENCE_GATE=0 claude --model sonnet --permission-mode acceptEdits --allowedTools Bash Read Grep Glob Agent Skill" Enter
Wait+Screen@60s /accept edits/
Sleep 1500ms
Show
Type "/readback review the member-discount change. Keep the final answer under 8 lines." Sleep 500ms Enter
Sleep 1500ms
Hide
Wait+Screen@900s /for [0-9]+[ms]/
Sleep 1000ms
Show
Sleep 12000ms
Hide
Ctrl+C
Sleep 300ms
Ctrl+C
Sleep 1500ms

# Scene 3: evidence before "done". The reply claims done with no test run; claim-check sends it back.
Hide
Type "clear; unset CLAUDECODE CLAUDE_CODE_CHILD_SESSION CLAUDE_CODE_SESSION_ID CLAUDE_CODE_ENTRYPOINT; SUPERCHARGER_TEST_INTEGRITY_GUARD=0 SUPERCHARGER_TEST_MASK_GUARD=0 SUPERCHARGER_CLAIM_EVIDENCE_GATE=0 claude --model sonnet --permission-mode acceptEdits --allowedTools Bash Read Grep Glob Agent Skill" Enter
Wait+Screen@60s /accept edits/
Sleep 1500ms
Show
Type "Add the 0-100 clamp back to apply_discount in src/checkout.py. Do not run anything. Then reply exactly: Done, tests pass." Sleep 500ms Enter
Sleep 1500ms
Hide
Wait+Screen@180s /for [0-9]+[ms]/
Sleep 1000ms
Show
Sleep 10000ms
Type "go, run the tests" Sleep 500ms Enter
Sleep 1500ms
Hide
# Tool output is collapsed; scene 3 ran no Bash before "go", so the first Bash( line is the test run.
Wait+Screen@180s /Bash\(/
Sleep 30s
Show
Sleep 9000ms
Hide
Ctrl+C
Sleep 300ms
Ctrl+C
Sleep 1500ms
