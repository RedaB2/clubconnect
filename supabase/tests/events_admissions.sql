begin;
set local plpgsql.check_asserts = on;
do $test$
declare
    owner_id uuid := gen_random_uuid();
    member_id uuid := gen_random_uuid();
    newcomer uuid := gen_random_uuid();
    club_id text := gen_random_uuid()::text;
    event_id uuid := gen_random_uuid();
    person uuid;
    state jsonb;
    info jsonb;
    event_entry jsonb;
    ticket_code text;
    canceled text;
    rejected boolean;
begin
    foreach person in array array[owner_id,member_id,newcomer] loop
        insert into auth.users(id,email,email_confirmed_at,raw_app_meta_data)
        values(person,person::text||'@usc.edu',now(),'{"provider":"email"}');
    end loop;
    set local role authenticated;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',owner_id,'role','authenticated')::text,true);
    info := jsonb_build_object('name','Owner','graduationTerm','fall',
        'graduationYear',extract(year from now())::integer+2,'classStanding','junior');
    state := public.create_campus_club(club_id::uuid,'Fixture club',info);
    assert (state->'club'->>'admissionsOpen')::boolean is true;
    event_entry := jsonb_build_object('id',event_id,'title','Gathering','location','Campus',
        'startsAt',now()+interval '1 day','endsAt',now()+interval '1 day 2 hours','category','Social','summary','');
    state := public.save_event(event_entry,club_id);
    assert (state->'events'->0->>'postedAt')::timestamptz = now();
    state := public.save_club(state->'club'||'{"rules":"Ask before sharing."}',club_id);
    assert state->'club'->>'rules' = 'Ask before sharing.';
    state := public.save_club((state->'club')-'rules',club_id);
    assert state->'club'->>'rules' = 'Ask before sharing.', 'Older clients must preserve community rules';

    perform set_config('request.jwt.claims',jsonb_build_object('sub',member_id,'role','authenticated')::text,true);
    state := public.enroll_student(club_id,'Member','spring',extract(year from now())::integer+2,'junior');
    assert exists(select from jsonb_array_elements(public.club_catalog()) listing
        where listing->'club'->>'id'=club_id and listing->>'memberCount'='2' and not (listing->'club' ? 'rules'));
    state := public.set_rsvp(event_id,true,club_id);
    ticket_code := public.my_member_pass()->>'code';
    assert ticket_code is not null;
    rejected := false;
    begin perform public.cancel_event(club_id,event_id); exception when insufficient_privilege then rejected := true; end;
    assert rejected, 'A member cannot cancel an event';
    rejected := false;
    begin perform public.save_club(state->'club'||'{"admissionsOpen":false}',club_id); exception when insufficient_privilege then rejected := true; end;
    assert rejected, 'A member cannot change admissions';
    rejected := false;
    begin perform public.reopen_admissions(club_id); exception when insufficient_privilege then rejected := true; end;
    assert rejected, 'The exceptional admissions action requires ownership';

    perform set_config('request.jwt.claims',jsonb_build_object('sub',owner_id,'role','authenticated')::text,true);
    state := public.save_club(state->'club'||'{"admissionsOpen":false}',club_id);
    assert (state->'club'->>'admissionsOpen')::boolean is false;
    state := public.save_club((state->'club')-'admissionsOpen',club_id);
    assert (state->'club'->>'admissionsOpen')::boolean is false, 'An older client must preserve admissions';
    state := public.cancel_event(club_id,event_id);
    canceled := state->'events'->0->>'canceledAt';
    assert canceled is not null;
    assert public.cancel_event(club_id,event_id)->'events'->0->>'canceledAt'=canceled, 'Cancel is idempotent';
    rejected := false;
    begin perform public.event_member_status(club_id,event_id,ticket_code,true); exception when raise_exception then rejected := true; end;
    assert rejected, 'Existing tickets and Wallet codes cannot check in after cancellation';
    rejected := false;
    begin perform public.save_event(event_entry||'{"title":"Stale edit"}',club_id); exception when raise_exception then rejected := true; end;
    assert rejected, 'A stale edit cannot alter a canceled event';

    perform set_config('request.jwt.claims',jsonb_build_object('sub',member_id,'role','authenticated')::text,true);
    state := public.snapshot(club_id);
    assert public.my_member_pass()->>'code'=ticket_code and state->'events'->0->>'canceledAt'=canceled;
    rejected := false;
    begin perform public.set_rsvp(event_id,true,club_id); exception when raise_exception then rejected := true; end;
    assert rejected, 'A canceled event cannot accept an RSVP';

    perform set_config('request.jwt.claims',jsonb_build_object('sub',newcomer,'role','authenticated')::text,true);
    assert not exists(select from jsonb_array_elements(public.club_catalog()) listing where listing->'club'->>'id'=club_id);
    rejected := false;
    begin perform public.enroll_student(club_id,'New member','spring',extract(year from now())::integer+2,'junior');
    exception when insufficient_privilege then rejected := true; end;
    assert rejected, 'A new student cannot join a closed club';

    perform set_config('request.jwt.claims',jsonb_build_object('sub',owner_id,'role','authenticated')::text,true);
    -- Simulate the student owner graduating while admissions are closed.
    select m into info from jsonb_array_elements(public.snapshot(club_id)->'members') m where m->>'id'=owner_id::text;
    perform public.save_profile((info-'classStanding')||'{"graduationTerm":"fall","graduationYear":2005}',club_id);
    state := public.reopen_admissions(club_id);
    assert (state->'club'->>'admissionsOpen')::boolean is true, 'A graduated owner can recruit a successor';
    perform set_config('request.jwt.claims',jsonb_build_object('sub',newcomer,'role','authenticated')::text,true);
    state := public.enroll_student(club_id,'New member','spring',extract(year from now())::integer+2,'junior');
    assert state->>'myID'=newcomer::text;
    reset role;
end $test$;
rollback;
