# 初回セットアップ手順

新しい PC でこのリポジトリを動かすときの手順。

## 前提
- macOS または Linux
- インターネット接続
- 監視専用の X アカウント（個人アカウントは使わない）

## ステップ

1. mise をインストール
   ```bash
   brew install mise   # Mac
   # or: curl https://mise.run | sh  # Linux
   ```

2. リポジトリに入る
   ```bash
   cd ~/projects/x-collector
   mise install        # .mise.toml に従って Python/uv/just を導入
   ```

3. 依存と Chromium を導入
   ```bash
   just setup
   uv run pre-commit install --install-hooks
   ```

4. 監視対象を `config/accounts.md` で設定

5. X セッションを生成
   ```bash
   just relogin
   # ブラウザが開く → 監視専用アカウントでログイン → 完了で自動保存
   ```

6. 動作確認
   ```bash
   just fetch
   # 初回は各アカウント最新 1 件だけ pending.json に出力される
   ```

7. （Agent 利用時）Claude Code or Codex CLI を起動して「収集を回して」と指示

## v7 で不要になったもの
- ~~Google Service Account JSON の配置~~
- ~~Sheets の共有設定~~
- ~~SPREADSHEET_ID を `.env` に設定~~

すべて `secrets/storageState.json` 1 つに集約。
