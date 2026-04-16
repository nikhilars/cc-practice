
#!/bin/bash

# Hacker News API からトップ10記事の ID・タイトル・URL を取得するスクリプト

HN_API="https://hacker-news.firebaseio.com/v0"
MAX_RETRIES=3
RETRY_DELAY=5
LIMIT=10
CATEGORIZE=false

usage() {
  cat <<EOF
Usage: $(basename "$0") [options]

Fetch top stories from Hacker News and output as JSON.

Options:
  -n <number>    Number of stories to fetch (default: 10, max: 500)
  -r <number>    Max retry attempts per request (default: 3)
  -d <seconds>   Delay between retries in seconds (default: 5)
  --categorize   Add a category field to each story (AI/ML, Security, Dev Tools, etc.)
  -h             Show this help message

Examples:
  $(basename "$0")                    Fetch top 10 stories
  $(basename "$0") -n 5               Fetch top 5 stories
  $(basename "$0") -n 20 --categorize Add category tags to each story
EOF
  exit 0
}

# Extract long options before getopts (which only handles short options)
filtered_args=()
for arg in "$@"; do
  case "$arg" in
    --help)        usage ;;
    --categorize)  CATEGORIZE=true ;;
    *)             filtered_args+=("$arg") ;;
  esac
done
set -- "${filtered_args[@]}"

# Parse short flags
while getopts "n:r:d:h" opt; do
  case $opt in
    n) LIMIT="$OPTARG" ;;
    r) MAX_RETRIES="$OPTARG" ;;
    d) RETRY_DELAY="$OPTARG" ;;
    h) usage ;;
    *) echo "[error] Unknown option. Run with -h for help." >&2; exit 1 ;;
  esac
done

# リトライ付き curl 関数
fetch_with_retry() {
  local url="$1"
  local attempt=1
  while [ $attempt -le $MAX_RETRIES ]; do
    local response
    response=$(curl -sf --max-time 10 "$url")
    if [ $? -eq 0 ] && [ -n "$response" ]; then
      echo "$response"
      return 0
    fi
    echo "[warn] attempt ${attempt}/${MAX_RETRIES} failed for: $url" >&2
    attempt=$((attempt + 1))
    [ $attempt -le $MAX_RETRIES ] && sleep $RETRY_DELAY
  done
  echo "[error] failed to fetch after ${MAX_RETRIES} attempts: $url" >&2
  return 1
}

# トップストーリー ID を取得
ids=$(fetch_with_retry "${HN_API}/topstories.json" | jq ".[0:${LIMIT}][]")
if [ $? -ne 0 ] || [ -z "$ids" ]; then
  echo "[error] could not fetch top story IDs. Aborting." >&2
  exit 1
fi

entries="[]"
rank=1
while IFS= read -r id; do
  item=$(fetch_with_retry "${HN_API}/item/${id}.json")
  if [ $? -ne 0 ]; then
    echo "[warn] skipping story ID ${id} due to fetch failure." >&2
    rank=$((rank + 1))
    continue
  fi

  if [ "$CATEGORIZE" = true ]; then
    entry=$(echo "$item" | jq \
      --argjson rank "$rank" \
      '{
        rank: $rank, id: .id, title: .title,
        url: (.url // "https://news.ycombinator.com/item?id=\(.id)"),
        category: (
          .title | ascii_downcase |
          if test("\\bai\\b|gpt|llm|claude|machine.?learning|neural|openai|anthropic|gemini") then "AI/ML"
          elif test("security|vulnerab|cve|hack|exploit|malware|breach|auth") then "Security"
          elif test("cli|terminal|pager|editor|ide|compiler|debugger|tool|plugin") then "Dev Tools"
          elif test("open.?source|github|oss|library|framework|release|\\bapi\\b") then "Open Source"
          elif test("web|\\bhttp\\b|browser|css|javascript|typescript|react|frontend|wasm") then "Web"
          elif test("chip|\\bcpu\\b|\\bgpu\\b|hardware|silicon|processor|fpga|\\barm\\b") then "Hardware"
          elif test("startup|funding|acquisition|\\bipo\\b|revenue|layoff|hiring") then "Business"
          else "Other"
          end
        )
      }')
  else
    entry=$(echo "$item" | jq \
      --argjson rank "$rank" \
      '{rank: $rank, id: .id, title: .title, url: (.url // "https://news.ycombinator.com/item?id=\(.id)")}')
  fi
  entries=$(echo "$entries" | jq --argjson e "$entry" '. += [$e]')
  rank=$((rank + 1))
  sleep 1
done <<< "$ids"

if [ "$entries" = "[]" ]; then
  echo "[error] no stories could be fetched." >&2
  exit 1
fi

echo "$entries" | jq .
