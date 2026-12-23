#!/bin/bash
# Rehearses upgrading an existing database on a throwaway local Postgres 17. Never connects anywhere else.
#   supabase/rollout/rehearse.sh <version of the last migration the database already has>
# Reports go to $OUT (default: a new temporary folder), including fingerprints to diff against hosted.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$(dirname "$here")
base=${1:?Usage: rehearse.sh <version of the last applied migration, e.g. 20261223040000>}; port=${PORT:-55470}; out=${OUT:-$(mktemp -d)}; mkdir -p "$out"
work=$(mktemp -d)
unset PGSERVICE PGPASSWORD PGHOSTADDR PGDATABASE PGOPTIONS
export PGHOST=127.0.0.1 PGPORT=$port PGCONNECT_TIMEOUT=5
initdb -D "$work/db" -U supabase_admin -A trust >/dev/null
pg_ctl -D "$work/db" -o "-p $port -c unix_socket_directories='' -c listen_addresses=127.0.0.1" -l "$work/log" -w start >/dev/null \
    || { rm -rf "$work"; echo "Could not start Postgres on port $port. Set PORT to a free one."; exit 1; }
trap 'pg_ctl -D "$work/db" -m immediate stop >/dev/null; rm -rf "$work"' EXIT
sql() { psql -X -q -v ON_ERROR_STOP=1 -U postgres -d postgres "$@"; }
say() { printf '\n== %s\n' "$1"; }
fail() { echo "FAILED: $1"; exit 1; }
# One checksum per table. Works in either database.
sums() { local t; for t in $(psql -XAt -U supabase_admin -d "$1" -c "select oid::regclass::text from pg_class where relkind='r' and relnamespace in ('club_private'::regnamespace,'auth'::regnamespace) order by 1"); do
    psql -XAt -U supabase_admin -d "$1" -c "select '$t',count(*),md5(coalesce(string_agg(md5(r::text),'' order by md5(r::text)),'')) from $t r"; done; }

psql -X -q -v ON_ERROR_STOP=1 -U supabase_admin -d postgres -f "$here/local-stub.sql"
pending=()
for f in "$root"/migrations/*.sql; do
    if [[ $(basename "$f") < "${base}_~" ]]; then sql -1 -f "$f" >/dev/null || fail "$f"; else pending+=("$f"); fi
done
[[ ${#pending[@]} -gt 0 ]] || fail "nothing is pending after $base"
say "Existing database: migrations through $base, fictional data"
sql -f "$here/seed.sql" >/dev/null
sql -c 'create table before_upgrade.read_log as select * from before_upgrade.reads()'
sql -At -F ': ' -c 'begin' -c 'select * from before_upgrade.writes()' -c 'rollback' > "$out/writes-before.txt"
sql -c "$(cat <<'Q'
do $$ declare t regclass; begin
    for t in select oid from pg_class where relkind='r' and relnamespace in ('club_private'::regnamespace,'auth'::regnamespace) loop
        execute format('create table before_upgrade.%I as table %s',replace(t::text,'.','__'),t);
    end loop; end $$;
create table before_upgrade.functions as select p.oid::regprocedure::text as signature,pg_get_function_result(p.oid) as result,
    pg_get_function_arguments(p.oid) as arguments,has_function_privilege('authenticated',p.oid,'execute') as member,has_function_privilege('anon',p.oid,'execute') as visitor
    from pg_proc p where pronamespace='public'::regnamespace;
Q
)"
sql -f "$here/fingerprint.sql" -A -F $'\t' -P footer=off > "$out/fingerprint-before.tsv"
sql -P footer=off -f "$here/preflight.sql" | tee "$out/preflight.txt"

say "Private copy: dump it, restore it into an empty database, compare"
pg_dump -U postgres -d postgres -Fc -n club_private -n auth -f "$work/copy.dump"
psql -X -q -U supabase_admin -d postgres -c 'create database restored template template0 owner postgres'
# The copy is of data. Its functions refer to public, so only complain if rows differ.
pg_restore -U supabase_admin -d restored --no-privileges "$work/copy.dump" 2> "$out/restore.log" || true
diff <(sums postgres) <(sums restored) && echo "ok  $(sums restored | wc -l | tr -d ' ') tables identical after a restore" || fail "the restored copy differs"

say "Applying ${#pending[@]} pending migrations, one transaction each"
for f in "${pending[@]}"; do
    start=$(date +%s%N); sql -1 -f "$f" >/dev/null || fail "$(basename "$f")"
    printf 'ok  %-58s %4d ms\n' "$(basename "$f")" $(( ($(date +%s%N)-start)/1000000 ))
done
sql -f "$here/fingerprint.sql" -A -F $'\t' -P footer=off > "$out/fingerprint-after.tsv"

say "Every earlier row, compared with its original columns"
sql -P footer=off -c "$(cat <<'Q'
create function before_upgrade.compare() returns table("table" text,rows bigint,changed bigint,unexplained bigint) language plpgsql as $$
declare t text; cols text; fixed text;
begin
    for t in select replace(tablename,'__','.') from pg_tables where schemaname='before_upgrade' and tablename like '%\_\_%' order by 1 loop
        select string_agg(quote_ident(attname),',' order by attnum),
            string_agg(case when attname='photoData' then 'case when length("photoData")%4=0 and "photoData" ~ ''^[A-Za-z0-9+/]*={0,2}$'' then "photoData" end' else quote_ident(attname) end,',' order by attnum)
            into cols,fixed from pg_attribute where attrelid=('before_upgrade.'||replace(t,'.','__'))::regclass and attnum>0;
        "table":=t;
        execute format('select count(*) from %s',t) into rows;
        execute format('select count(*) from (select %1$s from before_upgrade.%2$I except all select %1$s from %3$s) x',cols,replace(t,'.','__'),t) into changed;
        -- The only intended edit clears photos that no app version can decode. Anything else is unexplained.
        execute format('select count(*)+abs((select count(*) from before_upgrade.%1$I)-%2$s) from (select %3$s from before_upgrade.%1$I except all select %4$s from %5$s) x',replace(t,'.','__'),rows,fixed,cols,t) into unexplained;
        return next;
    end loop;
end $$;
select "table",rows,changed,case when changed=0 and unexplained=0 then '' when unexplained=0 then 'unreadable photos cleared' else 'UNEXPECTED' end as note from before_upgrade.compare();
Q
)"
[[ $(sql -At -c 'select count(*) from before_upgrade.compare() where unexplained<>0') == 0 ]] || fail "existing rows changed"

say "The installed app after the upgrade"
sql -At -c "$(cat <<'Q'
select case when count(*)=0 then 'ok  every earlier public function keeps its arguments, result and access' else 'FAILED: '||string_agg(signature,', ') end
    from before_upgrade.functions b where not exists(select from pg_proc p where p.oid=to_regprocedure(b.signature) and pg_get_function_result(p.oid)=b.result
    and pg_get_function_arguments(p.oid)=b.arguments and has_function_privilege('authenticated',p.oid,'execute')=b.member and has_function_privilege('anon',p.oid,'execute')=b.visitor);
with pairs as (select call,a.response as now,regexp_replace(b.response::text,'"photoData": "(not base64!|QUJDR|QUJD====)"','"photoData": null','g')::jsonb as was
    from before_upgrade.read_log b join before_upgrade.reads() a using(call))
select case when count(*) filter (where not coalesce(now @> was,false))=0 then 'ok  '||count(*)||' earlier reads still return everything they returned before'
    else 'FAILED: '||string_agg(call,'; ') filter (where not coalesce(now @> was,false)) end from pairs;
Q
)" | tee "$out/reads.txt"
grep -q FAILED "$out/reads.txt" && fail "an installed app read changed"
[[ $(grep -c '^ok' "$out/reads.txt") == 2 ]] || fail "the read comparison did not run"
sql -At -F ': ' -c 'begin' -c 'select * from before_upgrade.writes()' -c 'rollback' > "$out/writes-after.txt"
paste -d '|' "$out/writes-before.txt" "$out/writes-after.txt" | awk -F'|' '{split($1,a,": "); was=$1; now=$2; sub(/^[^:]*: /,"",was); sub(/^[^:]*: /,"",now);
    print (was==now ? "ok      " : "CHANGED ") a[1] ": " was (was==now ? "" : " -> " now)}'

say "Verification"
sql -P footer=off -f "$here/verify.sql" | tee "$out/verify.txt"
grep -q FAIL "$out/verify.txt" && fail "verification"
sql -c 'drop schema before_upgrade cascade' 2>/dev/null

say "Regression scripts on the upgraded database"
for f in "$root"/tests/*.sql; do sql -f "$f" >/dev/null && echo "ok  $(basename "$f")" || fail "$(basename "$f")"; done
printf '\nRehearsal finished. Reports: %s\n' "$out"
