begin;
set local plpgsql.check_asserts=on;
do $test$
declare
    owner uuid:=gen_random_uuid(); a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); outsider uuid:=gen_random_uuid();
    person uuid; c text:=gen_random_uuid()::text; second text:=gen_random_uuid()::text; other text:=gen_random_uuid()::text;
    info jsonb; first uuid:=gen_random_uuid(); reply uuid:=gen_random_uuid(); late uuid:=gen_random_uuid(); post uuid:=gen_random_uuid();
    fn text; page jsonb; cursor uuid;
begin
    foreach person in array array[owner,a,b,outsider] loop
        insert into auth.users(id,email,email_confirmed_at,raw_app_meta_data)
            values(person,person||'@usc.edu',now(),'{"provider":"email"}');
    end loop;
    info:=jsonb_build_object('name','Owner','graduationTerm','fall','graduationYear',extract(year from now())::int+2,'classStanding','junior');
    set local role authenticated;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',owner,'role','authenticated')::text,true);
    perform public.create_campus_club(c::uuid,'Community',info);
    perform public.create_campus_club(second::uuid,'Second',info);
    perform set_config('request.jwt.claims',jsonb_build_object('sub',outsider,'role','authenticated')::text,true);
    perform public.create_campus_club(other::uuid,'Another club',info);
    foreach person in array array[a,b] loop
        perform set_config('request.jwt.claims',jsonb_build_object('sub',person,'role','authenticated')::text,true);
        perform public.enroll_student(c,case person when a then 'Ada' else 'Basil' end,'fall',extract(year from now())::int+2,'junior');
        perform public.join_additional(second);
    end loop;

    -- Basil writes to Ada in both clubs and in the club chat.
    perform public.send_message(c,a,first,'You again');
    perform public.send_message(second,a,gen_random_uuid(),'Here too');
    perform public.send_community_message(c,post,'Something rude');
    perform set_config('request.jwt.claims',jsonb_build_object('sub',a,'role','authenticated')::text,true);
    perform public.send_message(c,b,reply,'Please stop');
    perform public.send_community_message(c,gen_random_uuid(),'Hello all');
    assert public.blocked_members()='[]'::jsonb and public.snapshot(c)->'blockedIDs'='[]'::jsonb;
    assert jsonb_array_length(public.account_message_inbox())=2 and jsonb_array_length(public.community_chat_history(c))=2;

    -- Reports of a direct message: only by someone in the conversation, never of your own words.
    perform public.report_post(c,'direct',first);
    perform public.report_post(c,'direct',first);
    begin
        perform public.report_post(c,'direct',reply);
        assert false,'Reported their own direct message';
    exception when invalid_parameter_value then null; end;
    begin
        perform public.report_post(second,'direct',first);
        assert false,'Reported a message under the wrong club';
    exception when invalid_parameter_value then null; end;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',owner,'role','authenticated')::text,true);
    begin
        perform public.report_post(c,'direct',first);
        assert false,'The owner reached a private message';
    exception when invalid_parameter_value then null; end;

    -- Reports of a profile keep the text and photo, and a changed profile can be reported again.
    perform set_config('request.jwt.claims',jsonb_build_object('sub',a,'role','authenticated')::text,true);
    begin
        perform public.report_post(c,'profile',a);
        assert false,'Reported their own profile';
    exception when invalid_parameter_value then null; end;
    begin
        perform public.report_post(c,'profile',outsider);
        assert false,'Reported someone from another club';
    exception when invalid_parameter_value then null; end;
    perform public.report_post(c,'profile',b);
    perform public.report_post(c,'profile',b);
    reset role;
    update club_private.members set bio='Rude bio',"photoData"='QUJD' where club_id=c and id=b;
    set local role authenticated;
    perform public.report_post(c,'profile',b);
    reset role;
    assert (select count(*)=1 and min(content)='You again' from club_private.content_reports where club_id=c and kind='direct' and author=b and reporter=a);
    assert (select array_agg(content order by id)=array['Basil',E'Basil\nRude bio'] and array_agg(photo order by id)=array[null,'QUJD']
        from club_private.content_reports where club_id=c and kind='profile' and post_id=b and author=b);
    set local role authenticated;

    -- Who can be blocked.
    begin
        perform public.block_member(c,a);
        assert false,'Blocked themselves';
    exception when insufficient_privilege then null; end;
    begin
        perform public.block_member(c,outsider);
        assert false,'Blocked someone from another club';
    exception when insufficient_privilege then null; end;
    begin
        perform public.block_member(other,outsider);
        assert false,'Blocked through a club they aren’t in';
    exception when insufficient_privilege then null; end;
    perform public.block_member(c,b);
    perform public.block_member(second,b);
    assert public.blocked_members()=jsonb_build_array(jsonb_build_object('id',b,'name','Basil'));
    assert public.snapshot(second)->'blockedIDs'=jsonb_build_array(b),'A block counts in every club';

    -- Ada no longer sees Basil's messages, in any club, on new and installed apps.
    assert public.account_message_inbox()='[]'::jsonb and public.message_inbox(c)='[]'::jsonb and public.message_inbox(second)='[]'::jsonb;
    page:=public.community_chat_history(c);
    assert jsonb_array_length(page)=1 and page->0->>'body'='Hello all';
    assert not public.message_recipients(c) @> jsonb_build_array(jsonb_build_object('id',b));
    assert (public.message_recipient_page(c)->>'total')::int=1;
    assert public.message_recipient_page(c,'basil')='{"total":0,"members":[]}'::jsonb;
    begin
        perform public.send_message(c,b,gen_random_uuid(),'One more thing');
        assert false,'Wrote to someone they blocked';
    exception when invalid_parameter_value then null; end;
    assert public.send_message(c,b,reply,'Please stop')->>'id'=reply::text,'A retry of a delivered message still succeeds';

    -- Basil can't write to Ada, isn't told why, and keeps everything he could already read.
    perform set_config('request.jwt.claims',jsonb_build_object('sub',b,'role','authenticated')::text,true);
    foreach fn in array array[c,second] loop
        begin
            perform public.send_message(fn,a,late,'Why?');
            assert false,'A blocked person got a message through';
        exception when invalid_parameter_value then assert sqlerrm not ilike '%block%'; end;
    end loop;
    assert public.blocked_members()='[]'::jsonb and public.snapshot(c)->'blockedIDs'='[]'::jsonb;
    assert jsonb_array_length(public.account_message_inbox())=2 and jsonb_array_length(public.message_history(c,a))=2;
    assert jsonb_array_length(public.community_chat_history(c))=2;
    perform public.send_community_message(c,gen_random_uuid(),'Latest');
    perform public.unblock_member(a);
    -- Other members are unaffected.
    perform set_config('request.jwt.claims',jsonb_build_object('sub',owner,'role','authenticated')::text,true);
    assert public.community_chat_previews(c)->0->>'body'='Latest' and jsonb_array_length(public.community_chat_history(c))=3;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',a,'role','authenticated')::text,true);
    assert public.community_chat_previews(c)->0->>'body'='Hello all','The preview skips to the latest visible message';

    -- A full page stays full when blocked messages are mixed in, and paging reaches the start.
    perform set_config('request.jwt.claims',jsonb_build_object('sub',owner,'role','authenticated')::text,true);
    for i in 1..45 loop
        perform public.send_community_message(c,gen_random_uuid(),'Post '||i);
        if i%3=0 then
            perform set_config('request.jwt.claims',jsonb_build_object('sub',b,'role','authenticated')::text,true);
            perform public.send_community_message(c,gen_random_uuid(),'Hidden '||i);
            perform set_config('request.jwt.claims',jsonb_build_object('sub',owner,'role','authenticated')::text,true);
        end if;
    end loop;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',a,'role','authenticated')::text,true);
    page:=public.community_chat_history(c); cursor:=(page->0->>'id')::uuid;
    assert jsonb_array_length(page)=40 and page->0->>'body'='Post 6' and page::text not like '%Hidden%';
    assert public.community_chat_history(c,cursor)->0->>'body'='Hello all' and jsonb_array_length(public.community_chat_history(c,cursor))=6;

    -- The list still works after leaving every shared club, and unblocking brings everything back.
    perform public.unblock_member(b);
    perform public.unblock_member(b);
    assert public.blocked_members()='[]'::jsonb and jsonb_array_length(public.account_message_inbox())=2;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',b,'role','authenticated')::text,true);
    assert public.send_message(c,a,late,'Sorry')->>'id'=late::text;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',a,'role','authenticated')::text,true);
    perform public.block_member(c,b);
    reset role;
    delete from club_private.members where id=b;
    set local role authenticated;
    assert public.blocked_members()->0->>'name'='Basil';
    perform public.unblock_member(b);
    assert public.blocked_members()='[]'::jsonb;

    -- No identity, no access. No direct table access.
    begin
        perform 1 from club_private.member_blocks;
        assert false,'Members can read blocks';
    exception when insufficient_privilege then null; end;
    perform set_config('request.jwt.claims','',true);
    begin
        perform public.block_member(c,a);
        assert false,'Accepted a caller without an account';
    exception when insufficient_privilege or invalid_authorization_specification then null; end;
    begin
        perform public.unblock_member(a);
        assert false,'Accepted a caller without an account';
    exception when insufficient_privilege or invalid_authorization_specification then null; end;
    begin
        perform public.blocked_members();
        assert false,'Accepted a caller without an account';
    exception when insufficient_privilege or invalid_authorization_specification then null; end;
    reset role;
    foreach fn in array array['public','club_private'] loop
        assert not has_function_privilege('anon',fn||'.block_member(text,uuid)','execute');
        assert not has_function_privilege('anon',fn||'.unblock_member(uuid)','execute');
        assert not has_function_privilege('anon',fn||'.blocked_members()','execute');
    end loop;
end $test$;
rollback;
