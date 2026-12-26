-- Leaving and being removed both delete the membership. The existing foreign keys take that person's RSVPs,
-- messages, chat posts, votes and roles in the club with it. Reports keep their copies.

-- Anyone at USC can join an open club, so removing someone has to be remembered or they could walk back in.
create table club_private.member_removals (
    club_id text not null references club_private.clubs on delete cascade,
    person uuid not null references auth.users on delete cascade,
    name text not null,
    removed_at timestamptz not null default now(),
    removed_by uuid references auth.users on delete set null,
    primary key (club_id,person)
);
create index member_removals_person on club_private.member_removals(person);
create index member_removals_by on club_private.member_removals(removed_by);
alter table club_private.member_removals enable row level security;
revoke all on club_private.member_removals from public, anon, authenticated;

create function club_private.refuse_removed_member() returns trigger
language plpgsql security definer set search_path='' as $$
begin
    if exists(select from club_private.member_removals where club_id=new.club_id and person=new.id) then
        raise exception 'An organizer removed you from this club. Ask them to let you join again.' using errcode='42501';
    end if;
    return new;
end $$;
revoke all on function club_private.refuse_removed_member() from public, anon, authenticated;
create trigger refuse_removed_member before insert on club_private.members
    for each row execute function club_private.refuse_removed_member();

-- An alum's approval ends with the membership, so they can ask again and an organizer decides.
create function club_private.end_membership(c text, person uuid, outcome text) returns void
language plpgsql security definer set search_path='' as $$
begin
    update club_private.alumni_applications set status=outcome,decided_at=clock_timestamp(),
            decided_by=case when person<>auth.uid() then auth.uid() end
        where club_id=c and applicant=person and status='approved';
    delete from club_private.members m where m.club_id=c and m.id=person;
end $$;
revoke all on function club_private.end_membership(text,uuid,text) from public, anon, authenticated;

create function club_private.leave_club(c text) returns void
language plpgsql security definer set search_path='' as $$
begin
    -- The same lock as ownership offers and acceptance, so nobody becomes the owner while leaving.
    perform from club_private.clubs where id=c for update;
    perform club_private.require_member(c);
    if club_private.is_club_owner(c) then
        raise exception 'Hand the club to someone else before you leave.' using errcode='22023';
    end if;
    perform club_private.end_membership(c,auth.uid(),'withdrawn');
end $$;

create function club_private.remove_member(c text, person uuid) returns void
language plpgsql security definer set search_path='' as $$
declare label text;
begin
    perform from club_private.clubs where id=c for update;
    perform club_private.require_member(c,true);
    if person is null or person=auth.uid() then raise exception 'Choose another member.' using errcode='22023'; end if;
    select name into label from club_private.members where club_id=c and id=person;
    if not found then return; end if;
    if exists(select from club_private.club_owners where club_id=c and member_id=person) then
        raise exception 'The owner can’t be removed.' using errcode='42501';
    end if;
    if not club_private.is_club_owner(c) and exists(select from club_private.club_admins where club_id=c and member_id=person) then
        raise exception 'Only the owner can remove an admin.' using errcode='42501';
    end if;
    if not club_private.approved_alum(c,person) then
        insert into club_private.member_removals(club_id,person,name,removed_by) values(c,remove_member.person,label,auth.uid());
    end if;
    perform club_private.end_membership(c,person,'declined');
end $$;

create function club_private.removed_members(c text) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
    perform club_private.require_member(c,true);
    return (select coalesce(jsonb_agg(jsonb_build_object('id',r.person,'name',r.name) order by r.removed_at desc,r.person),'[]'::jsonb)
        from club_private.member_removals r where r.club_id=c);
end $$;

-- Doesn't add them back. It lets them join again themselves.
create function club_private.readmit_member(c text, person uuid) returns void
language plpgsql security definer set search_path='' as $$
begin
    perform club_private.require_member(c,true);
    delete from club_private.member_removals r where r.club_id=c and r.person=readmit_member.person;
end $$;

create function public.leave_club(c text) returns void
language sql security invoker set search_path='' as $$ select club_private.leave_club(c) $$;
create function public.remove_member(c text, person uuid) returns void
language sql security invoker set search_path='' as $$ select club_private.remove_member(c,person) $$;
create function public.removed_members(c text) returns jsonb
language sql stable security invoker set search_path='' as $$ select club_private.removed_members(c) $$;
create function public.readmit_member(c text, person uuid) returns void
language sql security invoker set search_path='' as $$ select club_private.readmit_member(c,person) $$;
revoke all on function club_private.leave_club(text), public.leave_club(text),
    club_private.remove_member(text,uuid), public.remove_member(text,uuid),
    club_private.removed_members(text), public.removed_members(text),
    club_private.readmit_member(text,uuid), public.readmit_member(text,uuid) from public, anon;
grant execute on function club_private.leave_club(text), public.leave_club(text),
    club_private.remove_member(text,uuid), public.remove_member(text,uuid),
    club_private.removed_members(text), public.removed_members(text),
    club_private.readmit_member(text,uuid), public.readmit_member(text,uuid) to authenticated;
