#!/usr/bin/env bash
# CI only. Retry only a rate-limited dependency fetch, never a failed test.
set -euo pipefail
log=$(mktemp)
trap 'rm -f "$log"' EXIT
for delay in 0 60 180; do
  if (( delay )); then
    echo "Gradle repository rate limited. Waiting ${delay}s before retrying."
    sleep "$delay"
  fi
  if "$@" 2>&1 | tee "$log"; then
    exit 0
  fi
  grep -Eiq 'Received status code 429|HTTP (status )?429|429 Too Many Requests' "$log" || exit 1
done
exit 1
