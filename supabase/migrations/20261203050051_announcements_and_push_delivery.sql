-- In-app announcements survive opt-outs and delivery failures. Push work is committed with the post.
create table club_private.announcements (
    id uuid primary key,
    club_id text not null references club_private.clubs on delete cascade,
    title text not null check(length(trim(title)) between 1 and 100),
    body text not null check(length(trim(body)) between 1 and 2000),
    posted_at timestamptz not null default now()
);
create index announcements_latest on club_private.announcements(club_id,posted_at desc,id desc);
create table club_private.announcement_preferences (
    club_id text not null, member_id uuid not null, enabled boolean not null,
    primary key(club_id,member_id),
    foreign key(club_id,member_id) references club_private.members(club_id,id) on delete cascade
);
create table club_private.push_devices (
    id uuid primary key default gen_random_uuid(), installation uuid unique not null,
    member_id uuid not null references auth.users on delete cascade,
    session_id uuid not null references auth.sessions on delete cascade,
    token text not null check(length(token) between 32 and 256 and token ~ '^[0-9a-f]+$'), sandbox boolean not null,
    unique(token,sandbox)
);
create index push_devices_member on club_private.push_devices(member_id);
create index push_devices_session on club_private.push_devices(session_id);
create table club_private.announcement_deliveries (
    id bigint generated always as identity primary key,
    announcement_id uuid not null references club_private.announcements on delete cascade,
    device_id uuid not null references club_private.push_devices on delete cascade,
    available_at timestamptz not null default now(), lease uuid, attempts integer not null default 0,
    unique(announcement_id,device_id)
);
create index announcement_deliveries_ready on club_private.announcement_deliveries(available_at,id);
create index announcement_deliveries_device on club_private.announcement_deliveries(device_id);
alter table club_private.announcements enable row level security;
alter table club_private.announcement_preferences enable row level security;
alter table club_private.push_devices enable row level security;
alter table club_private.announcement_deliveries enable row level security;
revoke all on club_private.announcements, club_private.announcement_preferences, club_private.push_devices,
    club_private.announcement_deliveries from public,anon,authenticated;

create function club_private.announcement_board(c text) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
    perform club_private.require_member(c);
    return jsonb_build_object('pushEnabled',coalesce((select enabled from club_private.announcement_preferences
        where club_id=c and member_id=auth.uid()),true), 'posts',coalesce((
        select jsonb_agg(jsonb_build_object('id',id,'title',title,'body',body,'postedAt',extract(epoch from posted_at))
            order by posted_at desc,id desc)
        from (select id,title,body,posted_at from club_private.announcements where club_id=c order by posted_at desc,id desc limit 100) recent
    ),'[]'::jsonb));
end $$;

create function club_private.publish_announcement(c text,post_id uuid,title text,body text) returns jsonb
language plpgsql security definer set search_path='' as $$
begin
    perform club_private.require_member(c);
    if not club_private.can_operate_club(c) and not (club_private.eligible_leader(c,auth.uid()) and exists(
        select from club_private.club_eboard where club_id=c and member_id=auth.uid())) then
        raise exception 'Current club leadership or e-board membership required.' using errcode='42501';
    end if;
    insert into club_private.announcements(id,club_id,title,body) values(post_id,c,btrim(title),btrim(body)) on conflict(id) do nothing;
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

create function club_private.set_announcement_push(c text,enabled boolean) returns jsonb
language plpgsql security definer set search_path='' as $$
begin
    perform club_private.require_member(c);
    insert into club_private.announcement_preferences values(c,auth.uid(),enabled)
        on conflict(club_id,member_id) do update set enabled=excluded.enabled;
    if not enabled then
        delete from club_private.announcement_deliveries q using club_private.push_devices d, club_private.announcements a
        where d.id=q.device_id and d.member_id=auth.uid() and a.id=q.announcement_id and a.club_id=c;
    end if;
    return club_private.announcement_board(c);
end $$;

create function club_private.update_push_device(installation_id uuid,device_token text,development boolean) returns void
language plpgsql security definer set search_path='' as $$
declare sid uuid:=nullif(current_setting('request.jwt.claims',true),'')::jsonb->>'session_id';
begin
    perform club_private.verified_email();
    if device_token is null then
        delete from club_private.push_devices d where d.installation=installation_id and d.member_id=auth.uid();
        return;
    end if;
    if not exists(select from auth.sessions s where s.id=sid and s.user_id=auth.uid()) then
        raise exception 'Sign in again to register notifications.' using errcode='42501';
    end if;
    -- A reinstallation, account change, or token rotation must discard the old recipient's queued work.
    delete from club_private.push_devices d where (d.installation=installation_id or (d.token=device_token and d.sandbox=development))
        and (d.installation,d.token,d.sandbox,d.member_id,d.session_id) <> (installation_id,device_token,development,auth.uid(),sid);
    insert into club_private.push_devices(installation,member_id,session_id,token,sandbox)
        values(installation_id,auth.uid(),sid,device_token,development) on conflict do nothing;
end $$;

create function public.announcement_board(c text) returns jsonb language sql stable security invoker set search_path=''
as $$ select club_private.announcement_board(c) $$;
create function public.publish_announcement(c text,post_id uuid,title text,body text) returns jsonb language sql security invoker set search_path=''
as $$ select club_private.publish_announcement(c,post_id,title,body) $$;
create function public.set_announcement_push(c text,enabled boolean) returns jsonb language sql security invoker set search_path=''
as $$ select club_private.set_announcement_push(c,enabled) $$;
create function public.update_push_device(installation_id uuid,device_token text,development boolean) returns void language sql security invoker set search_path=''
as $$ select club_private.update_push_device(installation_id,device_token,development) $$;

revoke all on function public.announcement_board(text), public.publish_announcement(text,uuid,text,text),
    public.set_announcement_push(text,boolean), public.update_push_device(uuid,text,boolean),
    club_private.announcement_board(text), club_private.publish_announcement(text,uuid,text,text),
    club_private.set_announcement_push(text,boolean),club_private.update_push_device(uuid,text,boolean) from public,anon;
grant execute on function public.announcement_board(text), public.publish_announcement(text,uuid,text,text),
    public.set_announcement_push(text,boolean), public.update_push_device(uuid,text,boolean),
    club_private.announcement_board(text), club_private.publish_announcement(text,uuid,text,text),
    club_private.set_announcement_push(text,boolean),club_private.update_push_device(uuid,text,boolean) to authenticated;

-- Only the trusted worker may see tokens. Recheck membership, verified identity, session and preference at delivery.
create function public.take_announcement_pushes() returns jsonb language plpgsql security definer set search_path='' as $$
declare rows jsonb;
begin
    delete from club_private.announcement_deliveries q using club_private.announcements a
        where a.id=q.announcement_id and (a.posted_at<now()-interval '24 hours' or (q.attempts>=10 and q.available_at<=now()));
    with eligible as (
        select q.id,a.id post,a.club_id,c.name,d.member_id,a.title,left(a.body,180) as body,d.token,d.sandbox
        from club_private.announcement_deliveries q
        join club_private.announcements a on a.id=q.announcement_id
        join club_private.clubs c on c.id=a.club_id
        join club_private.push_devices d on d.id=q.device_id
        join auth.users u on u.id=d.member_id
        join auth.sessions s on s.id=d.session_id and s.user_id=u.id and (s.not_after is null or s.not_after>now())
        join club_private.members m on m.id=d.member_id and m.club_id=c.id
        left join club_private.announcement_preferences p on p.member_id=d.member_id and p.club_id=c.id
        where q.available_at<=now() and q.attempts<10 and coalesce(p.enabled,true) and u.email_confirmed_at is not null
            and not coalesce(u.is_anonymous,false) and u.raw_app_meta_data->>'provider'='email'
            and (club_private.is_usc_email(u.email) or club_private.approved_alum(c.id,u.id))
        order by q.available_at,q.id limit 50 for update of q skip locked
    ), claimed as (
        update club_private.announcement_deliveries q set attempts=q.attempts+1,lease=gen_random_uuid(),available_at=now()+interval '2 minutes'
        from eligible e where q.id=e.id returning q.id,q.lease,e.post,e.club_id,e.name,e.member_id,e.title,e.body,e.token,e.sandbox
    ) select coalesce(jsonb_agg(to_jsonb(claimed)),'[]'::jsonb) into rows from claimed;
    return rows;
end $$;

create function public.finish_announcement_push(delivery bigint,claim uuid,outcome text) returns void language plpgsql security definer set search_path='' as $$
declare device uuid;
begin
    if outcome='delivered' then
        delete from club_private.announcement_deliveries where id=delivery and lease=claim;
    elsif outcome='invalid' then
        delete from club_private.announcement_deliveries where id=delivery and lease=claim returning device_id into device;
        delete from club_private.push_devices where id=device;
    elsif outcome='retry' then
        update club_private.announcement_deliveries set lease=null,available_at=now()+make_interval(secs=>least(3600,60*(2^attempts)::integer))
        where id=delivery and lease=claim;
    else raise exception 'Unknown delivery outcome.';
    end if;
end $$;
revoke all on function public.take_announcement_pushes(),public.finish_announcement_push(bigint,uuid,text) from public,anon,authenticated;
grant execute on function public.take_announcement_pushes(),public.finish_announcement_push(bigint,uuid,text) to service_role;
