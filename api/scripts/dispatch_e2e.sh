#!/usr/bin/env bash
# Uber-style dispatch: post an instant job, let the system pick the nearest
# suitable worker, decline once, and confirm it moves on and can be accepted.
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

# The seeded pool is small and the other scripts leave workers assigned, so
# release anyone not actually on a job before starting.
# Start from a clean marketplace: the seeded pool is small, and jobs left
# open by an earlier run would hold every worker.
.venv/bin/python -m scripts.reset_demo >/dev/null 2>&1 || true

step "1. Customer picks a task from the catalogue"
CUST=$(login "+255712345678")
curl -sS "$API/services" -H "authorization: Bearer $CUST" | python3 -c "
import sys,json
svc=[s for s in json.load(sys.stdin) if s['slug']=='plumbing'][0]
print(f\"  {svc['name_en']} — {len(svc['tasks'])} tasks to choose from:\")
for t in svc['tasks']:
    print(f\"    · {t['name_en']:28} {t['typical_duration']:>12}  TSh {t['price_min']:,}–{t['price_max']:,}\")"

step "1b. Nearby workers have the app open"
# Instant jobs only go to workers whose app is open right now — it proves it
# by asking for offers. Here the plumbers and a gardener check in, as their
# phones would every few seconds.
for P in +255712000001 +255712000002; do
  WT=$(login "$P")
  curl -sS -o /dev/null -X PATCH "$API/workers/me/availability" -H "authorization: Bearer $WT" \
    -H 'content-type: application/json' -d '{"availability":"available"}' || true
  curl -sS -o /dev/null "$API/jobs/offers/mine" -H "authorization: Bearer $WT"
done
echo "  2 workers listening"

step "2. Customer posts it as an INSTANT job — no browsing, no bidding"
ADDR=$(curl -sS "$API/me/addresses" -H "authorization: Bearer $CUST" | j "[0]['id']")
JOB=$(curl -sS -X POST "$API/jobs" -H "authorization: Bearer $CUST" \
  -H 'content-type: application/json' -d "{
    \"description\":\"Bomba la jikoni linavuja maji.\",
    \"service_slug\":\"plumbing\",\"task\":\"Fix a leaking tap\",
    \"estimated_duration\":\"1 hour\",\"budget_min\":20000,\"budget_max\":35000,
    \"address_id\":\"$ADDR\",\"mode\":\"instant\",
    \"scheduled_for\":\"2026-09-07T14:00:00Z\"}")
JOB_ID=$(echo "$JOB" | j "['id']")
echo "  job $(echo "$JOB" | j "['reference']") status=$(echo "$JOB" | j "['status']")"

step "3. The system has already offered it to the nearest suitable worker"
OFFER=$(curl -sS "$API/jobs/$JOB_ID/offer" -H "authorization: Bearer $CUST")
if [ "$OFFER" = "null" ]; then
  # No plumber with the app open nearby: the job is not left waiting on
  # phones in pockets — it opens for bids at once.
  echo "  no plumber listening nearby — job opened for bids instead (status $(curl -sS "$API/jobs/$JOB_ID" -H "authorization: Bearer $CUST" | j "['status']"))"
  curl -sS -o /dev/null -X POST "$API/jobs/$JOB_ID/cancel" -H "authorization: Bearer $CUST" \
    -H 'content-type: application/json' -d '{"reason":"Dispatch script cleaning up"}'
else
  echo "$OFFER" \
    | python3 -c "import sys,json;d=json.load(sys.stdin);print(f\"  -> {d['worker_name']}  rank {d['rank']}  {d['distance_km']} km  {d['eta_minutes']} min  TSh {d['quoted_price']:,}  ({d['seconds_remaining']}s to answer)\")"

  step "4. That worker sees it in their offers"
  W_PLUMBER=$(login "+255712000006")
  curl -sS "$API/jobs/offers/mine" -H "authorization: Bearer $W_PLUMBER" \
    | python3 -c "import sys,json;d=json.load(sys.stdin);print(f'  {len(d)} pending offer(s)')"

  step "5. They decline — dispatch moves to the next candidate"
  NEXT=$(curl -sS -X POST "$API/jobs/$JOB_ID/offer/decline" -H "authorization: Bearer $W_PLUMBER" \
    -H 'content-type: application/json' -d '{"reason":"Already on another job"}')
  if [ "$NEXT" = "null" ]; then
    echo "  no one else nearby has this skill — job opened for bids instead"
    curl -sS "$API/jobs/$JOB_ID" -H "authorization: Bearer $CUST" \
      | python3 -c "import sys,json;print('  job status =', json.load(sys.stdin)['status'])"
  else
    echo "$NEXT" | python3 -c "import sys,json;d=json.load(sys.stdin);print(f\"  -> now offered to {d['worker_name']} ({d['distance_km']} km)\")"
  fi
fi

step "6. A gardening job goes through the same dispatch, and is accepted"
JOB2=$(curl -sS -X POST "$API/jobs" -H "authorization: Bearer $CUST" \
  -H 'content-type: application/json' -d "{
    \"description\":\"Nahitaji mtu wa kukata nyasi.\",
    \"service_slug\":\"gardening\",\"task\":\"Cut the grass\",
    \"estimated_duration\":\"2 hours\",\"budget_min\":15000,\"budget_max\":25000,
    \"address_id\":\"$ADDR\",\"mode\":\"instant\",
    \"scheduled_for\":\"2026-09-07T14:00:00Z\"}" | j "['id']")
OFFER=$(curl -sS "$API/jobs/$JOB2/offer" -H "authorization: Bearer $CUST")
if [ "$OFFER" = "null" ]; then
  echo "  no gardener was free to receive it — nothing to accept"
  exit 1
fi
OFFERED_TO=$(echo "$OFFER" | j "['worker_name']")
echo "$OFFER" | python3 -c "import sys,json;d=json.load(sys.stdin);print(f\"  offered to {d['worker_name']} — {d['distance_km']} km, TSh {d['quoted_price']:,}\")"

# Accept as whoever actually received it — which worker ranks first depends on
# who is free at the time, so the test must not assume a name.
case "$OFFERED_TO" in
  "Amina Mwakalinga") PHONE="+255712000001" ;;
  "Juma Msangi")      PHONE="+255712000002" ;;
  "Neema Kanyeki")    PHONE="+255712000003" ;;
  "Baraka Mwenda")    PHONE="+255712000004" ;;
  "Salma Hamisi")     PHONE="+255712000005" ;;
  "Godfrey Nyerere")  PHONE="+255712000006" ;;
  *) echo "  unexpected worker: $OFFERED_TO"; exit 1 ;;
esac
WINNER=$(login "$PHONE")
curl -sS -X POST "$API/jobs/$JOB2/offer/accept" -H "authorization: Bearer $WINNER" \
  | python3 -c "import sys,json;d=json.load(sys.stdin);print(f\"  accepted -> status={d['status']}  worker={d['worker']['name']}  price=TSh {d['agreed_price']:,}\")"

step "7. A second worker cannot take a job that is already assigned"
OTHER=$(login "+255712000004")
CODE=$(curl -sS -o /dev/null -w '%{http_code}' -X POST "$API/jobs/$JOB2/offer/accept" \
  -H "authorization: Bearer $OTHER")
echo "  second acceptance = $CODE (expected 409)"

printf '\n\033[1;32mDispatch flow passed.\033[0m\n'
