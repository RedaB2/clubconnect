-- A block belongs to two people, not to one club. It hides direct messages and club chat posts from the
-- blocker and stops direct messages in both directions. The other person isn't told.
-- The name is a copy, so the blocker still recognizes someone who has since left their clubs.
create table club_private.member_blocks (
    blocker uuid not null references auth.users on delete cascade,
    blocked uuid not null references auth.users on delete cascade,
    name text not null,
    blocked_at timestamptz not null default now(),
    primary key (blocker,blocked),
    check (blocker<>blocked)
);
create index member_blocks_blocked on club_private.member_blocks(blocked);
alter table club_private.member_blocks enable row level security;
revoke all on club_private.member_blocks from public, anon, authenticated;

create function club_private.has_blocked(person uuid) returns boolean
language sql stable security definer set search_path='' as $$
    select exists(select from club_private.member_blocks where blocker=auth.uid() and blocked=person)
$$;
revoke all on function club_private.has_blocked(uuid) from public, anon, authenticated;

create function club_private.block_member(c text, person uuid) returns void
language plpgsql security definer set search_path='' as $$
begin
    perform club_private.require_message_peer(c,person);
    insert into club_private.member_blocks(blocker,blocked,name)
        select auth.uid(),m.id,m.name from club_private.members m where m.club_id=c and m.id=person
        on conflict do nothing;
end $$;

-- Works without a shared club, so nobody is stuck with a block after one of them leaves.
create function club_private.unblock_member(person uuid) returns void
language plpgsql security definer set search_path='' as $$
begin
    perform club_private.verified_email();
    delete from club_private.member_blocks where blocker=auth.uid() and blocked=person;
end $$;

create function club_private.blocked_members() returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
    perform club_private.verified_email();
    return (select coalesce(jsonb_agg(jsonb_build_object('id',blocked,'name',name) order by blocked_at desc,blocked),'[]'::jsonb)
        from club_private.member_blocks where blocker=auth.uid());
end $$;

create function public.block_member(c text, person uuid) returns void
language sql security invoker set search_path='' as $$ select club_private.block_member(c,person) $$;
create function public.unblock_member(person uuid) returns void
language sql security invoker set search_path='' as $$ select club_private.unblock_member(person) $$;
create function public.blocked_members() returns jsonb
language sql stable security invoker set search_path='' as $$ select club_private.blocked_members() $$;
revoke all on function club_private.block_member(text,uuid), public.block_member(text,uuid),
    club_private.unblock_member(uuid), public.unblock_member(uuid),
    club_private.blocked_members(), public.blocked_members() from public, anon;
grant execute on function club_private.block_member(text,uuid), public.block_member(text,uuid),
    club_private.unblock_member(uuid), public.unblock_member(uuid),
    club_private.blocked_members(), public.blocked_members() to authenticated;

-- Reports now also cover a direct message someone received and another member's profile.
-- A profile can change after it is reported, so each version can be reported once, with its photo.
alter table club_private.content_reports add column photo text;
alter table club_private.content_reports drop constraint content_reports_kind_check;
alter table club_private.content_reports add constraint content_reports_kind_check
    check (kind in ('message','poll','announcement','direct','profile'));
alter table club_private.content_reports drop constraint content_reports_club_id_kind_post_id_reporter_key;
create unique index content_reports_once on club_private.content_reports
    (club_id,kind,post_id,reporter,md5(content||coalesce(photo,'')));

create or replace function club_private.report_post(c text, kind text, post_id uuid) returns void
language plpgsql security definer set search_path='' as $$
declare writer uuid; copy text; picture text;
begin
    perform club_private.require_member(c);
    if kind='message' then
        select m.sender,m.body into writer,copy from club_private.community_messages m
            where m.club_id=c and m.id=report_post.post_id and m.removed_by is null;
    elsif kind='poll' then
        select p.author,p.question||E'\n- '||array_to_string(p.choices,E'\n- ') into writer,copy
            from club_private.polls p where p.club_id=c and p.id=report_post.post_id;
    elsif kind='announcement' then
        select a.author,a.title||E'\n\n'||a.body into writer,copy from club_private.announcements a
            where a.club_id=c and a.id=report_post.post_id;
    elsif kind='direct' then
        -- Only the two people in a conversation can know that a message exists.
        select m.sender,m.body into writer,copy from club_private.messages m
            where m.club_id=c and m.id=report_post.post_id and auth.uid() in (m.sender,m.recipient);
    elsif kind='profile' then
        select m.id,concat_ws(E'\n',m.name,nullif(m.major,''),nullif(array_to_string(m.interests,', '),''),
                nullif(m.experience,''),nullif(m.bio,'')),m."photoData" into writer,copy,picture
            from club_private.members m where m.club_id=c and m.id=report_post.post_id;
    end if;
    if copy is null then raise exception 'This is no longer available.' using errcode='22023'; end if;
    if writer=auth.uid() then raise exception 'You can’t report your own post.' using errcode='22023'; end if;
    insert into club_private.content_reports(club_id,kind,post_id,content,photo,author,reporter)
        values(c,report_post.kind,report_post.post_id,copy,picture,writer,auth.uid()) on conflict do nothing;
end $$;

-- The functions below keep their signatures. Without any blocks they return exactly what they did before.
create or replace function club_private.send_message(c text,peer uuid,message_id uuid,content text) returns jsonb
language plpgsql security definer set search_path='' as $$
declare m club_private.messages;
begin
    perform club_private.require_message_peer(c,peer);
    if message_id is null or content is null or length(btrim(content)) not between 1 and 4000 then
        raise exception 'Enter a message of up to 4,000 characters.' using errcode='22023';
    end if;
    -- A lost response can be retried with the same message ID and body, even after a block.
    select * into m from club_private.messages where id=message_id and club_id=c and sender=auth.uid() and recipient=peer and body=btrim(content);
    if found then return club_private.message_json(m); end if;
    if club_private.has_blocked(peer) then
        raise exception 'Unblock this person to send them a message.' using errcode='22023';
    end if;
    -- The same words whoever the sender is, and nothing about a block.
    if exists(select from club_private.member_blocks where blocker=peer and blocked=auth.uid()) then
        raise exception 'This message can’t be delivered.' using errcode='22023';
    end if;
    insert into club_private.messages(id,club_id,sender,recipient,body)
        values(message_id,c,auth.uid(),peer,btrim(content)) on conflict(id) do nothing returning * into m;
    if not found then
        select * into m from club_private.messages where id=message_id and club_id=c and sender=auth.uid() and recipient=peer and body=btrim(content);
        if not found then raise exception 'Message could not be sent.' using errcode='22023'; end if;
    end if;
    return club_private.message_json(m);
end $$;

create or replace function club_private.message_inbox(c text,cursor_id uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare myself uuid:=auth.uid(); boundary timestamptz;
begin
    perform club_private.require_member(c);
    if cursor_id is not null then
        select sent_at into boundary from club_private.messages where id=cursor_id and club_id=c and myself in (sender,recipient);
        if not found then raise exception 'Inbox position is unavailable.' using errcode='22023'; end if;
    end if;
    return coalesce((select jsonb_agg(jsonb_build_object('peer',p.peer,'latest',club_private.message_json(p.msg),'unread',p.unread)
            order by (p.msg).sent_at desc,(p.msg).id desc) from (
        select * from (
            select distinct on (peer) (case when m.sender=myself then m.recipient else m.sender end) as peer, m as msg,
                count(*) filter(where m.recipient=myself and m.read_at is null) over
                    (partition by case when m.sender=myself then m.recipient else m.sender end) as unread
            from club_private.messages m where m.club_id=c and myself in (m.sender,m.recipient)
              and not exists(select from club_private.member_blocks b where b.blocker=myself and b.blocked in (m.sender,m.recipient))
            order by peer, m.sent_at desc, m.id desc
        ) latest where cursor_id is null or ((latest.msg).sent_at,(latest.msg).id)<(boundary,cursor_id)
        order by (latest.msg).sent_at desc,(latest.msg).id desc limit 40
    ) p), '[]');
end $$;

create or replace function club_private.account_message_inbox(filter_club text, cursor_id uuid, cursor_unread boolean)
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
              and not exists(select from club_private.member_blocks b where b.blocker=myself and b.blocked in (m.sender,m.recipient))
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

create or replace function club_private.message_recipients(c text) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
    perform club_private.require_member(c);
    return (select coalesce(jsonb_agg(club_private.message_contact(m) order by m.name,m.id),'[]'::jsonb)
        from club_private.members m where m.club_id=c and m.id<>auth.uid() and not club_private.has_blocked(m.id));
end $$;

create or replace function club_private.message_recipient_page(c text, search text, after_name text, after_id uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare term text := club_private.search_text(btrim(coalesce(search,'')));
begin
    perform club_private.require_member(c);
    if (after_name is null)<>(after_id is null) then
        raise exception 'List position is unavailable.' using errcode='22023';
    end if;
    return (
        with matches as (
            select m.id,m.name from club_private.members m where m.club_id=c and m.id<>auth.uid()
              and (term='' or strpos(club_private.search_text(m.name),term)>0 or strpos(club_private.search_text(m.major),term)>0)
              and not club_private.has_blocked(m.id)
        ), page as (
            select * from matches
            where after_id is null or (name collate club_private.directory,id)>(after_name collate club_private.directory,after_id)
            order by name collate club_private.directory,id limit 40
        )
        select jsonb_build_object('total',(select count(*) from matches),
            'members',coalesce(jsonb_agg(club_private.message_contact(m) order by p.name collate club_private.directory,p.id),'[]'::jsonb))
        from page p join club_private.members m on m.club_id=c and m.id=p.id
    );
end $$;

create or replace function club_private.community_chat_history(c text, cursor_id uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare boundary timestamptz;
begin
    perform club_private.require_member(c);
    if cursor_id is not null then
        select sent_at into boundary from club_private.community_messages where club_id=c and id=cursor_id;
        if not found then raise exception 'Chat position is unavailable.' using errcode='22023'; end if;
    end if;
    return (
        with page as (
            select m as msg from club_private.community_messages m
            where m.club_id=c and (cursor_id is null or (m.sent_at,m.id)<(boundary,cursor_id))
              and not exists(select from club_private.member_blocks b where b.blocker=auth.uid() and b.blocked=m.sender)
            order by m.sent_at desc,m.id desc limit 40
        )
        select coalesce(jsonb_agg(club_private.community_message_json(p.msg,a.name)
            order by (p.msg).sent_at,(p.msg).id),'[]'::jsonb)
        from page p join club_private.members a on a.club_id=c and a.id=(p.msg).sender
    );
end $$;

create or replace function club_private.community_chat_previews(filter_club text)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare campus boolean:=club_private.is_usc_email(club_private.verified_email());
begin
    if filter_club is not null then perform club_private.require_member(filter_club); end if;
    return (
        with recent as (
            select latest.msg from club_private.members own
            cross join lateral (
                select m as msg from club_private.community_messages m
                where m.club_id=own.club_id
                  and not exists(select from club_private.member_blocks b where b.blocker=own.id and b.blocked=m.sender)
                order by m.sent_at desc,m.id desc limit 1
            ) latest
            where own.id=auth.uid() and (filter_club is null or own.club_id=filter_club)
              and (campus or club_private.approved_alum(own.club_id,own.id))
            order by (latest.msg).sent_at desc,(latest.msg).id desc limit 40
        )
        select coalesce(jsonb_agg(club_private.community_message_json(r.msg,a.name)),'[]'::jsonb)
        from recent r join club_private.members a on a.club_id=(r.msg).club_id and a.id=(r.msg).sender
    );
end $$;
