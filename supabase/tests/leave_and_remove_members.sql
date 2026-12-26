begin;
set local plpgsql.check_asserts=on;
do $test$
declare
    owner uuid:=gen_random_uuid(); admin uuid:=gen_random_uuid(); second_admin uuid:=gen_random_uuid(); board uuid:=gen_random_uuid();
    a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); outsider uuid:=gen_random_uuid(); alum uuid:=gen_random_uuid();
    person uuid; c text:=gen_random_uuid()::text; other text:=gen_random_uuid()::text; info jsonb; app jsonb; fn text;
    eid uuid:=gen_random_uuid(); pid uuid:=gen_random_uuid(); post uuid:=gen_random_uuid();
    yr int:=extract(year from now())::int+2;
begin
    foreach person in array array[owner,admin,second_admin,board,a,b,outsider,alum] loop
        insert into auth.users(id,email,email_confirmed_at,raw_app_meta_data)
            values(person,person||case when person=alum then '@example.org' else '@usc.edu' end,now(),'{"provider":"email"}');
    end loop;
    info:=jsonb_build_object('name','Owner','graduationTerm','fall','graduationYear',yr,'classStanding','junior');
    set local role authenticated;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',owner,'role','authenticated')::text,true);
    perform public.create_campus_club(c::uuid,'Community',info);
    perform set_config('request.jwt.claims',jsonb_build_object('sub',outsider,'role','authenticated')::text,true);
    perform public.create_campus_club(other::uuid,'Another club',info);
    foreach person in array array[admin,second_admin,board,a,b] loop
        perform set_config('request.jwt.claims',jsonb_build_object('sub',person,'role','authenticated')::text,true);
        perform public.enroll_student(c,case person when a then 'Ada' when b then 'Basil' else 'Member' end,'fall',yr,'junior');
    end loop;
    perform public.join_additional(other);
    perform set_config('request.jwt.claims',jsonb_build_object('sub',alum,'role','authenticated')::text,true);
    perform public.save_alumni_profile('{"name":"Alma","graduationTerm":"spring","graduationYear":2005}');
    perform public.request_alumni_membership(c,'Hello');
    perform set_config('request.jwt.claims',jsonb_build_object('sub',owner,'role','authenticated')::text,true);
    app:=public.review_alumni_applications(c)->0;
    perform public.decide_alumni_application(c,(app->>'id')::uuid,true);
    perform public.set_club_admin(c,admin,true);
    perform public.set_club_admin(c,second_admin,true);
    perform public.set_club_eboard(c,board,true);
    perform public.save_event(jsonb_build_object('id',eid,'title','Tea','summary','','location','Hall','category','Social',
        'startsAt',now()+interval '1 day','endsAt',now()+interval '2 days'),c);
    perform public.publish_poll(c,pid,'When?',array['Tue','Wed'],3);

    -- Ada takes part, then leaves. Only what belongs to that membership goes.
    perform set_config('request.jwt.claims',jsonb_build_object('sub',a,'role','authenticated')::text,true);
    perform public.set_rsvp(eid,true,c);
    perform public.vote_poll(c,pid,0);
    perform public.send_community_message(c,post,'Hello');
    perform public.send_message(c,b,gen_random_uuid(),'Hi Basil');
    perform set_config('request.jwt.claims',jsonb_build_object('sub',b,'role','authenticated')::text,true);
    perform public.report_post(c,'message',post);
    perform set_config('request.jwt.claims',jsonb_build_object('sub',a,'role','authenticated')::text,true);
    begin
        perform public.leave_club(other);
        assert false,'Left a club they aren’t in';
    exception when insufficient_privilege then null; end;
    perform public.leave_club(c);
    begin
        perform public.snapshot(c);
        assert false,'Still reads the club after leaving';
    exception when insufficient_privilege then null; end;
    begin
        perform public.leave_club(c);
        assert false,'Left twice';
    exception when insufficient_privilege then null; end;
    reset role;
    assert not exists(select from club_private.members where club_id=c and id=a) and not exists(select from club_private.tickets t where t.owner=a)
        and not exists(select from club_private.poll_votes where member_id=a) and not exists(select from club_private.messages where sender=a)
        and not exists(select from club_private.community_messages where sender=a) and not exists(select from club_private.member_removals);
    assert (select content='Hello' and author=a from club_private.content_reports where post_id=post),'A report outlives the membership';
    set local role authenticated;
    perform public.enroll_student(c,'Ada','fall',yr,'junior');

    -- The owner hands over first. An offer to someone who leaves disappears.
    perform set_config('request.jwt.claims',jsonb_build_object('sub',owner,'role','authenticated')::text,true);
    begin
        perform public.leave_club(c);
        assert false,'The owner left the club without one';
    exception when invalid_parameter_value then null; end;
    perform public.invite_club_owner(c,a);
    perform set_config('request.jwt.claims',jsonb_build_object('sub',a,'role','authenticated')::text,true);
    perform public.leave_club(c);
    perform public.enroll_student(c,'Ada','fall',yr,'junior');
    perform set_config('request.jwt.claims',jsonb_build_object('sub',owner,'role','authenticated')::text,true);
    assert public.club_governance(c)->'pendingTransfer'='null'::jsonb;

    -- Members, e-board and other clubs' owners can't remove anyone or see who was removed.
    foreach person in array array[b,board,outsider,alum] loop
        perform set_config('request.jwt.claims',jsonb_build_object('sub',person,'role','authenticated')::text,true);
        begin
            perform public.remove_member(c,a);
            assert false,'Removed someone without the role';
        exception when insufficient_privilege then null; end;
        begin
            perform public.removed_members(c);
            assert false,'Listed removed people without the role';
        exception when insufficient_privilege then null; end;
        begin
            perform public.readmit_member(c,a);
            assert false,'Readmitted someone without the role';
        exception when insufficient_privilege then null; end;
    end loop;

    -- An admin can remove members and e-board, not the owner, another admin or themselves.
    perform set_config('request.jwt.claims',jsonb_build_object('sub',admin,'role','authenticated')::text,true);
    foreach person in array array[owner,second_admin] loop
        begin
            perform public.remove_member(c,person);
            assert false,'An admin removed a leader';
        exception when insufficient_privilege then null; end;
    end loop;
    begin
        perform public.remove_member(c,admin);
        assert false,'Removed themselves';
    exception when invalid_parameter_value then null; end;
    perform public.remove_member(c,b);
    perform public.remove_member(c,b);
    perform public.remove_member(c,board);
    perform public.remove_member(c,outsider);
    assert public.removed_members(c) @> jsonb_build_array(jsonb_build_object('id',b,'name','Basil')) and jsonb_array_length(public.removed_members(c))=2;
    assert public.club_governance(c)->'eBoardIDs'='[]'::jsonb;
    assert public.snapshot(c)->>'ownerID'=owner::text and public.snapshot(c)->'adminIDs'=jsonb_build_array(admin,second_admin);

    -- Basil is out of this club only, and can't walk back in either way.
    perform set_config('request.jwt.claims',jsonb_build_object('sub',b,'role','authenticated')::text,true);
    assert public.snapshot(other)->>'myID'=b::text;
    foreach fn in array array[format('select public.join_additional(%L)',c),
            format('select public.enroll_student(%L,%L,%L,%s,%L)',c,'Basil','fall',yr,'junior')] loop
        begin
            execute fn;
            assert false,'A removed person came back';
        exception when insufficient_privilege then assert sqlerrm like 'An organizer removed you%'; end;
    end loop;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',admin,'role','authenticated')::text,true);
    perform public.readmit_member(c,b);
    perform public.readmit_member(c,b);
    assert jsonb_array_length(public.removed_members(c))=1;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',b,'role','authenticated')::text,true);
    perform public.join_additional(c);

    -- An alum who is removed or leaves can ask again, and an organizer decides.
    perform set_config('request.jwt.claims',jsonb_build_object('sub',admin,'role','authenticated')::text,true);
    perform public.remove_member(c,alum);
    assert jsonb_array_length(public.removed_members(c))=1,'Their request already needs approval';
    perform set_config('request.jwt.claims',jsonb_build_object('sub',alum,'role','authenticated')::text,true);
    assert public.alumni_workspace()->'applications'->0->>'status'='declined';
    begin
        perform public.snapshot(c);
        assert false,'A removed alum still reads the club';
    exception when insufficient_privilege then null; end;
    perform public.request_alumni_membership(c,'Again');
    perform set_config('request.jwt.claims',jsonb_build_object('sub',admin,'role','authenticated')::text,true);
    app:=public.review_alumni_applications(c)->0;
    assert app->>'status'='pending';
    perform public.decide_alumni_application(c,(app->>'id')::uuid,true);
    perform set_config('request.jwt.claims',jsonb_build_object('sub',alum,'role','authenticated')::text,true);
    perform public.leave_club(c);
    assert public.alumni_workspace()->'applications'->0->>'status'='withdrawn';
    perform public.request_alumni_membership(c,'Once more');
    assert public.alumni_workspace()->'applications'->0->>'status'='pending';

    -- The owner can remove an admin. A former admin who comes back is a plain member.
    perform set_config('request.jwt.claims',jsonb_build_object('sub',owner,'role','authenticated')::text,true);
    perform public.remove_member(c,second_admin);
    perform public.readmit_member(c,second_admin);
    perform set_config('request.jwt.claims',jsonb_build_object('sub',second_admin,'role','authenticated')::text,true);
    perform public.enroll_student(c,'Member','fall',yr,'junior');
    assert public.snapshot(c)->>'role'='member';

    begin
        perform 1 from club_private.member_removals;
        assert false,'Members can read removals';
    exception when insufficient_privilege then null; end;
    perform set_config('request.jwt.claims','',true);
    foreach fn in array array[format('select public.leave_club(%L)',c),format('select public.remove_member(%L,%L)',c,a),
            format('select public.removed_members(%L)',c),format('select public.readmit_member(%L,%L)',c,b)] loop
        begin
            execute fn;
            assert false,'Accepted a caller without an account';
        exception when insufficient_privilege or invalid_authorization_specification then null; end;
    end loop;
    reset role;
    foreach fn in array array['public','club_private'] loop
        assert not has_function_privilege('anon',fn||'.leave_club(text)','execute');
        assert not has_function_privilege('anon',fn||'.remove_member(text,uuid)','execute');
        assert not has_function_privilege('anon',fn||'.removed_members(text)','execute');
        assert not has_function_privilege('anon',fn||'.readmit_member(text,uuid)','execute');
    end loop;
    assert not has_function_privilege('authenticated','club_private.end_membership(text,uuid,text)','execute');
    -- Accounts and clubs still delete cleanly.
    delete from auth.users where id in (board,admin);
    delete from club_private.clubs where id=c;
    assert not exists(select from club_private.member_removals where club_id=c);
end $test$;
rollback;
