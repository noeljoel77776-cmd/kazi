#!/usr/bin/env bash
# Leaves a job mid-negotiation with the move on the worker.
#
# Fixture for the Flutter worker-negotiation test: negotiation_e2e.sh proves the
# whole exchange and settles it, which is the wrong end state to open the app on.
set -euo pipefail
API="${API:-http://127.0.0.1:4000/api/v1}"
j() { python3 -c "import sys,json;d=json.load(sys.stdin);print(eval('d'+sys.argv[1]))" "$1"; }

login() {
  local code
  code=$(curl -sS -X POST "$API/auth/phone/start" -H 'content-type: application/json' \
    -d "{\"phone\":\"$1\"}" | j "['dev_code']")
  curl -sS -X POST "$API/auth/phone/verify" -H 'content-type: application/json' \
    -d "{\"phone\":\"$1\",\"code\":\"$code\"}" | j "['access_token']"
}

.venv/bin/python -m scripts.reset_demo >/dev/null 2>&1 || true

CUST=$(login "+255712345678")
WORKER=$(login "+255712000001")

ADDR=$(curl -sS "$API/me/addresses" -H "authorization: Bearer $CUST" | j "[0]['id']")
JOB=$(curl -sS -X POST "$API/jobs" -H "authorization: Bearer $CUST" \
  -H 'content-type: application/json' -d "{
    \"description\":\"Cut the grass and clear the beds.\",
    \"service_slug\":\"gardening\",\"task\":\"Grass cutting\",
    \"estimated_duration\":\"2 hours\",\"budget_min\":15000,\"budget_max\":25000,
    \"address_id\":\"$ADDR\",\"mode\":\"bid\",
    \"scheduled_for\":\"2026-09-09T09:00:00Z\"}" | j "['id']")

BID=$(curl -sS -X POST "$API/jobs/$JOB/bids" -H "authorization: Bearer $WORKER" \
  -H 'content-type: application/json' \
  -d '{"amount":24000,"estimated_duration":"2 hours","message":"I bring my own mower and fuel."}' \
  | j "['id']")

curl -sS -X POST "$API/jobs/$JOB/bids/$BID/counter" -H "authorization: Bearer $CUST" \
  -H 'content-type: application/json' \
  -d '{"amount":17000,"note":"The lawn is small — 17,000?"}' \
  | python3 -c "
import sys,json
d=json.load(sys.stdin)
print(f\"awaiting={d['awaiting']} on the table=TSh {d['current_amount']:,} rounds={d['rounds']}\")
"
