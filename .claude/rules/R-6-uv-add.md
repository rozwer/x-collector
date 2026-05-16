---
rule: R-6
title: 依存追加は uv add
priority: medium
---

# Rule R-6: Python 依存の追加は `uv add` 経由

## ルール
`pyproject.toml` の `dependencies` / `[dependency-groups]` を手編集しない。必ず:

```bash
uv add httpx                  # 本体依存
uv add --group dev pytest     # 開発依存（旧 --dev は deprecated）
```

## なぜ
- `uv.lock` が同時に更新され、バージョン解決が完全に再現可能
- 手編集後に `uv sync` を忘れて壊れる事故を防ぐ

## 例外
バージョン制約の調整（例: `>=2.10` → `>=2.11`）は手編集 + `uv lock --upgrade-package <name>` で可。
