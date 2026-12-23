-- Clients decode photos as Base64 inside a whole roster or inbox, so one unreadable value would hide every row.
update club_private.members set "photoData"=null
    where length("photoData")%4<>0 or "photoData" !~ '^[A-Za-z0-9+/]*={0,2}$';
update club_private.alumni_profiles set "photoData"=null
    where length("photoData")%4<>0 or "photoData" !~ '^[A-Za-z0-9+/]*={0,2}$';
alter table club_private.members add constraint members_photo_base64
    check (length("photoData")%4=0 and "photoData" ~ '^[A-Za-z0-9+/]*={0,2}$');
alter table club_private.alumni_profiles add constraint alumni_profiles_photo_base64
    check (length("photoData")%4=0 and "photoData" ~ '^[A-Za-z0-9+/]*={0,2}$');

-- Claim only what the worker sends immediately. A mute, sign-out or removal then applies to
-- everything still queued, and an interrupted run doesn't spend attempts on unsent work.
create or replace function public.take_announcement_pushes() returns jsonb language plpgsql security definer set search_path='' as $$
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
        order by q.available_at,q.id limit 10 for update of q skip locked
    ), claimed as (
        update club_private.announcement_deliveries q set attempts=q.attempts+1,lease=gen_random_uuid(),available_at=now()+interval '2 minutes'
        from eligible e where q.id=e.id returning q.id,q.lease,e.post,e.club_id,e.name,e.member_id,e.title,e.body,e.token,e.sandbox
    ) select coalesce(jsonb_agg(to_jsonb(claimed)),'[]'::jsonb) into rows from claimed;
    return rows;
end $$;

-- Events run late. Organizers can record arrivals for a day after the scheduled end.
create or replace function club_private.event_member_status(c text, eid uuid, member_code text, admit boolean) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
    attendee club_private.members;
    reservation club_private.tickets;
    result text;
begin
    perform club_private.require_member(c,true);
    perform from club_private.events e where e.id=eid and e.club_id=c
        and e."canceledAt" is null and e."endsAt">now()-interval '24 hours' for share;
    if not found then raise exception 'This event is closed for check-in.'; end if;
    -- Restrict the lookup to this club, even when the pass is valid in another club.
    select m.* into attendee from club_private.member_passes p
        join club_private.members m on m.club_id=c and m.id=p.owner
        where p.code=upper(replace(trim(member_code),'-',''));
    if not found then raise exception 'No member of this club matches that code.'; end if;
    select * into reservation from club_private.tickets t where t.club_id=c and t."eventID"=eid
        and t.owner=attendee.id for update;
    if not found then result:='noRSVP';
    elsif reservation."checkedIn" then result:='alreadyCheckedIn';
    elsif admit is true then
        update club_private.tickets set "checkedIn"=true where id=reservation.id;
        result:='checkedIn';
    else result:='going';
    end if;
    return jsonb_build_object('memberID',attendee.id,'name',attendee.name,
        'kind',coalesce(club_private.graduation_kind(attendee."graduationTerm",attendee."graduationYear"),attendee.kind),
        'status',result);
end $$;
