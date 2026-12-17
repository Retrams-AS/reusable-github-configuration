#!/usr/bin/env bash
# gh-retry.sh <gh args>: `gh`, retried while GitHub answers 5xx. A 5xx can come
# back for a write that landed, so every caller must be safe to repeat, and
# must pass a body as --input <file>: a retry would read an empty stdin.
set -uo pipefail
err=$(mktemp)
for attempt in 1 2 3 4 5; do
  if out=$(gh "$@" 2>"$err"); then
    rm -f "$err"
    printf '%s\n' "$out"
    exit 0
  fi
  grep -q 'HTTP 5[0-9][0-9]' "$err" || break
  [ "$attempt" -lt 5 ] || break
  echo >&2 "::warning::gh $* answered $(grep -o 'HTTP 5[0-9][0-9]' "$err" | head -1); retry ${attempt} of 4."
  sleep $((attempt * ${GH_RETRY_SLEEP:-5}))
done
cat "$err" >&2
rm -f "$err"
exit 1
