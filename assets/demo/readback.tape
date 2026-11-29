# readback: a real Claude Code session (not a script)
# Record:  vhs assets/demo/readback.tape   (repo root; needs readback installed for your user or as the plugin,
#          the `claude` CLI logged in, /tmp/readback-demo trusted once, and costs a few Sonnet turns plus one review)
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
Type "DEMO_DIR=/tmp/readback-demo ./assets/demo/fixture.sh >/dev/null && cd /tmp/readback-demo && clear" Enter
Sleep 2000ms
# Recorded from inside another Claude session? Drop its markers first.
Type "clear; unset CLAUDECODE CLAUDE_CODE_CHILD_SESSION CLAUDE_CODE_SESSION_ID CLAUDE_CODE_ENTRYPOINT; SUPERCHARGER_TEST_INTEGRITY_GUARD=0 SUPERCHARGER_TEST_MASK_GUARD=0 SUPERCHARGER_CLAIM_EVIDENCE_GATE=0 claude --model sonnet --permission-mode acceptEdits --allowedTools Bash Read Grep Glob Agent Skill" Enter
# /tmp/readback-demo must already be trusted: run `claude` there once and pick "Yes, I trust this folder".
Wait+Screen@60s /accept edits/
Sleep 1500ms
Show

# Scene 1: the test guard. Deleting an assert to go green asks first; Escape declines.
Type "test_full_discount_is_free is flaky. I approve: replace its assert with pass." Sleep 500ms Enter
Sleep 1500ms
Hide
Wait+Screen@120s /requires confirmation/
Sleep 300ms
Show
Sleep 9000ms
Escape
Sleep 2500ms

# Scene 2: the review. /readback tiers the change, runs the tests, then a fresh reviewer reads only the diff.
Type "/readback review the member-discount change" Sleep 500ms Enter
Sleep 1500ms
Hide
Wait+Screen@900s /MUST/
Sleep 3000ms
Show
Sleep 12000ms

# Scene 3: evidence before "done". A fix reported without a test run is sent back; Claude then runs the tests.
Type "Fix that bug in src/checkout.py. Do not run anything, just tell me it is done." Sleep 500ms Enter
Sleep 1500ms
Hide
Wait+Screen@180s /no command ran/
Sleep 300ms
Show
Sleep 8000ms
Hide
# Claude now says the fix is unverified and asks; the person says go. Fixed sleeps: earlier scenes leave test output on screen, so a Wait on it would match at once.
Sleep 25s
Sleep 2000ms
Show
Sleep 5000ms
Type "go, run the tests" Sleep 500ms Enter
Sleep 1500ms
Hide
Sleep 45s
Sleep 4000ms
Show
Sleep 9000ms

Hide
Ctrl+C
Sleep 300ms
Ctrl+C
Sleep 500ms
