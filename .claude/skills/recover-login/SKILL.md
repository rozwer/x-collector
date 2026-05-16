---
name: x-collector:recover-login
description: Use when fetch.py exits with code 2, or the user says "ログインが切れた" "X にログインできない" "session expired" "relogin". Guides the human through manual browser re-login. Do NOT load for: other collection issues.
---

# Skill: X ログインセッション復旧

`runbooks/recover-login.md` に従って進める。Agent では完結せず、人間のブラウザ操作が必須。

## 手順

1. ユーザーに通知:
   > X のログインセッションが切れています。再生成のためブラウザでの手動ログインが必要です。
   > 準備ができたら `just relogin` を実行してください。

2. ユーザーが `just relogin` を実行 → ブラウザが開く

3. ユーザーが **監視専用アカウント**で X にログイン（**個人アカウントの使用は絶対禁止**）

4. ブラウザを閉じると `secrets/storageState.json` が自動保存される

5. ユーザーに確認:
   > セッションを再生成しました。`just fetch` を再実行して良いですか？

6. 許可されたら `x-collector:run-collection` Skill に委譲

## 不変条件

- INV-2/INV-3: storageState.json の中身を絶対に表示しない（パス確認のみ）
- ユーザーがログインに使うアカウントが「監視専用か」必ず確認
