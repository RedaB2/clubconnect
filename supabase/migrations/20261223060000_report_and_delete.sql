-- Who posted, so nobody reports their own post. Earlier posts have no recorded author.
alter table club_private.polls add column author uuid references auth.users on delete set null;
alter table club_private.announcements add column author uuid references auth.users on delete set null;
create index polls_author on club_private.polls(author);
create index announcements_author on club_private.announcements(author);

-- A removed chat message keeps its row, so its place, sender and time stay in the conversation.
-- Its text is replaced, which also gives app versions that don't know removed_by something to show.
alter table club_private.community_messages add column removed_by text check (removed_by in ('sender','board'));

-- Each report keeps a copy of the text, because the post may be gone before anyone reads the report.
create table club_private.content_reports (
    id bigint generated always as identity primary key,
    reported_at timestamptz not null default now(),
    club_id text not null references club_private.clubs on delete cascade,
    kind text not null check (kind in ('message','poll','announcement')),
    post_id uuid not null,
    content text not null,
    author uuid references auth.users on delete cascade,
    reporter uuid references auth.users on delete set null,
    unique (club_id,kind,post_id,reporter)
);
create index content_reports_author on club_private.content_reports(author);
create index content_reports_reporter on club_private.content_reports(reporter);
alter table club_private.content_reports enable row level security;
revoke all on club_private.content_reports from public, anon, authenticated;

-- The same people who can publish updates: owner, admins and e-board.
create function club_private.can_manage_posts(c text) returns boolean
language sql stable security definer set search_path='' as $$
    select club_private.can_operate_club(c) or (club_private.eligible_leader(c,auth.uid()) and exists(
        select from club_private.club_eboard where club_id=c and member_id=auth.uid()))
$$;
revoke all on function club_private.can_manage_posts(text) from public, anon, authenticated;

create function club_private.report_post(c text, kind text, post_id uuid) returns void
language plpgsql security definer set search_path='' as $$
declare writer uuid; copy text;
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
    end if;
    if copy is null then raise exception 'This is no longer available.' using errcode='22023'; end if;
    if writer=auth.uid() then raise exception 'You can’t report your own post.' using errcode='22023'; end if;
    insert into club_private.content_reports(club_id,kind,post_id,content,author,reporter)
        values(c,report_post.kind,report_post.post_id,copy,writer,auth.uid()) on conflict do nothing;
end $$;

-- Polls and announcements disappear, along with their votes and unsent alerts through the existing foreign keys.
-- Chat messages leave a trace that says whether the sender or the board removed them, but not which leader.
-- Deleting something that is already gone does nothing.
create function club_private.delete_post(c text, kind text, post_id uuid) returns void
language plpgsql security definer set search_path='' as $$
declare manages boolean; writer uuid;
begin
    perform club_private.require_member(c);
    manages:=club_private.can_manage_posts(c);
    if kind='message' then
        select m.sender into writer from club_private.community_messages m where m.club_id=c and m.id=delete_post.post_id;
        if writer<>auth.uid() and not manages then
            raise exception 'You can only delete your own messages.' using errcode='42501';
        end if;
        update club_private.community_messages m
            set removed_by=case when writer=auth.uid() then 'sender' else 'board' end,
                body=case when writer=auth.uid() then 'Message removed' else 'Removed by the board' end
            where m.club_id=c and m.id=delete_post.post_id and m.removed_by is null;
        if found then perform realtime.send('{}'::jsonb,'changed','club-chat:'||c,true); end if;
    elsif not manages then
        raise exception 'Current club leadership or e-board membership required.' using errcode='42501';
    elsif kind='poll' then
        delete from club_private.polls p where p.club_id=c and p.id=delete_post.post_id;
    elsif kind='announcement' then
        delete from club_private.announcements a where a.club_id=c and a.id=delete_post.post_id;
    else raise exception 'This is no longer available.' using errcode='22023';
    end if;
end $$;

create function public.report_post(c text, kind text, post_id uuid) returns void
language sql security invoker set search_path='' as $$ select club_private.report_post(c,kind,post_id) $$;
create function public.delete_post(c text, kind text, post_id uuid) returns void
language sql security invoker set search_path='' as $$ select club_private.delete_post(c,kind,post_id) $$;
revoke all on function club_private.report_post(text,text,uuid), public.report_post(text,text,uuid),
    club_private.delete_post(text,text,uuid), public.delete_post(text,text,uuid) from public, anon;
grant execute on function club_private.report_post(text,text,uuid), public.report_post(text,text,uuid),
    club_private.delete_post(text,text,uuid), public.delete_post(text,text,uuid) to authenticated;

-- The functions below keep their signatures. Earlier app versions ignore the added "removedBy" and "mine" fields.
create or replace function club_private.community_message_json(m club_private.community_messages, sender_name text)
returns jsonb language sql stable set search_path='' as $$
    select jsonb_build_object('id',m.id,'clubID',m.club_id,'sender',m.sender,'senderName',sender_name,
                              'body',m.body,'sentAt',m.sent_at,'removedBy',m.removed_by)
$$;

create or replace function club_private.send_community_message(c text,message_id uuid,content text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare m club_private.community_messages;
begin
    perform club_private.require_member(c);
    content:=regexp_replace(content,'^[[:space:]]+|[[:space:]]+$','','g');
    if message_id is null or content is null or length(content) not between 1 and 4000 then
        raise exception 'Enter a message of up to 4,000 characters.' using errcode='22023';
    end if;
    insert into club_private.community_messages(id,club_id,sender,body)
        values(message_id,c,auth.uid(),content) on conflict(id) do nothing returning * into m;
    if found then
        -- Signals contain no text or sender details. Every history request checks current access again.
        perform realtime.send('{}'::jsonb,'changed','club-chat:'||c,true);
    else
        -- A retry can arrive after the message was removed. Confirm it so the outbox clears, and keep it removed.
        select * into m from club_private.community_messages
        where id=message_id and club_id=c and sender=auth.uid() and (body=content or removed_by is not null);
        if not found then raise exception 'Message could not be sent.' using errcode='22023'; end if;
    end if;
    return club_private.community_message_json(m,
        (select name from club_private.members where club_id=c and id=auth.uid()));
end $$;

create or replace function club_private.poll_result(p club_private.polls) returns jsonb
language sql stable set search_path='' as $$
    select jsonb_build_object(
        'clubID', p.club_id, 'id', p.id, 'question', p.question,
        'postedAt', extract(epoch from p.posted_at), 'endsAt', extract(epoch from p.ends_at),
        'mine', coalesce(p.author=auth.uid(),false),
        'choices', jsonb_agg(jsonb_build_object('title', title, 'votes', votes) order by idx),
        'selection', max(idx) filter (where mine)
    ) from (
        select o.title, o.pos - 1 as idx, count(v.member_id) as votes, bool_or(v.member_id=auth.uid()) as mine
        from unnest(p.choices) with ordinality o(title, pos)
        left join club_private.poll_votes v on v.club_id=p.club_id and v.poll_id=p.id and v.choice=o.pos-1
        group by o.pos, o.title
    ) totals
$$;

create or replace function club_private.publish_poll(c text, pid uuid, prompt text, options text[], days integer) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
    p club_private.polls;
    clean text[];
    trimmed text:=btrim(prompt, E' \t\n\r');
begin
    perform club_private.require_member(c);
    if not club_private.can_manage_posts(c) then
        raise exception 'Current club leadership or e-board membership required.' using errcode='42501';
    end if;
    if pid is null or trimmed is null or length(trimmed) not between 1 and 160
       or days is null or days not in (1,3,7) or options is null
       or array_ndims(options) <> 1 or cardinality(options) not between 2 and 5 then
        raise exception 'Use a question of up to 160 characters, 2–5 options and a valid duration.' using errcode='22023';
    end if;
    clean:=array(select btrim(item, E' \t\n\r') from unnest(options) with ordinality o(item,pos) order by pos);
    if (select count(distinct lower(item)) from unnest(clean) item where length(item) between 1 and 60) <> cardinality(clean) then
        raise exception 'Use distinct options of up to 60 characters each.' using errcode='22023';
    end if;
    insert into club_private.polls(club_id,id,question,choices,ends_at,author)
        values(c,pid,trimmed,clean,now()+days*interval '24 hours',auth.uid()) on conflict do nothing;
    select * into strict p from club_private.polls where club_id=c and id=pid;
    if p.question<>trimmed or p.choices<>clean or p.ends_at<>p.posted_at+days*interval '24 hours' then
        raise exception 'This poll was already posted. Refresh the feed.' using errcode='22023';
    end if;
    return club_private.poll_result(p);
end $$;

create or replace function club_private.announcement_board(c text) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
    perform club_private.require_member(c);
    return jsonb_build_object('pushEnabled',coalesce((select enabled from club_private.announcement_preferences
        where club_id=c and member_id=auth.uid()),true), 'posts',coalesce((
        select jsonb_agg(jsonb_build_object('id',id,'title',title,'body',body,'postedAt',extract(epoch from posted_at),
                'mine',coalesce(author=auth.uid(),false))
            order by posted_at desc,id desc)
        from (select id,title,body,posted_at,author from club_private.announcements where club_id=c order by posted_at desc,id desc limit 100) recent
    ),'[]'::jsonb));
end $$;

create or replace function club_private.publish_announcement(c text,post_id uuid,title text,body text) returns jsonb
language plpgsql security definer set search_path='' as $$
begin
    perform club_private.require_member(c);
    if not club_private.can_manage_posts(c) then
        raise exception 'Current club leadership or e-board membership required.' using errcode='42501';
    end if;
    insert into club_private.announcements(id,club_id,title,body,author)
        values(post_id,c,btrim(title),btrim(body),auth.uid()) on conflict(id) do nothing;
    if found then
        insert into club_private.announcement_deliveries(announcement_id,device_id)
            select post_id,d.id from club_private.push_devices d
            join club_private.members m on m.id=d.member_id and m.club_id=c
            left join club_private.announcement_preferences p on p.club_id=c and p.member_id=d.member_id
            where coalesce(p.enabled,true);
    elsif not exists(select from club_private.announcements a where a.club_id=c and a.id=post_id
                     and a.title=btrim(publish_announcement.title) and a.body=btrim(publish_announcement.body)) then
        raise exception 'Choose a new announcement ID.';
    end if;
    return club_private.announcement_board(c);
end $$;
