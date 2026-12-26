-- What the app needs at hand for the three migrations before this one. Installed apps ignore the added fields.
--   blockedIDs         whom this person has blocked, in any club
--   ownerID, adminIDs  who can't be removed by whom. club_governance already shows them to every member
--   attendance         RSVP totals by event, only for the owner and admins. Everyone else gets null, not zeros
create or replace function club_private.snapshot(c text) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
    perform club_private.require_member(c);
    return jsonb_build_object(
        'club',(select (to_jsonb(b)-'open_enrollment')||jsonb_build_object('admissionsOpen',b.open_enrollment) from club_private.clubs b where b.id=c),
        'members',coalesce((select jsonb_agg((to_jsonb(m)-'club_id'-'admin') ||
            jsonb_build_object('eBoardClubs',club_private.member_board_titles(c,m.id),'kind',coalesce(club_private.graduation_kind(m."graduationTerm",m."graduationYear"),m.kind))
            order by m.name,m.id) from club_private.members m where m.club_id=c),'[]'),
        'events',coalesce((select jsonb_agg(to_jsonb(e)-'club_id' order by e."startsAt",e.id) from club_private.events e where e.club_id=c),'[]'),
        'tickets',coalesce((select jsonb_agg(to_jsonb(t)-'club_id'-'owner') from club_private.tickets t where t.club_id=c and t.owner=auth.uid()),'[]'),
        'attendance',case when club_private.can_operate_club(c) then (select coalesce(jsonb_agg(counts),'[]'::jsonb) from (
            select t."eventID",count(*) as going,count(*) filter (where t."checkedIn") as "checkedIn"
            from club_private.tickets t where t.club_id=c group by t."eventID" order by t."eventID") counts) end,
        'isEBoard',exists(select from club_private.club_eboard e where e.club_id=c and e.member_id=auth.uid()
            and club_private.eligible_leader(c,e.member_id)),
        'ownerID',(select o.member_id from club_private.club_owners o where o.club_id=c),
        'adminIDs',coalesce((select jsonb_agg(a.member_id order by a.slot) from club_private.club_admins a
            where a.club_id=c and club_private.eligible_leader(c,a.member_id)),'[]'::jsonb),
        'blockedIDs',coalesce((select jsonb_agg(blocked order by blocked_at desc,blocked) from club_private.member_blocks where blocker=auth.uid()),'[]'::jsonb),
        'myID',auth.uid(),'isAdmin',club_private.can_operate_club(c),'role',club_private.leadership_role(c));
end $$;
