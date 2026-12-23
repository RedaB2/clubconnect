begin;
set local plpgsql.check_asserts=on;
do $test$
declare
    owner_id uuid := gen_random_uuid();
    guest_id uuid := gen_random_uuid();
    other_id uuid := gen_random_uuid();
    club_a text := gen_random_uuid()::text;
    club_b text := gen_random_uuid()::text;
    event_a uuid := gen_random_uuid();
    event_b uuid := gen_random_uuid();
    person uuid;
    profile jsonb := jsonb_build_object('name','Organizer','graduationTerm','fall','graduationYear',extract(year from now())::int+2,'classStanding','junior');
    event jsonb := jsonb_build_object('title','Gathering','location','Campus','summary','','category','Social',
        'startsAt',now()+interval '1 day','endsAt',now()+interval '2 days');
    pass_code text;
    other_code text;
    denied boolean;
begin
    foreach person in array array[owner_id,guest_id,other_id] loop
        insert into auth.users(id,email,email_confirmed_at,raw_app_meta_data)
        values(person,person::text||'@usc.edu',now(),'{"provider":"email"}');
    end loop;
    assert not has_function_privilege('anon','public.my_member_pass()','execute');
    assert not has_table_privilege('authenticated','club_private.member_passes','select');
    set local role authenticated;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',owner_id)::text,true);
    perform public.create_campus_club(club_a::uuid,'First club',profile);
    perform public.create_campus_club(club_b::uuid,'Second club',null);
    perform public.save_event(event||jsonb_build_object('id',event_a),club_a);
    perform public.save_event(event||jsonb_build_object('id',event_b),club_b);

    perform set_config('request.jwt.claims',jsonb_build_object('sub',guest_id)::text,true);
    perform public.enroll_student(club_a,'Guest','fall',extract(year from now())::int+2,'junior');
    pass_code := public.my_member_pass()->>'code';
    assert pass_code ~ '^[0-9A-F]{16}$', 'Pass is available without an RSVP';
    assert not (public.snapshot(club_a)::text like '%'||pass_code||'%'), 'Roster snapshots do not leak member passes';
    perform public.join_additional(club_b);
    assert public.my_member_pass()->>'code'=pass_code, 'Joining a second club preserves the pass';
    perform public.set_rsvp(event_a,true,club_a);
    perform public.set_rsvp(event_b,true,club_b);
    assert public.my_member_pass()->>'code'=pass_code;
    perform public.set_rsvp(event_b,false,club_b);
    assert public.my_member_pass()->>'code'=pass_code, 'Canceling an RSVP preserves the pass';
    denied := false;
    begin perform public.event_member_status(club_a,event_a,pass_code,false);
    exception when insufficient_privilege then denied := true; end;
    assert denied, 'Only club organizers may perform a lookup';

    perform set_config('request.jwt.claims',jsonb_build_object('sub',other_id)::text,true);
    perform public.enroll_student(club_b,'Other member','fall',extract(year from now())::int+2,'junior');
    other_code := public.my_member_pass()->>'code';
    assert other_code<>pass_code;

    perform set_config('request.jwt.claims',jsonb_build_object('sub',owner_id)::text,true);
    denied := false;
    begin perform public.event_member_status(club_a,event_a,other_code,false);
    exception when raise_exception then denied := true; end;
    assert denied, 'The scanner cannot look up members of other clubs';
    denied := false;
    begin perform public.event_member_status(club_b,event_a,pass_code,true);
    exception when raise_exception then denied := true; end;
    assert denied, 'A scan must match the event and club';
    assert public.event_member_status(club_b,event_b,pass_code,true)->>'status'='noRSVP';
    assert public.event_member_status(club_a,event_a,pass_code,false)->>'status'='going';
    assert public.event_member_status(club_a,event_a,pass_code,true)->>'status'='checkedIn';
    assert public.event_member_status(club_a,event_a,pass_code,true)->>'status'='alreadyCheckedIn';
    perform set_config('request.jwt.claims',jsonb_build_object('sub',guest_id)::text,true);
    perform public.set_rsvp(event_b,true,club_b);
    perform set_config('request.jwt.claims',jsonb_build_object('sub',owner_id)::text,true);
    assert public.event_member_status(club_b,event_b,pass_code,true)->>'status'='checkedIn',
        'A single pass admits an RSVPed member to independent events across clubs';
    denied := false;
    begin perform public.check_in(event_b,'UPDATE-APP',club_b); exception when raise_exception then denied:=true; end;
    assert denied, 'Retired event tickets cannot admit members';
    reset role;
    update club_private.events set "startsAt"=now()-interval '4 hours',"endsAt"=now()-interval '2 hours' where id=event_a;
    set local role authenticated;
    assert public.event_member_status(club_a,event_a,pass_code,false)->>'status'='alreadyCheckedIn',
        'Organizers can finish attendance after the scheduled end';
    reset role;
    update club_private.events set "startsAt"=now()-interval '3 days',"endsAt"=now()-interval '25 hours' where id=event_a;
    set local role authenticated;
    denied := false;
    begin perform public.event_member_status(club_a,event_a,pass_code,false); exception when raise_exception then denied:=true; end;
    assert denied, 'Check-in closes a day after the event';
end $test$;
rollback;
