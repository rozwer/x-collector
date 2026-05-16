# HANDOFF.md — X 投稿収集システム 引き継ぎドキュメント

- **最終更新**: 2026-05-16
- **対象読者**: このプロジェクトを次に触る AI Agent（Claude Code / Codex CLI）または人間
- **このドキュメントの目的**: 「**今どこまで進んでいて、次に何をすればいいか**」を 5 分で把握させる

---

## 0. まず読む順序（Agent 向け）

1. **このファイル** (HANDOFF.md) — 全体像と現在地（5 分）
2. **CLAUDE.md** / **AGENTS.md** — プロジェクト概要 + Rules + Skills 参照（2 分）
3. **docs/superpowers/specs/2026-05-13-x-posts-collector-agent-spec.md** — 操作仕様の詳細（20 分）
4. design.md は WHY が知りたい時のみ参照

---

## 1. 現在地スナップショット

| 領域 | 状態 |
|---|---|
| 仕様書 (design.md / agent-spec.md) | ✅ v7 完成（Sheets 撤廃済み） |
| プロジェクト構造（CLAUDE.md, .claude/, runbooks/, prompts/, config/ 等） | ✅ 実体配置済み（30 ファイル） |
| 開発ツールチェーン設定（.mise.toml, pyproject.toml, justfile, .pre-commit） | ✅ ファイル存在、未実行 |
| Python 実装 (`src/x_collector/`) | ❌ **未着手** |
| テスト (`tests/`) | ❌ 未着手 |
| 初回 `just setup` 実行 | ❌ 未実行 |
| Git リポジトリ | ✅ 本ドキュメントと同時に init |
| Remote (GitHub 等) | ⚠️ 別途設定要 |

**ステータス**: 仕様 + 構造ファイル完備、コード書き始める直前で停止中。

---

## 2. これまでの経緯（v1 → v7、超圧縮版）

| 版 | 重要な変更 | きっかけ |
|---|---|---|
| v1 | 初期設計（Codex Cloud + OpenAI API 要約） | 同僚の依頼を素直に設計 |
| v2 | **ローカル実行 + サブエージェント要約**に切替 | Cloud 不要・API キー不要にできる気付き |
| v3 | 開発ツールチェーン（mise/uv/ruff/mypy/just/pre-commit）追加 | 言語だけでなくツールも仕様化すべき |
| v4 | **人間向け / AI 向けに仕様分割** | 異なる読者向けに同一文書は不適 |
| v5 | Rules / Git Hooks / Skills（三層）追加 | Agent ガバナンス設計 |
| v6 | Claude Code Hooks（四層目）追加 | tool-call レベルの物理強制 |
| v7 | **Google Sheets 撤廃 → ローカル markdown 出力** | Sheets を介する複雑性が要件に比して過大 |

**「複雑性を呼び込む決定 → 後で気づいて削る」のサイクルが 3 回**（v2 で Cloud、v4 で混在仕様、v7 で Sheets）。次に検討する変更も同じ目で吟味すること。

---

## 3. 重要な設計決定（覚えておくべき 8 つ）

1. **Python は I/O 専任、LLM を呼ばない**（D5）。要約はサブエージェント並列ディスパッチで Agent が担当
2. **中間 JSON 2 ファイル方式**（D8）。`pending.json`（Python→Agent）⇄ `summarized.json`（Agent→Python）。再開可能性とテスト容易性が得られる
3. **X 取得は Playwright + storageState.json**（D1）。公式 API も 3rd party も使わない
4. **出力は markdown 一択**（D11a）。Obsidian frontmatter + wikilink で人と Agent 両方が読める
5. **アカウント一覧は `config/accounts.md`**（D11, R-4）。コードに埋め込まない、Sheets も使わない
6. **状態は SQLite**（D7）。`seen_post_ids` のみ。出力には使わない
7. **Agent ガバナンス四層**（D14）: Rules（誘導）+ Git Hooks（コミット時強制）+ Skills（自発起動）+ Claude Hooks（tool 物理強制）
8. **Claude Hooks はグローバル/プロジェクトで機能分担**（D15）。pip/npm 等の旧ツールブロックはグローバルに委譲、プロジェクト固有のみ追加

---

## 4. 次にやること（実装フェーズ P0〜P7）

`design.md §13` のフェーズ表に従う。合計 **3〜4 日見積**。

| Phase | 内容 | 完了条件 |
|---|---|---|
| **P0** | `just setup` を実際に走らせて環境が立ち上がることを確認 | `just --list` が動く、`uv sync` 完了、Chromium インストール完了 |
| P1 | `account_list.py`（markdown loader）+ `state.py`（SQLite）。テスト含む | `just test tests/test_account_list.py tests/test_state.py` が通る |
| P2 | `scraper.py`（Playwright）。fixture-based snapshot test 必須 | 1 アカウントの手動 E2E が通る |
| P3 | `link_resolver.py` + `article_fetcher.py` | テスト通る |
| P4 | `fetch.py` CLI。pending.json が正しく出る | `just fetch` が exit 0 |
| P5 | `write.py` CLI。markdown 出力 + state.db 更新 | `just write` で `output/posts/`, `output/digest/`, `output/runs/` に正しく書き込まれる |
| P6 | `prompts/summarize.md` を実用化、Agent 手動で run.md フロー実行 | 1 サイクル完走 |
| P7 | エラー処理強化、`output/runs/` 可視化、初回 RUNBOOK 完成 | DoD §15 を全項目クリア |

**実装開始の合図**: 次に Agent が立ち上がったら `writing-plans` スキルを起動し、P0〜P7 を更にタスク分解する。

---

## 5. 引き継ぎ時の Gotcha（よく踏むやつ）

| # | 罠 | 対策 |
|---|---|---|
| G1 | Playwright を headless で起動すると X に検知されて login wall になる | `headless="new"` + UA 偽装 or `--headed` + xvfb |
| G2 | サブエージェント並列度を 25-50 と書いてあるが現実は 10 が限界 | `≤10` でバッチ、Codex CLI 利用時は逐次 |
| G3 | ピン留め判定は `data-testid="socialContext"` の **存在**で（テキストは UI 言語依存） | 多言語対応のため `has-text` を使わない |
| G4 | scraper.py 編集後にテスト忘れがち | R-3 + PostToolUse hook + UserPromptSubmit hook で三重に思い出させる仕掛け済み |
| G5 | `secrets/storageState.json` を Read してしまう事故 | Hook で deny されるが、人間が触る時も `cat` しないこと |
| G6 | `pending.json` を要約完了前に消すと再実行不能 | INV-5 で防いでいるが、Agent 自身が忘れないように |
| G7 | `--cov-fail-under` を pyproject.toml に書くと日常 test がうるさい | v7 で `just ci` のみに移動済み |
| G8 | trafilatura 2.x はベータ。安定版 1.12 系を使うこと | `pyproject.toml` で `>=1.12,<2` 制約済み |
| G9 | Stop hook の `additionalContext` は次ターンに carry over しない | UserPromptSubmit 側で marker 検知して再注入する設計 |

---

## 6. 未解決のオープンクエスチョン

| ID | 内容 | 暫定 | 確認先 |
|---|---|---|---|
| OQ1 | Claude Code / Codex CLI どっちをメインに使うか | どちらでも動く設計だが要約並列の挙動が違う | 同僚 |
| OQ2 | cron 化のタイミング | 暫定: 手動運用 1 ヶ月後 | 同僚 |
| OQ3 | 要約スタイル（散文 vs 箇条書き、字数） | 暫定: 散文 200〜400 字 | 同僚 |
| OQ4 | リプライ・引用 RT・RT 含めるか | v1 除外、v2 検討 | 同僚 |
| OQ5 | 画像 OCR / 動画文字起こし | v1 スコープ外 | 同僚 |
| OQ6 | **監視専用 X アカウント用意** | **必須前提** | 同僚（最重要） |
| OQ8 | 「N 日 0 件」アラート閾値 | 暫定 7 日 | 同僚 |

OQ7（Sheets Service Account）は v7 で消滅。

---

## 7. 自力レビュー (2026-05-13) で残った 🟡 課題

実装着手前 or 実装中に方針確定すべき項目（仕様 v7 で対応済みのものは除く）:

- 🟡 **複数記事リンク**を持つ投稿で 2 件目以降が捨てられる。schema を `articles: []` に変更するか、v1 では先頭のみと明文化するか
- 🟡 **画像/動画のみの投稿**（テキスト空）の要約破綻。`summary_status: "text_only_unavailable"` を追加する案あり
- 🟡 **スレッド（self-reply chain）の文脈喪失**。単独投稿単位の要約と明記、`is_thread_part: bool` フィールド追加検討
- 🟡 **run_id 衝突**（秒精度、同秒内二重起動で被る）。UUID または ms+suffix に
- 🟡 **pending.json 上書きのレースコンディション**。`.lock` ファイル or `pending-{run_id}.json` 命名
- 🟡 `run_history` テーブルと `account_meta.last_error` の **無限肥大**。TTL or 文字数制限

詳細は前回セッションの自力レビュー結果を参照（あるいは agent-spec を再読して同じ目で再確認）。

---

## 8. リポジトリの歩き方（ファイルマップ）

```
.
├── HANDOFF.md                    ← イマココ
├── CLAUDE.md / AGENTS.md         ← Agent が自動読込（概要 + Rules/Skills 参照）
├── docs/superpowers/specs/
│   ├── 2026-05-13-x-posts-collector-design.md       人間向け（WHY + PLAN, v7）
│   └── 2026-05-13-x-posts-collector-agent-spec.md   AI 向け（操作仕様, v3）
├── .claude/
│   ├── settings.json              hook 設定
│   ├── rules/R-*.md (6)           常時提示ルール
│   ├── hooks/*.sh (8)             tool-call インターセプタ
│   ├── skills/*/SKILL.md (4)      自発起動 Skills
│   └── state/                     hook が使う marker（gitignore）
├── config/accounts.md             監視対象一覧（編集対象）
├── prompts/summarize.md           サブエージェント要約プロンプト
├── runbooks/                      run.md / recover-login.md / setup.md
├── scripts/git-hooks/             pre-commit 用シェル
├── .mise.toml                     ランタイム pin
├── pyproject.toml                 uv 管理の依存
├── justfile                       コマンド一覧 (`just --list`)
├── .pre-commit-config.yaml        Git hooks 定義
├── .gitignore / .env.example
├── src/x_collector/               ❌ 未作成
├── tests/                         ❌ 未作成
├── secrets/storageState.json      ❌ 未生成（`just relogin` で）
├── data/                          ❌ 実行時に作成
└── output/                        ❌ 実行時に作成
```

---

## 9. 引き継ぎを受けた Agent への最初の一手

1. このファイル全部読む
2. `ls -la` で実体ファイルが揃っていることを確認
3. `cat CLAUDE.md` → ルールを把握
4. `just --list` を試す（mise/uv が入っていれば動く、入ってなければ `runbooks/setup.md` へ）
5. ユーザーに「実装フェーズに入っていいですか？」と確認
6. 許可されたら `writing-plans` スキルで P0〜P7 を詳細タスク分解

**最初の質問でやってはいけないこと**:
- `cat secrets/*` （R-2 違反、Hook で deny される）
- `pip install ...` （ユーザーのグローバル hook で deny）
- `git commit --no-verify` （Hook で deny）

---

## 10. 連絡事項

- **次の Agent**: このプロジェクトは「同僚が依頼」「ユーザーが代理で設計」した構造。同僚に直接連絡する権限はないので、判断に迷う OQ は **ユーザーに**確認すること
- **コミット規約**: Conventional Commits（R-5）。違反は commit-msg hook でブロックされる
- **Sheets 復活の誘惑**: v7 で削ったが、同僚が「やっぱりスプレッドシートで…」と言い出した場合は **OPTIONAL な `just export-sheets` recipe を後付け**する案を出す（メインの出力は markdown のまま）

以上。引き継ぎ完了。お疲れ様、次の Agent。
