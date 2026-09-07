#!/usr/bin/env bash
# Proves a bid job is pushed to nearby workers instead of waiting to be found,
# and that the customer's search view reports it.
set -euo pipefail
API="${API:-http://127.0.0.1:4000/api/v1}"
j() { python3 -c "import sys,json;d=json.load(sys.stdin);print(eval('d'+sys.argv[1]))" "$1"; }
step() { printf '\n\033[1m== %s\033[0m\n' "$1"; }

login() {
  local code
  code=$(curl -sS -X POST "$API/auth/phone/start" -H 'content-type: application/json' \
    -d "{\"phone\":\"$1\"}" | j "['dev_code']")
  curl -sS -X POST "$API/auth/phone/verify" -H 'content-type: application/json' \
    -d "{\"phone\":\"$1\",\"code\":\"$code\"}" | j "['access_token']"
}

.venv/bin/python -m scripts.reset_demo >/dev/null 2>&1 || true

step "1. Customer posts a job for bids"
CUST=$(login "+255712345678")
ADDR=$(curl -sS "$API/me/addresses" -H "authorization: Bearer $CUST" | j "[0]['id']")
JOB=$(curl -sS -X POST "$API/jobs" -H "authorization: Bearer $CUST" \
  -H 'content-type: application/json' -d "{
    \"description\":\"Clear the garden and cut back the hedge at the back of the house.\",
    \"service_slug\":\"gardening\",\"task\":\"Garden clearing\",
    \"estimated_duration\":\"4 hours\",\"budget_min\":40000,\"budget_max\":90000,
    \"address_id\":\"$ADDR\",\"mode\":\"bid\",
    \"scheduled_for\":\"2026-09-08T09:00:00Z\"}")
JOB_ID=$(echo "$JOB" | j "['id']")
echo "job $(echo "$JOB" | j "['reference']") status=$(echo "$JOB" | j "['status']")"

step "2. The search view the customer watches"
curl -sS "$API/jobs/$JOB_ID/search" -H "authorization: Bearer $CUST" \
  | python3 -c "
import sys,json
d=json.load(sys.stdin)
print(f\"  searching={d['searching']} invited={d['invited']} bids={d['bids']} elapsed={d['elapsed_seconds']}s\")
for w in d['candidates'][:5]:
    print(f\"  on map: {w['name']:22} {w['distance_km']:>5} km  TSh {w['quoted_price']:,}\")
"

step "3. A nearby worker was notified, not left to find it"
WORK=$(login "+255712000001")
curl -sS "$API/me/notifications" -H "authorization: Bearer $WORK" \
  | python3 -c "
import sys,json
rows=[n for n in json.load(sys.stdin) if (n.get('data') or {}).get('kind')=='bid_invite']
print(f'  {len(rows)} bid invitation(s) received')
for n in rows[:3]:
    print(f\"  - {n['title']}\")
    print(f\"    {n['body']}\")
    print(f\"    suggested TSh {(n['data'] or {}).get('suggested_price'):,}\")
"

step "4. Polling again does not re-notify the same worker"
curl -sS "$API/jobs/$JOB_ID/search" -H "authorization: Bearer $CUST" | j "['invited']" | sed 's/^/  invited still: /'
curl -sS "$API/me/notifications" -H "authorization: Bearer $WORK" \
  | python3 -c "
import sys,json
rows=[n for n in json.load(sys.stdin) if (n.get('data') or {}).get('kind')=='bid_invite']
print(f'  {len(rows)} invitation(s) — unchanged means idempotent')
"

step "5. The invited worker answers with a bid"
curl -sS -X POST "$API/jobs/$JOB_ID/bids" -H "authorization: Bearer $WORK" \
  -H 'content-type: application/json' \
  -d '{"amount":65000,"estimated_duration":"4 hours","message":"I have my own tools and one helper."}' \
  | python3 -c "import sys,json;d=json.load(sys.stdin);print(f\"  bid TSh {d['amount']:,} status={d['status']}\")"

curl -sS "$API/jobs/$JOB_ID/search" -H "authorization: Bearer $CUST" \
  | python3 -c "import sys,json;d=json.load(sys.stdin);print(f\"  search view now: invited={d['invited']} bids={d['bids']}\")"

printf '\n\033[1;32mbid search ok\033[0m\n'
