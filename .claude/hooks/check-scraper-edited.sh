#!/usr/bin/env bash
# Stop - セッション中に scraper.py 編集ありかつテスト未実行なら stderr で警告
# v7: Stop hook の additionalContext は次ターンに carry over しない事実を踏まえ、
#     恒久的な再注入は UserPromptSubmit 側（suggest-skills.sh）で行う。
#     ここは「今セッションで」気づかせる目的でのみ stderr 出力。

MARKER=".claude/state/scraper-edited"
[ ! -f "$MARKER" ] && exit 0

TEST_MARKER=".claude/state/scraper-tested"
if [ ! -f "$TEST_MARKER" ] || [ "$MARKER" -nt "$TEST_MARKER" ]; then
  echo "[R-3 Stop check] scraper.py was edited but tests do not appear to have been run. Please confirm \`just test tests/test_scraper.py\` passes before claiming completion." 1>&2
fi
exit 0
