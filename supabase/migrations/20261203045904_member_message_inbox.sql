-- Return only member-facing profile fields. Both callers verify access to the club first.
create function club_private.message_contact(m club_private.members) returns jsonb
language sql stable set search_path='' as $$
    select jsonb_build_object('id',m.id,'name',m.name,
        'kind',coalesce(club_private.graduation_kind(m."graduationTerm",m."graduationYear"),m.kind),
        'major',m.major,'interests',m.interests,'experience',m.experience,'bio',m.bio,'photoData',m."photoData",
        'graduationTerm',m."graduationTerm",'graduationYear',m."graduationYear",'classStanding',m."classStanding",
        'eBoardClubs',club_private.member_board_titles(m.club_id,m.id))
$$;
revoke all on function club_private.message_contact(club_private.members) from public,anon,authenticated;

create function club_private.message_recipients(c text) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
    perform club_private.require_member(c);
    return (select coalesce(jsonb_agg(club_private.message_contact(m) order by m.name,m.id),'[]'::jsonb)
        from club_private.members m where m.club_id=c and m.id<>auth.uid());
end $$;
create function public.message_recipients(c text) returns jsonb language sql stable set search_path='' as $$
    select club_private.message_recipients(c)
$$;
revoke all on function club_private.message_recipients(text),public.message_recipients(text) from public,anon;
grant execute on function club_private.message_recipients(text),public.message_recipients(text) to authenticated;

-- Account-level listing preserves each conversation's original club and peer.
-- The cursor stores the unread bucket of the delivered row, even if it is later read.
create function club_private.account_message_inbox(filter_club text, cursor_id uuid, cursor_unread boolean)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare
    myself uuid := auth.uid();
    campus boolean := club_private.is_usc_email(club_private.verified_email());
    boundary timestamptz;
begin
    if filter_club is not null then perform club_private.require_member(filter_club); end if;
    if cursor_id is not null then
        select sent_at into boundary from club_private.messages
        where id=cursor_id and myself in (sender,recipient) and (filter_club is null or club_id=filter_club)
          and (campus or club_private.approved_alum(club_id,myself));
        if not found or cursor_unread is null then
            raise exception 'Inbox position is unavailable.' using errcode='22023';
        end if;
    end if;
    return (
        with my_mail as (
            select m as msg, m.club_id, case when m.sender=myself then m.recipient else m.sender end as peer,
                m.recipient=myself and m.read_at is null as unread
            from club_private.members own join club_private.messages m on m.club_id=own.club_id
            where own.id=myself and myself in (m.sender,m.recipient)
              and (filter_club is null or own.club_id=filter_club)
              and (campus or club_private.approved_alum(own.club_id,myself))
        ), latest as (
            select distinct on (club_id,peer) club_id,peer,msg,
                count(*) filter(where unread) over(partition by club_id,peer) as unread_count
            from my_mail order by club_id,peer,(msg).sent_at desc,(msg).id desc
        ), page as (
            select * from latest
            where cursor_id is null or (unread_count>0,(msg).sent_at,(msg).id)<(cursor_unread,boundary,cursor_id)
            order by (unread_count>0) desc,(msg).sent_at desc,(msg).id desc limit 40
        )
        select coalesce(jsonb_agg(jsonb_build_object('clubID',p.club_id,'member',club_private.message_contact(m),
            'latest',club_private.message_json(p.msg),'unread',p.unread_count)
            order by (p.unread_count>0) desc,(p.msg).sent_at desc,(p.msg).id desc),'[]'::jsonb)
        from page p join club_private.members m on m.club_id=p.club_id and m.id=p.peer
    );
end $$;
create function public.account_message_inbox(filter_club text default null,cursor_id uuid default null,cursor_unread boolean default null)
returns jsonb language sql stable set search_path='' as $$ select club_private.account_message_inbox(filter_club,cursor_id,cursor_unread) $$;
revoke all on function club_private.account_message_inbox(text,uuid,boolean),public.account_message_inbox(text,uuid,boolean) from public,anon;
grant execute on function club_private.account_message_inbox(text,uuid,boolean),public.account_message_inbox(text,uuid,boolean) to authenticated;

-- One private account topic keeps all club sections live over a single subscription.
-- Keep the club topics for thread views and previous releases.
create or replace function club_private.can_listen_to_mailbox(channel text) returns boolean
language plpgsql stable security definer set search_path='' as $$
declare myself uuid:=auth.uid(); campus boolean:=club_private.is_usc_email(club_private.verified_email());
begin
    return exists(select from club_private.members m where m.id=myself
        and (channel='inbox:'||myself or channel='mail:'||myself||':'||m.club_id)
        and (campus or club_private.approved_alum(m.club_id,myself)));
end $$;

create or replace function club_private.signal_mailboxes() returns trigger
language plpgsql security definer set search_path='' as $$
declare channel text;
begin
    for channel in
        with participants as (
            select sender as member,club_id from changed_messages
            union select recipient as member,club_id from changed_messages
        )
        select 'mail:'||member||':'||club_id from participants
        union select 'inbox:'||member from participants
    loop
        perform realtime.send('{}'::jsonb,'changed',channel,true);
    end loop;
    return null;
end $$;
