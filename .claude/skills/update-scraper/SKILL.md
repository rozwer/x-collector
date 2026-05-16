---
name: x-collector:update-scraper
description: Use when fetch.py returns exit 1 with high errors[] count AND posts[] is unexpectedly empty, OR when the user says "X の DOM が変わった" "scraper が壊れた" "tweet が取れない". Guides safe scraper.py repair with fixture-based TDD. Do NOT load for: login issues, article fetch failures.
---

# Skill: scraper.py 修正（DOM 変更対応）

`scraper.py` の修正のみで完結させる（INV-8）。

## 手順

1. 現状の fixture でテストが通っているか確認:
   ```bash
   uv run pytest tests/test_scraper.py -v
   ```

2. 通っているなら DOM 変更が起きた可能性。ユーザーに以下を依頼:
   > X の対象アカウントのプロフィールページを開き、HTML ソースを保存して `tests/fixtures/profile_page_new.html` として配置してください。

3. 配置されたら新 fixture でパースを試す:
   ```bash
   uv run python -c "from x_collector.scraper import parse_tweet_html; ..."
   ```
   失敗した DOM 要素を特定。

4. `tests/test_scraper.py` に新 fixture を使うテストを追加し、**まず失敗させる**

5. `src/x_collector/scraper.py` を最小変更で修正
   - 修正対象は CSS セレクタ / locator の調整に限定
   - parse 全体のロジック書き換えは行わない
   - **テキストマッチ（"固定されたツイート" 等）は UI 言語依存なので使わず、`data-testid` の存在判定で代替**

6. テストが両方の fixture（旧 + 新）で通ることを確認

7. R-3 に従い、変更前後で snapshot test 完走を確認 → `.claude/state/scraper-tested` を touch（hook 連携）

8. 古い fixture を `profile_page.html` で上書き（または並存）

## 不変条件
- INV-8: scraper.py 以外を修正しない
- R-3: 修正前後で必ずテスト実行
