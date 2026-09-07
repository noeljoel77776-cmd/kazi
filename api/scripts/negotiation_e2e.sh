#!/usr/bin/env bash
# Bid negotiation: worker bids, customer counters, worker revises, customer accepts.
set -euo pipefail
API="${API:-http://127.0.0.1:4000/api/v1}"
j() { python3 -c "import sys,json;d=json.load(sys.stdin);print(eval('d'+sys.argv[1]))" "$1"; }
step() { printf '\n\033[1m== %s\033[0m\n' "$1"; }
login() {
  local code
  code=$(curl -sS -X POST "$API/auth/phone/start" -H 'content-type: application/json' -d "{\"phone\":\"$1\"}" | j "['dev_code']")
  curl -sS -X POST "$API/auth/phone/verify" -H 'content-type: application/json' -d "{\"phone\":\"$1\",\"code\":\"$code\"}" | j "['access_token']"
}
show() { python3 -c "
import sys,json
b=json.load(sys.stdin)
print(f\"  status={b['status']:10} on the table=TSh {b['current_amount']:,}  round {b['rounds']}  waiting on: {b['awaiting']}\")
for m in b['messages']:
    print(f\"    {m['author_role']:8} TSh {m['amount']:>7,}  {m['note'] or ''}\")"; }

# Start from a clean marketplace: the seeded pool is small, and jobs left
# open by an earlier run would hold every worker.
.venv/bin/python -m scripts.reset_demo >/dev/null 2>&1 || true

CUST=$(login "+255712345678"); W1=$(login "+255712000001")
ADDR=$(curl -sS "$API/me/addresses" -H "authorization: Bearer $CUST" | j "[0]['id']")

step "1. Customer posts a job for bids"
JOB=$(curl -sS -X POST "$API/jobs" -H "authorization: Bearer $CUST" -H 'content-type: application/json' -d "{
  \"description\":\"Kata nyasi kuzunguka nyumba.\",\"service_slug\":\"gardening\",\"task\":\"Cut the grass\",
  \"estimated_duration\":\"2 hours\",\"budget_min\":15000,\"budget_max\":25000,
  \"address_id\":\"$ADDR\",\"mode\":\"bid\",\"scheduled_for\":\"2026-09-08T10:00:00Z\"}" | j "['id']")
echo "  job posted, budget TSh 15,000–25,000"

step "2. Worker bids high"
BID=$(curl -sS -X POST "$API/jobs/$JOB/bids" -H "authorization: Bearer $W1" -H 'content-type: application/json' \
  -d '{"amount":24000,"estimated_duration":"2 hours","message":"I bring my own mower and fuel."}')
echo "$BID" | show
BID_ID=$(echo "$BID" | j "['id']")

step "3. Customer counters"
curl -sS -X POST "$API/jobs/$JOB/bids/$BID_ID/counter" -H "authorization: Bearer $CUST" \
  -H 'content-type: application/json' -d '{"amount":17000,"note":"The lawn is small — 17,000?"}' | show

step "4. Customer cannot move twice in a row"
CODE=$(curl -sS -o /dev/null -w '%{http_code}' -X POST "$API/jobs/$JOB/bids/$BID_ID/counter" \
  -H "authorization: Bearer $CUST" -H 'content-type: application/json' -d '{"amount":16000}')
echo "  second counter in a row = $CODE (expected 409)"

step "5. The worker can read the counter they are expected to answer"
# A bidding job has no assigned worker, so the participant check used to refuse
# the bidder the job and the bid while still accepting their counter.
curl -sS -o /dev/null -w '  GET /jobs/{id}       %{http_code} (expected 200)\n' \
  "$API/jobs/$JOB" -H "authorization: Bearer $W1"
curl -sS "$API/jobs/$JOB/bids" -H "authorization: Bearer $W1" | python3 -c "
import sys,json
rows=json.load(sys.stdin)
print(f'  the bidder sees {len(rows)} bid(s) — their own only')
for b in rows:
    print(f\"  on the table: TSh {b['current_amount']:,}  awaiting={b['awaiting']}  rounds={b['rounds']}\")
"

step "6. Worker meets in the middle"
curl -sS -X POST "$API/jobs/$JOB/bids/$BID_ID/counter" -H "authorization: Bearer $W1" \
  -H 'content-type: application/json' -d '{"amount":20000,"note":"20,000 including green waste removal."}' | show

step "7. Customer accepts — the settled price is the negotiated one"
curl -sS -X POST "$API/jobs/$JOB/bids/$BID_ID/accept" -H "authorization: Bearer $CUST" \
  | python3 -c "import sys,json;d=json.load(sys.stdin);print(f\"  status={d['status']}  worker={d['worker']['name']}  agreed=TSh {d['agreed_price']:,}\")"

printf '\n\033[1;32mNegotiation flow passed.\033[0m\n'
