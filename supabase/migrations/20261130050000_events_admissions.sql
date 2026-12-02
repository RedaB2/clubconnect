alter table club_private.events add column "canceledAt" timestamptz;

-- Keep the attendee's ticket and shared link available as a record of the cancellation.
create function club_private.cancel_event(c text, eid uuid)
returns void language plpgsql security definer set search_path='' as $$
begin
    perform club_private.require_member(c,true);
    update club_private.events set "canceledAt"=coalesce("canceledAt",clock_timestamp())
    where club_id=c and id=eid and ("endsAt">now() or "canceledAt" is not null);
    if not found then raise exception 'Only a current or upcoming event can be canceled.'; end if;
end $$;

create function public.cancel_event(c text,eid uuid) returns jsonb language plpgsql set search_path='' as $$
begin
    perform club_private.cancel_event(c,eid);
    return club_private.snapshot(c);
end $$;

-- A graduated owner can reopen admissions to recruit a student successor.
create function club_private.reopen_admissions(c text)
returns void language plpgsql security definer set search_path='' as $$
begin
    perform club_private.lock_owner(c);
    update club_private.clubs set open_enrollment=true where id=c;
end $$;
create function public.reopen_admissions(c text) returns jsonb language plpgsql set search_path='' as $$
begin
    perform club_private.reopen_admissions(c);
    return club_private.snapshot(c);
end $$;

revoke all on function public.cancel_event(text,uuid), club_private.cancel_event(text,uuid),
    public.reopen_admissions(text), club_private.reopen_admissions(text) from public,anon;
grant execute on function public.cancel_event(text,uuid), club_private.cancel_event(text,uuid),
    public.reopen_admissions(text), club_private.reopen_admissions(text) to authenticated;

create or replace function club_private.save_club(c text, entry jsonb)
returns void language plpgsql security definer set search_path='' as $$
begin
    perform club_private.require_member(c, true);
    update club_private.clubs set
        open_enrollment = coalesce((entry->>'admissionsOpen')::boolean, open_enrollment),
        name = trim(entry->>'name'),
        "fullName" = trim(entry->>'fullName'),
        about = entry->>'about',
        "accentHex" = entry->>'accentHex',
        -- Older builds send only the primary color. Preserve the saved secondary color.
        "secondaryHex" = coalesce(entry->>'secondaryHex', "secondaryHex"),
        "logoData" = entry->>'logoData'
    where id = c;
end $$;

create or replace function club_private.save_event(c text, entry jsonb)
returns void language plpgsql security definer set search_path='' as $$
begin
    perform club_private.require_member(c,true);
    insert into club_private.events as existing(id,club_id,title,summary,location,"startsAt","endsAt",category)
    values((entry->>'id')::uuid,c,trim(entry->>'title'),entry->>'summary',trim(entry->>'location'),
        (entry->>'startsAt')::timestamptz,(entry->>'endsAt')::timestamptz,entry->>'category')
    on conflict (id) do update set title=excluded.title,summary=excluded.summary,location=excluded.location,
        "startsAt"=excluded."startsAt","endsAt"=excluded."endsAt",category=excluded.category where existing.club_id=c and existing."canceledAt" is null;
    if not found then raise exception 'Event unavailable.'; end if;
end $$;

create or replace function club_private.rsvp(c text, eid uuid, attending boolean)
returns void language plpgsql security definer set search_path='' as $$
declare finish timestamptz; canceled timestamptz;
begin
    perform club_private.require_member(c);
    select "endsAt", "canceledAt" into finish, canceled from club_private.events
        where id=eid and club_id=c for share;
    if canceled is not null then raise exception 'This event was canceled.'; end if;
    if finish is null or finish<=now() then raise exception 'This event is closed.'; end if;
    if attending then
        insert into club_private.tickets (club_id,"eventID",owner) values (c,eid,auth.uid()) on conflict ("eventID",owner) do nothing;
    else
        perform from club_private.tickets where "eventID"=eid and owner=auth.uid() and club_id=c for update;
        if exists(select from club_private.tickets where "eventID"=eid and owner=auth.uid() and "checkedIn") then
            raise exception 'This ticket has already been checked in.';
        end if;
        delete from club_private.tickets where "eventID"=eid and owner=auth.uid() and club_id=c;
    end if;
end $$;

create or replace function club_private.check_in(c text, eid uuid, ticket_code text)
returns text language plpgsql security definer set search_path='' as $$
declare attendee uuid;
begin
    perform club_private.require_member(c,true);
    perform from club_private.events where id=eid and club_id=c and "canceledAt" is null for share;
    if not found then raise exception 'Event unavailable for check-in.'; end if;
    update club_private.tickets set "checkedIn"=true where club_id=c and "eventID"=eid and code=upper(trim(ticket_code))
        and not "checkedIn" returning owner into attendee;
    if attendee is null then
        if exists(select from club_private.tickets where club_id=c and "eventID"=eid and code=upper(trim(ticket_code))) then
            raise exception 'This ticket has already been checked in.';
        end if;
        raise exception 'No matching ticket for this event.';
    end if;
    return (select name from club_private.members where club_id=c and id=attendee);
end $$;
