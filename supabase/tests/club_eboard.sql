begin;
set local plpgsql.check_asserts=on;
do $test$
declare
    owner_id uuid:=gen_random_uuid(); student uuid:=gen_random_uuid(); alum uuid:=gen_random_uuid();
    admin_id uuid:=gen_random_uuid(); person uuid; c text:=gen_random_uuid()::text; other text:=gen_random_uuid()::text;
    yr integer:=extract(year from now())::int+2;
    state jsonb; member_row jsonb;
begin
    foreach person in array array[owner_id,student,alum,admin_id] loop
        insert into auth.users(id,email,email_confirmed_at,raw_app_meta_data)
            values(person,person||'@usc.edu',now(),'{"provider":"email"}');
    end loop;
    set local role authenticated;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',owner_id)::text,true);
    perform public.create_campus_club(c::uuid,'Board test',jsonb_build_object('name','Owner','graduationTerm','fall','graduationYear',yr,'classStanding','junior'));
    perform public.create_campus_club(other::uuid,'Second club');
    foreach person in array array[student,admin_id] loop
        perform set_config('request.jwt.claims',jsonb_build_object('sub',person)::text,true);
        perform public.enroll_student(c,'Student','fall',yr,'junior');
        perform public.join_additional(other);
    end loop;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',alum)::text,true);
    perform public.enroll_student(c,'Alum','fall',2001,null);
    perform set_config('request.jwt.claims',jsonb_build_object('sub',owner_id)::text,true);
    begin perform public.set_club_eboard(c,alum,true); raise exception 'Graduated student appointed';
    exception when insufficient_privilege then null; end;
    perform public.set_club_admin(c,admin_id,true);
    begin perform public.set_club_eboard(c,admin_id,true); raise exception 'Existing admin appointed';
    exception when insufficient_privilege then null; end;
    state:=public.set_club_eboard(c,student,true);
    assert state->'eBoardIDs' ? student::text and not(state->'adminIDs' ? student::text);
    select m into member_row from jsonb_array_elements(public.snapshot(c)->'members') m where m->>'id'=student::text;
    assert member_row->'eBoardClubs'='["Board test"]'::jsonb;
    select m into member_row from jsonb_array_elements(public.snapshot(other)->'members') m where m->>'id'=student::text;
    assert member_row->'eBoardClubs'='[]'::jsonb, 'Roster in another club should not disclose this appointment';

    perform set_config('request.jwt.claims',jsonb_build_object('sub',student)::text,true);
    assert not (public.snapshot(c)->>'isAdmin')::boolean;
    select m into member_row from jsonb_array_elements(public.snapshot(other)->'members') m where m->>'id'=student::text;
    assert member_row->'eBoardClubs'='["Board test"]'::jsonb, 'Personal profile retains appointments across club selection';
    begin perform public.review_alumni_applications(c); raise exception 'Board member received admin powers';
    exception when insufficient_privilege then null; end;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',admin_id)::text,true);
    begin perform public.set_club_eboard(c,student,false); raise exception 'Non-owner removed a title';
    exception when insufficient_privilege then null; end;

    perform set_config('request.jwt.claims',jsonb_build_object('sub',owner_id)::text,true);
    state:=public.set_club_eboard(c,student,false);
    assert not(state->'eBoardIDs' ? student::text);
    perform public.set_club_eboard(c,student,true);
    state:=public.set_club_admin(c,student,true);
    assert not(state->'eBoardIDs' ? student::text);
    perform public.set_club_admin(c,student,false);
    perform public.set_club_eboard(c,student,true);
    perform set_config('request.jwt.claims',jsonb_build_object('sub',student)::text,true);
    perform public.enroll_student(c,'Graduated','fall',2001,null);
    perform public.enroll_student(c,'Changed term','fall',yr,'junior');
    assert not(public.club_governance(c)->'eBoardIDs' ? student::text);
    assert not has_function_privilege('anon','public.set_club_eboard(text,uuid,boolean)','execute');
end $test$;
rollback;
