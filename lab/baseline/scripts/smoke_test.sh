#!/usr/bin/env bash
# Added in this repository: checks that the running docker-compose stack serves
# requests and replays idempotent requests. Run from lab/baseline after
# `docker compose up -d --build`. Exits non-zero on the first failed check.
set -euo pipefail

API="http://localhost:5004"
BODY="origin_lat=0.0&origin_lon=0.0&target_lat=0.0&target_lon=0.0"
RUN_ID="$(date +%s)-$$"
KEY="smoke-${RUN_ID}-replay"

fail() { echo "FAIL: $*" >&2; exit 1; }

post() { # post <idempotency-key> <body> [extra curl args...]
  local key="$1" body="$2"; shift 2
  curl -s -o /dev/null -w "%{http_code}" -X POST "$API/rides" \
    -H "Authorization: user@example.com" -H "Idempotency-Key: $key" -d "$body" "$@"
}

echo "Waiting for the API..."
for _ in $(seq 1 60); do
  curl -s -o /dev/null "$API/" && break
  sleep 1
done
curl -s -o /dev/null "$API/" || fail "API did not start within 60s"

code=$(post "$KEY" "$BODY");                        [ "$code" = 201 ] || fail "new key: expected 201, got $code"
echo "ok   new idempotency key -> 201"
code=$(post "$KEY" "$BODY");                        [ "$code" = 201 ] || fail "replayed key: expected 201, got $code"
echo "ok   same key again -> 201 (replayed)"
code=$(post "$KEY" "origin_lat=1.0&origin_lon=0.0&target_lat=0.0&target_lon=0.0")
[ "$code" = 409 ] || fail "same key, different params: expected 409, got $code"
echo "ok   same key, different params -> 409"
code=$(post "smoke-${RUN_ID}-host" "$BODY" -H "Host: api:5004")
[ "$code" = 201 ] || fail "Host: api: expected 201, got $code"
echo "ok   request with Host: api -> 201"

rides=$(docker compose exec -T postgres psql -U postgres -At -d rocket-rides-atomic -c \
  "SELECT count(*) FROM rides r JOIN idempotency_keys k ON k.id = r.idempotency_key_id WHERE k.idempotency_key = '$KEY'")
[ "$rides" = 1 ] || fail "expected exactly 1 ride for the replayed key, found $rides"
echo "ok   exactly 1 ride recorded for the replayed key"

running=$(docker compose ps --status running --services)
for svc in api completer enqueuer reaper; do
  grep -qx "$svc" <<<"$running" || fail "service $svc is not running"
done
echo "ok   api, completer, enqueuer and reaper are running"

echo "Smoke test passed."
