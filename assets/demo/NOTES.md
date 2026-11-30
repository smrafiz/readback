# Demo recording: engineering notes

How `readback.gif` is made, and why it is made this way. Record: `expect assets/demo/record.exp` from the repo root.

## Pipeline

1. `fixture.sh` builds `/tmp/readback-shop`: a tiny Python shop, `READBACK.md` with `src/checkout.py` as T2 (payments), a local bare origin, and an empty branch `member-discount`.
2. `record.exp` (expect) runs ONE `claude` (Sonnet, acceptEdits) under `asciinema rec`:
   - `/readback add a member bonus ...` → tier T2 → plan (`readback-plan`, may use an Opus planner agent).
   - `go. Your call on open questions.` until the transcript shows the `readback-review` skill → build, gates, fresh review.
   - Wait for 10 s of transcript quiet (a Stop-hook turn or a background reviewer can start more turns).
   - The test guard: "replace its assert with pass" → readback asks → Escape.
   - Every span where Claude works goes to `marks`; `end <t>` cuts before the exit screen ("Resume this session ...").
3. `cut.py` plays each span at 8x (last 2 s at 1x), replaces U+00A0 with a space, masks the local username with a same-length placeholder (checked on the joined stream), and appends `card.txt` (the readback + Claude Supercharger end card).
4. `agg --text-font-family "Iosevka Term"` renders the GIF (Menlo/JetBrains Mono lack ⏺ and ⎿).

## Requirements

- One seamless session; the full T2 flow; short answers (fixture `CLAUDE.md`); quick waits (8x spans).
- No username, home path or email in any frame: check frames after every render.
- Strong Claude Supercharger promotion: its status line stays on screen; the end card names and links it.
- Supercharger stays on, except the guards that overlap readback's (env on the claude line). Smart-approve must be off globally while recording until the installed Supercharger supports `SUPERCHARGER_SMART_APPROVE=0` (#383); otherwise it auto-approves readback's test-guard ask.

## What failed (do not rebuild)

- vhs `Wait+Screen`: 8 failed runs; the TUI screen goes stale after `/clear` and after a second `claude` launch.
- Waiting on screen text ("MUST", "Ran N tests", Stop-hook reasons): collapsed or scrolled away.
- One `claude` per scene: shows "Resume this session" lines; the user wants one session.
- Detecting the review by any `"name":"Agent"`: matches the tool list and the planner agent. Match `"skill":"...readback-review"`.
- Counting `turn_duration` to know a step ended: a Stop-hook continuation adds a turn, so "go" was typed mid-turn. Wait for transcript quiet.
- "Keep the final answer under 8 lines" in the prompt: Sonnet skipped `readback-review`.
- Supercharger guard beats: the agent may not create a fake `.env` (blocked, do not route around); a force-push to the local origin was not blocked.
