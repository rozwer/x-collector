#!/usr/bin/env bash
# PreToolUse (Bash) - state.db を sqlite3 CLI で直接編集するのを deny
# NG-2
# v7: cd 経由 + 引用符 をカバーするよう強化

COMMAND=$(jq -r '.tool_input.command // empty' 2>/dev/null)
[ -z "$COMMAND" ] && exit 0

# sqlite3 が呼ばれる && どこかで state.db に触る → deny
if echo "$COMMAND" | grep -qE '\bsqlite3\b' \
   && echo "$COMMAND" | grep -qE '\bstate\.db\b'; then
  jq -n \
    '{
      hookSpecificOutput: {
        hookEventName: "PreToolUse",
        permissionDecision: "deny",
        permissionDecisionReason: "BLOCKED: NG-2 violation — never touch state.db with sqlite3 CLI (including via `cd data && sqlite3 state.db`). Use Python module: `uv run python -c \"from x_collector.state import ...\"`."
      }
    }'
  exit 0
fi
exit 0
