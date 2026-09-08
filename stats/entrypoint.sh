#!/bin/sh
# Starts the Telemetry Stats server and re-syncs the transcripts on an interval.
# The server syncs once on its first health probe and then only when someone
# presses Sync in the UI, so without this loop the dashboard goes stale.
set -eu

PORT="${PORT:-3847}"
INTERVAL="${STATS_SYNC_INTERVAL:-60}"
BASE="http://127.0.0.1:${PORT}"

telemetry-stats --host 0.0.0.0 --port "${PORT}" --no-open &
SERVER_PID=$!
trap 'kill "${SERVER_PID}" 2>/dev/null' INT TERM

probe() {
  node -e "fetch('${BASE}/api/health').then(r=>process.exit(r.ok?0:1),()=>process.exit(1))"
}

until probe; do sleep 1; done

while kill -0 "${SERVER_PID}" 2>/dev/null; do
  sleep "${INTERVAL}"
  node -e "fetch('${BASE}/api/sync',{method:'POST'}).catch(()=>{})" || true
done
