#!/bin/bash

# Hacker News トップ記事を取得し、Claude でサマリーを生成するスクリプト

HN_API="https://hacker-news.firebaseio.com/v0"
DATE=$(date '+%Y年%m月%d日')
COUNT=10
FORMAT="md"
CATEGORIZE=false

usage() {
  cat <<EOF
Usage: $(basename "$0") [OPTIONS]

Fetch top Hacker News stories and generate a summary using Claude.

Options:
  --help            Show this help message
  --count N         Number of stories to fetch (default: 10)
  --format FORMAT   Output format: md | html | json (default: md)
  --categorize      Group articles by tech category in the output

Examples:
  $(basename "$0")
  $(basename "$0") --count 5
  $(basename "$0") --count 20 --format html
  $(basename "$0") --categorize
  $(basename "$0") --format json --categorize > summary.json
EOF
  exit 0
}

# Parse long flags
while [[ $# -gt 0 ]]; do
  case "$1" in
    --help)        usage ;;
    --count)       COUNT="$2"; shift 2 ;;
    --format)      FORMAT="$2"; shift 2 ;;
    --categorize)  CATEGORIZE=true; shift ;;
    *) echo "[error] Unknown option: $1. Run with --help for usage." >&2; exit 1 ;;
  esac
done

# Validate format
case "$FORMAT" in
  md|html|json) ;;
  *) echo "[error] Invalid format '${FORMAT}'. Choose from: md, html, json." >&2; exit 1 ;;
esac

# Fetch top stories via hn-top10.sh (reuse retry logic)
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
hn_flags=(-n "$COUNT")
[ "$CATEGORIZE" = true ] && hn_flags+=(--categorize)
entries=$("${SCRIPT_DIR}/hn-top10.sh" "${hn_flags[@]}")
if [ $? -ne 0 ] || [ -z "$entries" ]; then
  echo "[error] Failed to fetch stories." >&2
  exit 1
fi

# Build format-specific prompt
if [ "$CATEGORIZE" = true ]; then
  case "$FORMAT" in
    md)
      PROMPT="The following is a list of Hacker News top stories in JSON format. Each story has a category field.
Create a Markdown summary with:
1. Today's tech trends (3 lines)
2. Articles grouped under ## Category headers, each as a bullet with title, URL, and one-line description
Do not include a date heading."
      ;;
    html)
      PROMPT="The following is a list of Hacker News top stories in JSON format. Each story has a category field.
Create an HTML summary (no <html>/<body> wrapper) with:
1. An <h2> for today's tech trends with a <p> of 3 sentences
2. Articles grouped under <h3> category headers, each as a <ul> with hyperlinked titles and one-line descriptions
Do not include a date heading."
      ;;
    json)
      PROMPT="The following is a list of Hacker News top stories in JSON format. Each story has a category field.
Return a JSON object with:
- \"trends\": array of 3 strings summarizing today's tech trends
- \"categories\": object where each key is a category name and the value is an array of objects with fields: rank, title, url, summary (one sentence)
Output raw JSON only, no markdown fences."
      ;;
  esac
else
  case "$FORMAT" in
    md)
      PROMPT="The following is a list of Hacker News top stories in JSON format.
Create a summary in Markdown with:
1. Today's tech trends (3 lines)
2. One-line summary per article as a bullet list including title and URL
Do not include a date heading."
      ;;
    html)
      PROMPT="The following is a list of Hacker News top stories in JSON format.
Create a summary in HTML (no <html>/<body> wrapper) with:
1. An <h2> section for today's tech trends (3 sentences in a <p>)
2. A <ul> list with one <li> per article including a hyperlinked title and one-line description
Do not include a date heading."
      ;;
    json)
      PROMPT="The following is a list of Hacker News top stories in JSON format.
Return a JSON object with:
- \"trends\": array of 3 strings summarizing today's tech trends
- \"articles\": array of objects with fields: rank, title, url, summary (one sentence)
Output raw JSON only, no markdown fences."
      ;;
  esac
fi

# Generate summary with Claude
summary=$(echo "$entries" | claude -p "$PROMPT")
if [ $? -ne 0 ]; then
  echo "[error] Claude failed to generate summary." >&2
  exit 1
fi

# Output with header (skip header for json/html)
case "$FORMAT" in
  md)   { echo "# Hacker News Summary — ${DATE}"; echo; echo "$summary"; } ;;
  html) { echo "<h1>Hacker News Summary — ${DATE}</h1>"; echo "$summary"; } ;;
  json) echo "$summary" ;;
esac
