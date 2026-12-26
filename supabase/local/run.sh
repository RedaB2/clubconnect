#!/bin/bash
# Runs a command with a throwaway database, a local stand-in for the hosted API, and the accounts that the
# account-backed UI tests need. Everything is on this Mac, fictional, and gone afterwards.
#   supabase/local/run.sh xcodebuild test -scheme CampuSync -destination 'platform=iOS Simulator,name=…' -only-testing:…
# Each test uses up its account, so start this again for another run. Needs Postgres 17 and Node.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$(dirname "$here")
[[ $# -gt 0 ]] || { echo "Usage: run.sh <command>"; exit 1; }
dbport=${DB_PORT:-55480}; port=${PORT:-55481}
work=$(mktemp -d); server=
unset PGSERVICE PGPASSWORD PGHOSTADDR PGDATABASE PGOPTIONS
export PGHOST=127.0.0.1 PGPORT=$dbport PGCONNECT_TIMEOUT=5
stop() { [[ -z $server ]] || { kill "$server"; wait "$server"; } 2>/dev/null || true; pg_ctl -D "$work/db" -m immediate stop >/dev/null 2>&1 || true; rm -rf "$work"; }
trap stop EXIT
initdb -D "$work/db" -U supabase_admin -A trust >/dev/null
pg_ctl -D "$work/db" -o "-p $dbport -c unix_socket_directories='' -c listen_addresses=127.0.0.1" -l "$work/log" -w start >/dev/null \
    || { echo "Could not start Postgres on port $dbport. Set DB_PORT to a free one."; exit 1; }
psql -X -q -v ON_ERROR_STOP=1 -U supabase_admin -d postgres -f "$root/rollout/local-stub.sql"
for f in "$root"/migrations/*.sql "$here/fixture.sql"; do
    psql -X -q -1 -v ON_ERROR_STOP=1 -U postgres -d postgres -f "$f" >/dev/null || { echo "FAILED: $f"; exit 1; }
done
node "$here/server.mjs" "$port" & server=$!
for _ in $(seq 50); do curl -s -o /dev/null "http://127.0.0.1:$port/" && break; sleep 0.1; done
kill -0 "$server" 2>/dev/null || { echo "Could not start the server on port $port. Set PORT to a free one."; exit 1; }

# Xcode passes on variables with this prefix to the tests, without the prefix.
give() { export "TEST_RUNNER_$1=$2"; }
give CC_ONBOARDING_PROJECT_URL "http://127.0.0.1:$port"
give CC_ONBOARDING_PUBLIC_KEY local
for role in CAMPUS:campus.fixture@usc.edu ALUMNI:alumni.fixture@example.com DELETION:deletion.fixture@usc.edu OWNER:owner.fixture@usc.edu; do
    give "CC_ONBOARDING_${role%%:*}_EMAIL" "${role#*:}"; give "CC_ONBOARDING_${role%%:*}_CODE" 123456
done
give CC_ONBOARDING_ALUMNI_CLUB fb000000-0000-4000-8000-000000000001
give CC_ONBOARDING_ALUMNI_SECOND_CLUB fb000000-0000-4000-8000-000000000002
give CC_ONBOARDING_REVIEW_TOKEN f0000000-0000-4000-8000-000000000004
give CC_TRANSFER_CLUB_ID fb000000-0000-4000-8000-000000000003
give CC_TRANSFER_CLUB_NAME "Transfer Fixture"
give CC_TRANSFER_OWNER_EMAIL president.fixture@usc.edu; give CC_TRANSFER_OWNER_CODE 123456; give CC_TRANSFER_OWNER_NAME "Priya Lang"
give CC_TRANSFER_RECIPIENT_EMAIL successor.fixture@usc.edu; give CC_TRANSFER_RECIPIENT_CODE 123456; give CC_TRANSFER_RECIPIENT_NAME "Sam Okafor"
"$@"
