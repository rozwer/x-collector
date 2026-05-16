---
rule: R-5
title: コミットメッセージは Conventional Commits
priority: medium
---

# Rule R-5: コミットメッセージは Conventional Commits 形式

## ルール
```
<type>(<scope>): <subject>

<body (任意)>
```

`<type>`: `feat` / `fix` / `chore` / `docs` / `refactor` / `test` / `ci` / `build` / `perf`

例:
- `feat(scraper): support pinned-tweet detection`
- `fix(state): correct seen_ids dedup for unicode handles`
- `docs(runbook): clarify recover-login step 3`

## 物理ガード
`commit-msg` hook の `conventional-pre-commit` が形式違反のコミットをブロック。
Claude Hook `block-no-verify.sh` が `--no-verify` / `-n` での bypass を阻止。

## なぜ
- 変更履歴の機械的な分類が可能
- 将来 CHANGELOG 自動生成に切り替えやすい
