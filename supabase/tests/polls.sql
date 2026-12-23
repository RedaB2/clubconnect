begin;
set local plpgsql.check_asserts=on;
do $test$
declare
    leader uuid:=gen_random_uuid(); member uuid:=gen_random_uuid(); outsider uuid:=gen_random_uuid();
    person uuid; c text:=gen_random_uuid()::text; other text:=gen_random_uuid()::text;
    pid uuid:=gen_random_uuid(); result jsonb; year_number integer:=extract(year from now())::int+2;
begin
    foreach person in array array[leader,member,outsider] loop
        insert into auth.users(id,email,email_confirmed_at,raw_app_meta_data)
            values(person,person||'@usc.edu',now(),'{"provider":"email"}');
    end loop;
    set local role authenticated;
    perform set_config('request.jwt.claims',jsonb_build_object('sub',leader,'role','authenticated')::text,true);
    perform public.create_campus_club(c::uuid,'Community',jsonb_build_object('name','Owner','graduationTerm','fall',
        'graduationYear',year_number,'classStanding','junior'));
    perform public.create_campus_club(other::uuid,'Another club');
    assert public.club_polls(c)='[]'::jsonb;
    begin
        perform public.publish_poll(c,pid,'When?',array['Tue',' tue '],1);
        assert false,'Reject duplicate choices';
    exception when invalid_parameter_value then null; end;
    begin
        perform public.publish_poll(c,pid,'When?',array['Tue',null],1);
        assert false,'Reject missing choices';
    exception when invalid_parameter_value then null; end;
    result:=public.publish_poll(c,pid,'When?',array['Tue','Wed'],3);
    assert result->>'clubID'=c and (result->>'endsAt')::numeric-(result->>'postedAt')::numeric=259200;
    perform public.publish_poll(c,pid,'When?',array['Tue','Wed'],3);
    assert jsonb_array_length(public.club_polls(c))=1,'Publish retries must be idempotent';
    assert public.club_polls(other)='[]'::jsonb;
    begin
        perform public.vote_poll(other,pid,0);
        assert false,'A valid choice in another community must be rejected';
    exception when invalid_parameter_value then null; end;
    perform public.vote_poll(c,pid,0);

    perform set_config('request.jwt.claims',jsonb_build_object('sub',outsider,'role','authenticated')::text,true);
    begin
        perform public.club_polls(c);
        assert false,'Nonmembers cannot read polls';
    exception when insufficient_privilege then null; end;
    begin
        perform public.vote_poll(c,pid,1);
        assert false,'Nonmembers cannot vote';
    exception when insufficient_privilege then null; end;

    perform set_config('request.jwt.claims',jsonb_build_object('sub',member,'role','authenticated')::text,true);
    perform public.enroll_student(c,'Member','fall',year_number,'junior');
    begin
        perform public.publish_poll(c,gen_random_uuid(),'When?',array['Tue','Wed'],1);
        assert false,'Ordinary members cannot publish';
    exception when insufficient_privilege then null; end;
    begin
        perform 1 from club_private.poll_votes;
        assert false,'No client access to individual ballots';
    exception when insufficient_privilege then null; end;
    begin
        perform public.vote_poll(c,pid,2);
        assert false,'Reject out-of-range options';
    exception when invalid_parameter_value then null; end;
    result:=public.club_polls(c)->0;
    assert result->>'selection' is null,'Other voters’ choices must never appear as mine';
    perform public.vote_poll(c,pid,0);
    perform public.vote_poll(c,pid,0);
    result:=public.vote_poll(c,pid,1);
    assert result->>'selection'='1';
    assert result->'choices'='[{"title":"Tue","votes":1},{"title":"Wed","votes":1}]'::jsonb,'A changed vote counts once';

    perform set_config('request.jwt.claims',jsonb_build_object('sub',leader,'role','authenticated')::text,true);
    assert public.club_polls(c)->0->>'selection'='0';
    perform public.set_club_eboard(c,member,true);
    perform set_config('request.jwt.claims',jsonb_build_object('sub',member,'role','authenticated')::text,true);
    perform public.publish_poll(c,gen_random_uuid(),'Where?',array['Park','Cafe'],7);
    assert jsonb_array_length(public.club_polls(c))=2,'E-board can publish';
    reset role;
    update club_private.polls set posted_at=now()-interval '4 days', ends_at=now()-interval '1 day'
        where club_id=c and id=pid;
    set local role authenticated;
    begin
        perform public.vote_poll(c,pid,0);
        assert false,'Closed polls cannot accept changes';
    exception when invalid_parameter_value then null; end;
    assert public.club_polls(c)->1->>'selection'='1','Closed poll results remain visible';
end $test$;
rollback;
