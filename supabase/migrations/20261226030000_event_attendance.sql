-- Who is coming, for the people who can check members in: the owner and admins.
create function club_private.event_attendees(c text, eid uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
    perform club_private.require_member(c,true);
    if not exists(select from club_private.events where club_id=c and id=eid) then
        raise exception 'This event is no longer available.' using errcode='22023';
    end if;
    return (select coalesce(jsonb_agg(jsonb_build_object('id',m.id,'name',m.name,'checkedIn',t."checkedIn")
            order by m.name collate club_private.directory,m.id),'[]'::jsonb)
        from club_private.tickets t join club_private.members m on m.club_id=t.club_id and m.id=t.owner
        where t.club_id=c and t."eventID"=eid);
end $$;
create function public.event_attendees(c text, eid uuid) returns jsonb
language sql stable security invoker set search_path='' as $$ select club_private.event_attendees(c,eid) $$;
revoke all on function club_private.event_attendees(text,uuid), public.event_attendees(text,uuid) from public, anon;
grant execute on function club_private.event_attendees(text,uuid), public.event_attendees(text,uuid) to authenticated;
