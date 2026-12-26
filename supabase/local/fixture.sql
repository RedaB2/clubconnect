-- Fictional accounts for the UI tests that sign in to a real database. Used by run.sh only.
-- Everyone signs in with the code 123456.
create schema fixture;
insert into auth.users(id,email,email_confirmed_at,raw_app_meta_data) values
    ('f0000000-0000-4000-8000-000000000001','campus.fixture@usc.edu',now(),'{"provider":"email"}'),
    ('f0000000-0000-4000-8000-000000000002','alumni.fixture@example.com',now(),'{"provider":"email"}'),
    ('f0000000-0000-4000-8000-000000000003','deletion.fixture@usc.edu',now(),'{"provider":"email"}'),
    ('f0000000-0000-4000-8000-000000000004','owner.fixture@usc.edu',now(),'{"provider":"email"}'),
    ('f0000000-0000-4000-8000-000000000005','president.fixture@usc.edu',now(),'{"provider":"email"}'),
    ('f0000000-0000-4000-8000-000000000006','successor.fixture@usc.edu',now(),'{"provider":"email"}');
insert into auth.sessions(id,user_id,created_at) select gen_random_uuid(),id,now() from auth.users;

do $$
declare
    transfer constant text:='fb000000-0000-4000-8000-000000000003'; grad int:=extract(year from now())::int+2;
    profile jsonb:=jsonb_build_object('graduationTerm','spring','graduationYear',grad,'classStanding','junior');
begin
    perform set_config('request.jwt.claims','{"sub":"f0000000-0000-4000-8000-000000000004","role":"authenticated"}',true);
    perform public.create_campus_club('fb000000-0000-4000-8000-000000000001','Alumni UI Fixture',profile||'{"name":"Olive Reyes"}');
    perform public.create_campus_club('fb000000-0000-4000-8000-000000000002','Alumni UI Studio',null);
    perform set_config('request.jwt.claims','{"sub":"f0000000-0000-4000-8000-000000000005","role":"authenticated"}',true);
    perform public.create_campus_club(transfer::uuid,'Transfer Fixture',profile||'{"name":"Priya Lang"}');
    perform set_config('request.jwt.claims','{"sub":"f0000000-0000-4000-8000-000000000006","role":"authenticated"}',true);
    perform public.enroll_student(transfer,'Sam Okafor','spring',grad,'junior');
end $$;

-- What the hosted API does with a request: finds the function, reads its arguments by name, and turns a refusal into JSON.
create function fixture.call(name text,args jsonb) returns jsonb language plpgsql as $$
declare signature text; result jsonb;
begin
    select string_agg(format('%I => %s',a.name,case when a.type='jsonb'::regtype then format('$1->%L',a.name)
        when a.type='text[]'::regtype then format('array(select jsonb_array_elements_text($1->%L))',a.name)
        else format('($1->>%L)::%s',a.name,a.type::regtype) end),', ') into signature
    from pg_proc p cross join lateral unnest(p.proargnames,p.proargtypes::oid[]) a(name,type)
    where p.pronamespace='public'::regnamespace and p.proname=call.name and call.args ? a.name;
    if not exists(select from pg_proc where pronamespace='public'::regnamespace and proname=call.name) then
        return jsonb_build_object('status',404,'body',jsonb_build_object('message','No function with this name.'));
    end if;
    execute format('select to_jsonb(r) from public.%I(%s) r',name,coalesce(signature,'')) into result using args;
    return jsonb_build_object('status',200,'body',result);
exception when others then
    return jsonb_build_object('status',case when sqlstate='42501' then 403 else 400 end,
        'body',jsonb_build_object('code',sqlstate,'message',sqlerrm));
end $$;
grant usage on schema fixture to authenticated;
grant execute on function fixture.call to authenticated;
