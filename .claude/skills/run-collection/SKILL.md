---
name: x-collector:run-collection
description: Use when the user asks to "collect", "fetch new posts", "回して", "fetch", "新規取って", "X 投稿を取って" — runs the full X-collection workflow (fetch → summarize → write). Do NOT load for: debugging, scraper fixes, login recovery.
---

# Skill: 定期収集ワークフロー実行

`docs/superpowers/specs/2026-05-13-x-posts-collector-agent-spec.md` §6.1 のフローを実行する。

## 手順

1. `just fetch` を実行
   - exit 0/1 → STEP 2 へ
   - exit 2 → `x-collector:recover-login` Skill に委譲して終了
   - exit 3/4 → ユーザーに状況を渡して停止
   - exit 99 → スタックトレースをユーザーに渡し、判断を仰ぐ

2. `data/pending.json` を Read
   - `posts[]` が空 → 「新規なし」とユーザー報告して終了
   - 1 件以上 → STEP 3 へ

3. `posts[]` の件数分、サブエージェントを並列ディスパッチ
   - プロンプト: `prompts/summarize.md` を Read して `{handle}` `{posted_at}` `{post_text}` `{article_title}` `{article_excerpt}` を埋める
   - 並列度: **≤10 件並列、超えるならバッチ**（v7 で API tier 現実に合わせて下方修正）
   - Codex CLI 利用時は逐次実行に切り替える
   - 失敗 1 件は 1 回リトライ、過半数失敗で中断

4. `data/summarized.json` を Write
   - スキーマ: agent-spec.md §5.2 に厳守
   - `run_id` は pending.json と一致させる

5. `just write` を実行
   - exit 0 → STEP 6 へ
   - exit 3 → pending/summarized を残したまま停止、ユーザー報告

6. ユーザー報告（agent-spec.md §11 フォーマット）
   - 結果に「`output/digest/YYYY-MM-DD.md` を確認してください」と添える

## 不変条件チェック

- INV-1: 重複は write.py 側で seen_posts と照合済みなので追加チェック不要
- INV-3: pending.json の link_urls や article.excerpt にトークンが混入しない仕様、念のため出力前に `auth_token` `ct0` 文字列を grep して 0 件確認
- INV-7: 同一 run_id で write を二度呼ばない
