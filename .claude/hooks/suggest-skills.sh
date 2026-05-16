#!/usr/bin/env bash
# UserPromptSubmit - ユーザー発話に応じて関連 Skill の存在を Agent に注入
# stdout がコンテキストに inject される
# v7: scraper-edited マーカーが残っていれば R-3 リマインドも併せて注入

INPUT=$(cat 2>/dev/null) || INPUT=""
PROMPT=$(echo "$INPUT" | jq -r '.prompt // empty' 2>/dev/null)
[ -z "$PROMPT" ] && exit 0

emit() {
  jq -n --arg msg "$1" \
    '{
      hookSpecificOutput: {
        hookEventName: "UserPromptSubmit",
        additionalContext: $msg
      }
    }'
}

# scraper.py を編集したまま放置中なら最優先で警告
MARKER=".claude/state/scraper-edited"
TEST_MARKER=".claude/state/scraper-tested"
if [ -f "$MARKER" ] && { [ ! -f "$TEST_MARKER" ] || [ "$MARKER" -nt "$TEST_MARKER" ]; }; then
  emit "[R-3 Reminder] scraper.py was edited but \`just test tests/test_scraper.py\` has not been re-run since. Please run tests before claiming completion or committing."
  # exit せず Skill 示唆も続ける
fi

# 収集系
if echo "$PROMPT" | grep -qE '(収集|fetch|新規取|新着取|回して|更新して)'; then
  emit "[Hint] Skill \`x-collector:run-collection\` is available for the full fetch→summarize→write workflow. See .claude/skills/run-collection/SKILL.md"
  exit 0
fi

# ログイン系
if echo "$PROMPT" | grep -qE '(ログイン.*切れ|セッション.*切れ|再ログイン|relogin|login.*expired)'; then
  emit "[Hint] Skill \`x-collector:recover-login\` is available. See .claude/skills/recover-login/SKILL.md"
  exit 0
fi

# DOM/scraper 系
if echo "$PROMPT" | grep -qE '(DOM.*変|scraper.*壊|tweet.*取れな|スクレイプ.*失敗)'; then
  emit "[Hint] Skill \`x-collector:update-scraper\` is available for safe scraper.py repair. See .claude/skills/update-scraper/SKILL.md"
  exit 0
fi

# アカウント追加系
if echo "$PROMPT" | grep -qE '(アカウント.*追加|監視.*追加|@\w+.*追加|新しい.*アカウント)'; then
  emit "[Hint] Skill \`x-collector:add-account\` is available — note that R-4 mandates editing config/accounts.md rather than code."
  exit 0
fi

exit 0
