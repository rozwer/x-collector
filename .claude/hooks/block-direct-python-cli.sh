#!/usr/bin/env bash
# PreToolUse (Bash) - x_collector を素の python で直接呼ぶのを deny
# R-1: 操作は just <recipe> 経由のみ
# v7: regex を強化（env 変数前置・スペースなし・cd 経由を検知）

COMMAND=$(jq -r '.tool_input.command // empty' 2>/dev/null)
[ -z "$COMMAND" ] && exit 0

deny() {
  jq -n --arg cmd "$1" --arg alt "$2" \
    '{
      hookSpecificOutput: {
        hookEventName: "PreToolUse",
        permissionDecision: "deny",
        permissionDecisionReason: ("BLOCKED: R-1 violation — `" + $cmd + "` should be invoked via `" + $alt + "`.")
      }
    }'
  exit 0
}

# パターン: ① 通常 ② env 変数前置 ③ スペースなし -m ④ cd 経由
# `(^|[\s;&|=])` で行頭・空白・`;`・`&`・`|`・`=`（env-var 前置 `FOO=bar python ...`）の直前を許容
if echo "$COMMAND" | grep -qE '(^|[[:space:];&|=])(uv\s+run\s+)?python3?\s+-m\s*x_collector\.fetch'; then
  deny "python -m x_collector.fetch" "just fetch"
fi
if echo "$COMMAND" | grep -qE '(^|[[:space:];&|=])(uv\s+run\s+)?python3?\s+-m\s*x_collector\.write'; then
  deny "python -m x_collector.write" "just write"
fi

exit 0
