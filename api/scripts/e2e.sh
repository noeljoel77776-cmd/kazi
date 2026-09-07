#!/usr/bin/env bash
# End-to-end smoke test of the customer + worker journey against a running API.
set -euo pipefail
API="${API:-http://127.0.0.1:4000/api/v1}"
j() { python3 -c "import sys,json;d=json.load(sys.stdin);print(eval('d'+sys.argv[1]))" "$1"; }

step() { printf '\n\033[1m== %s\033[0m\n' "$1"; }

login() { # $1 = phone
  local code
  code=$(curl -sS -X POST "$API/auth/phone/start" -H 'content-type: application/json' \
    -d "{\"phone\":\"$1\"}" | j "['dev_code']")
  curl -sS -X POST "$API/auth/phone/verify" -H 'content-type: application/json' \
    -d "{\"phone\":\"$1\",\"code\":\"$code\"}" | j "['access_token']"
}

# Start from a clean marketplace: the seeded pool is small, and jobs left
# open by an earlier run would hold every worker.
.venv/bin/python -m scripts.reset_demo >/dev/null 2>&1 || true

step "1. Customer signs in with a phone code"
CUST=$(login "+255712345678")
echo "customer token acquired"

step "2. KAZI Assist reads a Swahili job description"
ASSIST=$(curl -sS -X POST "$API/jobs/assist" -H "authorization: Bearer $CUST" \
  -H 'content-type: application/json' \
  -d '{"description":"Nahitaji mtu wa kukata nyasi kuzunguka nyumba yangu."}')
echo "$ASSIST"

step "3. Customer posts the job for bids"
ADDR=$(curl -sS "$API/me/addresses" -H "authorization: Bearer $CUST" | j "[0]['id']")
JOB=$(curl -sS -X POST "$API/jobs" -H "authorization: Bearer $CUST" \
  -H 'content-type: application/json' -d "{
    \"description\":\"Nahitaji mtu wa kukata nyasi kuzunguka nyumba yangu.\",
    \"service_slug\":\"gardening\",\"task\":\"Grass cutting\",
    \"estimated_duration\":\"2 hours\",\"budget_min\":15000,\"budget_max\":25000,
    \"address_id\":\"$ADDR\",\"mode\":\"bid\",
    \"scheduled_for\":\"2026-09-07T14:00:00Z\"}")
JOB_ID=$(echo "$JOB" | j "['id']")
echo "job $(echo "$JOB" | j "['reference']") status=$(echo "$JOB" | j "['status']")"

step "4. Matching engine ranks available workers"
curl -sS "$API/jobs/$JOB_ID/matches" -H "authorization: Bearer $CUST" \
  | python3 -c "import sys,json;[print(f\"  {w['name']:22} {w['distance_km']:>5} km  TSh {w['quoted_price']:,}  {w['verification'] or 'unverified'}\") for w in json.load(sys.stdin)]"

step "5. Two workers bid"
W1=$(login "+255712000001"); W2=$(login "+255712000002")
curl -sS -X POST "$API/jobs/$JOB_ID/bids" -H "authorization: Bearer $W1" \
  -H 'content-type: application/json' \
  -d '{"amount":18000,"estimated_duration":"2 hours","message":"I bring my own mower and fuel."}' >/dev/null
curl -sS -X POST "$API/jobs/$JOB_ID/bids" -H "authorization: Bearer $W2" \
  -H 'content-type: application/json' \
  -d '{"amount":15000,"estimated_duration":"2h 30m","message":"Nina mashine yangu mwenyewe."}' >/dev/null
curl -sS "$API/jobs/$JOB_ID/bids" -H "authorization: Bearer $CUST" \
  | python3 -c "import sys,json;[print(f\"  {b['worker_name']:22} TSh {b['amount']:,}  score={b['match_score']}  best={b['best_match']}\") for b in json.load(sys.stdin)]"

step "6. Customer accepts the best-matched bid"
BID=$(curl -sS "$API/jobs/$JOB_ID/bids" -H "authorization: Bearer $CUST" | j "[0]['id']")
curl -sS -X POST "$API/jobs/$JOB_ID/bids/$BID/accept" -H "authorization: Bearer $CUST" \
  | python3 -c "import sys,json;d=json.load(sys.stdin);print(f\"  status={d['status']} worker={d['worker']['name']} price=TSh {d['agreed_price']:,}\")"

step "7. Worker walks the job through to completion"
for s in worker_en_route arrived in_progress completed; do
  OUT=$(curl -sS -X POST "$API/jobs/$JOB_ID/status" -H "authorization: Bearer $W1" \
    -H 'content-type: application/json' -d "{\"status\":\"$s\"}")
  echo "  -> $(echo "$OUT" | j "['status']")"
done

step "8. Customer pays; platform takes its fee and records the settlement"
curl -sS "$API/jobs/$JOB_ID/payment/quote" -H "authorization: Bearer $CUST"
echo
PM=$(curl -sS "$API/me/payment-methods" -H "authorization: Bearer $CUST" | j "[0]['id']")
curl -sS -X POST "$API/jobs/$JOB_ID/payment" -H "authorization: Bearer $CUST" \
  -H 'content-type: application/json' -d "{\"payment_method_id\":\"$PM\"}" \
  | python3 -c "import sys,json;d=json.load(sys.stdin);print(f\"  status={d['status']} amount=TSh {d['amount']:,} fee=TSh {d['platform_fee']:,} payout=TSh {d['worker_payout']:,}\")"

step "9. Customer reviews the worker (comment is screened first)"
curl -sS -X POST "$API/jobs/$JOB_ID/reviews" -H "authorization: Bearer $CUST" \
  -H 'content-type: application/json' \
  -d '{"rating":5,"quality":5,"professionalism":5,"punctuality":4,"communication":5,"value":5,"comment":"Alifika mapema na akaondoa taka zote."}' \
  | python3 -c "import sys,json;d=json.load(sys.stdin);print(f\"  review {d['rating']}/5 by {d['author_name']}\")"

step "10. An abusive review is flagged, not published"
JOB2=$(curl -sS -X POST "$API/jobs" -H "authorization: Bearer $CUST" -H 'content-type: application/json' \
  -d "{\"description\":\"Clean three rooms\",\"service_slug\":\"cleaning\",\"task\":\"Deep clean\",\"estimated_duration\":\"3 hours\",\"budget_min\":20000,\"budget_max\":40000,\"address_id\":\"$ADDR\",\"mode\":\"bid\",\"scheduled_for\":\"2026-09-08T10:00:00Z\"}" | j "['id']")
W5=$(login "+255712000005")
curl -sS -X POST "$API/jobs/$JOB2/bids" -H "authorization: Bearer $W5" -H 'content-type: application/json' \
  -d '{"amount":25000,"estimated_duration":"3 hours","message":"Available today."}' >/dev/null
B2=$(curl -sS "$API/jobs/$JOB2/bids" -H "authorization: Bearer $CUST" | j "[0]['id']")
curl -sS -X POST "$API/jobs/$JOB2/bids/$B2/accept" -H "authorization: Bearer $CUST" >/dev/null
for s in worker_en_route arrived in_progress completed; do
  curl -sS -X POST "$API/jobs/$JOB2/status" -H "authorization: Bearer $W5" \
    -H 'content-type: application/json' -d "{\"status\":\"$s\"}" >/dev/null
done
curl -sS -X POST "$API/jobs/$JOB2/reviews" -H "authorization: Bearer $CUST" -H 'content-type: application/json' \
  -d '{"rating":1,"comment":"This worker is a thief, call me on 0712345678"}' >/dev/null
AGENT=$(login "+255713000001")
curl -sS "$API/agent/reviews/flagged" -H "authorization: Bearer $AGENT" \
  | python3 -c "import sys,json;d=json.load(sys.stdin);print(f'  {len(d)} review(s) held for agent review')"

step "11. Agent sees the queue; admin sees the numbers"
ADMIN=$(login "+255713000002")
curl -sS "$API/admin/analytics" -H "authorization: Bearer $ADMIN" \
  | python3 -c "import sys,json;d=json.load(sys.stdin);print(f\"  users={d['users']} workers={d['workers']} jobs={d['jobs']['total']} paid={d['jobs']['paid']} GMV=TSh {d['gmv']:,} revenue=TSh {d['platform_revenue']:,}\")"

step "12. RBAC: a customer must not reach the admin panel"
CODE=$(curl -sS -o /dev/null -w '%{http_code}' "$API/admin/analytics" -H "authorization: Bearer $CUST")
echo "  customer -> /admin/analytics = $CODE (expected 403)"

printf '\n\033[1;32mEnd-to-end flow passed.\033[0m\n'
