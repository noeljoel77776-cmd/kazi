#!/usr/bin/env bash
# A person with no worker profile becomes a worker and gets offered work.
set -euo pipefail
API="${API:-http://127.0.0.1:4000/api/v1}"
j() { python3 -c "import sys,json;d=json.load(sys.stdin);print(eval('d'+sys.argv[1]))" "$1"; }
step() { printf '\n\033[1m== %s\033[0m\n' "$1"; }
login() {
  local code
  code=$(curl -sS -X POST "$API/auth/phone/start" -H 'content-type: application/json' \
    -d "{\"phone\":\"$1\",\"full_name\":\"$2\"}" | j "['dev_code']")
  curl -sS -X POST "$API/auth/phone/verify" -H 'content-type: application/json' \
    -d "{\"phone\":\"$1\",\"code\":\"$code\"}" | j "['access_token']"
}

.venv/bin/python -m scripts.reset_demo >/dev/null 2>&1 || true

# A fresh, correctly shaped Tanzanian mobile number each run, so the script
# always exercises a genuinely new account.
NEW_PHONE=$(printf '+2557%08d' $(( (RANDOM * 32768 + RANDOM) % 100000000 )))
step "1. Someone signs in who has never worked"
T=$(login "$NEW_PHONE" "Signup Script")
curl -sS "$API/workers/me" -H "authorization: Bearer $T" \
  | python3 -c "import sys,json;print('  /workers/me ->', json.load(sys.stdin))"
curl -sS "$API/auth/me" -H "authorization: Bearer $T" | j "['roles']" | sed 's/^/  roles: /'

step "1b. They register — citizenship document and home — and an admin approves"
# Nobody hires or works until an administrator has checked who they are.
REG_FILE=$(mktemp -t kazi-reg).png
printf '\x89PNG\r\n\x1a\n' > "$REG_FILE"
head -c 512 /dev/zero >> "$REG_FILE"
REG_DOC=$(curl -sS -X POST "$API/media" -H "authorization: Bearer $T" \
  -F "kind=verification_document" -F "file=@$REG_FILE" | j "['id']")
rm -f "$REG_FILE"
curl -sS -X POST "$API/me/registration" -H "authorization: Bearer $T" -H 'content-type: application/json' -d "{
    \"intent\":\"work\",\"document_type\":\"national_id\",\"document_media_id\":\"$REG_DOC\",
    \"lat\":-6.7719,\"lng\":39.2652,\"gps_lat\":-6.7720,\"gps_lng\":39.2650,\"accuracy_m\":12}" \
  | j "['identity_status']" | sed 's/^/  registration: /'
ADMIN=$(curl -sS -X POST "$API/auth/password" -H 'content-type: application/json' \
  -d '{"email":"neema@kazi.co.tz","password":"kazi-admin-2026"}' | j "['access_token']")
ME_ID=$(curl -sS "$API/auth/me" -H "authorization: Bearer $T" | j "['id']")
REG_ID=$(curl -sS "$API/admin/registrations?status=pending" -H "authorization: Bearer $ADMIN" \
  | python3 -c "import sys,json;print(next(r['id'] for r in json.load(sys.stdin) if r['user_id']=='$ME_ID'))")
curl -sS -X POST "$API/admin/registrations/$REG_ID/approve" -H "authorization: Bearer $ADMIN" \
  | j "['status']" | sed 's/^/  admin decision: /'

# Whatever happens below, close the test account and its job on the way out,
# so repeated runs do not fill the worker directory with copies of it.
cleanup() {
  [ -n "${JOB:-}" ] && curl -sS -o /dev/null -X POST "$API/jobs/$JOB/cancel" -H "authorization: Bearer ${CUST:-}" \
    -H 'content-type: application/json' -d '{"reason":"Signup script cleaning up"}' || true
  curl -sS -o /dev/null -X DELETE "$API/admin/people/$ME_ID" -H "authorization: Bearer $ADMIN" || true
}
trap cleanup EXIT

step "2. They register what they do and where"
curl -sS -X POST "$API/workers/me/profile" -H "authorization: Bearer $T" \
  -H 'content-type: application/json' -d '{
    "headline":"Gardener with my own mower",
    "bio":"Ten years around Mikocheni.",
    "base_lat":-6.7719,"base_lng":39.2652,
    "service_radius_km":12,
    "service_slugs":["gardening","cleaning"]}' \
  | python3 -c "
import sys,json
d=json.load(sys.stdin)
print(f\"  {d['name']}: {', '.join(s['name_en'] for s in d['skills'])} — {d['availability']}\")
"

step "3. The worker role is granted by that call"
curl -sS "$API/auth/me" -H "authorization: Bearer $T" | j "['roles']" | sed 's/^/  roles: /'

step "4. They set a price"
curl -sS -X POST "$API/workers/me/prices" -H "authorization: Bearer $T" \
  -H 'content-type: application/json' \
  -d '{"service_slug":"gardening","label":"Cut a small lawn","amount":16000}' \
  | python3 -c "
import sys,json
d=json.load(sys.stdin)
print('  ' + ', '.join(f\"{p['label']} TSh {p['amount']:,}\" for p in d['price_items']))
"

step "5. They photograph an ID and ask to be verified — an agent decides"
# A reference is not a string a client can invent: it has to name an upload
# this account actually made, so the document is sent first and submitted second.
ID_FILE=$(mktemp -t kazi-id).png
printf '\x89PNG\r\n\x1a\n' > "$ID_FILE"
head -c 512 /dev/zero >> "$ID_FILE"
DOC=$(curl -sS -X POST "$API/media" -H "authorization: Bearer $T" \
  -F "kind=verification_document" -F "file=@$ID_FILE" | j "['id']")
rm -f "$ID_FILE"
echo "  uploaded document $DOC"
curl -sS -X POST "$API/workers/me/verification" -H "authorization: Bearer $T" \
  -H 'content-type: application/json' \
  -d "{\"level\":\"identity_verified\",\"document_refs\":[\"$DOC\"]}" \
  | python3 -c "import sys,json;d=json.load(sys.stdin);print(f\"  request {d['status']} at level {d['level']}, {len(d['documents'])} document(s) attached\")"

# And another worker submitting that same document is refused: holding the id
# is not the same as having uploaded what it names.
OTHER=$(login "+255712000001" "Amina Mwakalinga")
curl -sS -X POST "$API/workers/me/verification" -H "authorization: Bearer $OTHER" \
  -H 'content-type: application/json' \
  -d "{\"level\":\"identity_verified\",\"document_refs\":[\"$DOC\"]}" \
  | python3 -c "import sys,json;print('  another worker submitting it:', json.load(sys.stdin)['detail'])"
curl -sS "$API/workers/me" -H "authorization: Bearer $T" \
  | python3 -c "import sys,json;print('  verification now:', json.load(sys.stdin)['verification'])"

step "6. They go on duty"
curl -sS -X PATCH "$API/workers/me/availability" -H "authorization: Bearer $T" \
  -H 'content-type: application/json' -d '{"availability":"available"}' \
  | python3 -c "import sys,json;print('  availability:', json.load(sys.stdin)['availability'])"

step "7. A real job now ranks them"
CUST=$(login "+255712345678" "Fatma Hamad")
ADDR=$(curl -sS "$API/me/addresses" -H "authorization: Bearer $CUST" | j "[0]['id']")
JOB=$(curl -sS -X POST "$API/jobs" -H "authorization: Bearer $CUST" -H 'content-type: application/json' -d "{
    \"description\":\"Cut the grass at the back.\",
    \"service_slug\":\"gardening\",\"task\":\"Grass cutting\",
    \"estimated_duration\":\"2 hours\",\"budget_min\":15000,\"budget_max\":25000,
    \"address_id\":\"$ADDR\",\"mode\":\"bid\",
    \"scheduled_for\":\"2026-09-10T09:00:00Z\"}" | j "['id']")
curl -sS "$API/jobs/$JOB/matches" -H "authorization: Bearer $CUST" | python3 -c "
import sys,json
rows=json.load(sys.stdin)
mine=[w for w in rows if w['name']=='Signup Script']
print(f'  {len(rows)} candidate(s); the new worker is ranked: ' + ('yes' if mine else 'NO'))
for w in mine: print(f\"    {w['name']} {w['distance_km']} km  TSh {w['quoted_price']:,}\")
"

step "8. And the job is on their board"
curl -sS "$API/jobs/open" -H "authorization: Bearer $T" \
  | python3 -c "import sys,json;print(f'  {len(json.load(sys.stdin))} open job(s) matching their skills')"

printf '\n\033[1;32mworker signup ok\033[0m\n'
