#!/usr/bin/env bash
# PreToolUse (Read) - secrets/ 配下の中身参照を deny
# R-2 / INV-2 / INV-3

FILE_PATH=$(jq -r '.tool_input.file_path // empty' 2>/dev/null)
[ -z "$FILE_PATH" ] && exit 0

case "$FILE_PATH" in
  */secrets/*|secrets/*)
    jq -n \
      --arg p "$FILE_PATH" \
      '{
        hookSpecificOutput: {
          hookEventName: "PreToolUse",
          permissionDecision: "deny",
          permissionDecisionReason: ("BLOCKED: R-2 violation — refusing to read secrets/ contents (" + $p + "). Confirm existence with `ls secrets/` only.")
        }
      }'
    exit 0
    ;;
esac
exit 0
