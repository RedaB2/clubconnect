begin;
set local plpgsql.check_asserts=on;
do $test$
declare
    owner uuid:=gen_random_uuid(); admin uuid:=gen_random_uuid(); board uuid:=gen_random_uuid(); a uuid:=gen_random_uuid(); outsider uuid:=gen_random_uuid();
    person uuid; c text:=gen_random_uuid()::text; other text:=gen_random_uuid()::text; info jsonb; list jsonb;
    eid uuid:=gen_random_uuid(); empty uuid:=gen_random_uuid(); fn text; yr int:=extract(year from now())::int+2;
begin
    foreach person in array array[owner,admin,board,a,outsider] loop
        insert into auth.users(id,email,email_confirmed_at,raw_app_meta_data)
            values(person,person||'@usc.edu',now(),'{"provider":"email"}');
    end loop;
    info:=jsonb_build_object('name','Owner','graduationTerm','fall','graduationYear',yr,'classStanding','junior');
    set local role authenticated;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',owner,'role','authenticated')::text,true);
    perform public.create_campus_club(c::uuid,'Community',info);
    perform set_config('request.jwt.claims',jsonb_build_object('sub',outsider,'role','authenticated')::text,true);
    perform public.create_campus_club(other::uuid,'Another club',info);
    foreach person in array array[admin,board,a] loop
        perform set_config('request.jwt.claims',jsonb_build_object('sub',person,'role','authenticated')::text,true);
        perform public.enroll_student(c,case person when a then 'Member 9' when board then 'Member 10' else 'Admin' end,'fall',yr,'junior');
    end loop;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',owner,'role','authenticated')::text,true);
    perform public.set_club_admin(c,admin,true);
    perform public.set_club_eboard(c,board,true);
    assert public.snapshot(c)->'attendance'='[]'::jsonb;
    foreach person in array array[eid,empty] loop
        perform public.save_event(jsonb_build_object('id',person,'title','Tea','summary','','location','Hall','category','Social',
            'startsAt',now()+interval '5 minutes','endsAt',now()+interval '2 hours'),c);
    end loop;
    foreach person in array array[a,board,admin] loop
        perform set_config('request.jwt.claims',jsonb_build_object('sub',person,'role','authenticated')::text,true);
        perform public.set_rsvp(eid,true,c);
    end loop;
    reset role;
    update club_private.tickets t set "checkedIn"=true where t.owner=a and t."eventID"=eid;
    set local role authenticated;

    -- The owner and admins see names in directory order and the same totals.
    foreach person in array array[owner,admin] loop
        perform set_config('request.jwt.claims',jsonb_build_object('sub',person,'role','authenticated')::text,true);
        list:=public.event_attendees(c,eid);
        assert list=jsonb_build_array(jsonb_build_object('id',admin,'name','Admin','checkedIn',false),
            jsonb_build_object('id',a,'name','Member 9','checkedIn',true),jsonb_build_object('id',board,'name','Member 10','checkedIn',false));
        assert public.event_attendees(c,empty)='[]'::jsonb;
        assert public.snapshot(c)->'attendance'=jsonb_build_array(jsonb_build_object('eventID',eid,'going',3,'checkedIn',1));
    end loop;
    perform public.set_rsvp(eid,false,c);
    assert jsonb_array_length(public.event_attendees(c,eid))=2,'Someone who cancels leaves the list';

    -- Nobody else does, and an event only answers through its own club.
    foreach person in array array[a,board,outsider] loop
        perform set_config('request.jwt.claims',jsonb_build_object('sub',person,'role','authenticated')::text,true);
        begin
            perform public.event_attendees(c,eid);
            assert false,'Listed attendees without the role';
        exception when insufficient_privilege then null; end;
    end loop;
    begin
        perform public.event_attendees(other,eid);
        assert false,'Reached another club’s event';
    exception when invalid_parameter_value then null; end;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',board,'role','authenticated')::text,true);
    assert public.snapshot(c)->'attendance'='null'::jsonb;
    perform set_config('request.jwt.claims','',true);
    begin
        perform public.event_attendees(c,eid);
        assert false,'Accepted a caller without an account';
    exception when insufficient_privilege or invalid_authorization_specification then null; end;
    reset role;
    foreach fn in array array['public','club_private'] loop
        assert not has_function_privilege('anon',fn||'.event_attendees(text,uuid)','execute');
    end loop;
end $test$;
rollback;
