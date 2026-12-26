#!/bin/sh
# Claude Code's PostToolUse hook (Edit|Write|MultiEdit): runs scripts/check-file.sh on the edited file.
# Only translates: the file comes from the hook's JSON on stdin, and a failure becomes exit code 2, which
# makes Claude Code show the summary on stderr to the agent.

file=$(python3 -c 'import json,sys
try:
    d = json.load(sys.stdin)
except Exception:
    d = {}
t = d.get("tool_input") or {}
print(t.get("file_path") or t.get("path") or "")' 2>/dev/null)

"$(dirname "$0")/check-file.sh" "$file" || exit 2
