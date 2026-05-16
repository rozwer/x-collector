---
rule: R-4
title: 新規アカウントは config/accounts.md を編集
priority: high
---

# Rule R-4: 新規アカウント追加は `config/accounts.md` で行う

## ルール
ユーザーから「@xxx を監視対象に追加して」と頼まれても、コード変更で実装しない。`x-collector:add-account` Skill を起動し、ユーザーに `config/accounts.md` を編集してもらう。

## なぜ
- アカウント一覧は `config/accounts.md` が単一の真実 (single source of truth)
- コードに埋め込むと、同僚が自分で変更できなくなる
- markdown 編集なら code review もデプロイも不要
- v7 で Google Sheets を撤廃したため、Sheets 経由の運用は廃止

## 例外
仕組み上の改修（例: `enabled` 列の semantics 変更、`notes` 列の活用方法変更）はコード修正可。「アカウントの追加・削除・有効化切替」は markdown。

## 物理ガード
- 物理強制は弱め（Agent が R-4 を理解していれば守る）。ユーザーが明示的に「コードで管理したい」と言わない限り Rule のみで十分
