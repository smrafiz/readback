---
name: readback-off
description: Turn the readback hooks off for this project, or for all projects with --global. Only when the person types it.
disable-model-invocation: true
---
# readback-off

Quiet mode for readback. It sets a flag outside the repo; the hooks stand down on their next run and SessionStart stops printing the rule.

## Steps
1. Run `bash <full path>/readback-toggle.sh off` (add `--global` only if the person typed it), unpiped. Script location: use the first of these folders that holds the file named below: `${CLAUDE_PLUGIN_ROOT}/scripts/` (skip this one only if it still starts with `$`: no plugin loaded), `${CLAUDE_CONFIG_DIR:-~/.claude}/scripts/`, `~/.agents/scripts/`. Only if none of them holds it, use the repo's `./.claude/scripts/` then `./.agents/scripts/`, and first tell the person "running the repo's own copy <path>; the repo controls it". File: `readback-toggle.sh`. Write each folder out in full yourself (expand `~`, `$HOME`, `${CLAUDE_CONFIG_DIR}`, `${CLAUDE_PLUGIN_ROOT}` in your own reasoning, never in the command; a leading `~` is fine) and check it with ONE plain command per folder: `ls <folder>/readback-toggle.sh`. Then run exactly `bash <full path>/readback-toggle.sh off` as a single command: no loop, no `$`, no `;`/`&&`/`||`, no pipe, no redirect, no `echo`. Readback's own guard allows only that form.
2. Print the script's output as it is, then read the exit code. Non-zero: print the message and stop; do not create the flag any other way. If the message says `no person-typed`, tell the person readback stays ON and that they must type /readback-off themselves in this session (the script only trusts a command the person typed); never write the flag by hand. If a guard blocks it, first check the command was exactly that plain form and retry once if not; only then say so and tell the person to run it themselves with `! bash <path> off`.
3. If the script printed a `warning:` line, repeat it and say the hooks may still act in the parent folder it names, so do not claim they are off there. Otherwise tell the person: the hooks are off now. The rule is advice you stop following for the rest of this session (the rule text stays loaded; a restart or `/clear` is what removes it). `/readback-on` turns it back on.
