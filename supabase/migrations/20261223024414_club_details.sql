-- Give new event cards a stable feed position independent of their scheduled time.
-- Existing events have no reliable publication date and sort behind dated posts.
alter table club_private.events add column "postedAt" timestamptz;
alter table club_private.events alter column "postedAt" set default now();

alter table club_private.clubs add column rules text not null default '' check (length(rules) <= 4000);

create or replace function club_private.save_club(c text, entry jsonb)
returns void language plpgsql security definer set search_path='' as $$
begin
    perform club_private.require_member(c, true);
    update club_private.clubs set
        open_enrollment = coalesce((entry->>'admissionsOpen')::boolean, open_enrollment),
        name = trim(entry->>'name'),
        "fullName" = trim(entry->>'fullName'),
        about = entry->>'about',
        rules = coalesce(entry->>'rules', rules),
        "accentHex" = entry->>'accentHex',
        -- Older builds send only the primary color. Preserve the saved secondary color.
        "secondaryHex" = coalesce(entry->>'secondaryHex', "secondaryHex"),
        "logoData" = entry->>'logoData'
    where id = c;
end $$;

-- Only expose the member count for clubs already visible in the catalog.
create or replace function club_private.club_catalog() returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare campus boolean:=club_private.is_usc_email(club_private.verified_email());
begin
    if not campus and not exists(select from club_private.alumni_profiles where id=auth.uid()) then return '[]'::jsonb; end if;
    return (select coalesce(jsonb_agg(jsonb_build_object(
        'club',case when campus or m.id is not null then to_jsonb(b)-'open_enrollment'-'rules'
            else jsonb_build_object('id',b.id,'name',b.name,'fullName',b."fullName",'about',left(b.about,300),
                'accentHex',b."accentHex",'secondaryHex',b."secondaryHex") end,
        'memberCount',(select count(*) from club_private.members roster where roster.club_id=b.id),
        'joined',m.id is not null,'canJoin',b.open_enrollment,'isAdmin',r.operates,
        'isEBoard',m.id is not null and exists(select from club_private.club_eboard e where e.club_id=b.id and e.member_id=m.id
            and club_private.eligible_leader(b.id,e.member_id)),
        'isOwner',r.owns,'needsSuccession',r.owns and not r.operates,
        'incomingOwnership',coalesce(i.recipient=auth.uid(),false),'outgoingOwnership',coalesce(i.sender=auth.uid(),false)) ||
        case when r.operates then jsonb_build_object('pendingRequestCount',(select count(*) from club_private.alumni_applications a
            where a.club_id=b.id and a.status='pending')) else '{}'::jsonb end order by b.name,b.id),'[]'::jsonb)
        from club_private.clubs b left join club_private.members m on m.club_id=b.id and m.id=auth.uid() and
            (campus or club_private.approved_alum(b.id,m.id))
        left join club_private.ownership_invitations i on i.club_id=b.id and i.status='pending' and auth.uid() in (i.sender,i.recipient)
        cross join lateral (select m.id is not null and club_private.can_operate_club(b.id) as operates,
            m.id is not null and club_private.is_club_owner(b.id) as owns) r
        where b.open_enrollment or m.id is not null or (
            not campus and exists(select from club_private.alumni_applications a where a.club_id=b.id and a.applicant=auth.uid())));
end $$;
