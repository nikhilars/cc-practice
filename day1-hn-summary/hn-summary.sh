#!/bin/bash

# Hacker News トップ10記事を取得し、Claude で Markdown サマリーを生成するスクリプト

HN_API="https://hacker-news.firebaseio.com/v0"
DATE=$(date '+%Y年%m月%d日')

# トップ10記事を JSON で取得
ids=$(curl -s "${HN_API}/topstories.json" | jq '.[0:10][]')

entries="[]"
rank=1
while IFS= read -r id; do
  item=$(curl -s "${HN_API}/item/${id}.json")
  entry=$(echo "$item" | jq \
    --argjson rank "$rank" \
    '{rank: $rank, id: .id, title: .title, url: (.url // "https://news.ycombinator.com/item?id=\(.id)")}')
  entries=$(echo "$entries" | jq --argjson e "$entry" '. += [$e]')
  rank=$((rank + 1))
done <<< "$ids"

# Claude でサマリー生成
echo "$entries" | claude -p "$(cat <<'PROMPT'
以下は Hacker News のトップ10記事リスト（JSON形式）です。
Markdown 形式で以下の構成のサマリーを作成してください。

## 構成
1. 今日のトレンド（3行で要約）
2. 各記事の1行サマリー（箇条書き、タイトルと URL を含める）

見出しに日付は不要です（呼び出し元で付与します）。
PROMPT
)" | cat <(echo "# Hacker News サマリー — ${DATE}") -
