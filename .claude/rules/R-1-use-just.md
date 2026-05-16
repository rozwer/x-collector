---
rule: R-1
title: 操作は just <recipe> 経由のみ
priority: critical
---

# Rule R-1: 操作は `just <recipe>` 経由のみ

## ルール
素の `python` / `uv run python` / `pip` を直接シェルで実行しない。すべて `just <recipe>` でラップする。新しい操作が必要なら `justfile` に recipe を追加してから呼ぶ。

## なぜ
- 同僚が `just --list` だけで操作可能なものを把握できる
- 環境変数・引数の typo を集約化
- CI と同じ呼び方で再現性が保てる

## 例外
インタラクティブな探索（`uv run python` で REPL 起動など）は許容。コミットされる操作はすべて just 経由。
