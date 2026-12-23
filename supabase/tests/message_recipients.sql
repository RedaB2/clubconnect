-- All identities exist only within this transaction.
begin;
set local plpgsql.check_asserts=on;
do $test$
declare
  me uuid:=gen_random_uuid(); stranger uuid:=gen_random_uuid(); unverified uuid:=gen_random_uuid(); alum uuid:=gen_random_uuid();
  c text:='page-'||gen_random_uuid(); other text:='page-'||gen_random_uuid();
  person uuid; page jsonb; last jsonb; denied boolean; seen text[]:='{}'; names text[]:='{}'; pages int:=0;
begin
  insert into club_private.clubs(id,name,"fullName",about,"accentHex") values
    (c,'Large','Recipient fixture','','#445566'),(other,'Other','Other recipient fixture','','#445566');
  foreach person in array array[me,stranger,unverified,alum] loop
    insert into auth.users(id,email,email_confirmed_at,raw_app_meta_data)
      values(person,person::text||case when person=alum then '@example.org' else '@usc.edu' end,
             case when person=unverified then null else now() end,'{"provider":"email"}');
  end loop;
  insert into club_private.members(club_id,id,name) values(c,me,'Aaron Self'),(c,unverified,'Aaron Unverified'),(other,stranger,'Aaron Stranger');
  for i in 1..313 loop
    person:=gen_random_uuid();
    insert into auth.users(id,email,email_confirmed_at,raw_app_meta_data) values(person,person::text||'@usc.edu',now(),'{"provider":"email"}');
    -- Shared names exercise the ID tiebreak across a page boundary.
    insert into club_private.members(club_id,id,name,major,"photoData") values(c,person,
      case when i<=90 then 'Same Name' when i=91 then 'Zoë Straße' when i=92 then 'zara 100%' when i=93 then 'محمّد' else 'Member '||i end,
      case when i=200 then 'Géologie' else 'Economics' end,case when i=91 then 'AAAA' end);
  end loop;

  assert not has_function_privilege('anon','public.message_recipient_page(text,text,text,uuid)','execute');
  assert not has_function_privilege('anon','club_private.message_recipient_page(text,text,text,uuid)','execute');
  assert not has_function_privilege('authenticated','club_private.search_text(text)','execute');

  set local role authenticated;
  perform set_config('request.jwt.claims',jsonb_build_object('sub',me,'role','authenticated')::text,true);
  loop
    page:=public.message_recipient_page(c,null,last->>'name',(last->>'id')::uuid);
    assert (page->>'total')::int=314, 'Every page reports the full count without the caller';
    exit when page->'members'='[]';
    pages:=pages+1;
    select seen||array_agg(r->>'id'), names||array_agg(r->>'name') into seen,names from jsonb_array_elements(page->'members') r;
    last:=page->'members'->-1;
    exit when jsonb_array_length(page->'members')<40;
  end loop;
  assert pages=8 and cardinality(seen)=314, 'Pages cover every member';
  assert (select count(distinct id) from unnest(seen) id)=314, 'No one is repeated, including across tied names';
  assert (select array_agg(id order by id) from unnest(seen) id)
       = (select array_agg(r->>'id' order by r->>'id') from jsonb_array_elements(public.message_recipients(c)) r),
    'The same people as the original list, which stays available to installed apps';
  assert (select r from jsonb_array_elements(public.message_recipients(c)) r where r->>'id'=last->>'id')=last,
    'Rows carry the same fields as the original list';
  assert not me::text=any(seen) and not stranger::text=any(seen);
  assert array_position(names,'Member 99')<array_position(names,'Member 100'), 'Numbers sort naturally';
  assert array_position(names,'zara 100%')<array_position(names,'Zoë Straße'), 'Case does not affect the order';

  page:=public.message_recipient_page(c,' ZOE strasse ');
  assert (page->>'total')::int=1 and page->'members'->0->>'name'='Zoë Straße' and page->'members'->0->>'photoData'='AAAA',
    'Search ignores case, accents and outer spaces, and reaches members beyond the first page';
  assert public.message_recipient_page(c,'geologie')->'members'->0->>'name'='Member 200', 'Search covers majors';
  assert public.message_recipient_page(c,'محمد')->'members'->0->>'name'='محمّد', 'Search ignores Arabic vowel marks';
  assert public.message_recipient_page(c,'100%')->'total'='1' and public.message_recipient_page(c,'%')->'total'='1'
     and public.message_recipient_page(c,'_')->'total'='0', 'Search text is literal';
  assert public.message_recipient_page(c,'Self')->'total'='0', 'The caller is never a recipient';
  assert public.message_recipient_page(c,'Stranger')->'total'='0', 'Search stays inside the club';
  page:=public.message_recipient_page(c,'same');
  assert page->'total'='90' and jsonb_array_length(page->'members')=40;
  last:=page->'members'->-1;
  page:=public.message_recipient_page(c,'same',last->>'name',(last->>'id')::uuid);
  last:=page->'members'->-1;
  assert jsonb_array_length(public.message_recipient_page(c,'same',last->>'name',(last->>'id')::uuid)->'members')=10, 'Search results are paged';
  assert public.message_recipient_page(c,null,'Member 100',gen_random_uuid())->'members'->0->>'name' in ('Member 100','Member 101'),
    'A position survives the departure of the person it names';

  denied:=false; begin perform public.message_recipient_page(c,null,'Member 100',null); exception when invalid_parameter_value then denied:=true; end;
  assert denied, 'A partial position is refused';
  denied:=false; begin perform public.message_recipient_page(other); exception when insufficient_privilege then denied:=true; end;
  assert denied, 'Only members can list a club';
  denied:=false; begin perform public.message_recipient_page(other,'Aaron'); exception when insufficient_privilege then denied:=true; end;
  assert denied, 'Only members can search a club';
  denied:=false; begin perform public.message_recipient_page(null); exception when insufficient_privilege then denied:=true; end;
  assert denied, 'A club is required';
  perform set_config('request.jwt.claims',jsonb_build_object('sub',alum,'role','authenticated')::text,true);
  denied:=false; begin perform public.message_recipient_page(c); exception when insufficient_privilege then denied:=true; end;
  assert denied, 'Alumni without approval cannot list a club';
  perform set_config('request.jwt.claims',jsonb_build_object('sub',unverified,'role','authenticated')::text,true);
  denied:=false; begin perform public.message_recipient_page(c); exception when invalid_authorization_specification then denied:=true; end;
  assert denied, 'An unverified address cannot list a club it was added to';
  perform set_config('request.jwt.claims','',true);
  denied:=false; begin perform public.message_recipient_page(c); exception when invalid_authorization_specification or insufficient_privilege then denied:=true; end;
  assert denied, 'A session is required';
end $test$;
rollback;
