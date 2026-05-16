# X 投稿収集システム — AI Agent 仕様書

- **作成日**: 2026-05-13
- **対象 Agent**: Claude Code / Codex CLI
- **対の設計書**: [2026-05-13-x-posts-collector-design.md](./2026-05-13-x-posts-collector-design.md) （WHY が知りたい時に参照）
- **このドキュメントの位置づけ**: 実行時に Agent が参照する操作仕様。**命令形・参照効率優先**。

---

## 0. このドキュメントの読み方（Agent 向け）

このファイルは「**何をどう操作するか**」のみを書く。設計判断の理由は対の design.md にある。

困った時の参照優先順位:

1. このファイル（agent-spec.md）の **§7 エラーコード対応表**
2. このファイルの **§9 禁止事項**
3. リポジトリ直下の `runbooks/*.md`
4. design.md（WHY 系の疑問のみ）

---

## 1. プロジェクト概要（1 段落）

`config/accounts.md` で管理する X (Twitter) アカウントの新規投稿を Playwright で取得し、外部記事リンクを展開・本文抽出し、サブエージェント並列で日本語要約を生成して、**ローカル markdown ファイル**（Obsidian frontmatter 付き）として `output/` 配下に保存する。Python は I/O 専任（LLM を呼ばない）、Agent が要約とオーケストレーションを担当。**v7 で Google Sheets 連携は撤廃**（複雑性が要件に比して過大だったため）。

---

## 2. 不変条件（絶対に守るルール）

| # | ルール | 違反時の影響 |
|---|---|---|
| INV-1 | **重複投稿を Sheets に書かない**。書き込み前に `seen_posts` テーブル確認必須 | データ汚染、信頼性喪失 |
| INV-2 | **`secrets/` 配下のファイルを絶対にコミット・出力しない** | アカウント乗っ取り |
| INV-3 | **`storageState.json` の内容を stdout/log に出さない** | 同上 |
| INV-4 | **`fetch.py` の exit code を必ず確認**してから次ステップへ。0/1/2/3 で分岐 | 障害の沈黙 |
| INV-5 | **`pending.json` を消すのは `write.py` 成功後のみ**。要約失敗時は残す | 再実行不能 |
| INV-6 | **要約失敗 1 件はスキップ、過半数失敗は中断**してユーザー報告 | コスト・誤情報拡散 |
| INV-7 | **同一 `run_id` で `write.py` を二度呼ばない** | 重複書き込み |
| INV-8 | **X の DOM 変更検知 → 修正は `scraper.py` のみ**で完結させる | 影響範囲拡大 |

---

## 3. ファイル配置（What is where）

```
/                                          リポジトリ直下
├── CLAUDE.md                              Claude Code 自動読込（概要 + Rules/Skills 参照）
├── AGENTS.md                              Codex CLI 自動読込（同上）
├── pyproject.toml
├── .mise.toml
├── .pre-commit-config.yaml                Git Hooks 定義 → §13, Appendix G
├── justfile                               操作コマンド一覧
├── .env                                   オプション設定（gitignore）
├── .claude/
│   ├── settings.json                      Claude Code hooks 設定 → §15, Appendix L
│   ├── rules/                             プロジェクトルール → §12, Appendix F
│   │   ├── R-1-use-just.md
│   │   ├── R-2-secrets-handling.md
│   │   ├── R-3-scraper-snapshot.md
│   │   ├── R-4-account-via-sheets.md
│   │   ├── R-5-conventional-commits.md
│   │   └── R-6-uv-add.md
│   ├── hooks/                             Claude tool-call インターセプタ → §15, Appendix L
│   │   ├── block-secrets-read.sh
│   │   ├── block-direct-python-cli.sh
│   │   ├── block-sqlite-direct.sh
│   │   ├── block-no-verify.sh
│   │   ├── block-output-direct-write.sh
│   │   ├── remind-scraper-test.sh
│   │   ├── suggest-skills.sh
│   │   └── check-scraper-edited.sh
│   ├── skills/                            プロジェクト固有 Skills → §14, Appendix H〜K
│   │   ├── run-collection/SKILL.md
│   │   ├── recover-login/SKILL.md
│   │   ├── update-scraper/SKILL.md
│   │   └── add-account/SKILL.md
│   └── state/                             hook が使うマーカー（gitignore）
├── prompts/
│   └── summarize.md                       サブエージェント要約プロンプトテンプレート
├── runbooks/
│   ├── run.md
│   ├── recover-login.md
│   └── setup.md
├── scripts/
│   ├── generate_storage_state.py
│   ├── seed_state_db.py
│   └── git-hooks/                         Hook 用シェルスクリプト → Appendix G
│       ├── check-secrets-dir.sh
│       └── uv-sync-if-changed.sh
├── src/x_collector/                       Python ソース
├── tests/                                 pytest
├── config/
│   └── accounts.md                        監視対象一覧（git tracked）
├── output/                                収集結果の markdown 出力
│   ├── posts/YYYY-MM-DD/*.md              投稿ごとの記事（Obsidian frontmatter）
│   ├── digest/YYYY-MM-DD.md               日次ダイジェスト（wikilink）
│   └── runs/YYYY-MM.md                    月次実行履歴
├── secrets/                               機密（gitignore、絶対に内容出力禁止）
│   └── storageState.json
├── data/                                  実行時データ（gitignore）
│   ├── state.db
│   ├── pending.json
│   └── summarized.json
└── docs/superpowers/specs/
    ├── 2026-05-13-x-posts-collector-design.md       人間向け設計書
    └── 2026-05-13-x-posts-collector-agent-spec.md   このファイル
```

---

## 4. 操作可能なコマンド一覧

すべて `just <recipe>` でラップ済み。素の Python/uv を直接呼ばない。

| コマンド | 目的 | 副作用 | 期待 exit |
|---|---|---|---|
| `just setup` | 依存 + Chromium 一括導入 | `~/.cache/ms-playwright/` に Chromium | 0 |
| `just fetch` | 新規投稿を取得し `data/pending.json` を生成 | `data/state.db` は読むだけ、書かない | 0/1/2/3（§7 参照） |
| `just write` | `data/summarized.json` を読み `output/posts/`, `output/digest/`, `output/runs/` に markdown 書き出し、`seen_posts` 更新 | `output/` 配下にファイル作成、`state.db` 更新、`pending.json` 削除 | 0/3 |
| `just relogin` | X セッション再生成（ブラウザ起動） | `secrets/storageState.json` 上書き | 0（人間操作必須） |
| `just test` | pytest + カバレッジ | – | 0/1 |
| `just lint` | ruff チェック | – | 0/1 |
| `just typecheck` | mypy | – | 0/1 |
| `just ci` | lint + typecheck + test | – | 0/1 |

**Agent への指示**: 上記以外の Python コマンドを直接実行しない。何か追加で必要なら `justfile` に recipe を足す。

---

## 5. 中間データスキーマ（厳密）

### 5.1 `data/pending.json`（fetch.py が出力、Agent が読む）

```json
{
  "run_id": "string (ISO8601 UTC, e.g. '2026-05-13T15-30-00Z')",
  "generated_at": "string (ISO8601 with offset, e.g. '2026-05-13T15:31:02+09:00')",
  "posts": [
    {
      "post_id": "string (X numeric ID)",
      "handle": "string (X handle, no @)",
      "posted_at": "string (ISO8601 with offset)",
      "post_url": "string (https://x.com/{handle}/status/{post_id})",
      "post_text": "string (post body, with \\n preserved)",
      "link_urls": ["string (expanded URLs, t.co already resolved)"],
      "article": {                              // optional, present only if first link_url is fetchable article
        "url": "string",
        "title": "string",
        "published_at": "string|null (YYYY-MM-DD)",
        "excerpt": "string (first 1000 chars of body)"
      }
    }
  ],
  "errors": [
    {"handle": "string", "error": "string (error class name)"}
  ]
}
```

**バリデーション**: Agent は `posts[].post_id` の存在のみ確認。それ以外の欠落は無視可能。

### 5.2 `data/summarized.json`（Agent が書く、write.py が読む）

```json
{
  "run_id": "string (must match pending.json's run_id)",
  "posts": [
    {
      "post_id": "string (must exist in pending.json)",
      "summary_jp": "string (200-400 chars, 4-6 sentences). empty if summary_status != 'ok'",
      "summary_status": "ok | no_article | summary_failed"
    }
  ]
}
```

**バリデーション**: write.py 側で `run_id` 一致と `post_id` 集合の包含をチェック。違反なら exit 3。

### 5.3 SQLite (`data/state.db`)

Agent は直接書き込まない。**読みたい時は `python -c` ではなく必ず Python モジュール経由**:

```bash
uv run python -c "from x_collector.state import load_seen_ids; print(load_seen_ids('handle'))"
```

ただし通常は state.db を直接見る必要はない（fetch.py/write.py が内部で扱う）。

---

## 6. 主要ワークフロー

### 6.1 定期収集ワークフロー

```
[START]
   │
   ├─ just fetch
   │     exit 0 → STEP 2
   │     exit 1 (部分失敗) → STEP 2（errors[] を後で報告）
   │     exit 2 (ログイン期限切れ) → §7-E2 へ
   │     exit 3 (Sheets 接続不可) → §7-E3 へ
   │
   ├─ STEP 2: pending.json を Read
   │     posts[] が空 → 「新規なし」とユーザー報告して終了
   │     posts[] が 1 件以上 → STEP 3
   │
   ├─ STEP 3: 件数分のサブエージェント並列ディスパッチ
   │     入力: pending.json の各 post
   │     プロンプト: prompts/summarize.md を読んで {placeholder} を埋める
   │     並列度: 25 件以下なら全件並列、それ以上は 10 並列バッチ
   │     リトライ: 失敗 1 件は 1 回まで再試行
   │     失敗扱い: 過半数失敗 → 中断、ユーザー報告
   │
   ├─ STEP 4: summarized.json を Write
   │     pending.json の run_id をコピー
   │     各 post に summary_jp と summary_status を付与
   │
   ├─ just write
   │     exit 0 → STEP 6
   │     exit 3 → §7-E3 へ
   │
   ├─ STEP 6: ユーザーへ結果サマリ報告
   │     例: "5 アカウント確認、新規 12 件、要約成功 11 件、Sheets 追記完了"
   │
[END]
```

### 6.2 ログイン期限切れ復旧ワークフロー

→ `runbooks/recover-login.md` を読みながら進める。要点:

1. ユーザーに「X セッションが切れている」と報告
2. `just relogin` の実行を依頼（**人間がブラウザでログインする必要があるため、Agent では完結しない**）
3. 完了後にユーザーに `just fetch` 再実行の許可を確認
4. 許可されたら通常ワークフロー (6.1) を再開

### 6.3 DOM 変更疑い時のワークフロー

`fetch.py` が exit 1 で `errors[]` が大量、かつ posts[] が著しく少ない場合:

1. ユーザーに「X の DOM が変わった可能性がある」と報告
2. `tests/fixtures/profile_page.html` を **最新の X プロフィール HTML で差し替え**することを提案
3. ユーザー許可後、`just test` を走らせて scraper のテストが落ちることを確認
4. scraper.py の修正を提案（INV-8: scraper.py の変更のみで完結）

---

## 7. エラーコード対応表

### fetch.py の exit code

| exit | 意味 | Agent の取るべき行動 |
|---|---|---|
| 0 | 成功（投稿 0 件もあり得る） | STEP 2 へ |
| 1 | 部分失敗（一部アカウント取得不可） | STEP 2 へ。errors[] を最後にユーザー報告 |
| 2 | **ログイン期限切れ** (E2) | §6.2 復旧ワークフローへ |
| 3 | **入出力ファイル書込失敗 / 出力ディレクトリ作成失敗** (E3) | 即停止。「ディスク空き容量と書込権限を確認してください」とユーザー報告 |
| 4 | **Playwright 起動失敗** (E4) | 「`just setup` の再実行を試してください」と報告 |
| 99 | 想定外例外 | スタックトレースをユーザーに渡し、対応指示を仰ぐ |

### write.py の exit code

| exit | 意味 | 行動 |
|---|---|---|
| 0 | 成功 | STEP 6 へ |
| 3 | markdown 書き込み失敗 / `summarized.json` バリデーション失敗 | `pending.json` と `summarized.json` を残したまま停止。ユーザーに状況を渡す |
| 99 | 想定外 | 同上 |

### サブエージェント要約のエラー

| 状況 | 行動 |
|---|---|
| サブエージェントが空文字返却 | 1 回リトライ → なお空なら `summary_status: "summary_failed"`, `summary_jp: ""` |
| サブエージェントタイムアウト | 同上 |
| 過半数（>50%）の post で失敗 | 全体中断、ユーザー報告 |

---

## 8. サブエージェント呼び出しテンプレート

`prompts/summarize.md` を読み、以下の placeholder を pending.json の値で置換してサブエージェントに渡す:

| placeholder | 値 |
|---|---|
| `{handle}` | `posts[i].handle` |
| `{posted_at}` | `posts[i].posted_at` |
| `{post_text}` | `posts[i].post_text` |
| `{article_title}` | `posts[i].article.title`（無ければ "（なし）"） |
| `{article_excerpt}` | `posts[i].article.excerpt`（無ければ "（なし）"） |

**サブエージェントの期待出力**: 日本語の散文 4〜6 文、200〜400 字、それ以外（前置き・コードブロック・箇条書き）を含まない。

**並列起動の指針**:
- Claude Code: 1 メッセージ内で複数の `Task` ツールコールを発行（並列実行される）
- Codex CLI: 同等の並列呼び出し機能を使う

---

## 9. 禁止事項

| # | 禁止 | 理由 |
|---|---|---|
| NG-1 | `secrets/` 配下のファイル内容を Read してその内容を出力する | INV-2/INV-3 |
| NG-2 | `state.db` を `sqlite3` CLI で直接編集する | データ整合性 |
| NG-3 | `pending.json` を要約完了前に削除する | INV-5、再実行不能化 |
| NG-4 | `output/` 配下を `write.py` 以外で書き換える | INV-1/重複防止が壊れる |
| NG-5 | `scraper.py` 以外を「DOM 変更対応」と称して修正する | INV-8 |
| NG-6 | 要約の事実誤認を「補完」「推定」で埋める | hallucination |
| NG-7 | OpenAI API / Claude API を直接呼ぶコードを Python に足す | 設計判断 D5 違反 |
| NG-8 | `--no-verify` で pre-commit を bypass する | 品質ゲート無効化 |

---

## 10. 成功判定基準（1 回の実行）

以下をすべて満たした時のみ「成功」と報告:

- [ ] `just fetch` が exit 0 で完了
- [ ] `pending.json` 内の `posts[]` の **全件** に対し summarized.json のエントリが存在
- [ ] 要約成功率 ≥ 50%
- [ ] `just write` が exit 0 で完了
- [ ] Sheets の `runs` タブに対応する `run_id` 行が追記された

部分成功（errors[] あり、または要約失敗あり）の場合は **成功扱いだが必ず内訳を報告**。

---

## 11. ユーザー報告フォーマット

実行終了時に必ず以下のフォーマットでユーザーへ:

```
[X 投稿収集 結果]
- 確認アカウント: 5 件 (うちエラー: 1 件)
- 新規投稿: 12 件
- 要約成功: 11 件 / 失敗: 1 件 (post_id=xxx)
- Sheets 追記: 完了
- 実行 ID: 2026-05-13T15-30-00Z

[エラー詳細]（あれば）
- handle=broken_user: AccountNotFoundError
- post_id=1234567890: summary failed (timeout)
```

---

---

## 12. プロジェクトルール（Rules）

CLAUDE.md / AGENTS.md と `.claude/rules/*.md` で Agent に常時提示する静的規則。**「忘れさせない」目的**であり、強制力は Hooks 側が担う。

| ID | ルール | 強制力 | 完成形 |
|---|---|---|---|
| R-1 | 操作は必ず `just <recipe>` 経由。素の `python` `uv` を直接呼ばない | Rules のみ | Appendix F-1 |
| R-2 | `secrets/` 配下のファイル内容を Read で取り出して出力しない | Rules + Hook (gitleaks) | Appendix F-2 |
| R-3 | `scraper.py` 修正前後で `tests/fixtures/profile_page.html` の snapshot test を必ず走らせる | Rules のみ | Appendix F-3 |
| R-4 | 新規アカウント追加要求は「`config/accounts.md` を編集してください」と案内し、コード変更で実装しない | Rules のみ | Appendix F-4 |
| R-5 | コミットメッセージは Conventional Commits 形式（`feat:` `fix:` `chore:` …） | Rules + Hook (commit-msg) | Appendix F-5 |
| R-6 | 新規 Python 依存追加時は `uv add <pkg>` を使い、`pyproject.toml` を手編集しない | Rules のみ | Appendix F-6 |

ルールは **1 ファイル 1 ルール**として `.claude/rules/<id>.md` に置く（一括有効/個別無効が可能）。

---

## 13. Git Hooks

`pre-commit` フレームワーク経由で管理。手書きシェルスクリプトはコミット禁止。

| Stage | フック | 内容 | 想定実行時間 |
|---|---|---|---|
| `pre-commit` | ruff format | フォーマット強制 | <1s |
| `pre-commit` | ruff check --fix | Lint 自動修正 | <1s |
| `pre-commit` | mypy | 型チェック | 2〜5s |
| `pre-commit` | gitleaks | コミットに混入したシークレット検出 | <1s |
| `pre-commit` | check-added-large-files | 1MB 超のファイル混入防止（Chromium・state.db 対策） | <1s |
| `pre-commit` | check-secrets-dir | `secrets/` 配下が staged されていないか確認（自前） | <1s |
| `commit-msg` | conventional-pre-commit | Conventional Commits 形式チェック | <1s |
| `pre-push` | pytest (fast subset) | 単体テスト | 10〜30s |
| `post-merge` | uv-sync-if-changed | `pyproject.toml` / `uv.lock` 変更時に自動 `uv sync` | 2〜10s |
| `post-checkout` | 同上 | ブランチ切替時の依存ドリフト防止 | 同上 |

完成形 `.pre-commit-config.yaml` → **Appendix G**

---

## 14. プロジェクト固有 Skills

`.claude/skills/<name>/SKILL.md` 形式で配置。Agent が `description` のトリガに合致したら自発的に起動する。

| Skill 名 | 起動トリガ | 内容 | 完成形 |
|---|---|---|---|
| `x-collector:run-collection` | 「収集して」「fetch」「新規取って」等 | §6.1 定期収集ワークフローを順に実行 | Appendix H |
| `x-collector:recover-login` | `fetch` が exit 2 / ユーザーが「ログイン切れた」 | §6.2 セッション復旧ワークフロー | Appendix I |
| `x-collector:update-scraper` | DOM 変更疑い / parser エラー多発 | §6.3 fixture 差し替え→test→修正の手順 | Appendix J |
| `x-collector:add-account` | 「アカウント追加して」「監視対象増やして」 | R-4 に従い Sheets 編集を案内 | Appendix K |

**Skill 設計の指針**:
- 各 Skill は **単一の責務**。複数手順を 1 Skill に詰めない
- `description` の冒頭に「**いつ使うか**」を明示（"Use when ..." パターン）
- 内部で参照する runbook がある場合は **runbook を真の source of truth** とし、Skill は薄いラッパーにする

---

## 15. Claude Code Hooks（プロジェクト固有）

`.claude/settings.json` で定義する **tool call インターセプタ**。Git Hooks（コミット時）とは別系統で、**Agent の操作レベルで物理強制**する。

### 15.1 既存グローバル hook との分担

ユーザーのグローバル hook (`~/.claude/hooks/`) で既に以下は防がれている前提:

| 既存グローバル | 何を防ぐ |
|---|---|
| `enforce-toolchain.sh` | `pip`/`pip3`/`python -m pip`/`python -m venv`/`npm`/`yarn`/`nvm`/`fnm`/`volta`/`pyenv`/`nodenv`/`rbenv` |
| `python-unbuffered-guard.sh` | バッファリングされた Python 長時間スクリプトの実行 |
| `verify-git-identity.sh` | 想定外の Git identity でのコミット |
| `rtk-rewrite.sh` | トークン消費の大きいコマンドの自動最適化 |
| `auto-format.sh` | JS/TS の自動 Biome 整形 |

**プロジェクト hook で重複追加しない**。重複検知はメンテ負債になる。

### 15.2 プロジェクト追加分

| Hook | Stage | Matcher | 目的 | 対応規則 |
|---|---|---|---|---|
| `block-secrets-read.sh` | PreToolUse | `Read` | `secrets/*` の Read を deny | R-2 / INV-2 / INV-3 |
| `block-direct-python-cli.sh` | PreToolUse | `Bash` | `python -m x_collector.fetch/write` 直接呼出を deny（`just` 強制） | R-1 |
| `block-sqlite-direct.sh` | PreToolUse | `Bash` | `sqlite3 data/state.db` を deny | NG-2 |
| `block-no-verify.sh` | PreToolUse | `Bash` | `git commit --no-verify` / `--no-gpg-sign` を deny | NG-8 |
| `block-output-direct-write.sh` | PreToolUse | `Bash` | `output/posts/`, `output/digest/`, `output/runs/` 配下への `write.py` 以外からの書き込みを deny | NG-4 |
| `remind-scraper-test.sh` | PostToolUse | `Edit\|Write` | `scraper.py` 編集後に R-3 リマインド（warning のみ、ブロックしない） | R-3 |
| `suggest-skills.sh` | UserPromptSubmit | – | 「収集」「fetch」「ログイン切れ」等で関連 Skill を示唆 | Skills 起動率向上 |
| `check-scraper-edited.sh` | Stop | – | セッション中に `scraper.py` 編集ありなら「テスト走らせた？」確認 | R-3 |

完成形 → **Appendix L**

### 15.3 設計指針

- **deny は教育的に**: `permissionDecision: "deny"` を返して理由を渡す。Agent は別手段を探せる
- **PostToolUse は基本 warning**: 編集後のリマインドはブロックせず stderr に出すだけ（編集を巻き戻されると壊れる）
- **UserPromptSubmit は inject 形式**: hook の stdout が Agent のコンテキストに注入される。Skill 示唆はこちら
- **冪等にする**: 同じ条件で何度呼ばれても同じ結果。状態を持つ hook は副作用を最小化

---

## Appendix A. `CLAUDE.md` / `AGENTS.md` の中身（リポジトリ直下用）

両方とも同じ内容で良い（中身は短く、詳細はこのファイルに委譲）:

```markdown
# X 投稿収集システム

スプレッドシートで管理する X アカウントの新規投稿を取得し、日本語要約付きで Sheets に追記する。

## 重要な参照先
- 操作仕様（このファイルの親）: `docs/superpowers/specs/2026-05-13-x-posts-collector-agent-spec.md`
- 設計判断（WHY）: `docs/superpowers/specs/2026-05-13-x-posts-collector-design.md`

## ルール（`.claude/rules/*.md` で個別管理）
- R-1: 操作は `just <recipe>` 経由のみ
- R-2: `secrets/` 配下の内容を出力しない
- R-3: scraper.py 修正は snapshot test 必須
- R-4: 新規アカウントは Sheets を編集（コード変更しない）
- R-5: コミットメッセージは Conventional Commits
- R-6: 依存追加は `uv add`

詳細 → `.claude/rules/R-*.md`

## Skills（`.claude/skills/<name>/SKILL.md`）
- `x-collector:run-collection` - 定期収集（「収集して」「fetch」で起動）
- `x-collector:recover-login` - ログイン期限切れ復旧
- `x-collector:update-scraper` - DOM 変更時の修正手順
- `x-collector:add-account` - 新規アカウント追加案内

## よく使うコマンド
- `just fetch` / `just write` / `just relogin` / `just ci`

## 困った時
agent-spec.md §7 エラーコード対応表 → §9 禁止事項 の順に確認。
```

---

## Appendix B. `runbooks/run.md`（定期実行手順）

```markdown
# 定期実行手順

agent-spec.md §6.1 のフローに従う。以下は短縮版。

1. `just fetch`
   - exit 0/1: 続行
   - exit 2: `runbooks/recover-login.md` へ
   - exit 3/4: ユーザーに状況報告して停止

2. `data/pending.json` を読む
   - `posts[]` が空 → 「新規なし」と報告して終了

3. `posts[]` の件数分、サブエージェントを並列ディスパッチ
   - プロンプト: `prompts/summarize.md` を読み、{placeholder} を埋める
   - 並列度: ≤25 件は全件並列、>25 件は 10 並列バッチ
   - 失敗 1 件は 1 回リトライ、過半数失敗で中断

4. `data/summarized.json` を書く
   - スキーマは agent-spec.md §5.2

5. `just write`
   - exit 0: 続行
   - exit 3: ユーザー報告して停止（pending/summarized は残す）

6. agent-spec.md §11 のフォーマットでユーザーに結果報告
```

---

## Appendix C. `runbooks/recover-login.md`（セッション復旧）

```markdown
# X セッション期限切れ復旧

## 検知
`just fetch` が exit 2 を返した時。

## 復旧手順

1. ユーザーに以下を伝える:
   > X のログインセッションが切れています。再生成のため、ブラウザでの手動ログインが必要です。
   > 準備ができたら `just relogin` を実行してください。

2. ユーザーが `just relogin` を実行 → ブラウザが開く → 手動で X にログイン

3. ログイン完了後、ユーザーから「再生成完了」の合図を待つ

4. ユーザーに以下を確認:
   > セッションを再生成しました。`just fetch` を再実行して良いですか？

5. 許可されたら通常ワークフロー (run.md) を再開
```

---

## Appendix D. `runbooks/setup.md`（初回セットアップ）

```markdown
# 初回セットアップ手順

ユーザー（同僚）が新しい PC でこのリポジトリを動かすときの手順。

## 前提
- macOS または Linux
- インターネット接続
- Google Sheets の編集権を持っている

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
   uv run pre-commit install
   uv run pre-commit install --hook-type pre-push
   ```

4. X セッションを生成
   ```bash
   just relogin
   # ブラウザが開く → 監視専用アカウントでログイン → 完了で自動保存
   ```

5. Google Service Account JSON を配置
   ```bash
   cp ~/Downloads/google-sa.json secrets/google_sa.json
   ```

6. 環境変数を設定
   ```bash
   cp .env.example .env
   # .env を編集して SPREADSHEET_ID を入れる
   ```

7. Sheets の Service Account に編集権を付与
   - secrets/google_sa.json の `client_email` を Sheets の「共有」へ追加（編集者）

8. 動作確認
   ```bash
   just fetch
   # 初回は各アカウント最新 1 件だけ pending.json に出力される
   ```
```

---

## Appendix E. `prompts/summarize.md`（サブエージェント要約プロンプト）

```markdown
# 役割
あなたは X 投稿の要約担当です。

# タスク
以下の投稿と添付記事を、日本語で 4〜6 文に要約してください。

# 遵守事項
- 事実のみ。原文にない推測・補完を加えない
- 固有名詞・数値はそのまま残す
- 投稿者の意見と記事の事実を混同しない
- 出力は要約本文のみ。前置き・後置き・コードブロック・箇条書きを含めない
- 200〜400 字、4〜6 文

# 入力

## 投稿者
@{handle}

## 投稿日時
{posted_at}

## 投稿本文
{post_text}

## 添付記事
- タイトル: {article_title}
- 本文抜粋: {article_excerpt}

# 出力
要約本文（日本語、4〜6 文、200〜400 字）
```

---

---

## Appendix F. Rules ファイル群（`.claude/rules/`）

各ルールは独立した markdown ファイル。`R-1.md` 〜 `R-6.md` をそのまま配置する。

### F-1. `.claude/rules/R-1-use-just.md`

```markdown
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
```

### F-2. `.claude/rules/R-2-secrets-handling.md`

```markdown
---
rule: R-2
title: secrets/ の内容を出力しない
priority: critical
---

# Rule R-2: `secrets/` 配下の内容を出力しない

## ルール
`secrets/storageState.json` `secrets/google_sa.json` の中身を Read で取り出してチャット・ログ・コミットメッセージ・PR 本文に貼り付けない。**存在確認** は `ls secrets/` で可、**中身参照** は厳禁。

## なぜ
- storageState.json には X のセッショントークンが入っており、漏洩 = アカウント乗っ取り
- Service Account JSON が漏洩 = Sheets と GCP リソースへの不正アクセス

## 物理ガード
- pre-commit hook の gitleaks + check-secrets-dir が staged 検出時にブロック
- `.gitignore` に `secrets/` を含む

## 違反時
即座に該当ファイルを削除（git history からも）し、X のセッションと Service Account キーを再発行。
```

### F-3. `.claude/rules/R-3-scraper-snapshot.md`

```markdown
---
rule: R-3
title: scraper.py 修正は snapshot test 必須
priority: high
---

# Rule R-3: `scraper.py` 修正は snapshot test 必須

## ルール
`src/x_collector/scraper.py` を編集する前後で必ず `uv run pytest tests/test_scraper.py -v` を実行する。

- 編集 **前**: 既存テストが現状の挙動を保護していることを確認
- 編集 **後**: 期待通りの挙動変化が起きていることを確認

DOM 変更で fixture を更新する場合は `x-collector:update-scraper` Skill のフローに従う。

## なぜ
scraper は **唯一外部の不安定性に晒される部分**。テストなしの修正は容易にリグレッションを生む。
```

### F-4. `.claude/rules/R-4-account-via-sheets.md`

```markdown
---
rule: R-4
title: 新規アカウントは Sheets を編集
priority: high
---

# Rule R-4: 新規アカウント追加は Sheets で行う

## ルール
ユーザーから「@xxx を監視対象に追加して」と頼まれても、コード変更で実装しない。`x-collector:add-account` Skill を起動し、ユーザーに Sheets の `accounts` タブを編集してもらう。

## なぜ
- アカウント一覧は Sheets が単一の真実 (single source of truth)
- コードに埋め込むと、同僚が自分で変更できなくなる
- Sheets 編集なら code review もデプロイも不要

## 例外
仕組み上の改修（例: enabled 列の semantics 変更）はコード修正可。「追加・削除・有効化切替」は Sheets。
```

### F-5. `.claude/rules/R-5-conventional-commits.md`

```markdown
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

## なぜ
- 変更履歴の機械的な分類が可能
- 将来 CHANGELOG 自動生成に切り替えやすい
```

### F-6. `.claude/rules/R-6-uv-add.md`

```markdown
---
rule: R-6
title: 依存追加は uv add
priority: medium
---

# Rule R-6: Python 依存の追加は `uv add` 経由

## ルール
`pyproject.toml` の `dependencies` / `[dependency-groups]` を手編集しない。必ず:

```bash
uv add httpx          # 本体依存
uv add --dev pytest   # 開発依存
```

## なぜ
- `uv.lock` が同時に更新され、バージョン解決が完全に再現可能
- 手編集後に `uv sync` を忘れて壊れる事故を防ぐ

## 例外
バージョン制約の調整（例: `>=2.10` → `>=2.11`）は手編集 + `uv lock --upgrade-package <name>` で可。
```

---

## Appendix G. Git Hooks 完成形

### G-1. `.pre-commit-config.yaml`（フル）

```yaml
default_install_hook_types: [pre-commit, commit-msg, pre-push, post-merge, post-checkout]

repos:
  # --- pre-commit: format + lint + types + secrets ---
  - repo: local
    hooks:
      - id: ruff-format
        name: ruff format
        entry: uv run ruff format
        language: system
        types: [python]
        stages: [pre-commit]

      - id: ruff-check
        name: ruff check
        entry: uv run ruff check --fix
        language: system
        types: [python]
        stages: [pre-commit]

      - id: mypy
        name: mypy
        entry: uv run mypy
        language: system
        types: [python]
        pass_filenames: false
        stages: [pre-commit]

      - id: check-secrets-dir
        name: ensure secrets/ is not staged
        entry: bash scripts/git-hooks/check-secrets-dir.sh
        language: system
        pass_filenames: false
        stages: [pre-commit]

      - id: uv-sync-if-changed
        name: uv sync (post-merge/checkout)
        entry: bash scripts/git-hooks/uv-sync-if-changed.sh
        language: system
        pass_filenames: false
        stages: [post-merge, post-checkout]
        always_run: true

  - repo: https://github.com/gitleaks/gitleaks
    rev: v8.21.2
    hooks:
      - id: gitleaks
        stages: [pre-commit]

  - repo: https://github.com/pre-commit/pre-commit-hooks
    rev: v5.0.0
    hooks:
      - id: check-added-large-files
        args: ["--maxkb=1024"]
        stages: [pre-commit]
      - id: check-merge-conflict
        stages: [pre-commit]

  # --- commit-msg: conventional commits ---
  - repo: https://github.com/compilerla/conventional-pre-commit
    rev: v3.6.0
    hooks:
      - id: conventional-pre-commit
        stages: [commit-msg]
        args: [feat, fix, chore, docs, refactor, test, ci, build, perf]

  # --- pre-push: tests ---
  - repo: local
    hooks:
      - id: pytest-fast
        name: pytest (fast subset, no coverage)
        entry: uv run pytest -x -q --no-cov tests/
        language: system
        pass_filenames: false
        stages: [pre-push]
```

### G-2. `scripts/git-hooks/check-secrets-dir.sh`

```bash
#!/usr/bin/env bash
set -euo pipefail

# Reject any commit that stages files under secrets/
staged=$(git diff --cached --name-only | grep -E '^secrets/' || true)
if [ -n "$staged" ]; then
  echo "ERROR: refusing to commit files under secrets/:"
  echo "$staged" | sed 's/^/  - /'
  exit 1
fi
```

### G-3. `scripts/git-hooks/uv-sync-if-changed.sh`

```bash
#!/usr/bin/env bash
set -euo pipefail

# After merge/checkout, if pyproject.toml or uv.lock differ from previous HEAD,
# re-sync the environment to avoid silent dependency drift.
changed=$(git diff --name-only HEAD@{1} HEAD 2>/dev/null | grep -E '^(pyproject\.toml|uv\.lock)$' || true)
if [ -n "$changed" ]; then
  echo "[hook] pyproject.toml or uv.lock changed -> running 'uv sync'"
  uv sync
fi
```

### G-4. 初回フック導入

```bash
uv run pre-commit install --install-hooks
# default_install_hook_types のおかげで pre-commit / commit-msg / pre-push / post-merge / post-checkout が全て入る
```

---

## Appendix H. Skill: `x-collector:run-collection`

`.claude/skills/run-collection/SKILL.md`

```markdown
---
name: x-collector:run-collection
description: Use when the user asks to "collect", "fetch new posts", "回して", "fetch", "新規取って" — runs the full X-collection workflow (fetch → summarize → write). Do NOT load for: debugging, scraper fixes, login recovery.
---

# Skill: 定期収集ワークフロー実行

agent-spec.md §6.1 のフローを実行する。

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
   - 並列度: ≤25 件は全件並列、>25 件は 10 並列バッチ
   - 失敗 1 件は 1 回リトライ、過半数失敗で中断

4. `data/summarized.json` を Write
   - スキーマ: agent-spec.md §5.2 に厳守
   - `run_id` は pending.json と一致させる

5. `just write` を実行
   - exit 0 → STEP 6 へ
   - exit 3 → pending/summarized を残したまま停止、ユーザー報告

6. ユーザー報告（agent-spec.md §11 フォーマット）

## 不変条件チェック

- INV-1: 重複は write.py 側で seen_posts と照合済みなので追加チェック不要
- INV-3: pending.json の link_urls や article.excerpt にトークンが混入しない仕様、念のため出力前に "auth_token" "ct0" 文字列を grep して 0 件確認
- INV-7: 同一 run_id で write を二度呼ばない
```

---

## Appendix I. Skill: `x-collector:recover-login`

`.claude/skills/recover-login/SKILL.md`

```markdown
---
name: x-collector:recover-login
description: Use when fetch.py exits with code 2, or the user says "ログインが切れた" "X にログインできない" "session expired". Guides the human through manual browser re-login. Do NOT load for: other collection issues.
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
```

---

## Appendix J. Skill: `x-collector:update-scraper`

`.claude/skills/update-scraper/SKILL.md`

```markdown
---
name: x-collector:update-scraper
description: Use when fetch.py returns exit 1 with high errors[] count AND posts[] is unexpectedly empty, OR when the user says "X の DOM が変わった" "scraper が壊れた" "tweet が取れない". Guides safe scraper.py repair with fixture-based TDD. Do NOT load for: login issues, article fetch failures.
---

# Skill: scraper.py 修正（DOM 変更対応）

`scraper.py` の修正のみで完結させる（INV-8）。

## 手順

1. 現状の fixture でテストが通っているか確認:
   ```bash
   uv run pytest tests/test_scraper.py -v
   ```

2. 通っているなら DOM 変更が起きた可能性。ユーザーに以下を依頼:
   > X の対象アカウントのプロフィールページを開き、HTML ソースを保存して `tests/fixtures/profile_page_new.html` として配置してください。

3. 配置されたら新 fixture でパースを試す:
   ```bash
   uv run python -c "from x_collector.scraper import parse_tweet_html; ..."
   ```
   失敗した DOM 要素を特定。

4. `tests/test_scraper.py` に新 fixture を使うテストを追加し、**まず失敗させる**

5. `src/x_collector/scraper.py` を最小変更で修正
   - 修正対象は CSS セレクタ / locator の調整に限定
   - parse 全体のロジック書き換えは行わない

6. テストが両方の fixture（旧 + 新）で通ることを確認

7. R-3 に従い、変更前後で snapshot test 完走を確認

8. 古い fixture を `profile_page.html` で上書き（または並存）

## 不変条件
- INV-8: scraper.py 以外を修正しない
- R-3: 修正前後で必ずテスト実行
```

---

## Appendix K. Skill: `x-collector:add-account`

`.claude/skills/add-account/SKILL.md`

```markdown
---
name: x-collector:add-account
description: Use when the user asks to "add account", "監視対象を追加", "@xxx も追加", "新しいアカウント増やして". Guides the user to edit the Sheets accounts tab rather than code. Do NOT load for: removing accounts (similar flow), disabling accounts (just toggle `enabled` column).
---

# Skill: 新規アカウント追加案内

R-4 に従い、コード変更ではなく Sheets 編集で対応する。

## 手順

1. ユーザーに以下を伝える:
   > 新規アカウント追加は Sheets で行います。`accounts` タブを開いて以下の列を埋めてください:
   > - `handle`: @ を含まないハンドル（例: `elonmusk`）
   > - `display_name`: 表示名（任意）
   > - `enabled`: `TRUE`
   > - `notes`: 任意のメモ

2. 確認事項を伝える:
   > - アカウントが鍵化されていないか
   > - リポスト中心のアカウントは v1 では取得対象が少ない可能性あり

3. 編集完了後、すぐ反映確認したいなら `x-collector:run-collection` Skill を起動
   - 初回は最新 1 件だけ取得される（is_initial 判定）

## 不変条件
- R-4: コード変更で実装しない
```

---

---

## Appendix L. Claude Code Hooks 完成形

### L-1. `.claude/settings.json`

```json
{
  "hooks": {
    "PreToolUse": [
      {
        "matcher": "Read",
        "hooks": [
          {
            "type": "command",
            "command": "bash .claude/hooks/block-secrets-read.sh"
          }
        ]
      },
      {
        "matcher": "Bash",
        "hooks": [
          {
            "type": "command",
            "command": "bash .claude/hooks/block-direct-python-cli.sh"
          },
          {
            "type": "command",
            "command": "bash .claude/hooks/block-sqlite-direct.sh"
          },
          {
            "type": "command",
            "command": "bash .claude/hooks/block-no-verify.sh"
          },
          {
            "type": "command",
            "command": "bash .claude/hooks/block-output-direct-write.sh"
          }
        ]
      }
    ],
    "PostToolUse": [
      {
        "matcher": "Edit|Write",
        "hooks": [
          {
            "type": "command",
            "command": "bash .claude/hooks/remind-scraper-test.sh"
          }
        ]
      }
    ],
    "UserPromptSubmit": [
      {
        "hooks": [
          {
            "type": "command",
            "command": "bash .claude/hooks/suggest-skills.sh"
          }
        ]
      }
    ],
    "Stop": [
      {
        "hooks": [
          {
            "type": "command",
            "command": "bash .claude/hooks/check-scraper-edited.sh"
          }
        ]
      }
    ]
  }
}
```

### L-2. `.claude/hooks/block-secrets-read.sh`

```bash
#!/usr/bin/env bash
# PreToolUse (Read) - secrets/ 配下の中身参照を deny
# R-2 / INV-2 / INV-3

FILE_PATH=$(jq -r '.tool_input.file_path // empty' 2>/dev/null)
[ -z "$FILE_PATH" ] && exit 0

# secrets/ 配下のファイルか判定（絶対パス・相対パス両対応）
case "$FILE_PATH" in
  */secrets/*|secrets/*)
    jq -n \
      --arg p "$FILE_PATH" \
      '{
        hookSpecificOutput: {
          hookEventName: "PreToolUse",
          permissionDecision: "deny",
          permissionDecisionReason: ("BLOCKED: R-2 violation — refusing to read secrets/ contents (" + $p + "). Confirm existence with `ls secrets/` only.")
        }
      }'
    exit 0
    ;;
esac
exit 0
```

### L-3. `.claude/hooks/block-direct-python-cli.sh`

```bash
#!/usr/bin/env bash
# PreToolUse (Bash) - x_collector を素の python で直接呼ぶのを deny
# R-1: 操作は just <recipe> 経由のみ

COMMAND=$(jq -r '.tool_input.command // empty' 2>/dev/null)
[ -z "$COMMAND" ] && exit 0

deny() {
  jq -n --arg cmd "$1" --arg alt "$2" \
    '{
      hookSpecificOutput: {
        hookEventName: "PreToolUse",
        permissionDecision: "deny",
        permissionDecisionReason: ("BLOCKED: R-1 violation — `" + $cmd + "` should be invoked via `" + $alt + "`.")
      }
    }'
  exit 0
}

echo "$COMMAND" | grep -qE '(uv run )?python3?\s+-m\s+x_collector\.fetch'  && deny "python -m x_collector.fetch"  "just fetch"
echo "$COMMAND" | grep -qE '(uv run )?python3?\s+-m\s+x_collector\.write'  && deny "python -m x_collector.write"  "just write"

exit 0
```

### L-4. `.claude/hooks/block-sqlite-direct.sh`

```bash
#!/usr/bin/env bash
# PreToolUse (Bash) - state.db を sqlite3 CLI で直接編集するのを deny
# NG-2

COMMAND=$(jq -r '.tool_input.command // empty' 2>/dev/null)
[ -z "$COMMAND" ] && exit 0

# sqlite3 で data/state.db を書き換える操作を検知
# 読み取り専用クエリ（SELECT のみ）も含めて全面禁止にする（誤操作リスク高）
if echo "$COMMAND" | grep -qE '\bsqlite3\b.*\bdata/state\.db\b'; then
  jq -n \
    '{
      hookSpecificOutput: {
        hookEventName: "PreToolUse",
        permissionDecision: "deny",
        permissionDecisionReason: "BLOCKED: NG-2 violation — never touch data/state.db with sqlite3 CLI. Use Python module: `uv run python -c \"from x_collector.state import ...\"`."
      }
    }'
  exit 0
fi
exit 0
```

### L-5. `.claude/hooks/block-no-verify.sh`

```bash
#!/usr/bin/env bash
# PreToolUse (Bash) - git commit/push の hook 回避フラグを deny
# NG-8 / R-5

COMMAND=$(jq -r '.tool_input.command // empty' 2>/dev/null)
[ -z "$COMMAND" ] && exit 0

if echo "$COMMAND" | grep -qE '\bgit\b.*(--no-verify|--no-gpg-sign|-c\s+commit\.gpgsign=false)'; then
  jq -n \
    '{
      hookSpecificOutput: {
        hookEventName: "PreToolUse",
        permissionDecision: "deny",
        permissionDecisionReason: "BLOCKED: NG-8 violation — refusing to bypass git hooks. Fix the underlying issue (lint/test/format) instead of skipping verification."
      }
    }'
  exit 0
fi
exit 0
```

### L-6. `.claude/hooks/block-output-direct-write.sh`

```bash
#!/usr/bin/env bash
# PreToolUse (Bash) - output/ 配下を write.py 以外で書き換えるのを deny
# NG-4: output/ への書き込みは write.py 経由必須（INV-1 dedup を通すため）

COMMAND=$(jq -r '.tool_input.command // empty' 2>/dev/null)
[ -z "$COMMAND" ] && exit 0

# rm/mv/cp/sed -i 等で output/ 配下を編集しようとしているケース
# (write.py 経由は問題ないので、その内部呼び出しは検知対象外)
if echo "$COMMAND" | grep -qE '(rm|mv|cp|sed\s+-i|>|>>)\s.*\boutput/(posts|digest|runs)/' \
   && ! echo "$COMMAND" | grep -qE 'x_collector\.write|just\s+write'; then
  jq -n \
    '{
      hookSpecificOutput: {
        hookEventName: "PreToolUse",
        permissionDecision: "deny",
        permissionDecisionReason: "BLOCKED: NG-4 violation — output/ must be written only via `just write` (x_collector.write). Manual edits bypass INV-1 dedup and state.db sync."
      }
    }'
  exit 0
fi
exit 0
```

### L-7. `.claude/hooks/remind-scraper-test.sh`

```bash
#!/usr/bin/env bash
# PostToolUse (Edit|Write) - scraper.py 編集を検知してリマインド
# R-3: ブロックしない（warning のみ）

INPUT=$(cat 2>/dev/null) || INPUT=""
FILE_PATH=$(echo "$INPUT" | jq -r '.tool_input.file_path // empty' 2>/dev/null)
[ -z "$FILE_PATH" ] && exit 0

case "$FILE_PATH" in
  */src/x_collector/scraper.py|src/x_collector/scraper.py)
    # マーカーを置いて Stop hook で「テスト走らせた？」と確認できるようにする
    mkdir -p .claude/state
    touch .claude/state/scraper-edited

    # stderr に警告（PostToolUse の stderr は Agent に伝わる）
    echo "[R-3 Reminder] scraper.py was edited. Run \`just test tests/test_scraper.py\` before committing." 1>&2
    ;;
esac
exit 0
```

### L-8. `.claude/hooks/suggest-skills.sh`

```bash
#!/usr/bin/env bash
# UserPromptSubmit - ユーザー発話に応じて関連 Skill の存在を Agent に注入
# stdout がコンテキストに inject される

INPUT=$(cat 2>/dev/null) || INPUT=""
PROMPT=$(echo "$INPUT" | jq -r '.prompt // empty' 2>/dev/null)
[ -z "$PROMPT" ] && exit 0

emit() {
  jq -n --arg msg "$1" \
    '{
      hookSpecificOutput: {
        hookEventName: "UserPromptSubmit",
        additionalContext: $msg
      }
    }'
}

# 収集系
if echo "$PROMPT" | grep -qE '(収集|fetch|新規取|新着取|回して|更新して)'; then
  emit "[Hint] Skill \`x-collector:run-collection\` is available for the full fetch→summarize→write workflow. See .claude/skills/run-collection/SKILL.md"
  exit 0
fi

# ログイン系
if echo "$PROMPT" | grep -qE '(ログイン.*切れ|セッション.*切れ|再ログイン|relogin|login.*expired)'; then
  emit "[Hint] Skill \`x-collector:recover-login\` is available. See .claude/skills/recover-login/SKILL.md"
  exit 0
fi

# DOM/scraper 系
if echo "$PROMPT" | grep -qE '(DOM.*変|scraper.*壊|tweet.*取れな|スクレイプ.*失敗)'; then
  emit "[Hint] Skill \`x-collector:update-scraper\` is available for safe scraper.py repair. See .claude/skills/update-scraper/SKILL.md"
  exit 0
fi

# アカウント追加系
if echo "$PROMPT" | grep -qE '(アカウント.*追加|監視.*追加|@\w+.*追加|新しい.*アカウント)'; then
  emit "[Hint] Skill \`x-collector:add-account\` is available — note that R-4 mandates Sheets editing rather than code changes."
  exit 0
fi

exit 0
```

### L-9. `.claude/hooks/check-scraper-edited.sh`

```bash
#!/usr/bin/env bash
# Stop - セッション中に scraper.py 編集ありなら、テスト未実行を Agent に通知

MARKER=".claude/state/scraper-edited"
[ ! -f "$MARKER" ] && exit 0

# このセッションで Bash 経由で test_scraper.py を実行した形跡をチェック
# （シンプルにマーカーが残っていれば「テストの記録なし」と判断する設計）
TEST_MARKER=".claude/state/scraper-tested"

if [ ! -f "$TEST_MARKER" ] || [ "$MARKER" -nt "$TEST_MARKER" ]; then
  # Stop hook で additionalContext を返すと次ターンに継続される
  jq -n \
    '{
      hookSpecificOutput: {
        hookEventName: "Stop",
        additionalContext: "[R-3 Reminder] scraper.py was edited but tests do not appear to have been run. Please confirm `just test tests/test_scraper.py` passes before claiming completion."
      }
    }'
fi

# クリーンアップは次のターン or 手動で行う（このセッションは終わるので残しておく）
exit 0
```

> **補助**: `tests/conftest.py` などで `test_scraper.py` 実行時に `.claude/state/scraper-tested` を touch する仕掛けを入れると `check-scraper-edited.sh` が正しく機能する。実装フェーズ P2 で組み込む。

### L-10. 配置と権限

```bash
chmod +x .claude/hooks/*.sh
mkdir -p .claude/state   # マーカー用
echo '.claude/state/' >> .gitignore
```

`.claude/settings.json` は **コミットしてチーム共有可**（プロジェクト hook なので全員に効かせるべき）。
`.claude/settings.local.json` は個人用上書き、こちらは gitignore 推奨。

---

## 改訂履歴

| 日付 | 版 | 変更 |
|---|---|---|
| 2026-05-13 | v1 | 初版（design.md v3 から AI 向け部分を分離） |
| 2026-05-13 | v2 | §12 Rules / §13 Git Hooks / §14 Skills を追加。Appendix F (Rules), G (Hooks), H〜K (Skills) を新設 |
| 2026-05-13 | v3 | §15 Claude Code Hooks (project-level) を追加。Appendix L (`.claude/settings.json` + 8 つの hook script) を新設。ユーザーのグローバル hook と重複しない設計に |
