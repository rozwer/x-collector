# 定期実行手順

`docs/superpowers/specs/2026-05-13-x-posts-collector-agent-spec.md` §6.1 のフローに従う。以下は短縮版。

1. `just fetch`
   - exit 0/1: 続行
   - exit 2: `runbooks/recover-login.md` へ
   - exit 3/4: ユーザーに状況報告して停止

2. `data/pending.json` を読む
   - `posts[]` が空 → 「新規なし」と報告して終了

3. `posts[]` の件数分、サブエージェントを並列ディスパッチ
   - プロンプト: `prompts/summarize.md` を読み、`{placeholder}` を埋める
   - 並列度: ≤10 件並列、超えるならバッチ
   - Codex CLI 利用時は逐次
   - 失敗 1 件は 1 回リトライ、過半数失敗で中断

4. `data/summarized.json` を書く
   - スキーマは agent-spec.md §5.2

5. `just write`
   - exit 0: 続行
   - exit 3: ユーザー報告して停止（pending/summarized は残す）

6. agent-spec.md §11 のフォーマットでユーザーに結果報告
   - 「`output/digest/YYYY-MM-DD.md` を確認してください」と添える
