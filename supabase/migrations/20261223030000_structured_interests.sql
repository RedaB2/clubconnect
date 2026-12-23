-- Both student and personal-email profiles persist a small set of choices.
-- Keep the wire format compatible with older snapshots and enrollment RPCs.
create function club_private.check_profile_interests() returns trigger
language plpgsql set search_path='' as $$
declare
    allowed constant text[]:=array[
        'Design','Film','Music','Photography','Writing','Dance','Art','Books',
        'Mentorship','Volunteering','Languages','Culture','Arabic coffee','Food','Community gardens','Cooking',
        'Hiking','Soccer','Cycling','Running','Board games','Technology','Robotics','Entrepreneurship'
    ];
begin
    if tg_op='UPDATE' and new.interests=old.interests then return new; end if;
    if coalesce(array_ndims(new.interests),1)=1 and cardinality(new.interests)<=6
       and new.interests <@ allowed
       and cardinality(new.interests)=(select count(distinct topic) from unnest(new.interests) topic)
    then return new; end if;

    -- An enrollment, approval or alumni upsert can copy a preexisting legacy
    -- profile. Never introduce a new free-form value or block an unrelated edit.
    if exists(select from club_private.members m where m.id=new.id and m.interests=new.interests)
        or exists(select from club_private.alumni_profiles a where a.id=new.id and a.interests=new.interests)
    then return new; end if;
    raise exception 'Choose up to six different interests from the list.' using errcode='22023';
end $$;
revoke all on function club_private.check_profile_interests() from public,anon,authenticated;
create trigger member_interests before insert or update of interests on club_private.members
    for each row execute function club_private.check_profile_interests();
create trigger alumni_interests before insert or update of interests on club_private.alumni_profiles
    for each row execute function club_private.check_profile_interests();

-- Only disclose IDs in communities the signed-in viewer can already access.
-- A pending application grants no visibility in either direction.
create function club_private.shared_communities(person uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare
    viewer uuid:=auth.uid();
    campus boolean:=club_private.is_usc_email(club_private.verified_email());
begin
    return (select coalesce(jsonb_agg(mine.club_id order by mine.club_id),'[]'::jsonb)
        from club_private.members mine
        join club_private.members peer on peer.club_id=mine.club_id and peer.id=person
        where mine.id=viewer and (campus or club_private.approved_alum(mine.club_id,viewer)));
end $$;
create function public.shared_communities(person uuid) returns jsonb
language sql stable set search_path='' as $$ select club_private.shared_communities(person) $$;
revoke all on function club_private.shared_communities(uuid),public.shared_communities(uuid) from public,anon;
grant execute on function club_private.shared_communities(uuid),public.shared_communities(uuid) to authenticated;
