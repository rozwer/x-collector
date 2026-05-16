#!/usr/bin/env bash
# PreToolUse (Bash) - git commit/push の hook 回避フラグを deny
# NG-8 / R-5
# v7: -n 短縮形をカバー

COMMAND=$(jq -r '.tool_input.command // empty' 2>/dev/null)
[ -z "$COMMAND" ] && exit 0

# 検知パターン:
#  - --no-verify
#  - --no-gpg-sign
#  - -c commit.gpgsign=false
#  - git commit ... -n （短縮形、ただし -nfoo のような連結を除外）
if echo "$COMMAND" | grep -qE '\bgit\b.*(--no-verify|--no-gpg-sign|-c\s+commit\.gpgsign=false)' \
   || echo "$COMMAND" | grep -qE '\bgit\s+commit\b[^|;&]*\s-n(\s|$)'; then
  jq -n \
    '{
      hookSpecificOutput: {
        hookEventName: "PreToolUse",
        permissionDecision: "deny",
        permissionDecisionReason: "BLOCKED: NG-8 violation — refusing to bypass git hooks (--no-verify / -n / --no-gpg-sign). Fix the underlying issue instead of skipping verification."
      }
    }'
  exit 0
fi
exit 0
