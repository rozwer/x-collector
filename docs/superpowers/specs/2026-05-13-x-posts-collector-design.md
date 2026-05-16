# X 投稿収集・要約システム 設計書

- **作成日**: 2026-05-13
- **改訂日**: 2026-05-13 (v7: Sheets を撤廃しローカル markdown 出力に変更)
- **対象読者**: 同僚（実装者・依頼者）。設計判断・代替案・リスク・スケジュールを理解するための文書
- **対の AI 仕様書**: [2026-05-13-x-posts-collector-agent-spec.md](./2026-05-13-x-posts-collector-agent-spec.md) （Agent が実行時に読む手順書・スキーマ・エラー対応表）
- **実行環境**: ローカル（macOS / Linux）+ Claude Code or Codex CLI
- **ステータス**: ドラフト v7（実装着手前）

> **このドキュメントの位置づけ**: なぜそう設計したか、どんな代替を退けたか、何がリスクか、いつまでに何ができるか — つまり **WHY と PLAN** を書く。具体的なコマンド・JSON スキーマ・エラーコード対応・サブエージェント呼び出しテンプレートは AI 仕様書に集約してある。実装時に Agent が読むのはあちら。

---

## 1. 目的とスコープ

### 1.1 目的
スプレッドシートで管理する X アカウント群について、新規投稿と紐づく外部記事を自動収集し、AI エージェント（Claude Code または Codex CLI）が日本語要約を付けてスプレッドシートに蓄積する。

### 1.2 スコープ内
- スプレッドシートからの監視対象アカウント一覧の読み込み
- Playwright によるログイン済みセッションでの X 投稿スクレイピング
- 投稿本文・投稿日時・投稿 URL・外部リンクの抽出
- t.co 短縮 URL の展開と外部記事の本文抽出
- AI エージェント（およびそのサブエージェント）による日本語要約
- 取得結果のスプレッドシート書き出し
- 重複投稿の排除（投稿 ID ベース）
- ローカル実行（手動 or cron/launchd）

### 1.3 スコープ外（v1）
- 画像・動画コンテンツの解析
- リプライ／引用 RT／RT の追跡（本人の純正投稿のみ）
- ハッシュタグ検索
- Web UI / ダッシュボード
- 多言語要約（日本語固定）
- リアルタイム通知
- クラウド実行（v2 で再検討）

---

## 2. 主要な設計判断

| # | 項目 | 決定 | 主な代替案 | 採用理由 |
|---|---|---|---|---|
| D1 | X 取得方式 | Playwright + ローカル保存の `storageState.json` | 公式 API ($200/月), 3rd party | コスト 0、件数無制限 |
| D2 | 実行環境 | **ローカル（同僚の PC）** | Codex Cloud, GitHub Actions | デバッグ容易、storageState 運用が単純、セッション永続化に悩まない |
| D3 | オーケストレータ | **Claude Code or Codex CLI** が直接手で起動 | Python の main 関数 | 「AI エージェントが管理する」要件への素直な実装 |
| D4 | 要約方式 | **サブエージェント並列ディスパッチ**（Claude Code: Task tool / Codex CLI: 同等機能） | OpenAI API (4o-mini), Claude API 直叩き | API キー・コスト・レートリミット管理が不要、プロンプト改修も容易 |
| D5 | Python 側の責務 | I/O のみ（取得・抽出・書き込み・状態管理）。**LLM 呼び出しを一切持たない** | 一枚岩 Python | Agent と Python の責務を明確分離 |
| D6 | 言語 | Python 3.12 系（mise で固定） | Node.js | スクレイピング・記事抽出のエコシステムが揃う |
| D6a | 主要ライブラリ | Playwright / trafilatura / httpx / pydantic / PyYAML | – | 後述 §3 ツールチェーンで詳細 |
| D7 | 状態保存 | SQLite ファイル `data/state.db` | Sheets を唯一の真実, JSONL | UNIQUE 制約で重複検出が速い、ローカルなので消えない |
| D8 | データ受け渡し | Python → Agent: **JSON ファイル** (`data/pending.json`)、Agent → Python: 同じく JSON (`data/summarized.json`) | stdout pipe | 中断・再開・人の確認が楽 |
| D9 | 記事抽出 | trafilatura | readability-lxml | 日本語精度高い実績 |
| D10 | t.co 展開 | httpx HEAD（リダイレクト追跡） | Playwright | 軽量、並列化可能 |
| D11 | 入力 | `config/accounts.md`（markdown table）or `config/accounts.yml`、リポジトリに git-tracked | Google Sheets, CLI args | 同僚要件「スプレッドシートで管理」の本質は "編集しやすい構造化リスト"。markdown ならエディタ・Obsidian で編集可、PR で履歴追跡、GCP セットアップ不要 |
| D11a | 出力 | **ローカル markdown ファイル**: ① 投稿ごとに `output/posts/YYYY-MM-DD/{handle}-{post_id}.md`（Obsidian frontmatter 付き） ② 日次ダイジェスト `output/digest/YYYY-MM-DD.md`（wikilink 付き） | Google Sheets, Notion, JSONL, SQLite のみ | Obsidian で閲覧、git で版管理、grep / Dataview で検索。Sheets 経由の複雑性（Service Account, API クォータ, セル上限, ネットワーク依存）を一掃 |
| D12 | 初回 vs 通常 | アカウント単位で `seen_post_ids` 空 = 1件、ある = 最大 5件 | 全アカウント一律 | 新規アカウント追加時にも正しく動く |
| D13 | スケジューリング | v1 は **手動起動**（同僚が `claude` or `codex` で）。安定後に launchd/cron 化 | 最初から cron | まずは挙動を目視確認できる方が早い |
| D14 | Agent ガバナンス | **Rules + Git Hooks + Skills + Claude Hooks の四層**で誘導・強制・呼び出し制御 | CLAUDE.md 一枚に全部書く | 役割の異なる仕組みを混ぜると保守不能。詳細は agent-spec.md §12〜15 |
| D15 | Claude hook の重複回避 | ユーザーの **グローバル hook と機能分担**（pip/npm ブロック等はグローバルに委譲、プロジェクト固有のみ追加） | プロジェクト hook で全部書く | 重複は保守負債。詳細は agent-spec.md §15.1 |

---

## 3. 開発ツールチェーン

### 3.1 ツール一覧

| レイヤ | ツール | バージョン目安 | 役割 |
|---|---|---|---|
| ランタイム版固定 | **mise** | 2025+ | Python のバージョンを `.mise.toml` で固定。同僚 PC との完全一致 |
| Python 本体 | **Python** | 3.12.x（mise 経由） | 言語処理系 |
| パッケージ管理 | **uv** | 0.5+ | 依存解決・lockfile・仮想環境・実行を 1 ツールで |
| Lint + Format | **ruff** | 0.8+ | flake8/black/isort/pyupgrade を統合 |
| 型チェック | **mypy** (strict) | 1.13+ | 型安全 |
| テスト | **pytest** + `pytest-cov` + `pytest-httpx` | 8+ / 5+ / 0.30+ | 単体・カバレッジ・HTTP モック |
| タスクランナー | **just** | 1.36+ | `just fetch` / `just test` 等 |
| Pre-commit | **pre-commit** | 4+ | コミット前に ruff/mypy/pytest 自動実行 |
| ブラウザ自動化 | **Playwright** (Python) | 1.49+ | X スクレイピング |
| Chromium バイナリ | `uv run playwright install chromium` | – | 初回セットアップで取得（~300MB） |

### 3.2 設定ファイルと初回セットアップ手順

設定ファイルの **完成版コード**（`.mise.toml`, `pyproject.toml`, `justfile`, `.pre-commit-config.yaml`）と **初回セットアップ手順 8 ステップ** は AI 仕様書側に集約してある:

- 設定ファイル中身 → [agent-spec.md §3.2 と Appendix A〜E](./2026-05-13-x-posts-collector-agent-spec.md)
- 初回セットアップ → 同 Appendix D (`runbooks/setup.md`)

ここで設定の重複を避ける理由は **drift の予防**: 同じ設定が二箇所にあると必ず片方が古くなる。AI 仕様書側を単一の正とする。

### 3.3 ツール選定の根拠

| 採用 | 不採用 | 理由 |
|---|---|---|
| mise | asdf, pyenv | mise は単一バイナリ、設定 1 ファイル、Python だけでなく uv/just 自体も管理できる |
| uv | pip, poetry, pdm, rye | Rust 実装で **10〜100 倍速い**、lockfile が標準、PEP 621 完全準拠、Astral 製で ruff と連携 |
| ruff | black + isort + flake8 + pyupgrade | 1 ツールで全部、Rust 実装で爆速、設定が pyproject.toml に集約 |
| mypy | pyright | Python 標準的、エラーメッセージが安定、`--strict` の挙動が予測可能 |
| just | make, scripts/*.sh | クロスプラットフォーム、`just --list` でタスク一覧が即見える、シェル制約なし |
| pre-commit | husky, lefthook | Python エコ標準、`.pre-commit-config.yaml` だけで完結 |

---

## 4. アーキテクチャ

### 4.1 全体像

```
┌─────────────────────────────────────────────────────────────────┐
│  同僚のローカル PC                                                │
│                                                                  │
│  ┌────────────────────────────────────────────────────────────┐ │
│  │  Agent (Claude Code or Codex CLI)                          │ │
│  │  ── orchestration / cognition layer ──                     │ │
│  │                                                             │ │
│  │  STEP 1: 取得層を起動                                       │ │
│  │    $ python -m x_collector.fetch --out data/pending.json   │ │
│  │                                                             │ │
│  │       ┌───────────────────────────────────────────────┐    │ │
│  │       │ Python I/O layer (deterministic, no LLM)      │    │ │
│  │       │                                                │    │ │
│  │       │  account_list → state → scraper (Playwright)  │    │ │
│  │       │   → link_resolver → article_fetcher           │    │ │
│  │       │   → write pending.json                        │    │ │
│  │       └───────────────────────────────────────────────┘    │ │
│  │                                                             │ │
│  │  STEP 2: pending.json を読み、件数分の Task を並列発火     │ │
│  │    Task("post_001 を要約") ─┐                              │ │
│  │    Task("post_002 を要約") ─┤  並列実行                    │ │
│  │    Task("post_003 を要約") ─┘                              │ │
│  │       ↓                                                     │ │
│  │    結果集約 → data/summarized.json                          │ │
│  │                                                             │ │
│  │  STEP 3: 書き出し & 状態更新                                │ │
│  │    $ python -m x_collector.write --in data/summarized.json │ │
│  │       ┌───────────────────────────────────────────────┐    │ │
│  │       │  sink → Google Sheets                          │    │ │
│  │       │  state.mark_seen() → state.db                  │    │ │
│  │       └───────────────────────────────────────────────┘    │ │
│  │                                                             │ │
│  │  STEP 4: 結果サマリを同僚に報告                              │ │
│  └────────────────────────────────────────────────────────────┘ │
└─────────────────────────────────────────────────────────────────┘
```

### 4.2 コンポーネント責務

**Python I/O 層**（LLM 一切呼ばない）

| モジュール | 責務 | 依存 |
|---|---|---|
| `fetch.py` (CLI) | エントリ。account_list → scraper → link_resolver → article_fetcher を順に実行し、新規投稿を `pending.json` に吐く | 下記すべて |
| `write.py` (CLI) | `summarized.json` を読んで Sheets 追記 + state 更新 | sink, state |
| `account_list.py` | Sheets 入力タブから監視対象を取得 | gspread |
| `state.py` | SQLite で `seen_post_ids`, `account_meta`, `run_history` 管理 | sqlite3 |
| `scraper.py` | Playwright で X プロフィールページをスクレイプ、新規投稿抽出 | playwright |
| `link_resolver.py` | t.co を実 URL に展開 | httpx |
| `article_fetcher.py` | 外部記事の本文・タイトル・公開日抽出 | httpx, trafilatura |
| `sink.py` | Sheets 出力タブに新規行を追記 | gspread |
| `models.py` | RawPost / Article / PendingPost / SummarizedPost のデータクラス | – |
| `config.py` | 環境変数読み込み | – |

**Agent 層**（手動実行 or `runbooks/run.md` の手順書通り）

| 責務 | 担当 |
|---|---|
| 全工程の起動・進行 | Agent 本体 |
| 各投稿の要約（並列） | サブエージェント |
| エラー発生時の判断（リトライ vs 中断 vs スキップ） | Agent 本体 |
| 同僚への結果報告 | Agent 本体 |

---

## 5. データモデル

### 5.1 SQLite スキーマ (`data/state.db`)

```sql
CREATE TABLE IF NOT EXISTS seen_posts (
  post_id      TEXT PRIMARY KEY,
  handle       TEXT NOT NULL,
  collected_at TEXT NOT NULL,
  posted_at    TEXT
);
CREATE INDEX IF NOT EXISTS idx_seen_handle ON seen_posts(handle);

CREATE TABLE IF NOT EXISTS account_meta (
  handle             TEXT PRIMARY KEY,
  first_seen_at      TEXT NOT NULL,
  last_collected_at  TEXT,
  last_error         TEXT
);

CREATE TABLE IF NOT EXISTS run_history (
  run_id            TEXT PRIMARY KEY,
  started_at        TEXT NOT NULL,
  finished_at       TEXT,
  status            TEXT NOT NULL,   -- 'ok' | 'partial' | 'failed' | 'login_expired'
  accounts_checked  INTEGER,
  posts_collected   INTEGER,
  error_summary     TEXT
);
```

### 5.2 中間 JSON フォーマット（概念）

Python 層と Agent 層の境界に 2 つのファイルを置く:

- `data/pending.json`: fetch.py が出力、Agent が読む。**まだ要約されていない投稿の集合 + 取得時エラー一覧**
- `data/summarized.json`: Agent が書く、write.py が読む。**post_id ごとの日本語要約 + status**

**設計上の効用**:
- Python 側を単独で smoke test できる（要約結果を手書きの JSON で代用可能）
- 要約が失敗しても fetch をやり直さなくて済む（pending.json が残ってる）
- 再現可能なバグ報告が出しやすい（pending.json を添付すれば再現）

**厳密なスキーマ**（型・必須性・バリデーションルール）→ [agent-spec.md §5](./2026-05-13-x-posts-collector-agent-spec.md)

### 5.3 入出力 markdown スキーマ

**入力 `config/accounts.md`**（markdown table 形式、git tracked）

| 列 | 型 | 必須 | 説明 |
|---|---|---|---|
| `handle` | string | ✓ | `@` 抜き |
| `display_name` | string | – | ラベル |
| `enabled` | bool | ✓ | true のみ収集 |
| `notes` | string | – | メモ |

YAML 派の場合は `config/accounts.yml` も許容（loader が両対応）。

**出力 1: 投稿ごとの markdown** `output/posts/YYYY-MM-DD/{handle}-{post_id}.md`

```markdown
---
post_id: "1791234567890123456"
handle: "elonmusk"
posted_at: "2026-05-13T14:05:00+09:00"
post_url: "https://x.com/elonmusk/status/..."
article_url: "https://arxiv.org/abs/2501.12345"
article_title: "Foo Bar: A New Approach"
article_published_at: "2026-05-12"
collected_at: "2026-05-13T15:31:02+09:00"
status: "ok"   # ok / no_article / article_fetch_failed / summary_failed / text_only_unavailable
tags: ["x-post", "@elonmusk"]
---

# @elonmusk · 2026-05-13 14:05

## 投稿本文
...

## 外部リンク
- [Foo Bar: A New Approach](https://arxiv.org/abs/2501.12345)

## 要約
（日本語 4〜6 文）

## 元データ
- [元 Post](https://x.com/elonmusk/status/...)
```

**出力 2: 日次ダイジェスト** `output/digest/YYYY-MM-DD.md`

```markdown
# X 投稿ダイジェスト · 2026-05-13

## 新着 12 件

- @elonmusk: 新論文公開 → [[posts/2026-05-13/elonmusk-179...]]
...
```

**出力 3: 実行履歴** `output/runs/YYYY-MM.md`（月次に追記）

| run_id | started_at | accounts | new_posts | errors |
|---|---|---|---|---|

**Obsidian 親和性**: frontmatter で型付き属性、`[[wikilink]]` でクロスリンク、`tags` で絞り込み可能。

---

## 6. 主要フロー

### 6.1 投稿取得（`scraper.py`）

**設計上の要点**:

- **ログイン壁検知が最優先**。プロフィール遷移直後に `input[name="text"]` または URL に `/login` が含まれていたら即 `LoginExpiredError`
- **アカウント存在チェック**: 空状態 DOM を見て `AccountNotFoundError`
- **ピン留め・リプライ・RT は v1 では除外**（投稿時刻が新→旧の単調減少を仮定できないため）
- **打ち切り条件は二重**: `seen_ids` ヒット OR `max_posts` 到達。`max_posts` は初回 1 / 通常 5
- パース実装の詳細は agent-spec.md ではなく **`scraper.py` のテストで担保**する（INV-8）

### 6.2 リンク展開と記事取得

- t.co の展開は `httpx.head(url, follow_redirects=True)` で最終 URL を取得
- `x.com` / `twitter.com` ドメインは除外（自己引用 RT の混入防止）
- 記事抽出は trafilatura、失敗時は `None` → `pending.json` の `article` フィールドを省略
- PDF / 動画は MIME タイプで判定してスキップ

### 6.3 要約フロー（Agent 層）

Python 側は要約に関与しない。Agent が `pending.json` を読み、件数分のサブエージェントを並列ディスパッチして要約を生成し、`summarized.json` に書く。

**並列度の指針**: 25 件以下なら全件並列、それ以上は 10 並列バッチ。

**プロンプトテンプレート** → [agent-spec.md Appendix E](./2026-05-13-x-posts-collector-agent-spec.md) （`prompts/summarize.md` の完成形）

### 6.4 全体オーケストレーション

Agent が `runbooks/run.md` を読みながら進める 6 ステップ。詳細手順とエラー分岐 → [agent-spec.md §6.1](./2026-05-13-x-posts-collector-agent-spec.md)

---

## 7. 認証情報・シークレット

| 名前 | 場所 | 用途 |
|---|---|---|
| `storageState.json` | `secrets/storageState.json`（gitignore） | Playwright ログイン状態 |

**v7 で Sheets を撤廃したため、必要なシークレットは `storageState.json` のみ**。Google Service Account, SPREADSHEET_ID は不要。

セッション再生成:
```bash
just relogin
# → ブラウザが開く → X にログイン → 「保存」→ secrets/storageState.json 更新
```

---

## 8. エラーハンドリングの方針

7 種類の障害を **「停止すべき」「スキップして続行」「リトライしてから判断」** の 3 戦略に分類:

| 戦略 | 該当障害 |
|---|---|
| **即停止 + ユーザー通知** | ログイン期限切れ、出力ディレクトリ書込失敗、Playwright 起動失敗 |
| **スキップして続行** | アカウント削除/凍結/鍵化、記事サイト取得失敗 |
| **リトライ → ダメなら部分失敗** | サブエージェント要約失敗、Playwright 一時クラッシュ |

**最も重要なのは「沈黙故障の根絶」**: ログイン期限切れと DOM 変更は、検知が遅れると数日間 0 件取得が続く。両方とも即座に Agent がユーザーに報告するゲートを置く。

具体的な **exit code → Agent の取るべき行動** の対応表は [agent-spec.md §7](./2026-05-13-x-posts-collector-agent-spec.md) を参照。

---

## 9. 実行と運用

### 9.1 ローカル実行（v1: 手動）

```bash
# 同僚の PC で
cd ~/projects/x-collector
claude  # or: codex
```

Agent に「**収集を回して**」と一言指示。Agent は `runbooks/run.md` に従って全工程を進め、結果を報告。

### 9.2 半自動化（安定後）

`launchd`（macOS）または `cron`（Linux）で:

```bash
# 30 分ごとに Python 単独実行（要約・書き込みは別途 Agent 起動時に）
*/30 * * * * cd ~/projects/x-collector && python -m x_collector.fetch --out data/pending.json
```

→ ユーザーが朝開いたとき、Agent に「**溜まってる pending を処理して**」と指示すれば要約 + markdown 書き込みが進む。

### 9.3 ディレクトリ構成

```
/
├── README.md
├── RUNBOOK.md                    # 障害対応・セッション再生成・初期セットアップ
├── pyproject.toml
├── Makefile
├── .env.example
├── .gitignore                    # secrets/, data/, .env を含む
├── docs/superpowers/specs/2026-05-13-x-posts-collector-design.md
├── prompts/
│   └── summarize.md              # サブエージェント要約プロンプト
├── runbooks/
│   ├── run.md                    # 定期実行手順
│   └── recover-login.md          # セッション期限切れ復旧
├── src/x_collector/
│   ├── __init__.py
│   ├── fetch.py                  # CLI: 取得 → pending.json
│   ├── write.py                  # CLI: summarized.json → Sheets
│   ├── account_list.py
│   ├── state.py
│   ├── scraper.py
│   ├── link_resolver.py
│   ├── article_fetcher.py
│   ├── sink.py
│   ├── models.py
│   └── config.py
├── tests/
│   ├── test_account_list.py
│   ├── test_state.py
│   ├── test_scraper.py
│   ├── test_link_resolver.py
│   ├── test_article_fetcher.py
│   ├── test_fetch_cli.py
│   ├── test_write_cli.py
│   └── fixtures/
│       ├── profile_page.html
│       ├── sample_article.html
│       └── sample_pending.json
├── scripts/
│   ├── generate_storage_state.py
│   └── seed_state_db.py
├── config/
│   └── accounts.md               # 監視対象一覧（git tracked）
├── output/                       # git tracked (or gitignore w/ git push 別運用)
│   ├── posts/YYYY-MM-DD/*.md
│   ├── digest/YYYY-MM-DD.md
│   └── runs/YYYY-MM.md
├── secrets/                      # gitignore
│   └── storageState.json
└── data/                         # gitignore
    ├── state.db
    ├── pending.json
    └── summarized.json
```

---

## 10. テスト戦略

| レイヤ | 方針 |
|---|---|
| パース（scraper） | 保存した X HTML を fixture に snapshot test |
| 状態管理（state） | 一時 SQLite で CRUD・冪等性 |
| リンク展開 | `pytest-httpx` でリダイレクトチェーンを検証 |
| 記事抽出 | 既知記事 HTML を fixture 化 |
| fetch.py CLI | account_list / scraper をモックして pending.json 生成を検証 |
| write.py CLI | markdown 出力先を tmpdir に向けて summarized.json → 期待ファイル群を検証 |
| 要約プロンプト | 人手で 5〜10 件サンプル評価。自動テストは入れない（LLM 出力の非決定性） |
| E2E | 月次でローカル 1 アカウント手動 smoke test |

カバレッジ目標: Python コア 80%+。

---

## 11. 監視

- v1 はターミナル出力で目視
- `run_history` テーブルを月次で `output/runs/YYYY-MM.md` に書き出して可視化
- アカウントごとの「最終取得日時」が一定期間（例: 7日）停滞したら、Agent が次回起動時に警告

---

## 12. リスクと残課題

| # | リスク | 影響 | 緩和策 |
|---|---|---|---|
| R1 | X の ToS 違反による BAN | アカウント停止 = システム停止 | 監視専用アカウント、低頻度実行 |
| R2 | X DOM 変更 | 取得不能 | パース異常検知 + テスト ID 中心、修正は scraper.py のみで完結する設計 |
| R3 | セッション失効の沈黙故障 | 数日気付かない | 期限切れ即時検知 → Agent がユーザーに警告 |
| R4 | 記事サイトの robots.txt 違反 | 法務・倫理 | v1 では尊重しないが、要件次第で `robotexclusionrulesparser` 追加 |
| R5 | 要約の事実誤認 | 信頼性低下 | プロンプトで「推測禁止」明記、原文 URL を markdown に必ず併載 |
| R6 | （旧 Sheets セル上限）→ markdown 化で消滅 | – | – |
| R7 | 同僚 PC が落ちている時間は取得されない | 取得抜け | v2 で cron/launchd 化検討 |
| R8 | 監視アカウントの鍵化・削除 | 静かに 0 件 | 「N日 0 件アラート」を Agent 側で実装 |

（旧 R7「Cloud ワークスペース消失」は v2 で消滅）

---

## 13. 実装フェーズ

| Phase | 内容 | 目安 |
|---|---|---|
| P0 | ツールチェーン整備: `.mise.toml`, `pyproject.toml`, `justfile`, `.pre-commit-config.yaml`, `.gitignore`, `RUNBOOK.md` ドラフト。`just setup` が通る状態 | 0.5 日 |
| P1 | `account_list`（markdown loader）+ `state`（SQLite）。`just test` で疎通テスト通る | 0.5 日 |
| P2 | `scraper.py` 実装、フィクスチャでテスト、1 アカウント手動 E2E | 1.5 日 |
| P3 | `link_resolver` + `article_fetcher` | 0.5 日 |
| P4 | `fetch.py` CLI 完成、pending.json まで出る | 0.5 日 |
| P5 | `write.py` CLI、summarized.json → output/posts/*.md + digest + runs。state 更新 | 0.5 日 |
| P6 | `prompts/summarize.md` 作成、Agent 手動で `runbooks/run.md` 実行確認 | 0.5 日 |
| P7 | エラー処理強化、`runs` 可視化、`RUNBOOK.md` 完成 | 0.5 日 |

合計目安: **4〜5 日**（Cloud 版より 1 日短縮）。

---

## 14. オープンクエスチョン

| Q | 内容 | 暫定 |
|---|---|---|
| OQ1 | 同僚は Claude Code / Codex CLI どちらをメインに使うか？ | どちらでも動くが、サブエージェント並列の挙動が違うので最終的に確認したい |
| OQ2 | 実行頻度（手動 → cron 化）の希望時期 | 暫定: 1 ヶ月運用してから cron 化判断 |
| OQ3 | 要約スタイル（散文 vs 箇条書き、文字数） | 暫定: 散文 4〜6 文、200〜400 字 |
| OQ4 | リプライ・引用 RT・RT を将来含めるか？ | v1 除外。v2 検討 |
| OQ5 | 画像 OCR / 動画文字起こしの将来需要 | v1 スコープ外 |
| OQ6 | 監視専用 X アカウントの用意 | **必須前提**として確認 |
| OQ7 | （旧 Sheets Service Account）→ markdown 化で消滅 | – |
| OQ8 | 「N 日 0 件アラート」の閾値（3日? 7日?） | 暫定: 7 日 |

---

## 15. 完了の定義 (DoD)

- [ ] 監視対象 5 アカウント以上で 7 日間、Agent 主導で実行が安定
- [ ] 重複投稿が Sheets に書き出されていない
- [ ] ログイン期限切れ時、Agent が `runbooks/recover-login.md` を案内できる
- [ ] X DOM 変更を模擬したフィクスチャでテストが正しく失敗する
- [ ] `RUNBOOK.md` に従って別の開発者がセットアップを完遂できる
- [ ] サブエージェント要約のサンプル 20 件を同僚が目視確認し品質 OK と判断
- [ ] Python コアのテストカバレッジ 80% 以上

---

## 改訂履歴

### v1 → v2
- 実行環境: Codex Cloud → ローカル
- 要約: OpenAI gpt-4o-mini → Agent のサブエージェント並列
- データ受け渡し: プロセス内 → `pending.json` ⇄ `summarized.json` 中間ファイル
- 必要 API キー: OpenAI/Google SA/Slack → Google SA のみ
- 想定コスト: $200/月〜 + Cloud 利用料 → **ほぼ 0**
- リスク R7（ワークスペース消失）消滅
- 実装日数: 5〜6 日 → 4〜5 日

### v2 → v3
- §3「開発ツールチェーン」を新設
- 採用ツール明示: `mise` / `uv` / `ruff` / `mypy` / `pytest` / `just` / `pre-commit`
- 設定ファイル雛形を仕様書に同梱（`.mise.toml`, `pyproject.toml`, `justfile`, `.pre-commit-config.yaml`）
- 初回セットアップ手順を §3.3 に追加
- ツール選定の根拠を §3.4 に追加
- P0 フェーズの内容を「ツールチェーン整備が `just setup` で通ること」に明確化
- 採用判断 D6 を「言語」と「ライブラリ」に分割し D6/D6a に再整理

### v3 → v4
- **人間向けと AI 向けに仕様書を分割**
  - 人間向け（このファイル）: WHY と PLAN（設計判断・代替案・リスク・スケジュール）
  - AI 向け（[agent-spec.md](./2026-05-13-x-posts-collector-agent-spec.md)）: 不変条件・厳密スキーマ・エラーコード対応表・サブエージェント呼び出しテンプレート・`CLAUDE.md`/`AGENTS.md`/runbooks/prompts の完成形を Appendix で同梱
- design.md からの削除（agent-spec.md に移動）:
  - §3.2/3.3 の設定ファイル中身と初回セットアップ手順
  - §5.2 中間 JSON の厳密スキーマ
  - §6 各フローの疑似コード・正規表現・プロンプトテンプレート
  - §8 エラーハンドリングの exit code 一覧
- design.md に残したもの: 設計判断 (§2, §3.3)、概念図 (§4)、フロー概念 (§6)、エラー戦略の分類 (§8)、リスク (§12)、フェーズ (§13)、OQ (§14)、DoD (§15)
- 各削除箇所には agent-spec.md の該当節へのリンクを残置

### v4 → v5
- 設計判断 **D14「Agent ガバナンスの三層構造」** を追加
- agent-spec.md に以下を追加（design.md は概観のみ言及）:
  - §12 プロジェクトルール（R-1〜R-6）
  - §13 Git Hooks（pre-commit/commit-msg/pre-push/post-merge/post-checkout）
  - §14 プロジェクト固有 Skills（run-collection / recover-login / update-scraper / add-account）
  - Appendix F: ルールファイル群（`.claude/rules/R-*.md`）
  - Appendix G: Hook 完成形（`.pre-commit-config.yaml` + `scripts/git-hooks/*.sh`）
  - Appendix H〜K: 各 Skill の `SKILL.md`
- ファイル配置ツリー (§3) に `.claude/rules/`, `.claude/skills/`, `scripts/git-hooks/` を追加

### v5 → v6
- D14 を「**四層構造**」（Rules + Git Hooks + Skills + Claude Hooks）に拡張
- 設計判断 **D15「Claude hook のグローバル/プロジェクト分担」** を追加
- agent-spec.md §15「Claude Code Hooks（プロジェクト固有）」を新設
  - ユーザー既存のグローバル hook（`enforce-toolchain.sh` 等）と機能を分担
  - PreToolUse / PostToolUse / UserPromptSubmit / Stop の 4 stage に 8 つの hook
- Appendix L: `.claude/settings.json` + 8 つの hook script の完成形を同梱
- ファイル配置ツリーに `.claude/settings.json`, `.claude/hooks/`, `.claude/state/` を追加

### v6 → v7（**Sheets 撤廃**）
- **D11 を分割**: D11 入力 = `config/accounts.md`、D11a 出力 = ローカル markdown ファイル群
- 削除した依存・複雑性:
  - 依存: `gspread`, `google-auth`
  - シークレット: `secrets/google_sa.json`, `SPREADSHEET_ID`
  - Python モジュール: `sink.py`（→ `markdown_sink.py` に置換）
  - 規則: R-4「Sheets 編集」→ `config/accounts.md` 編集に簡略化、NG-4 削除
  - Claude Hook: Appendix L-6 `block-direct-gspread.sh` 削除
  - Skill: `add-account` を簡略化（Sheets 編集 → markdown 編集）
  - エラーコード: E3 を「出力ディレクトリ書込失敗」に再定義
  - リスク: R6（Sheets セル上限）消滅
  - OQ: OQ7（Service Account 権限）削除
- 新しい出力構造: `output/posts/YYYY-MM-DD/{handle}-{post_id}.md`（Obsidian frontmatter）+ `output/digest/YYYY-MM-DD.md`（wikilink）+ `output/runs/YYYY-MM.md`（実行履歴）
- セキュリティ簡素化: 必要シークレットが `storageState.json` 1 つだけに
- v7 で実装日数: 4〜5 日 → **3〜4 日**（gspread 周りが消えた分）

### v7 で得たもの
- Service Account / Sheets API / クォータ管理が**完全に不要**
- Obsidian で閲覧、grep で検索、git で差分追跡
- レビュー指摘の 🟡「セル上限 / API 失敗 retry」が両方消える
- 同僚への共有が必要になったら、後付けで `just export-sheets` を OPTIONAL recipe として足せる（v2 候補）
