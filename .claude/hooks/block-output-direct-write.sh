#!/usr/bin/env bash
# PreToolUse (Bash) - output/ 配下を write.py 以外で書き換えるのを deny
# NG-4 (v7): output/ への書き込みは write.py 経由必須（INV-1 dedup を通すため）

COMMAND=$(jq -r '.tool_input.command // empty' 2>/dev/null)
[ -z "$COMMAND" ] && exit 0

# 編集系コマンド: rm, mv, cp, sed -i, リダイレクト
# しかし just write / x_collector.write 経由は許可
if echo "$COMMAND" | grep -qE '(rm|mv|cp|sed\s+-i|>>?)\s.*\boutput/(posts|digest|runs)/' \
   && ! echo "$COMMAND" | grep -qE '(x_collector\.write|just\s+write)'; then
  jq -n \
    '{
      hookSpecificOutput: {
        hookEventName: "PreToolUse",
        permissionDecision: "deny",
        permissionDecisionReason: "BLOCKED: NG-4 violation — output/ must be written only via `just write` (x_collector.write). Manual edits bypass INV-1 dedup and state.db sync."
      }
    }'
  exit 0
fi
exit 0
