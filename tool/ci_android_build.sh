#!/usr/bin/env bash
set -euo pipefail

# Flutter's immediate retry is too short for Maven Central rate limits.
build_log=$(mktemp)
trap 'rm -f "$build_log"' EXIT
attempt=1
delay=30
while true; do
  set +e
  flutter build apk --release --no-pub "$@" 2>&1 | tee "$build_log"
  build_status=${PIPESTATUS[0]}
  set -e
  if [ "$build_status" -eq 0 ]; then
    exit 0
  fi
  if [ "$attempt" -ge 4 ] || ! grep -Eqi \
    'Received status code (429|502|503|504)|Too Many Requests|Read timed out|Connection timed out|Connection reset|Temporary failure in name resolution|UnknownHostException' "$build_log"; then
    exit "$build_status"
  fi
  echo "Temporary dependency download failure; retrying in ${delay}s (${attempt}/3)."
  sleep "$delay"
  attempt=$((attempt + 1))
  delay=$((delay * 2))
done
