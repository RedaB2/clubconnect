-- Read-only. Run before upgrading a database. Counts only, no user data.
-- Stop and decide first if any line starts with STOP.
with marker(migration,present) as (values
    ('20261130024813_campusync_identity',exists(select from pg_policies where schemaname='realtime' and policyname='campusync_own_mailbox')),
    ('20261130042722_club_governance',to_regclass('club_private.club_owners') is not null),
    ('20261130050000_events_admissions',to_regprocedure('public.cancel_event(text,uuid)') is not null),
    ('20261203045431_member_pass',to_regclass('club_private.member_passes') is not null),
    ('20261203045456_club_eboard',to_regclass('club_private.club_eboard') is not null),
    ('20261203045904_member_message_inbox',to_regprocedure('public.account_message_inbox(text,uuid,boolean)') is not null),
    ('20261203050051_announcements_and_push_delivery',to_regclass('club_private.announcement_deliveries') is not null),
    ('20261223010000_polls',to_regclass('club_private.polls') is not null),
    ('20261223020000_community_chat',to_regclass('club_private.community_messages') is not null),
    ('20261223024414_club_details',exists(select from pg_attribute where attrelid=to_regclass('club_private.clubs') and attname='rules')),
    ('20261223030000_structured_interests',to_regprocedure('public.shared_communities(uuid)') is not null),
    ('20261223040000_delivery_and_checkin_hardening',exists(select from pg_constraint where conname='members_photo_base64')),
    ('20261223050000_message_recipient_pages',to_regprocedure('public.message_recipient_page(text,text,text,uuid)') is not null),
    ('20261223060000_report_and_delete',to_regclass('club_private.content_reports') is not null),
    ('20261226010000_blocking_and_reports',to_regclass('club_private.member_blocks') is not null),
    ('20261226020000_leave_and_remove_members',to_regclass('club_private.member_removals') is not null),
    ('20261226030000_event_attendance',to_regprocedure('public.event_attendees(text,uuid)') is not null),
    ('20261226040000_snapshot_additions',coalesce((select prosrc like '%blockedIDs%' from pg_proc where oid=to_regprocedure('club_private.snapshot(text)')),false))
), photos as (
    select count(*) filter (where p is not null) as total,
        count(*) filter (where length(p)%4<>0 or p !~ '^[A-Za-z0-9+/]*={0,2}$') as unreadable
    from (select "photoData" p from club_private.members union all select "photoData" from club_private.alumni_profiles) x
)
select 1 as part,migration as item,case when present then 'applied' else 'pending' end as result from marker
union all select 2,'profile photos that 20261223040000 would clear',
    case when unreadable>0 then 'STOP: '||unreadable||' of '||total else '0 of '||total end from photos
union all select 2,'open tickets whose old QR code stops working',
    case when count(*)>0 then 'STOP: '||count(*) else '0' end
    from club_private.tickets t join club_private.events e on e.id=t."eventID"
    where e."endsAt">now() and not t."checkedIn" and to_jsonb(e)->>'canceledAt' is null and to_regclass('club_private.member_passes') is null
union all select 3,'can reference auth.sessions',case when has_table_privilege(current_user,'auth.sessions','references') then 'yes' else 'STOP: no' end
union all select 3,'other sessions with an open transaction',count(*)::text from pg_stat_activity
    where xact_start is not null and pid<>pg_backend_pid() and backend_type='client backend'
union all select 4,'rows: '||name,n::text from (
    select 'auth.users',count(*) from auth.users union all select 'clubs',count(*) from club_private.clubs
    union all select 'members',count(*) from club_private.members union all select 'alumni_profiles',count(*) from club_private.alumni_profiles
    union all select 'alumni_applications',count(*) from club_private.alumni_applications
    union all select 'alumni_invitations',count(*) from club_private.alumni_invitations
    union all select 'organizer_invites',count(*) from club_private.organizer_invites
    union all select 'events',count(*) from club_private.events
    union all select 'tickets',count(*) from club_private.tickets union all select 'messages',count(*) from club_private.messages) c(name,n)
order by part,item;
