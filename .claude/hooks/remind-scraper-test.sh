#!/usr/bin/env bash
# PostToolUse (Edit|Write) - scraper.py 編集を検知してリマインド
# R-3: ブロックしない（warning のみ）

INPUT=$(cat 2>/dev/null) || INPUT=""
FILE_PATH=$(echo "$INPUT" | jq -r '.tool_input.file_path // empty' 2>/dev/null)
[ -z "$FILE_PATH" ] && exit 0

case "$FILE_PATH" in
  */src/x_collector/scraper.py|src/x_collector/scraper.py)
    # マーカーを置いて UserPromptSubmit hook 等から検知できるようにする
    mkdir -p .claude/state
    touch .claude/state/scraper-edited

    # stderr に警告（PostToolUse の stderr は Agent に伝わる）
    echo "[R-3 Reminder] scraper.py was edited. Run \`just test tests/test_scraper.py\` before committing." 1>&2
    ;;
esac
exit 0
