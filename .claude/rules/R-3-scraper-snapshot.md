---
rule: R-3
title: scraper.py 修正は snapshot test 必須
priority: high
---

# Rule R-3: `scraper.py` 修正は snapshot test 必須

## ルール
`src/x_collector/scraper.py` を編集する前後で必ず `uv run pytest tests/test_scraper.py -v` を実行する。

- 編集 **前**: 既存テストが現状の挙動を保護していることを確認
- 編集 **後**: 期待通りの挙動変化が起きていることを確認

DOM 変更で fixture を更新する場合は `x-collector:update-scraper` Skill のフローに従う。

## なぜ
scraper は **唯一外部の不安定性に晒される部分**。テストなしの修正は容易にリグレッションを生む。

## 物理ガード
- PostToolUse hook `remind-scraper-test.sh` が編集後にリマインド + `.claude/state/scraper-edited` をマーカー
- `.claude/state/scraper-tested` が古ければ Stop hook が警告
