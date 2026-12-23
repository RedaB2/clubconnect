begin;
set local plpgsql.check_asserts=on;
do $test$
declare
    owner uuid:=gen_random_uuid(); admin uuid:=gen_random_uuid(); board uuid:=gen_random_uuid();
    a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); outsider uuid:=gen_random_uuid();
    person uuid; c text:=gen_random_uuid()::text; other text:=gen_random_uuid()::text;
    sid uuid:=gen_random_uuid(); jobs jsonb; page jsonb; item text; code text; info jsonb;
    own_msg uuid:=gen_random_uuid(); a_msg uuid:=gen_random_uuid(); pid uuid:=gen_random_uuid(); post uuid:=gen_random_uuid();
    alum uuid:=gen_random_uuid(); dm uuid:=gen_random_uuid(); application uuid; before jsonb;
    oldest uuid; signals bigint; targets jsonb; fn text;
begin
    foreach person in array array[owner,admin,board,a,b,outsider] loop
        insert into auth.users(id,email,email_confirmed_at,raw_app_meta_data)
            values(person,person||'@usc.edu',now(),'{"provider":"email"}');
    end loop;
    insert into auth.users(id,email,email_confirmed_at,raw_app_meta_data)
        values(alum,alum||'@example.org',now(),'{"provider":"email"}');
    insert into auth.sessions(id,user_id,created_at,updated_at) values(sid,b,now(),now());
    info:=jsonb_build_object('name','Owner','graduationTerm','fall','graduationYear',extract(year from now())::int+2,'classStanding','junior');
    set local role authenticated;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',owner,'role','authenticated')::text,true);
    perform public.create_campus_club(c::uuid,'Community',info);
    perform set_config('request.jwt.claims',jsonb_build_object('sub',outsider,'role','authenticated')::text,true);
    perform public.create_campus_club(other::uuid,'Another club',info);
    foreach person in array array[admin,board,a,b] loop
        perform set_config('request.jwt.claims',jsonb_build_object('sub',person,'role','authenticated')::text,true);
        perform public.enroll_student(c,'Member','fall',extract(year from now())::int+2,'junior');
    end loop;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',owner,'role','authenticated')::text,true);
    reset role;
    insert into club_private.alumni_profiles(id,name,"graduationTerm","graduationYear") values(alum,'Alum','spring',2005);
    set local role authenticated;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',alum,'role','authenticated')::text,true);
    perform public.request_alumni_membership(c,'Hello');
    reset role;
    select id into strict application from club_private.alumni_applications where club_id=c and applicant=alum;
    set local role authenticated;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',owner,'role','authenticated')::text,true);
    perform public.decide_alumni_application(c,application,true);
    perform public.set_club_admin(c,admin,true);
    perform public.set_club_eboard(c,board,true);
    perform public.publish_poll(c,pid,'When?',array['Tue','Wed'],3);
    assert (public.club_polls(c)->0->>'mine')::boolean;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',b,'session_id',sid,'role','authenticated')::text,true);
    perform public.update_push_device(gen_random_uuid(),repeat('b',64),true);
    perform public.send_community_message(c,own_msg,'Mine to delete');
    perform public.vote_poll(c,pid,1);
    perform set_config('request.jwt.claims',jsonb_build_object('sub',a,'role','authenticated')::text,true);
    perform public.send_community_message(c,a_msg,'Something rude');
    perform set_config('request.jwt.claims',jsonb_build_object('sub',owner,'role','authenticated')::text,true);
    perform public.publish_announcement(c,post,'Screening','Doors open at six.');
    assert (public.announcement_board(c)->'posts'->0->>'mine')::boolean;
    targets:=jsonb_build_object('message',a_msg,'poll',pid,'announcement',post);

    -- Plain members can report other people's posts and can't delete them.
    perform set_config('request.jwt.claims',jsonb_build_object('sub',b,'session_id',sid,'role','authenticated')::text,true);
    assert not (public.club_polls(c)->0->>'mine')::boolean;
    assert not (public.announcement_board(c)->'posts'->0->>'mine')::boolean;
    foreach item in array array['message','poll','announcement'] loop
        begin
            perform public.delete_post(c,item,(targets->>item)::uuid);
            assert false,'A plain member deleted someone else’s '||item;
        exception when insufficient_privilege then null; end;
        perform public.report_post(c,item,(targets->>item)::uuid);
        perform public.report_post(c,item,(targets->>item)::uuid);
        begin
            perform public.report_post(c,item,gen_random_uuid());
            assert false,'Reported a missing '||item;
        exception when invalid_parameter_value then null; end;
        begin
            perform public.report_post(other,item,(targets->>item)::uuid);
            assert false,'Reported into a club without membership';
        exception when insufficient_privilege then null; end;
    end loop;
    -- Students and approved alumni can neither publish nor delete updates.
    foreach person in array array[b,alum] loop
        perform set_config('request.jwt.claims',jsonb_build_object('sub',person,'role','authenticated')::text,true);
        begin
            perform public.publish_poll(c,gen_random_uuid(),'Mine?',array['Yes','No'],1);
            assert false,'A plain member published a poll';
        exception when insufficient_privilege then null; end;
        begin
            perform public.publish_announcement(c,gen_random_uuid(),'Mine','Hello');
            assert false,'A plain member published an announcement';
        exception when insufficient_privilege then null; end;
        foreach item in array array['message','poll','announcement'] loop
            begin
                perform public.delete_post(c,item,(targets->>item)::uuid);
                assert false,'A student or alum deleted someone else’s '||item;
            exception when insufficient_privilege then null; end;
        end loop;
    end loop;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',b,'session_id',sid,'role','authenticated')::text,true);
    begin
        perform public.report_post(c,'message',own_msg);
        assert false,'Reported their own message';
    exception when invalid_parameter_value then null; end;
    begin
        perform public.report_post(c,'event',a_msg);
        assert false,'Accepted an unknown kind';
    exception when invalid_parameter_value then null; end;
    begin
        perform public.report_post(c,null,a_msg);
        assert false,'Accepted a missing kind';
    exception when invalid_parameter_value then null; end;
    begin
        perform 1 from club_private.content_reports;
        assert false,'Members can read reports';
    exception when insufficient_privilege then null; end;

    -- The leader of a different club has no access here, whichever club ID they send.
    perform set_config('request.jwt.claims',jsonb_build_object('sub',outsider,'role','authenticated')::text,true);
    foreach item in array array['message','poll','announcement'] loop
        foreach fn in array array['delete_post','report_post'] loop
            foreach code in array array[c,other] loop
                begin
                    execute format('select public.%I($1,$2,$3)',fn) using code,item,(targets->>item)::uuid;
                    assert code=other and fn='delete_post','Another club reached this '||item;
                exception when insufficient_privilege or invalid_parameter_value then null; end;
            end loop;
        end loop;
    end loop;

    -- No identity, even with the app's role.
    perform set_config('request.jwt.claims','',true);
    foreach fn in array array['delete_post','report_post'] loop
        begin
            execute format('select public.%I($1,$2,$3)',fn) using c,'message',a_msg;
            assert false,'Accepted a caller without an account';
        exception when insufficient_privilege or invalid_authorization_specification then null; end;
    end loop;
    reset role;
    assert not has_function_privilege('anon','public.delete_post(text,text,uuid)','execute');
    assert not has_function_privilege('anon','public.report_post(text,text,uuid)','execute');
    assert not has_function_privilege('anon','club_private.delete_post(text,text,uuid)','execute');
    assert not has_function_privilege('anon','club_private.report_post(text,text,uuid)','execute');
    assert (select count(*) from club_private.community_messages where club_id=c)=2
        and not exists(select from club_private.community_messages where club_id=c and removed_by is not null)
        and exists(select from club_private.polls where id=pid) and exists(select from club_private.announcements where id=post);
    assert (select count(*) from club_private.content_reports where club_id=c)=3,'One report per person and post';
    assert (select content='Something rude' and author=a and reporter=b from club_private.content_reports where post_id=a_msg);
    assert (select content=E'When?\n- Tue\n- Wed' and author=owner from club_private.content_reports where post_id=pid);
    assert (select content=E'Screening\n\nDoors open at six.' and author=owner from club_private.content_reports where post_id=post);

    -- A sender's removal keeps the message's place, sender and time, and nothing else.
    select count(*) into signals from realtime.messages where topic='club-chat:'||c;
    set local role authenticated;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',b,'session_id',sid,'role','authenticated')::text,true);
    before:=public.community_chat_history(c);
    assert before->0->>'id'=own_msg::text and before->0->'removedBy'='null'::jsonb;
    perform public.delete_post(c,'message',own_msg);
    perform public.delete_post(c,'message',own_msg);
    page:=public.community_chat_history(c);
    assert page->0=before->0||'{"body":"Message removed","removedBy":"sender"}'::jsonb and page->1=before->1;
    assert public.send_community_message(c,own_msg,'Mine to delete')=page->0,'An outbox retry gets the removed message back';
    assert public.community_chat_history(c)=page,'A retry does not restore it';
    -- Removing the latest message keeps the time that orders the inbox.
    perform set_config('request.jwt.claims',jsonb_build_object('sub',admin,'role','authenticated')::text,true);
    begin
        perform public.report_post(c,'message',own_msg);
        assert false,'Reported a removed message';
    exception when invalid_parameter_value then null; end;
    before:=public.community_chat_previews(c)->0;
    assert before->>'id'=a_msg::text;
    perform public.delete_post(c,'message',a_msg);
    assert public.community_chat_previews(c)->0=before||'{"body":"Removed by the board","removedBy":"board"}'::jsonb;
    -- Whoever got there first is the one the trace describes.
    perform set_config('request.jwt.claims',jsonb_build_object('sub',a,'role','authenticated')::text,true);
    perform public.delete_post(c,'message',a_msg);
    assert public.community_chat_history(c)->1->>'removedBy'='board';
    begin
        perform public.send_community_message(c,own_msg,'Something else');
        assert false,'Another member reused a removed message';
    exception when invalid_parameter_value then null; end;
    -- Private messages stay out of reach, also for the owner.
    perform public.send_message(c,b,dm,'Just between us');
    perform set_config('request.jwt.claims',jsonb_build_object('sub',owner,'role','authenticated')::text,true);
    perform public.delete_post(c,'message',dm);
    begin
        perform public.report_post(c,'message',dm);
        assert false,'Reached a private message';
    exception when invalid_parameter_value then null; end;
    reset role;
    assert (select body='Just between us' from club_private.messages where id=dm);
    assert not exists(select from club_private.community_messages where body in ('Mine to delete','Something rude'));
    assert (select count(*) from realtime.messages where topic='club-chat:'||c)=signals+2,'Each removal signals once';
    assert not exists(select from realtime.messages where topic='club-chat:'||c and payload<>'{}'::jsonb);

    -- Owner, admins and e-board can each delete any kind. Their own messages count as removed by the sender.
    foreach person in array array[owner,admin,board] loop
        targets:=jsonb_build_object('message',gen_random_uuid(),'poll',gen_random_uuid(),'announcement',gen_random_uuid());
        set local role authenticated;
        perform set_config('request.jwt.claims',jsonb_build_object('sub',a,'role','authenticated')::text,true);
        perform public.send_community_message(c,(targets->>'message')::uuid,'Off topic');
        perform set_config('request.jwt.claims',jsonb_build_object('sub',owner,'role','authenticated')::text,true);
        perform public.publish_poll(c,(targets->>'poll')::uuid,'Where?',array['Park','Cafe'],1);
        perform public.publish_announcement(c,(targets->>'announcement')::uuid,'Draft','Posted by mistake');
        perform set_config('request.jwt.claims',jsonb_build_object('sub',person,'role','authenticated')::text,true);
        foreach item in array array['message','poll','announcement'] loop
            perform public.delete_post(c,item,(targets->>item)::uuid);
        end loop;
        assert public.community_chat_previews(c)->0->>'removedBy'='board';
        page:=public.send_community_message(c,gen_random_uuid(),'From a leader');
        perform public.delete_post(c,'message',(page->>'id')::uuid);
        assert public.community_chat_previews(c)->0->>'removedBy'='sender';
        assert jsonb_array_length(public.club_polls(c))=1 and jsonb_array_length(public.announcement_board(c)->'posts')=1;
        reset role;
    end loop;

    -- Deleting takes the votes and any alert still waiting to be sent.
    assert exists(select from club_private.poll_votes where poll_id=pid);
    set local role authenticated;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',board,'role','authenticated')::text,true);
    perform public.delete_post(c,'poll',pid);
    perform public.delete_post(c,'announcement',post);
    assert public.club_polls(c)='[]'::jsonb and public.announcement_board(c)->'posts'='[]'::jsonb;
    perform public.delete_post(c,'poll',pid);
    begin
        perform public.vote_poll(c,pid,0);
        assert false,'Voted in a deleted poll';
    exception when invalid_parameter_value then null; end;
    reset role;
    assert not exists(select from club_private.poll_votes where poll_id=pid);
    set local role service_role;
    jobs:=public.take_announcement_pushes();
    assert jobs='[]'::jsonb,'A deleted announcement still sends its alert';
    reset role;
    assert (select count(*) from club_private.content_reports where club_id=c)=3,'Reports outlive the post';

    -- Losing the role ends the permission.
    set local role authenticated;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',owner,'role','authenticated')::text,true);
    perform public.set_club_eboard(c,board,false);
    perform set_config('request.jwt.claims',jsonb_build_object('sub',board,'role','authenticated')::text,true);
    begin
        perform public.delete_post(c,'message',a_msg);
        assert false,'A former e-board member deleted a message';
    exception when insufficient_privilege then null; end;

    -- Paging still works from a removed message.
    perform set_config('request.jwt.claims',jsonb_build_object('sub',a,'role','authenticated')::text,true);
    for i in 1..45 loop
        perform public.send_community_message(c,gen_random_uuid(),'Reply '||i);
    end loop;
    page:=public.community_chat_history(c);
    oldest:=(page->0->>'id')::uuid;
    before:=public.community_chat_history(c,oldest);
    assert jsonb_array_length(page)=40 and page->0->>'body'='Reply 6' and before->-1->>'body'='Reply 5';
    perform public.delete_post(c,'message',oldest);
    assert public.community_chat_history(c)->0->>'removedBy'='sender' and jsonb_array_length(public.community_chat_history(c))=40;
    assert public.community_chat_history(c,oldest)=before;
    reset role;

    -- Account deletion removes the person's messages and reports about them, and keeps reports they made.
    delete from auth.users where id=a;
    assert not exists(select from club_private.community_messages where sender=a);
    assert not exists(select from club_private.content_reports where post_id=a_msg);
    delete from auth.users where id=b;
    assert (select count(*) from club_private.content_reports where club_id=c and reporter is null)=2;
    -- A club still closes, along with everything posted in it.
    delete from club_private.clubs where id=c;
    assert not exists(select from club_private.content_reports where club_id=c);
end $test$;
rollback;
