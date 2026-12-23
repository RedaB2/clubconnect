-- Fictional data written through the RPCs of the already-installed app, plus the awkward rows a real
-- database collects: legacy interests, unreadable photos and a pending ownership offer. Local rehearsal only.
create schema before_upgrade;
create function before_upgrade.sign_in(who int) returns uuid language plpgsql as $$
declare person uuid:=('00000000-0000-4000-8000-'||lpad(who::text,12,'0'))::uuid;
begin
    perform set_config('request.jwt.claims',jsonb_build_object('sub',person,'role','authenticated')::text,false);
    return person;
end $$;

-- Later baselines refuse new free-text interests. Existing rows still have them.
do $$ declare t record; begin
    for t in select tgname,tgrelid::regclass as rel from pg_trigger where tgname in ('member_interests','alumni_interests') loop
        execute format('alter table %s disable trigger %I',t.rel,t.tgname); end loop;
end $$;
-- 1 owner, 2 admin, 3 member, 4 second owner, 5 approved alum, 6 pending alum, 7 declined alum, 101-220 roster.
insert into auth.users(id,email,email_confirmed_at,raw_app_meta_data)
select ('00000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid,
    'person'||n||case when n between 5 and 7 then '@example.invalid' else '@usc.edu' end, now(), '{"provider":"email"}'
from (select generate_series(1,7) union all select generate_series(101,220)) s(n);
insert into auth.sessions(id,user_id,created_at) select gen_random_uuid(),id,now() from auth.users;

do $$
declare
    a text:='a0000000-0000-4000-8000-000000000001'; b text:='b0000000-0000-4000-8000-000000000001';
    grad int:=extract(year from now())::int+2; app jsonb; ev uuid; n int;
    alum jsonb:='{"name":"Former Member","graduationTerm":"spring","graduationYear":2012,"major":"Film","interests":["Oud","Film"],"bio":"Hello"}';
begin
    perform before_upgrade.sign_in(1);
    perform public.create_campus_club(a::uuid,'Rehearsal A',jsonb_build_object('name','Owner One','graduationTerm','spring','graduationYear',grad,'classStanding','junior'));
    perform before_upgrade.sign_in(4);
    perform public.create_campus_club(b::uuid,'Rehearsal B',jsonb_build_object('name','Owner Four','graduationTerm','spring','graduationYear',grad,'classStanding','junior'));
    for n in 2..3 loop
        perform before_upgrade.sign_in(n);
        perform public.enroll_student(a,'Member '||n,'fall',grad,'sophomore');
        perform public.join_additional(b);
    end loop;
    for n in 5..7 loop
        perform before_upgrade.sign_in(n);
        perform public.save_alumni_profile(alum);
        perform public.request_alumni_membership(a,'Events committee');
    end loop;
    perform before_upgrade.sign_in(1);
    perform public.set_club_admin(a,'00000000-0000-4000-8000-000000000002',true);
    for app in select * from jsonb_array_elements(public.review_alumni_applications(a)) loop
        if app->>'email'='person5@example.invalid' then perform public.decide_alumni_application(a,(app->>'id')::uuid,true); end if;
        if app->>'email'='person7@example.invalid' then perform public.decide_alumni_application(a,(app->>'id')::uuid,false); end if;
    end loop;
    perform public.invite_club_owner(a,'00000000-0000-4000-8000-000000000003');

    -- e1 upcoming, e2 later canceled, e3 already over.
    for n in 1..3 loop
        ev:=('e0000000-0000-4000-8000-00000000000'||n)::uuid;
        perform before_upgrade.sign_in(1);
        perform public.save_event(jsonb_build_object('id',ev,'title','Event '||n,'summary','','location','Campus','category','Social',
            'startsAt',now()+interval '1 day','endsAt',now()+interval '2 days'),a);
        perform before_upgrade.sign_in(2); perform public.set_rsvp(ev,true,a);
        perform before_upgrade.sign_in(3); perform public.set_rsvp(ev,true,a);
        perform before_upgrade.sign_in(5); perform public.set_rsvp(ev,true,a);
    end loop;
    perform before_upgrade.sign_in(1);
    perform public.cancel_event(a,'e0000000-0000-4000-8000-000000000002');
    begin
        perform public.check_in('e0000000-0000-4000-8000-000000000003',
            (select code from club_private.tickets where "eventID"='e0000000-0000-4000-8000-000000000003' and owner='00000000-0000-4000-8000-000000000002'),a);
    exception when raise_exception then
        raise notice 'This baseline already uses member passes, so the seed has no ticket check-in.';
    end;

    for n in 1..45 loop
        perform before_upgrade.sign_in(2+n%2);
        perform public.send_message(a,('00000000-0000-4000-8000-00000000000'||(3-n%2))::uuid,gen_random_uuid(),'Message '||n);
    end loop;
    perform before_upgrade.sign_in(3);
    perform public.send_message(b,'00000000-0000-4000-8000-000000000004',gen_random_uuid(),'Another club');
end $$;
update club_private.events set "startsAt"=now()-interval '9 days',"endsAt"=now()-interval '8 days' where id='e0000000-0000-4000-8000-000000000003';
-- A roster with large photos, so the photo check scans a realistic amount of data.
insert into club_private.members(club_id,id,name,major,interests,"photoData","graduationTerm","graduationYear","classStanding")
select 'a0000000-0000-4000-8000-000000000001',id,'Roster '||email,'Undeclared','{Backgammon,Film}',
    case when random()<0.8 then repeat('QUJD',25000) end,'spring',extract(year from now())::int+1,'senior'
from auth.users where email ~ '^person[12]\d\d@';
-- Three photos no app version can decode. 20261223040000 clears exactly these, and later baselines refuse them.
do $$ begin
    update club_private.members set "photoData"='not base64!' where club_id like 'a%' and id='00000000-0000-4000-8000-000000000003';
    update club_private.members set "photoData"='QUJDR' where club_id like 'b%' and id='00000000-0000-4000-8000-000000000003';
    update club_private.alumni_profiles set "photoData"='QUJD====' where id='00000000-0000-4000-8000-000000000006';
exception when check_violation then null;
end $$;
do $$ declare t record; begin
    for t in select tgname,tgrelid::regclass as rel from pg_trigger where tgname in ('member_interests','alumni_interests') loop
        execute format('alter table %s enable trigger %I',t.rel,t.tgname); end loop;
end $$;

-- Reads made by the installed app. Taken before the upgrade and repeated after it.
create function before_upgrade.reads() returns table(call text, response jsonb) language plpgsql as $$
declare who int; club text; fn text;
begin
    foreach who in array array[1,2,3,4,5,6] loop
        perform before_upgrade.sign_in(who);
        foreach fn in array array['club_catalog()','alumni_workspace()'] loop
            call:=who||' '||fn;
            begin execute 'select public.'||fn into response; exception when others then response:=to_jsonb(sqlstate); end;
            return next;
        end loop;
        foreach club in array array['a0000000-0000-4000-8000-000000000001','b0000000-0000-4000-8000-000000000001'] loop
            foreach fn in array array['snapshot($1)','club_governance($1)','message_inbox($1)','message_history($1,''00000000-0000-4000-8000-000000000003'')','review_alumni_applications($1)'] loop
                call:=who||' '||left(club,1)||' '||fn;
                begin execute 'select public.'||fn into response using club; exception when others then response:=to_jsonb(sqlstate); end;
                return next;
            end loop;
        end loop;
    end loop;
end $$;

-- Writes made by the installed app. The caller rolls them back.
create function before_upgrade.writes() returns table(action text, outcome text) language plpgsql as $$
declare
    step record; a text:='a0000000-0000-4000-8000-000000000001'; ticket text; answer text;
begin
    for step in select * from (values
        (3,'RSVP to an event','select public.set_rsvp(''e0000000-0000-4000-8000-000000000001'',true,$1)::text'),
        (3,'Drop an RSVP','select public.set_rsvp(''e0000000-0000-4000-8000-000000000001'',false,$1)::text'),
        (3,'Send a direct message','select public.send_message($1,''00000000-0000-4000-8000-000000000002'',gen_random_uuid(),''Hi'')::text'),
        (3,'Edit a profile, keep old interests','select public.save_profile(jsonb_build_object(''name'',m.name,''kind'',m.kind,''major'',''New'',''interests'',m.interests,''experience'','''',''bio'','''',''graduationTerm'',m."graduationTerm",''graduationYear'',m."graduationYear",''classStanding'',m."classStanding"),$1)::text from club_private.members m where club_id=$1 and id=auth.uid()'),
        (3,'Add a free-text interest','select public.save_profile(jsonb_build_object(''name'',m.name,''kind'',m.kind,''major'','''',''interests'',array[''Calligraphy club''],''experience'','''',''bio'','''',''graduationTerm'',m."graduationTerm",''graduationYear'',m."graduationYear",''classStanding'',m."classStanding"),$1)::text from club_private.members m where club_id=$1 and id=auth.uid()'),
        (1,'Edit the club','select public.save_club(''{"name":"Renamed","fullName":"Renamed club","about":"","accentHex":"#112233"}'',$1)::text'),
        (1,'Create an event','select public.save_event(jsonb_build_object(''id'',gen_random_uuid(),''title'',''New'',''summary'','''',''location'',''Campus'',''category'',''Social'',''startsAt'',now()+interval ''1 day'',''endsAt'',now()+interval ''2 days''),$1)::text'),
        (1,'Check in with an event ticket code','select public.check_in(''e0000000-0000-4000-8000-000000000001'',(select code from club_private.tickets where "eventID"=''e0000000-0000-4000-8000-000000000001'' and owner=''00000000-0000-4000-8000-000000000002''),$1)')
    ) s(who,label,command) loop
        perform before_upgrade.sign_in(step.who);
        action:=step.label;
        begin execute step.command into answer using a; outcome:='works';
        exception when others then outcome:='refused: '||sqlerrm; end;
        return next;
    end loop;
end $$;
