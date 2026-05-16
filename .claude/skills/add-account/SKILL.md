---
name: x-collector:add-account
description: Use when the user asks to "add account", "監視対象を追加", "@xxx も追加", "新しいアカウント増やして". Guides the user to edit config/accounts.md rather than code. Do NOT load for: removing accounts (similar flow), disabling accounts (just toggle `enabled` column).
---

# Skill: 新規アカウント追加案内

R-4 に従い、コード変更ではなく `config/accounts.md` 編集で対応する（v7 以降）。

## 手順

1. ユーザーに以下を伝える:
   > 新規アカウント追加は `config/accounts.md` で行います。エディタで開いて以下の列を追記してください:
   > - `handle`: @ を含まないハンドル（例: `elonmusk`）
   > - `display_name`: 表示名（任意）
   > - `enabled`: `true`
   > - `notes`: 任意のメモ

2. 確認事項を伝える:
   > - アカウントが鍵化されていないか
   > - リポスト中心のアカウントは v1 では取得対象が少ない可能性あり

3. 編集完了後、すぐ反映確認したいなら `x-collector:run-collection` Skill を起動
   - 初回は最新 1 件だけ取得される（is_initial 判定）

## 例: accounts.md の編集

```diff
 | handle | display_name | enabled | notes |
 |---|---|---|---|
 | elonmusk | Elon Musk | true | |
+| new_user | New Account | true | 2026-05 追加 |
```

## 不変条件
- R-4: コード変更で実装しない（gspread や DB を編集しない）
