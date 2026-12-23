-- One ballot per member per poll. The composite keys also prevent cross-club ballots.
create table club_private.polls (
    club_id text not null references club_private.clubs on delete cascade,
    id uuid not null,
    question text not null check (length(question) between 1 and 160),
    choices text[] not null check (cardinality(choices) between 2 and 5),
    posted_at timestamptz not null default now(),
    ends_at timestamptz not null check (ends_at > posted_at),
    primary key (club_id, id)
);
create index polls_latest on club_private.polls(club_id, posted_at desc, id desc);

create table club_private.poll_votes (
    club_id text not null,
    poll_id uuid not null,
    member_id uuid not null,
    choice integer not null check (choice between 0 and 4),
    primary key (club_id, poll_id, member_id),
    foreign key (club_id, poll_id) references club_private.polls on delete cascade,
    foreign key (club_id, member_id) references club_private.members(club_id, id) on delete cascade
);
create index poll_votes_member on club_private.poll_votes(club_id, member_id);
alter table club_private.polls enable row level security;
alter table club_private.poll_votes enable row level security;
revoke all on club_private.polls, club_private.poll_votes from public, anon, authenticated;

-- No voter IDs or individual ballots leave this function. App indexes start at zero.
create function club_private.poll_result(p club_private.polls) returns jsonb
language sql stable set search_path='' as $$
    select jsonb_build_object(
        'clubID', p.club_id, 'id', p.id, 'question', p.question,
        'postedAt', extract(epoch from p.posted_at), 'endsAt', extract(epoch from p.ends_at),
        'choices', jsonb_agg(jsonb_build_object('title', title, 'votes', votes) order by idx),
        'selection', max(idx) filter (where mine)
    ) from (
        select o.title, o.pos - 1 as idx, count(v.member_id) as votes, bool_or(v.member_id=auth.uid()) as mine
        from unnest(p.choices) with ordinality o(title, pos)
        left join club_private.poll_votes v on v.club_id=p.club_id and v.poll_id=p.id and v.choice=o.pos-1
        group by o.pos, o.title
    ) totals
$$;
revoke all on function club_private.poll_result(club_private.polls) from public, anon, authenticated;

create function club_private.club_polls(c text) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
    perform club_private.require_member(c);
    return (select coalesce(jsonb_agg(club_private.poll_result(p) order by p.posted_at desc, p.id desc), '[]'::jsonb)
        from (select * from club_private.polls where club_id=c order by posted_at desc, id desc limit 50) p);
end $$;

create function club_private.publish_poll(c text, pid uuid, prompt text, options text[], days integer) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
    p club_private.polls;
    clean text[];
    trimmed text:=btrim(prompt, E' \t\n\r');
begin
    perform club_private.require_member(c);
    if not club_private.can_operate_club(c) and not (club_private.eligible_leader(c,auth.uid()) and exists(
        select from club_private.club_eboard where club_id=c and member_id=auth.uid())) then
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
    insert into club_private.polls(club_id,id,question,choices,ends_at)
        values(c,pid,trimmed,clean,now()+days*interval '24 hours') on conflict do nothing;
    select * into strict p from club_private.polls where club_id=c and id=pid;
    if p.question<>trimmed or p.choices<>clean or p.ends_at<>p.posted_at+days*interval '24 hours' then
        raise exception 'This poll was already posted. Refresh the feed.' using errcode='22023';
    end if;
    return club_private.poll_result(p);
end $$;

create function club_private.vote_poll(c text, pid uuid, selection integer) returns jsonb
language plpgsql security definer set search_path='' as $$
declare p club_private.polls;
begin
    perform club_private.require_member(c);
    select * into p from club_private.polls where club_id=c and id=pid;
    if not found or p.ends_at<=clock_timestamp() then
        raise exception 'This poll has closed or is unavailable. Refresh the feed.' using errcode='22023';
    end if;
    if selection is null or selection < 0 or selection >= cardinality(p.choices) then
        raise exception 'Choose an option from this poll.' using errcode='22023';
    end if;
    insert into club_private.poll_votes(club_id,poll_id,member_id,choice) values(c,pid,auth.uid(),selection)
        on conflict (club_id,poll_id,member_id) do update set choice=excluded.choice;
    return club_private.poll_result(p);
end $$;

create function public.club_polls(c text) returns jsonb
language sql stable security invoker set search_path='' as $$ select club_private.club_polls(c) $$;
create function public.publish_poll(c text, pid uuid, prompt text, options text[], days integer) returns jsonb
language sql security invoker set search_path='' as $$ select club_private.publish_poll(c,pid,prompt,options,days) $$;
create function public.vote_poll(c text, pid uuid, selection integer) returns jsonb
language sql security invoker set search_path='' as $$ select club_private.vote_poll(c,pid,selection) $$;

revoke all on function public.club_polls(text), public.publish_poll(text,uuid,text,text[],integer),
    public.vote_poll(text,uuid,integer), club_private.club_polls(text), club_private.publish_poll(text,uuid,text,text[],integer),
    club_private.vote_poll(text,uuid,integer) from public,anon;
grant execute on function public.club_polls(text), public.publish_poll(text,uuid,text,text[],integer),
    public.vote_poll(text,uuid,integer), club_private.club_polls(text), club_private.publish_poll(text,uuid,text,text[],integer),
    club_private.vote_poll(text,uuid,integer) to authenticated;
