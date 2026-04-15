#!/bin/bash

# Hacker News API からトップ10記事の ID・タイトル・URL を取得するスクリプト

HN_API="https://hacker-news.firebaseio.com/v0"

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

echo "$entries" | jq .
