begin;
set local plpgsql.check_asserts=on;
do $$
declare
    student uuid:=gen_random_uuid();
    peer uuid:=gen_random_uuid();
    alum uuid:=gen_random_uuid();
    mutual text:='mutual-'||gen_random_uuid();
    other text:='other-'||gen_random_uuid();
    profile jsonb;
    bad jsonb;
begin
    assert not has_function_privilege('anon','public.shared_communities(uuid)','execute');
    insert into auth.users(id,email,email_confirmed_at,raw_app_meta_data) values
        (student,student||'@usc.edu',now(),'{"provider":"email"}'),
        (peer,peer||'@usc.edu',now(),'{"provider":"email"}'),
        (alum,alum||'@example.org',now(),'{"provider":"email"}');
    insert into club_private.clubs(id,name,"fullName",about,"accentHex")
        values(mutual,'Shared','Shared','','#974A30'),(other,'Other','Other','','#974A30');
    set local role authenticated;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',student,'role','authenticated')::text,true);
    profile:=(public.enroll_student(mutual,'Alex','spring',extract(year from now())::int+2,'junior'))->'members'->0;
    profile:=profile||'{"interests":["Film","Arabic coffee","Design"]}';
    assert public.save_profile(profile,mutual)->'members'->0->'interests'=profile->'interests';
    for bad in select value from jsonb_array_elements('[["Chair of finance"],["Music","Music"],["Art",null],
          ["Design","Photography","Film","Music","Art","Food","Languages"]]'::jsonb)
    loop
        begin
            perform public.save_profile(profile||jsonb_build_object('interests',bad),mutual);
            raise exception 'Invalid interests accepted %',bad;
        exception when invalid_parameter_value then null;
        end;
    end loop;
    assert public.shared_communities(peer)='[]'::jsonb;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',peer,'role','authenticated')::text,true);
    perform public.enroll_student(mutual,'Jess','spring',extract(year from now())::int+1,'senior');
    perform public.join_additional(other);
    perform set_config('request.jwt.claims',jsonb_build_object('sub',student,'role','authenticated')::text,true);
    assert public.shared_communities(peer)=jsonb_build_array(mutual),'An unshared club must remain hidden';
    perform public.join_additional(other);
    assert public.shared_communities(peer)=jsonb_build_array(mutual,other);
    perform public.save_profile(profile||'{"interests":[]}',mutual);
    assert exists(select from jsonb_array_elements(public.snapshot(other)->'members') m
                  where m->>'id'=student::text and m->'interests'='[]'::jsonb);

    perform set_config('request.jwt.claims',jsonb_build_object('sub',alum,'role','authenticated')::text,true);
    profile:='{"name":"Pat","graduationTerm":"spring","graduationYear":2010,"interests":["Film"]}';
    perform public.save_alumni_profile(profile);
    begin
        perform public.save_alumni_profile(profile||'{"interests":["Invented title"]}');
        raise exception 'Free-form alumni interests accepted';
    exception when invalid_parameter_value then null;
    end;
    perform public.request_alumni_membership(mutual);
    assert public.shared_communities(student)='[]'::jsonb;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',student,'role','authenticated')::text,true);
    assert public.shared_communities(alum)='[]'::jsonb;
end $$;
rollback;
