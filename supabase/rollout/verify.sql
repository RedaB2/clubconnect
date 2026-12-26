-- Read-only. Run after upgrading a database. Every line should say ok. Counts only, no user data.
with app_functions as (select p.* from pg_proc p where p.pronamespace in ('public'::regnamespace,'club_private'::regnamespace)
        and p.prokind='f' and not exists(select from pg_depend d where d.objid=p.oid and d.deptype='e')),
private_tables as (select * from pg_class where relnamespace='club_private'::regnamespace and relkind in ('r','p')),
worker(fn) as (values (to_regprocedure('public.take_announcement_pushes()')),(to_regprocedure('public.finish_announcement_push(bigint,uuid,text)'))),
client(fn) as (select to_regprocedure('public.'||s) from unnest(array['my_member_pass()','event_member_status(text,uuid,text,boolean)',
    'set_club_eboard(text,uuid,boolean)','message_recipients(text)','account_message_inbox(text,uuid,boolean)','announcement_board(text)',
    'publish_announcement(text,uuid,text,text)','set_announcement_push(text,boolean)','update_push_device(uuid,text,boolean)','club_polls(text)',
    'publish_poll(text,uuid,text,text[],integer)','vote_poll(text,uuid,integer)','community_chat_history(text,uuid)',
    'community_chat_previews(text)','send_community_message(text,uuid,text)','shared_communities(uuid)',
    'message_recipient_page(text,text,text,uuid)','report_post(text,text,uuid)','delete_post(text,text,uuid)','block_member(text,uuid)','unblock_member(uuid)',
    'blocked_members()','leave_club(text)','remove_member(text,uuid)','removed_members(text)','readmit_member(text,uuid)','event_attendees(text,uuid)']) s),
checks(item,passed,detail) as (
    select 'new tables exist',count(to_regclass('club_private.'||t))=12,count(to_regclass('club_private.'||t))||' of 12'
        from unnest(array['member_passes','club_eboard','announcements','announcement_preferences','push_devices','announcement_deliveries',
        'polls','poll_votes','community_messages','content_reports','member_blocks','member_removals']) t
    union all select 'new app functions exist and members can call them',count(fn)=27 and bool_and(coalesce(has_function_privilege('authenticated',fn,'execute'),false)),count(fn)||' of 27' from client
    union all select 'signed-out visitors cannot call app functions',count(*)=0,count(*)||' callable' from app_functions
        where has_function_privilege('anon',oid,'execute')
    union all select 'only the push worker can read device tokens',count(fn)=2 and bool_and(coalesce(has_function_privilege('service_role',fn,'execute')
        and not has_function_privilege('authenticated',fn,'execute') and not has_function_privilege('anon',fn,'execute'),false)),count(fn)||' functions' from worker
    union all select 'row-level security is on for every private table',bool_and(relrowsecurity),count(*) filter (where relrowsecurity)||' of '||count(*) from private_tables
    union all select 'app roles have no direct table access',count(*)=0,count(*)||' tables exposed' from private_tables
        where has_table_privilege('anon',oid,'select,insert,update,delete') or has_table_privilege('authenticated',oid,'select,insert,update,delete')
    union all select 'privileged functions pin their search path',count(*)=0,count(*)||' unpinned' from app_functions
        where prosecdef and not coalesce(proconfig,'{}') && array['search_path=""','search_path=']
    union all select 'private message and club chat channels are guarded',count(*)=2,count(*)||' of 2 policies' from pg_policies
        where schemaname='realtime' and tablename='messages' and policyname in ('campusync_own_mailbox','member_community_chat')
    union all select 'photo and interest rules are active',(select count(*)=2 from pg_constraint where conname in ('members_photo_base64','alumni_profiles_photo_base64') and convalidated)
        and (select count(*)=2 from pg_trigger where tgname in ('member_interests','alumni_interests') and tgenabled='O'),'2 constraints, 2 triggers expected'
    union all select 'removed members stay out',count(*)=1,count(*)||' of 1 triggers' from pg_trigger where tgname='refuse_removed_member' and tgenabled='O'
    union all select 'every claimed club still has its owner in the roster',count(*)=0,count(*)||' orphaned' from club_private.club_owners o
        where not exists(select from club_private.members m where m.club_id=o.club_id and m.id=o.member_id)
    union all select 'no invalid indexes',count(*)=0,count(*)||' invalid' from pg_index i join private_tables t on t.oid=i.indrelid where not i.indisvalid
)
select case when passed then 'ok' else 'FAIL' end as result,item,detail from checks
union all select 'info','scheduled jobs',case when to_regclass('cron.job') is null then 'none, Cron is not enabled'
    else (xpath('/row/n/text()',query_to_xml('select count(*) as n from cron.job',false,true,'')))[1]::text||' in cron.job' end
union all select 'info','announcement push queue',(xpath('/row/n/text()',query_to_xml('select count(*) as n from club_private.announcement_deliveries',false,true,'')))[1]::text||' waiting';
