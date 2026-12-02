-- All clubs, invitations and identities are transaction-local fixtures.
begin;
set local plpgsql.check_asserts=on;
do $test$
declare
    owner_id uuid:=gen_random_uuid(); first_admin uuid:=gen_random_uuid(); second_admin uuid:=gen_random_uuid();
    third uuid:=gen_random_uuid(); campus_alum uuid:=gen_random_uuid(); personal_alum uuid:=gen_random_uuid();
    outsider uuid:=gen_random_uuid(); person uuid; c text:=gen_random_uuid()::text; other text:=gen_random_uuid()::text;
    person_id uuid; invite_id uuid; replaced_id uuid;
    next_year integer:=extract(year from now() at time zone 'America/Los_Angeles')::int+2;
    student jsonb; state jsonb; entry jsonb;
begin
    foreach person_id in array array[owner_id,first_admin,second_admin,third,campus_alum,outsider] loop
        insert into auth.users(id,email,email_confirmed_at,raw_app_meta_data) values(person_id,person_id||'@usc.edu',now(),'{"provider":"email"}');
    end loop;
    insert into auth.users(id,email,email_confirmed_at,raw_app_meta_data) values(personal_alum,personal_alum||'@example.org',now(),'{"provider":"email"}');
    student:=jsonb_build_object('name','Current student','graduationTerm','fall','graduationYear',next_year,'classStanding','junior');
    set local role authenticated;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',owner_id)::text,true);
    assert public.create_campus_club(c::uuid,'Governance tests',student)->>'role'='owner';
    perform public.create_campus_club(other::uuid,'Independent leadership');
    foreach person_id in array array[first_admin,second_admin,third] loop
        perform set_config('request.jwt.claims',jsonb_build_object('sub',person_id)::text,true);
        perform public.enroll_student(c,'Student','fall',next_year,'junior');
    end loop;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',campus_alum)::text,true);
    perform public.enroll_student(c,'Campus alum','fall',2001,null);
    begin perform public.create_campus_club(gen_random_uuid(),'Former student'); raise exception 'Graduated creator should be refused';
    exception when insufficient_privilege then null; end;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',personal_alum)::text,true);
    perform public.save_alumni_profile('{"name":"Approved alum","graduationTerm":"spring","graduationYear":2001}');
    perform public.request_alumni_membership(c,'Former member');

    perform set_config('request.jwt.claims',jsonb_build_object('sub',owner_id)::text,true);
    perform public.decide_alumni_application(c,(public.review_alumni_applications(c)->0->>'id')::uuid,true);
    state:=public.club_governance(c);
    assert state->>'ownerID'=owner_id::text and (state->>'canManage')::boolean;
    assert jsonb_array_length(state->'eligibleIDs')=3 and not(state->'eligibleIDs' ? personal_alum::text);
    foreach person in array array[campus_alum,personal_alum,outsider] loop
        begin perform public.invite_club_owner(c,person); raise exception 'Ineligible nominee accepted';
        exception when insufficient_privilege then null; end;
        begin perform public.set_club_admin(c,person,true); raise exception 'Ineligible administrator appointed';
        exception when insufficient_privilege then null; end;
    end loop;
    perform public.set_club_admin(c,first_admin,true);
    perform public.set_club_admin(c,first_admin,true);
    state:=public.set_club_admin(c,second_admin,true);
    assert jsonb_array_length(state->'adminIDs')=2 and state->'adminIDs' ? first_admin::text;
    begin perform public.set_club_admin(c,third,true); raise exception 'Third administrator exceeded seat limit';
    exception when invalid_parameter_value then null; end;
    perform public.set_club_admin(c,second_admin,false);
    perform public.set_club_admin(c,third,true);

    perform set_config('request.jwt.claims',jsonb_build_object('sub',first_admin)::text,true);
    assert public.snapshot(c)->>'role'='admin';
    perform public.review_alumni_applications(c);
    begin perform public.set_club_admin(c,second_admin,true); raise exception 'Deputy appointed administrator';
    exception when insufficient_privilege then null; end;
    begin perform public.step_down(c,second_admin); raise exception 'Deputy promoted successor through older client';
    exception when insufficient_privilege then null; end;
    begin perform public.invite_club_owner(c,third); raise exception 'Deputy invited successor';
    exception when insufficient_privilege then null; end;
    assert public.step_down(c)->>'role'='member';
    perform set_config('request.jwt.claims',jsonb_build_object('sub',outsider)::text,true);
    begin perform public.club_governance(c); raise exception 'Nonmember read club leadership';
    exception when insufficient_privilege then null; end;

    perform set_config('request.jwt.claims',jsonb_build_object('sub',owner_id)::text,true);
    perform public.set_club_admin(c,first_admin,true);
    replaced_id:=(public.invite_club_owner(c,first_admin)->'pendingTransfer'->>'id')::uuid;
    assert (public.invite_club_owner(c,first_admin)->'pendingTransfer'->>'id')::uuid=replaced_id;
    invite_id:=(public.invite_club_owner(c,third)->'pendingTransfer'->>'id')::uuid;
    perform public.cancel_owner_transfer(c);
    perform set_config('request.jwt.claims',jsonb_build_object('sub',first_admin)::text,true);
    begin perform public.respond_owner_transfer(c,replaced_id,true); raise exception 'Replaced invitation accepted';
    exception when invalid_parameter_value then null; end;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',third)::text,true);
    begin perform public.respond_owner_transfer(c,invite_id,true); raise exception 'Canceled invitation accepted';
    exception when invalid_parameter_value then null; end;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',owner_id)::text,true);
    invite_id:=(public.invite_club_owner(c,third)->'pendingTransfer'->>'id')::uuid;
    begin perform public.delete_account(); raise exception 'Outgoing owner deleted account during transfer';
    exception when invalid_parameter_value then null; end;
    begin perform public.close_owned_club(c); raise exception 'Multi-member club closed';
    exception when invalid_parameter_value then null; end;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',second_admin)::text,true);
    assert public.club_governance(c)->'pendingTransfer'='null'::jsonb;
    begin perform public.respond_owner_transfer(c,invite_id,true); raise exception 'Wrong recipient accepted';
    exception when insufficient_privilege then null; end;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',third)::text,true);
    state:=public.respond_owner_transfer(c,invite_id,false);
    assert state->>'ownerID'=owner_id::text and state->'pendingTransfer'='null'::jsonb;

    -- An ordinary administrator who graduates before their invitation is accepted loses management immediately.
    perform set_config('request.jwt.claims',jsonb_build_object('sub',owner_id)::text,true);
    invite_id:=(public.invite_club_owner(c,first_admin)->'pendingTransfer'->>'id')::uuid;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',first_admin)::text,true);
    perform public.enroll_student(c,'Former administrator','spring',2000,null);
    assert public.snapshot(c)->>'role'='member' and not(public.snapshot(c)->>'isAdmin')::boolean;
    begin perform public.review_alumni_applications(c); raise exception 'Graduated administrator retained access';
    exception when insufficient_privilege then null; end;
    begin perform public.respond_owner_transfer(c,invite_id,true); raise exception 'Graduated recipient accepted ownership';
    exception when insufficient_privilege then null; end;
    perform public.respond_owner_transfer(c,invite_id,false);
    perform public.enroll_student(c,'Updated term','spring',next_year,'senior');
    assert public.snapshot(c)->>'role'='member', 'Editing a term cannot reactivate an old administrator seat';

    -- Eligibility is evaluated against the campus date on every privileged operation.
    perform set_config('request.jwt.claims',jsonb_build_object('sub',owner_id)::text,true);
    perform public.enroll_student(c,'Graduated owner','fall',2002,null);
    select x into strict entry from jsonb_array_elements(public.club_catalog()) x where x->'club'->>'id'=c;
    assert (entry->>'isOwner')::boolean and (entry->>'needsSuccession')::boolean and not(entry->>'isAdmin')::boolean;
    begin perform public.enroll_student(c,'Back to student','fall',next_year,'senior'); raise exception 'Owner reactivated graduation privileges';
    exception when invalid_parameter_value then null; end;
    begin perform public.set_club_admin(c,second_admin,true); raise exception 'Graduated owner appointed administrator';
    exception when insufficient_privilege then null; end;
    begin perform public.review_alumni_applications(c); raise exception 'Graduated owner accessed organizer queue';
    exception when insufficient_privilege then null; end;
    state:=public.step_down(c,third);
    assert state->>'role'='owner','Legacy client retains outgoing ownership';
    invite_id:=(public.club_governance(c)->'pendingTransfer'->>'id')::uuid;
    select x into strict entry from jsonb_array_elements(public.club_catalog()) x where x->'club'->>'id'=c;
    assert (entry->>'outgoingOwnership')::boolean;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',third)::text,true);
    select x into strict entry from jsonb_array_elements(public.club_catalog()) x where x->'club'->>'id'=c;
    assert (entry->>'incomingOwnership')::boolean;
    state:=public.respond_owner_transfer(c,invite_id,true);
    assert state->>'ownerID'=third::text and not(state->'adminIDs' ? third::text);
    assert public.respond_owner_transfer(c,invite_id,true)->>'ownerID'=third::text;
    assert public.snapshot(c)->>'role'='owner' and (public.snapshot(c)->>'isAdmin')::boolean;
    perform public.set_club_admin(c,second_admin,true);
    perform set_config('request.jwt.claims',jsonb_build_object('sub',owner_id)::text,true);
    assert public.snapshot(c)->>'role'='member' and public.snapshot(other)->>'role'='owner';
    begin perform public.delete_account(); raise exception 'Second owned club ignored'; exception when invalid_parameter_value then null; end;
    assert (public.club_governance(other)->>'canClose')::boolean;
    perform public.close_owned_club(other);
    perform public.delete_account();
    reset role;
    assert not exists(select from auth.users where id=owner_id);
    assert not exists(select from club_private.clubs where id=other);
    assert exists(select from club_private.club_owners where club_id=c and member_id=third);
    assert not has_function_privilege('anon','public.invite_club_owner(text,uuid)','execute');
    assert not has_table_privilege('authenticated','club_private.club_owners','update');
end $test$;
rollback;
