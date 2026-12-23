-- E-board members have a visible club title and can publish announcements.
-- Event, admissions and settings authority stays with club_owners and club_admins.
create table club_private.club_eboard (
    club_id text not null,
    member_id uuid not null,
    primary key (club_id, member_id),
    foreign key (club_id,member_id) references club_private.members(club_id,id) on delete cascade
);
create index club_eboard_by_member on club_private.club_eboard(member_id);
alter table club_private.club_eboard enable row level security;
revoke all on club_private.club_eboard from public, anon, authenticated;

-- Helpers are only called after the enclosing member-scoped RPC authorizes access.
create function club_private.member_board_titles(c text, person uuid) returns text[]
language sql stable set search_path='' as $$
    select array(select b.name from club_private.club_eboard e
        join club_private.clubs b on b.id=e.club_id
        where e.member_id=person and (e.club_id=c or person=auth.uid())
          and club_private.eligible_leader(e.club_id,person) order by b.name,b.id)
$$;

create function club_private.clear_eboard_on_promotion() returns trigger
language plpgsql set search_path='' as $$
begin
    delete from club_private.club_eboard where club_id=new.club_id and member_id=new.member_id;
    return new;
end $$;
create trigger admin_ends_eboard after insert or update on club_private.club_admins
    for each row execute function club_private.clear_eboard_on_promotion();
create trigger owner_ends_eboard after insert or update on club_private.club_owners
    for each row execute function club_private.clear_eboard_on_promotion();

create function club_private.set_club_eboard(c text, member_id uuid, enabled boolean) returns jsonb
language plpgsql security definer set search_path='' as $$
begin
    perform club_private.lock_owner(c);
    if not club_private.eligible_leader(c,auth.uid()) then
        raise exception 'Choose a current student successor to manage appointments.' using errcode='42501';
    end if;
    if member_id is null or enabled is null then raise exception 'Choose a member and a role.' using errcode='22023'; end if;
    if enabled then
        perform from club_private.members m where m.club_id=c and m.id=set_club_eboard.member_id for update;
        if not club_private.eligible_leader(c,member_id) or member_id=auth.uid() or exists(
            select from club_private.club_admins a where a.club_id=c and a.member_id=set_club_eboard.member_id
        ) then raise exception 'Choose an eligible current student member below admin.' using errcode='42501'; end if;
        insert into club_private.club_eboard values(c,member_id) on conflict do nothing;
    else
        delete from club_private.club_eboard e where e.club_id=c and e.member_id=set_club_eboard.member_id;
    end if;
    return club_private.club_governance(c);
end $$;
create function public.set_club_eboard(c text,member_id uuid,enabled boolean) returns jsonb
language sql set search_path='' as $$select club_private.set_club_eboard(c,member_id,enabled)$$;
revoke all on function club_private.member_board_titles(text,uuid), club_private.clear_eboard_on_promotion(),
    club_private.set_club_eboard(text,uuid,boolean), public.set_club_eboard(text,uuid,boolean) from public,anon,authenticated;
grant execute on function club_private.set_club_eboard(text,uuid,boolean), public.set_club_eboard(text,uuid,boolean) to authenticated;


create or replace function club_private.club_governance(c text) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare owner_id uuid; mine boolean;
begin
    perform club_private.require_member(c);
    select member_id into owner_id from club_private.club_owners where club_id=c;
    mine:=coalesce(owner_id=auth.uid(),false);
    return jsonb_build_object('ownerID',owner_id,'canManage',mine,'canClose',mine and not exists(
          select from club_private.members where club_id=c and id<>auth.uid()),
        'eBoardIDs',coalesce((select jsonb_agg(e.member_id order by m.name,m.id) from club_private.club_eboard e
          join club_private.members m on m.club_id=e.club_id and m.id=e.member_id
          where e.club_id=c and club_private.eligible_leader(c,e.member_id)),'[]'::jsonb),
        'adminIDs',coalesce((select jsonb_agg(a.member_id order by a.slot) from club_private.club_admins a
          where a.club_id=c and club_private.eligible_leader(c,a.member_id)),'[]'::jsonb),
        'eligibleIDs',coalesce((select jsonb_agg(m.id order by m.name,m.id) from club_private.members m
          where mine and m.club_id=c and m.id<>owner_id and club_private.eligible_leader(c,m.id)),'[]'::jsonb),
        'pendingTransfer',(select jsonb_build_object('id',i.id,'fromID',i.sender,'toID',i.recipient)
          from club_private.ownership_invitations i where i.club_id=c and i.status='pending'
          and auth.uid() in(i.sender,i.recipient)));
end $$;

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
        'isEBoard',exists(select from club_private.club_eboard e where e.club_id=c and e.member_id=auth.uid()
            and club_private.eligible_leader(c,e.member_id)),
        'myID',auth.uid(),'isAdmin',club_private.can_operate_club(c),'role',club_private.leadership_role(c));
end $$;

create or replace function club_private.club_catalog() returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare campus boolean:=club_private.is_usc_email(club_private.verified_email());
begin
    if not campus and not exists(select from club_private.alumni_profiles where id=auth.uid()) then return '[]'::jsonb; end if;
    return (select coalesce(jsonb_agg(jsonb_build_object(
        'club',case when campus or m.id is not null then to_jsonb(b)-'open_enrollment'
            else jsonb_build_object('id',b.id,'name',b.name,'fullName',b."fullName",'about',left(b.about,300),
                'accentHex',b."accentHex",'secondaryHex',b."secondaryHex") end,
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

create or replace function club_private.leadership_graduation() returns trigger language plpgsql security definer set search_path='' as $$
declare former_kind text:=club_private.graduation_kind(old."graduationTerm",old."graduationYear");
    next_kind text:=club_private.graduation_kind(new."graduationTerm",new."graduationYear");
begin
    if former_kind='alumni' and next_kind='student' and exists(
        select from club_private.club_owners where member_id=old.id) then
        raise exception 'Complete the ownership handoff before changing a completed graduation term to a future term.' using errcode='22023';
    end if;
    if former_kind='alumni' or next_kind='alumni' then
        delete from club_private.club_eboard where club_id=old.club_id and member_id=old.id;
        delete from club_private.club_admins where club_id=old.club_id and member_id=old.id;
    end if;
    return new;
end $$;
