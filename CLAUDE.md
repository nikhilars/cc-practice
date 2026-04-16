# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Overview

This project contains Bash scripts that fetch Hacker News top stories via the [HN Firebase API](https://hacker-news.firebaseio.com/v0) and generate Japanese summaries using `claude -p`.

## Dependencies

- `curl` — HTTP requests to HN API
- `jq` — JSON parsing and construction
- `claude` CLI — summarization via `claude -p`

## Scripts

**`hn-top10.sh`** — Fetches top 10 HN stories and outputs a JSON array:
```bash
./hn-top10.sh
```
Each element: `{ rank, id, title, url }`. If a story has no URL, falls back to `https://news.ycombinator.com/item?id=<id>`.

**`hn-summary.sh`** — Fetches top 10 stories and pipes them to Claude to produce a Japanese Markdown summary with a date header:
```bash
./hn-summary.sh
./hn-summary.sh > summary.md
```

## Key Design Notes

- `hn-top10.sh` builds the JSON array incrementally with `jq --argjson` inside a loop (one API call per story).
- `hn-summary.sh` passes the full JSON to `claude -p` via stdin, then prepends the date header using `cat <(echo "...") -`. Do not pipe `hn-top10.sh` directly into `claude -p` — the 10-second fetch time exceeds claude CLI's stdin wait. Always buffer first (temp file or process substitution).
- The Claude prompt is embedded as a heredoc inside `$()` to keep everything in one script.

## セッション振り返り（2026-04-15）

### うまくいった指示のパターン

- **出力形式を明示する** — 「JSON 形式で」「Markdown で」と指定すると、後続処理にそのまま使える出力になった
- **構成を数字で指定する** — 「3行で要約 + 各記事を1行で」のように構造を示すと再現性が上がった
- **ペルソナを指定する** — 「CTOとして経営層向けに」で、同じデータから視点と粒度が変わった
- **要件を箇条書きで並べる** — 「1スクリプトにまとめて。Markdown 出力。日付をヘッダーに。」のように複数条件を並列で渡すと一発で意図通りになった
- **「覚えておいて」で明示的に記憶させる** — 暗黙の了解にせず口頭で宣言すると、次セッションに持ち越せた

### 手戻りが発生した場面と原因

- **`[選んだ番号]` プレースホルダーが残ったまま送信（2回）** — メッセージが未完成のまま送られ、意図確認が必要になった。送信前に文面を確認する習慣が必要
- **`./hn-top10.sh | claude -p "..."` がタイムアウト** — API を10回叩くため stdin 待機時間（約3秒）を超えた。一時ファイルか `< <()` 経由に変更して解決
- **CLAUDE.md が意図と異なるディレクトリに作成された** — `day1-hn-summary/` に置くつもりが親ディレクトリ `CC-pratice/` に作成された。ファイル作成時はパスを明示的に指定する

### 次回のセッションで気をつけること

- HN API ループに `sleep 1` を追加する（未対応のまま持ち越し）
- `claude -p` へのパイプは必ずバッファ経由（`> /tmp/file && claude -p ... < /tmp/file` または `< <(...)`）
- CLAUDE.md の配置は `day1-hn-summary/` 直下に移動するか確認する
