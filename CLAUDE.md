# X 投稿収集システム

`config/accounts.md` で管理する X (Twitter) アカウントの新規投稿を取得し、日本語要約付きで `output/` 配下に markdown として保存する。

## 重要な参照先
- **操作仕様（厳密）**: `docs/superpowers/specs/2026-05-13-x-posts-collector-agent-spec.md`
- **設計判断（WHY）**: `docs/superpowers/specs/2026-05-13-x-posts-collector-design.md`

## ルール（`.claude/rules/*.md` で個別管理）
- R-1: 操作は `just <recipe>` 経由のみ
- R-2: `secrets/` 配下の内容を出力しない
- R-3: scraper.py 修正は snapshot test 必須
- R-4: 新規アカウントは `config/accounts.md` を編集（コード変更しない）
- R-5: コミットメッセージは Conventional Commits
- R-6: 依存追加は `uv add`

詳細 → `.claude/rules/R-*.md`

## Skills（`.claude/skills/<name>/SKILL.md`）
- `x-collector:run-collection` — 定期収集（「収集して」「fetch」で起動）
- `x-collector:recover-login` — ログイン期限切れ復旧
- `x-collector:update-scraper` — DOM 変更時の修正手順
- `x-collector:add-account` — 新規アカウント追加案内

## よく使うコマンド
- `just fetch` / `just write` / `just relogin` / `just ci`

## 困った時
agent-spec.md §7 エラーコード対応表 → §9 禁止事項 の順に確認。
