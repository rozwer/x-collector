---
rule: R-2
title: secrets/ の内容を出力しない
priority: critical
---

# Rule R-2: `secrets/` 配下の内容を出力しない

## ルール
`secrets/storageState.json` の中身を Read で取り出してチャット・ログ・コミットメッセージ・PR 本文に貼り付けない。**存在確認** は `ls secrets/` で可、**中身参照** は厳禁。

## なぜ
- storageState.json には X のセッショントークン（auth_token, ct0）が入っており、漏洩 = アカウント乗っ取り

## 物理ガード
- Claude Hook `.claude/hooks/block-secrets-read.sh` が Read tool を deny
- pre-commit hook の gitleaks + check-secrets-dir.sh が staged 検出時にブロック
- `.gitignore` に `secrets/` を含む

## 違反時
即座に該当ファイルを削除（git history からも）し、X のセッションを再発行。
