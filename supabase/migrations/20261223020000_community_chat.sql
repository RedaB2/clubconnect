-- One text channel per club. Deleting a membership removes that sender's posts.
create table club_private.community_messages (
    id uuid primary key,
    club_id text not null,
    sender uuid not null,
    body text not null check (length(body) between 1 and 4000 and body ~ '[^[:space:]]'),
    sent_at timestamptz not null default clock_timestamp(),
    foreign key (club_id,sender) references club_private.members(club_id,id) on delete cascade
);
create index community_messages_history on club_private.community_messages(club_id,sent_at desc,id desc);
create index community_messages_author on club_private.community_messages(club_id,sender);
alter table club_private.community_messages enable row level security;
revoke all on club_private.community_messages from public, anon, authenticated;

create function club_private.community_message_json(m club_private.community_messages, sender_name text)
returns jsonb language sql stable set search_path='' as $$
    select jsonb_build_object('id',m.id,'clubID',m.club_id,'sender',m.sender,'senderName',sender_name,
                              'body',m.body,'sentAt',m.sent_at)
$$;
revoke all on function club_private.community_message_json(club_private.community_messages,text) from public,anon,authenticated;

create function club_private.community_chat_history(c text, cursor_id uuid)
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
            order by m.sent_at desc,m.id desc limit 40
        )
        select coalesce(jsonb_agg(club_private.community_message_json(p.msg,a.name)
            order by (p.msg).sent_at,(p.msg).id),'[]'::jsonb)
        from page p join club_private.members a on a.club_id=c and a.id=(p.msg).sender
    );
end $$;

-- Fetch just the latest message per joined club, without granting access to any other membership.
create function club_private.community_chat_previews(filter_club text)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare campus boolean:=club_private.is_usc_email(club_private.verified_email());
begin
    if filter_club is not null then perform club_private.require_member(filter_club); end if;
    return (
        with recent as (
            select latest.msg from club_private.members own
            cross join lateral (
                select m as msg from club_private.community_messages m
                where m.club_id=own.club_id order by m.sent_at desc,m.id desc limit 1
            ) latest
            where own.id=auth.uid() and (filter_club is null or own.club_id=filter_club)
              and (campus or club_private.approved_alum(own.club_id,own.id))
            order by (latest.msg).sent_at desc,(latest.msg).id desc limit 40
        )
        select coalesce(jsonb_agg(club_private.community_message_json(r.msg,a.name)),'[]'::jsonb)
        from recent r join club_private.members a on a.club_id=(r.msg).club_id and a.id=(r.msg).sender
    );
end $$;

create function club_private.send_community_message(c text,message_id uuid,content text)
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
        select * into m from club_private.community_messages
        where id=message_id and club_id=c and sender=auth.uid() and body=content;
        if not found then raise exception 'Message could not be sent.' using errcode='22023'; end if;
    end if;
    return club_private.community_message_json(m,
        (select name from club_private.members where club_id=c and id=auth.uid()));
end $$;

create function club_private.can_listen_to_community_chat(channel text)
returns boolean language plpgsql stable security definer set search_path='' as $$
declare campus boolean:=club_private.is_usc_email(club_private.verified_email());
begin
    return exists(select from club_private.members m where m.id=auth.uid()
        and channel='club-chat:'||m.club_id and (campus or club_private.approved_alum(m.club_id,m.id)));
end $$;
create policy member_community_chat on realtime.messages for select to authenticated
using (extension='broadcast' and (select club_private.can_listen_to_community_chat((select realtime.topic()))));

create function public.community_chat_history(c text,cursor_id uuid default null)
returns jsonb language sql stable set search_path='' as $$
    select club_private.community_chat_history(c,cursor_id)
$$;
create function public.community_chat_previews(filter_club text default null)
returns jsonb language sql stable set search_path='' as $$
    select club_private.community_chat_previews(filter_club)
$$;
create function public.send_community_message(c text,message_id uuid,content text)
returns jsonb language sql set search_path='' as $$
    select club_private.send_community_message(c,message_id,content)
$$;

revoke all on function club_private.community_chat_history(text,uuid),public.community_chat_history(text,uuid),
    club_private.community_chat_previews(text),public.community_chat_previews(text),
    club_private.send_community_message(text,uuid,text),public.send_community_message(text,uuid,text),
    club_private.can_listen_to_community_chat(text) from public,anon;
grant execute on function club_private.community_chat_history(text,uuid),public.community_chat_history(text,uuid),
    club_private.community_chat_previews(text),public.community_chat_previews(text),
    club_private.send_community_message(text,uuid,text),public.send_community_message(text,uuid,text),
    club_private.can_listen_to_community_chat(text) to authenticated;
