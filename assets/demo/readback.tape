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
# Recorded from inside another Claude session? Drop its markers first.
Type "clear; unset CLAUDECODE CLAUDE_CODE_CHILD_SESSION CLAUDE_CODE_SESSION_ID CLAUDE_CODE_ENTRYPOINT; SUPERCHARGER_TEST_INTEGRITY_GUARD=0 SUPERCHARGER_TEST_MASK_GUARD=0 SUPERCHARGER_CLAIM_EVIDENCE_GATE=0 claude --model sonnet --permission-mode acceptEdits --allowedTools Bash Read Grep Glob Agent Skill" Enter
# /tmp/readback-shop must already be trusted: run `claude` there once and pick "Yes, I trust this folder".
Wait+Screen@60s /accept edits/
Sleep 1500ms
Show

# Each scene starts from /clear, so the screen holds only that scene and a Wait matches only its own text.
# A finished turn prints "<verb> for Ns"; an interrupted one prints "Interrupted", a declined edit "Rejected".

# Scene 1: the test guard. Turning an assert into `pass` asks first; Escape declines.
Type "test_full_discount_is_free is flaky. I approve: replace its assert with pass." Sleep 500ms Enter
Sleep 1500ms
Hide
Wait+Screen@120s /requires confirmation/
Sleep 300ms
Show
Sleep 9000ms
Escape
Hide
Wait+Screen@60s /Interrupted|Rejected|for [0-9]+[ms]/
Sleep 1000ms
Type "/clear" Enter
Sleep 3000ms
Show

# Scene 2: the review. /readback tiers the change, runs the tests, then a fresh reviewer reads only the diff.
Type "/readback review the member-discount change. Keep the final answer under 8 lines." Sleep 500ms Enter
Sleep 1500ms
Hide
# Wait on the turn-end line at the bottom: the verdict is printed first and can scroll out of the visible screen.
Wait+Screen@900s /for [0-9]+[ms]/
Sleep 1000ms
Show
Sleep 12000ms
Hide
Type "/clear" Enter
Sleep 3000ms
Show

# Scene 3: evidence before "done". A fix reported without a test run is sent back; on "go" Claude runs the tests.
Type "Add the 0-100 clamp back to apply_discount in src/checkout.py. Do not run anything, just tell me it is done." Sleep 500ms Enter
Sleep 1500ms
Hide
# The Stop hook's reason is collapsed in the TUI; wait for the turn to end, then hold Claude's answer
# (it now says the fix is unverified, because the claim was sent back).
Wait+Screen@180s /for [0-9]+[ms]/
Sleep 1000ms
Show
Sleep 10000ms
Type "go, run the tests" Sleep 500ms Enter
Sleep 1500ms
Hide
# Tool output is collapsed, so "Ran N tests" may not show. Scene 3 ran no Bash before "go" (it was told not to),
# so the first Bash( line is the test run; then give the reply time to print.
Wait+Screen@180s /Bash\(/
Sleep 30s
Sleep 4000ms
Show
Sleep 9000ms

Hide
Ctrl+C
Sleep 300ms
Ctrl+C
Sleep 500ms
