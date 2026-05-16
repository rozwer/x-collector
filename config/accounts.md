# 監視対象 X アカウント

このファイルは X 投稿収集システムの **入力** です。エディタで自由に編集してください（R-4）。
コード変更は不要、`just fetch` を次に走らせれば即反映されます。

## 列の意味
- `handle`: X のハンドル（`@` なし）
- `display_name`: 表示名（任意）
- `enabled`: `true` = 取得対象 / `false` = 一時停止
- `notes`: 任意メモ

## アカウント一覧

| handle | display_name | enabled | notes |
|---|---|---|---|
| elonmusk | Elon Musk | false | サンプル。実運用時は削除 or 有効化 |
| sama | Sam Altman | false | サンプル |

## 編集例

新規追加:
```diff
 | handle | display_name | enabled | notes |
 |---|---|---|---|
 | elonmusk | Elon Musk | false | |
+| new_user | New Account | true | 2026-05 追加 |
```

一時停止: `enabled` を `false` に変更するだけ。
削除: 行ごと消す（履歴は `output/posts/` に残るので大丈夫）。
