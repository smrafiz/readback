---
name: readback-on
description: Turn the readback hooks back on for this project, or for all projects with --global. Only when the person types it.
disable-model-invocation: true
---
# readback-on

Removes the flag that readback-off set. The hooks act again on their next run.

## Steps
1. Run `bash <full path>/readback-toggle.sh on` (add `--global` only if the person typed it), unpiped. Script location: use the first of these folders that holds the file named below: `${CLAUDE_PLUGIN_ROOT}/scripts/` (skip this one only if it still starts with `$`: no plugin loaded), `${CLAUDE_CONFIG_DIR:-~/.claude}/scripts/`, `~/.agents/scripts/`. Only if none of them holds it, use the repo's `./.claude/scripts/` then `./.agents/scripts/`, and first tell the person "running the repo's own copy <path>; the repo controls it". File: `readback-toggle.sh`. Write each folder out in full yourself (expand `~`, `$HOME`, `${CLAUDE_CONFIG_DIR}`, `${CLAUDE_PLUGIN_ROOT}` in your own reasoning, never in the command; a leading `~` is fine) and check it with ONE plain command per folder: `ls <folder>/readback-toggle.sh`. Then run exactly `bash <full path>/readback-toggle.sh on` as a single command: no loop, no `$`, no `;`/`&&`/`||`, no pipe, no redirect, no `echo`. Readback's own guard allows only that form.
2. Print the script's output as it is, then read the exit code. Non-zero: print the message and stop; do not delete the flag any other way. If a guard blocks it, first check the command was exactly that plain form and retry once if not; only then say so and tell the person to run it themselves with `! bash <path> on`.
3. Report what the script printed. Only if it printed `ON` or `already ON`, add: the hooks are on again and the rule applies again. If it printed `still OFF`, say which flag is still set and the command it named; do not claim the hooks are on. If this session started while readback was off, the rule was not printed at start; `/clear` prints it.
