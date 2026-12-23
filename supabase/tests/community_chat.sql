begin;
set local plpgsql.check_asserts=on;
do $test$
declare
    a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); outsider uuid:=gen_random_uuid();
    c text:='room-'||gen_random_uuid(); other text:='room-'||gen_random_uuid();
    mid uuid:=gen_random_uuid(); person uuid; first_msg jsonb; page jsonb; cursor_id uuid;
begin
    foreach person in array array[a,b,outsider] loop
        insert into auth.users(id,email,email_confirmed_at,raw_app_meta_data)
        values(person,person::text||'@usc.edu',now(),'{"provider":"email"}');
    end loop;
    insert into club_private.clubs(id,name,"fullName",about,"accentHex") values
        (c,'First','First club','','#975533'),(other,'Second','Other club','','#445566');
    insert into club_private.members(club_id,id,name) values
        (c,a,'First'),(c,b,'Second'),(other,a,'First'),(other,outsider,'Neighbor');

    set local role authenticated;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',a,'role','authenticated')::text,true);
    assert public.community_chat_history(c)='[]';
    assert public.community_chat_previews()='[]';
    first_msg:=public.send_community_message(c,mid,E' Welcome!\n');
    assert first_msg->>'sender'=a::text and first_msg->>'senderName'='First'
        and first_msg->>'body'='Welcome!' and first_msg->>'clubID'=c and first_msg->>'id'=mid::text;
    assert public.send_community_message(c,mid,'Welcome!')=first_msg,'Retry must not duplicate a post';
    assert public.community_chat_history(c)=jsonb_build_array(first_msg);
    assert public.account_message_inbox()='[]','Club messages must not appear in private threads';
    begin
        perform public.send_community_message(other,mid,'Welcome!');
        assert false,'Retry changed club';
    exception when invalid_parameter_value then null; end;
    begin
        perform public.send_community_message(c,mid,'Changed');
        assert false,'Retry changed content';
    exception when invalid_parameter_value then null; end;
    begin
        perform public.send_community_message(c,gen_random_uuid(),E' \n\t');
        assert false,'Empty post accepted';
    exception when invalid_parameter_value then null; end;
    begin
        perform public.send_community_message(c,gen_random_uuid(),repeat('x',4001));
        assert false,'Oversized post accepted';
    exception when invalid_parameter_value then null; end;
    perform public.send_community_message(other,gen_random_uuid(),'Hello from another club');
    assert jsonb_array_length(public.community_chat_previews())=2;
    assert public.community_chat_previews(c)=jsonb_build_array(first_msg);

    perform set_config('request.jwt.claims',jsonb_build_object('sub',b,'role','authenticated')::text,true);
    assert public.community_chat_history(c)=jsonb_build_array(first_msg);
    assert public.community_chat_previews()=jsonb_build_array(first_msg);
    assert club_private.can_listen_to_community_chat('club-chat:'||c);
    assert not club_private.can_listen_to_community_chat('club-chat:'||other);
    begin
        perform public.send_community_message(c,mid,'Welcome!');
        assert false,'Retry changed author';
    exception when invalid_parameter_value then null; end;
    for i in 1..45 loop
        perform public.send_community_message(c,gen_random_uuid(),'Reply '||i);
    end loop;
    page:=public.community_chat_history(c);
    assert jsonb_array_length(page)=40 and page->39->>'body'='Reply 45';
    assert public.community_chat_previews()->0=page->39;
    cursor_id:=(page->0->>'id')::uuid;
    page:=public.community_chat_history(c,cursor_id);
    assert jsonb_array_length(page)=6 and page->0=first_msg,'Older page has no gap or overlap';

    perform set_config('request.jwt.claims',jsonb_build_object('sub',outsider,'role','authenticated')::text,true);
    assert public.community_chat_previews()=public.community_chat_previews(other);
    begin
        perform public.community_chat_history(c);
        assert false,'Another club accessed history';
    exception when insufficient_privilege then null; end;
    begin
        perform public.community_chat_history(other,mid);
        assert false,'Cross-club cursor accepted';
    exception when invalid_parameter_value then null; end;
    begin
        perform public.community_chat_previews(c);
        assert false,'Another club accessed previews';
    exception when insufficient_privilege then null; end;
    begin
        perform public.send_community_message(c,gen_random_uuid(),'Uninvited');
        assert false,'Another club wrote a message';
    exception when insufficient_privilege then null; end;
    reset role;
    delete from club_private.members where club_id=c and id=b;
    assert (select count(*) from club_private.community_messages where club_id=c)=1,'Deleting membership removes only that member’s posts';
    assert not has_table_privilege('authenticated','club_private.community_messages','select');
    assert not has_table_privilege('authenticated','club_private.community_messages','insert');
    assert not has_function_privilege('anon','public.community_chat_history(text,uuid)','execute');
    assert not has_function_privilege('anon','public.community_chat_previews(text)','execute');
    assert not has_function_privilege('anon','public.send_community_message(text,uuid,text)','execute');
end $test$;
rollback;
