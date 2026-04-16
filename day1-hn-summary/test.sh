#!/bin/bash

# test.sh — Test suite for hn-top10.sh and hn-summary.sh

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
HN_TOP10="${SCRIPT_DIR}/hn-top10.sh"
HN_SUMMARY="${SCRIPT_DIR}/hn-summary.sh"
MOCK_DIR=$(mktemp -d)
PASS=0; FAIL=0

trap 'rm -rf "$MOCK_DIR"' EXIT

# ── Colors ────────────────────────────────────────────────────────────────────
GREEN='\033[0;32m'; RED='\033[0;31m'; YELLOW='\033[1;33m'; NC='\033[0m'

section() { printf "\n${YELLOW}=== %s ===${NC}\n" "$1"; }
pass()    { printf "${GREEN}[PASS]${NC} %s\n" "$1"; PASS=$((PASS+1)); }
fail()    { printf "${RED}[FAIL]${NC} %s — %s\n" "$1" "${2:-}"; FAIL=$((FAIL+1)); }

# ── Assertions ────────────────────────────────────────────────────────────────
assert_exit() {
  [ "$2" = "$3" ] && pass "$1" || fail "$1" "expected exit $2, got $3"
}
assert_contains() {
  echo "$3" | grep -qF -- "$2" && pass "$1" || fail "$1" "expected to contain: '$2'"
}
assert_not_contains() {
  if echo "$3" | grep -qF -- "$2"; then fail "$1" "should NOT contain: '$2'"; else pass "$1"; fi
}
assert_empty() {
  [ -z "$2" ] && pass "$1" || fail "$1" "expected empty, got: '$2'"
}
assert_json_valid() {
  echo "$2" | jq . >/dev/null 2>&1 && pass "$1" || fail "$1" "invalid JSON"
}
assert_json_length() {
  local actual; actual=$(echo "$3" | jq 'length' 2>/dev/null)
  [ "$2" = "$actual" ] && pass "$1" || fail "$1" "expected length $2, got $actual"
}
assert_json_field() {
  local val; val=$(echo "$3" | jq -r "$2" 2>/dev/null)
  [ "$val" != "null" ] && [ -n "$val" ] && pass "$1" || fail "$1" "field '$2' is null or missing"
}

# ── capture: run a command, set OUT / ERR / CODE ──────────────────────────────
capture() {
  local tmpout tmperr
  tmpout=$(mktemp); tmperr=$(mktemp)
  PATH="${MOCK_DIR}:$PATH" "$@" >"$tmpout" 2>"$tmperr"
  CODE=$?
  OUT=$(cat "$tmpout"); ERR=$(cat "$tmperr")
  rm -f "$tmpout" "$tmperr"
}

# ── Mock builders ─────────────────────────────────────────────────────────────
mock_sleep() {
  printf '#!/bin/bash\nexit 0\n' > "${MOCK_DIR}/sleep"
  chmod +x "${MOCK_DIR}/sleep"
}

# Normal success: topstories returns 12 IDs, items return valid JSON
mock_curl_success() {
  cat > "${MOCK_DIR}/curl" <<'EOF'
#!/bin/bash
for arg in "$@"; do [[ "$arg" == https* ]] && URL="$arg"; done
if [[ "$URL" == *"topstories"* ]]; then
  echo '[1001,1002,1003,1004,1005,1006,1007,1008,1009,1010,1011,1012]'
elif [[ "$URL" == *"/item/"* ]]; then
  ID=$(basename "$URL" .json)
  printf '{"id":%s,"title":"Test Story %s","url":"https://example.com/%s"}\n' "$ID" "$ID" "$ID"
fi
EOF
  chmod +x "${MOCK_DIR}/curl"
}

# Items have no URL field — should trigger fallback to HN item URL
mock_curl_no_url() {
  cat > "${MOCK_DIR}/curl" <<'EOF'
#!/bin/bash
for arg in "$@"; do [[ "$arg" == https* ]] && URL="$arg"; done
if [[ "$URL" == *"topstories"* ]]; then
  echo '[1001,1002,1003]'
elif [[ "$URL" == *"/item/"* ]]; then
  ID=$(basename "$URL" .json)
  printf '{"id":%s,"title":"Test Story %s"}\n' "$ID" "$ID"
fi
EOF
  chmod +x "${MOCK_DIR}/curl"
}

# All requests fail immediately
mock_curl_fail() {
  printf '#!/bin/bash\nexit 1\n' > "${MOCK_DIR}/curl"
  chmod +x "${MOCK_DIR}/curl"
}

# topstories fails N times then succeeds (item calls always succeed)
mock_curl_retry_succeed() {
  local fails="$1"
  local count_file="${MOCK_DIR}/ts_count"
  echo 0 > "$count_file"
  cat > "${MOCK_DIR}/curl" <<EOF
#!/bin/bash
for arg in "\$@"; do [[ "\$arg" == https* ]] && URL="\$arg"; done
if [[ "\$URL" == *"topstories"* ]]; then
  N=\$(cat "${count_file}"); N=\$((N+1)); echo "\$N" > "${count_file}"
  [ "\$N" -le "${fails}" ] && exit 1
  echo '[1001,1002,1003]'
elif [[ "\$URL" == *"/item/"* ]]; then
  ID=\$(basename "\$URL" .json)
  printf '{"id":%s,"title":"Test Story %s","url":"https://example.com/%s"}\n' "\$ID" "\$ID" "\$ID"
fi
EOF
  chmod +x "${MOCK_DIR}/curl"
}

# Item 1002 always fails; others succeed
mock_curl_partial_fail() {
  cat > "${MOCK_DIR}/curl" <<'EOF'
#!/bin/bash
for arg in "$@"; do [[ "$arg" == https* ]] && URL="$arg"; done
if [[ "$URL" == *"topstories"* ]]; then
  echo '[1001,1002,1003]'
elif [[ "$URL" == *"/item/1002"* ]]; then
  exit 1
elif [[ "$URL" == *"/item/"* ]]; then
  ID=$(basename "$URL" .json)
  printf '{"id":%s,"title":"Test Story %s","url":"https://example.com/%s"}\n' "$ID" "$ID" "$ID"
fi
EOF
  chmod +x "${MOCK_DIR}/curl"
}

# Claude returns format-aware mock output
mock_claude_success() {
  cat > "${MOCK_DIR}/claude" <<'EOF'
#!/bin/bash
prompt=""
while [[ $# -gt 0 ]]; do
  [[ "$1" == "-p" ]] && { prompt="$2"; shift 2; } || shift
done
cat >/dev/null  # consume and discard stdin

if echo "$prompt" | grep -qi "html"; then
  echo "<h2>Trends</h2><p>Trend line.</p><ul><li><a href='https://example.com'>Story</a> - Summary.</li></ul>"
elif echo "$prompt" | grep -qi "Return a JSON object"; then
  echo '{"trends":["t1","t2","t3"],"articles":[{"rank":1,"title":"Test","url":"https://example.com","summary":"A story."}]}'
else
  printf "## Today's Tech Trends\nTrend 1. Trend 2. Trend 3.\n\n## Top Stories\n- **[Test](https://example.com)** - A story.\n"
fi
EOF
  chmod +x "${MOCK_DIR}/claude"
}

mock_claude_fail() {
  printf '#!/bin/bash\ncat >/dev/null\nexit 1\n' > "${MOCK_DIR}/claude"
  chmod +x "${MOCK_DIR}/claude"
}

# ─────────────────────────────────────────────────────────────────────────────
# hn-top10.sh tests
# ─────────────────────────────────────────────────────────────────────────────

section "hn-top10.sh — Help & flags"

capture bash "$HN_TOP10" -h
assert_exit   "-h exits 0" 0 $CODE
assert_contains "-h shows Usage" "Usage:" "$OUT"
assert_contains "-h lists -n flag" "-n" "$OUT"
assert_contains "-h lists -r flag" "-r" "$OUT"
assert_contains "-h lists -d flag" "-d" "$OUT"

capture bash "$HN_TOP10" -z
assert_exit   "unknown flag -z exits 1" 1 $CODE
assert_contains "unknown flag writes [error] to stderr" "[error]" "$ERR"
assert_empty  "unknown flag produces no stdout" "$OUT"

# ── Output format ─────────────────────────────────────────────────────────────
section "hn-top10.sh — Output format (mocked)"
mock_curl_success; mock_sleep

capture bash "$HN_TOP10"
assert_exit       "exits 0 on success" 0 $CODE
assert_json_valid "output is valid JSON" "$OUT"
assert_json_length "default returns 10 results" 10 "$OUT"
assert_empty      "no stderr on clean run" "$ERR"

for field in rank id title url; do
  assert_json_field ".[0] has field: $field" ".[0].${field}" "$OUT"
done

ranks=$(echo "$OUT" | jq -c '[.[].rank]')
[ "$ranks" = "[1,2,3,4,5,6,7,8,9,10]" ] \
  && pass "ranks are sequential 1–10" \
  || fail "ranks are sequential 1–10" "got: $ranks"

# ── --count flag ──────────────────────────────────────────────────────────────
section "hn-top10.sh — -n (count) flag (mocked)"
mock_curl_success; mock_sleep

for n in 1 3 5; do
  capture bash "$HN_TOP10" -n "$n"
  assert_exit       "-n $n exits 0" 0 $CODE
  assert_json_valid "-n $n output is valid JSON" "$OUT"
  assert_json_length "-n $n returns exactly $n results" "$n" "$OUT"
done

# ── URL fallback ──────────────────────────────────────────────────────────────
section "hn-top10.sh — URL fallback when item has no URL (mocked)"
mock_curl_no_url; mock_sleep

capture bash "$HN_TOP10" -n 2
assert_exit       "exits 0 with no-URL stories" 0 $CODE
assert_json_valid "output is valid JSON" "$OUT"

url=$(echo "$OUT" | jq -r '.[0].url')
assert_contains "URL falls back to news.ycombinator.com/item" "news.ycombinator.com/item" "$url"

# ── Total failure ─────────────────────────────────────────────────────────────
section "hn-top10.sh — Total failure (mocked)"
mock_curl_fail; mock_sleep

capture bash "$HN_TOP10"
assert_exit     "exits 1 when all requests fail" 1 $CODE
assert_empty    "no JSON output on total failure (stdout clean)" "$OUT"
assert_contains "stderr has [error]" "[error]" "$ERR"
assert_contains "stderr has [warn] for retry attempts" "[warn]" "$ERR"

warn_count=$(echo "$ERR" | grep -c "\[warn\]" || true)
[ "$warn_count" -ge 3 ] \
  && pass "retries at least 3 times ($warn_count [warn] lines seen)" \
  || fail "retries at least 3 times" "got $warn_count [warn] lines"

# ── Retry then succeed ────────────────────────────────────────────────────────
section "hn-top10.sh — Retry then succeed (mocked)"
mock_curl_retry_succeed 2; mock_sleep

capture bash "$HN_TOP10" -n 1
assert_exit       "exits 0 after 2 failures then success" 0 $CODE
assert_json_valid "output is valid JSON after retry recovery" "$OUT"

warn_count=$(echo "$ERR" | grep -c "\[warn\]" || true)
[ "$warn_count" -ge 2 ] \
  && pass "emits [warn] for each failed attempt ($warn_count seen)" \
  || fail "emits [warn] for each failed attempt" "got $warn_count"

# ── Partial item failure ──────────────────────────────────────────────────────
section "hn-top10.sh — Partial item failure (mocked)"
mock_curl_partial_fail; mock_sleep

capture bash "$HN_TOP10" -n 3
assert_exit       "exits 0 when only some items fail" 0 $CODE
assert_json_valid "output is valid JSON with partial failure" "$OUT"

item_count=$(echo "$OUT" | jq 'length')
[ "$item_count" -lt 3 ] \
  && pass "failed item is skipped ($item_count of 3 returned)" \
  || fail "failed item is skipped" "expected <3, got $item_count"
assert_contains "stderr warns about skipped item" "[warn]" "$ERR"

# ── Errors go to stderr, not stdout ──────────────────────────────────────────
section "hn-top10.sh — Errors go to stderr, not stdout (mocked)"
mock_curl_fail; mock_sleep

capture bash "$HN_TOP10"
assert_empty    "stdout contains no [error] text" "$(echo "$OUT" | grep '\[error\]' || true)"
assert_empty    "stdout contains no [warn] text"  "$(echo "$OUT" | grep '\[warn\]'  || true)"
assert_contains "stderr contains [error]" "[error]" "$ERR"

# ── Custom retry / delay flags ────────────────────────────────────────────────
section "hn-top10.sh — Custom -r and -d flags (mocked)"
mock_curl_retry_succeed 1; mock_sleep

capture bash "$HN_TOP10" -n 1 -r 2 -d 0
assert_exit       "-r 2 exits 0 after 1 failure" 0 $CODE
assert_json_valid "-r 2 output is valid JSON" "$OUT"

# ─────────────────────────────────────────────────────────────────────────────
# hn-summary.sh tests
# ─────────────────────────────────────────────────────────────────────────────

section "hn-summary.sh — Help & flags"

capture bash "$HN_SUMMARY" --help
assert_exit     "--help exits 0" 0 $CODE
assert_contains "--help shows Usage" "Usage:" "$OUT"
assert_contains "--help documents --count" "--count" "$OUT"
assert_contains "--help documents --format" "--format" "$OUT"

capture bash "$HN_SUMMARY" --format bad_format
assert_exit     "invalid --format exits 1" 1 $CODE
assert_contains "invalid --format error on stderr" "[error]" "$ERR"

capture bash "$HN_SUMMARY" --unknown-flag
assert_exit     "unknown flag exits 1" 1 $CODE
assert_contains "unknown flag error on stderr" "[error]" "$ERR"

# ── Markdown output ───────────────────────────────────────────────────────────
section "hn-summary.sh — Markdown output (mocked)"
mock_curl_success; mock_sleep; mock_claude_success

capture bash "$HN_SUMMARY" --count 2
assert_exit         "md: exits 0" 0 $CODE
assert_contains     "md: has # header" "# Hacker News" "$OUT"
assert_contains     "md: header has current year" "$(date '+%Y')" "$OUT"
assert_not_contains "md: no raw JSON in output" '"rank":' "$OUT"

# ── HTML output ───────────────────────────────────────────────────────────────
section "hn-summary.sh — HTML output (mocked)"
mock_curl_success; mock_sleep; mock_claude_success

capture bash "$HN_SUMMARY" --count 2 --format html
assert_exit         "html: exits 0" 0 $CODE
assert_contains     "html: has <h1> date header" "<h1>" "$OUT"
assert_contains     "html: has <ul> list" "<ul>" "$OUT"
assert_not_contains "html: no Markdown # header" "# Hacker News" "$OUT"
assert_not_contains "html: no raw JSON in output" '"rank":' "$OUT"

# ── JSON output ───────────────────────────────────────────────────────────────
section "hn-summary.sh — JSON output (mocked)"
mock_curl_success; mock_sleep; mock_claude_success

capture bash "$HN_SUMMARY" --count 2 --format json
assert_exit         "json: exits 0" 0 $CODE
assert_json_valid   "json: output is valid JSON" "$OUT"
assert_json_field   "json: has .trends field"   ".trends"   "$OUT"
assert_json_field   "json: has .articles field" ".articles" "$OUT"

trends_len=$(echo "$OUT" | jq '.trends | length' 2>/dev/null)
[ "$trends_len" -ge 1 ] && pass "json: .trends is non-empty" || fail "json: .trends is non-empty" "got length $trends_len"

assert_not_contains "json: no Markdown header" "# Hacker News" "$OUT"

# ── Claude failure propagation ────────────────────────────────────────────────
section "hn-summary.sh — Claude failure propagation (mocked)"
mock_curl_success; mock_sleep; mock_claude_fail

capture bash "$HN_SUMMARY" --count 1
assert_exit     "exits 1 when Claude fails" 1 $CODE
assert_contains "stderr reports [error]" "[error]" "$ERR"
assert_empty    "no partial output on Claude failure" "$OUT"

# ── hn-top10.sh fetch failure propagates through hn-summary.sh ────────────────
section "hn-summary.sh — Propagates fetch failure (mocked)"
mock_curl_fail; mock_sleep; mock_claude_success

capture bash "$HN_SUMMARY" --count 1
assert_exit     "exits 1 when fetch fails" 1 $CODE
assert_contains "stderr reports [error]" "[error]" "$ERR"

# ─────────────────────────────────────────────────────────────────────────────
# Summary
# ─────────────────────────────────────────────────────────────────────────────
TOTAL=$((PASS + FAIL))
printf "\n──────────────────────────────────────\n"
printf "Results: ${GREEN}%d passed${NC} / ${RED}%d failed${NC} / %d total\n" $PASS $FAIL $TOTAL
printf "──────────────────────────────────────\n"
[ $FAIL -eq 0 ] && exit 0 || exit 1
