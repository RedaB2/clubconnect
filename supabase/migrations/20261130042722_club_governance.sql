-- Existing clubs recorded organizer flags but no creator or appointment timestamps.
-- Keep leadership with existing organizers. Prefer a current student for ownership.
create table club_private.club_owners (
    club_id text primary key references club_private.clubs on delete cascade,
    member_id uuid not null,
    foreign key (club_id,member_id) references club_private.members(club_id,id) deferrable initially deferred
);
create index club_owners_by_member on club_private.club_owners(member_id);

create table club_private.club_admins (
    club_id text not null,
    slot smallint not null check (slot between 1 and 2),
    member_id uuid not null,
    primary key (club_id,slot),
    unique (club_id,member_id),
    foreign key (club_id,member_id) references club_private.members(club_id,id) on delete cascade
);
create table club_private.ownership_invitations (
    id uuid primary key default gen_random_uuid(),
    club_id text not null,
    sender uuid not null,
    recipient uuid not null check (recipient <> sender),
    status text not null default 'pending' check (status in ('pending','accepted','declined','canceled')),
    foreign key (club_id,sender) references club_private.members(club_id,id) on delete cascade,
    foreign key (club_id,recipient) references club_private.members(club_id,id) on delete cascade
);
create unique index one_pending_owner_invitation on club_private.ownership_invitations(club_id) where status='pending';
create index ownership_invitation_recipient on club_private.ownership_invitations(club_id,recipient);
create index ownership_invitation_sender on club_private.ownership_invitations(club_id,sender);

alter table club_private.club_owners enable row level security;
alter table club_private.club_admins enable row level security;
alter table club_private.ownership_invitations enable row level security;
revoke all on club_private.club_owners,club_private.club_admins,club_private.ownership_invitations from public,anon,authenticated;

create function club_private.eligible_leader(c text, person uuid) returns boolean
language sql stable security definer set search_path='' as $$
    select exists(select from club_private.members m join auth.users u on u.id=m.id
      where m.club_id=c and m.id=person and club_private.is_usc_email(u.email)
        and u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false)
        and u.raw_app_meta_data->>'provider'='email'
        and m."classStanding" is not null and club_private.graduation_kind(m."graduationTerm",m."graduationYear")='student')
$$;

insert into club_private.club_owners(club_id,member_id)
select distinct on (m.club_id) m.club_id,m.id from club_private.members m where m.admin
order by m.club_id,club_private.eligible_leader(m.club_id,m.id) desc,m.id;

insert into club_private.club_admins(club_id,slot,member_id)
select club_id,position,id from (
    select m.club_id,m.id,row_number() over(partition by m.club_id order by m.id) as position
    from club_private.members m join club_private.club_owners o on o.club_id=m.club_id and o.member_id<>m.id
    where m.admin and club_private.eligible_leader(m.club_id,m.id)
) ranked where position<=2;
-- No ordinary member is promoted in an unclaimed pilot. Its private bootstrap invitation still works.
update club_private.members set admin=false where admin;

create function club_private.is_club_owner(c text) returns boolean language sql stable security definer set search_path='' as $$
    select exists(select from club_private.club_owners where club_id=c and member_id=auth.uid())
$$;

create function club_private.leadership_role(c text) returns text language sql stable security definer set search_path='' as $$
    select case when club_private.is_club_owner(c) then 'owner'
        when club_private.eligible_leader(c,auth.uid()) and exists(
            select from club_private.club_admins where club_id=c and member_id=auth.uid()) then 'admin'
        else 'member' end
$$;

create function club_private.can_operate_club(c text) returns boolean language sql stable security definer set search_path='' as $$
    select club_private.eligible_leader(c,auth.uid()) and (
        club_private.is_club_owner(c) or exists(select from club_private.club_admins where club_id=c and member_id=auth.uid()))
$$;

create or replace function club_private.require_member(c text,organizer boolean default false) returns void
language plpgsql stable security definer set search_path='' as $$
declare campus boolean:=club_private.is_usc_email(club_private.verified_email());
begin
    if not exists(select from club_private.members where club_id=c and id=auth.uid())
       or (not campus and not club_private.approved_alum(c,auth.uid()))
       or (organizer and not club_private.can_operate_club(c)) then
        raise exception 'Club membership or current leadership access required.' using errcode='42501';
    end if;
end $$;

create or replace function club_private.create_club(c uuid,title text,first_profile jsonb default null)
returns void language plpgsql security definer set search_path='' as $$
begin
    perform club_private.require_usc();
    perform pg_advisory_xact_lock(hashtextextended(auth.uid()::text,0));
    insert into club_private.clubs(id,name,"fullName",about) values(c::text,trim(title),trim(title),'') on conflict do nothing;
    if not found then
        if not club_private.is_club_owner(c::text) then raise exception 'This club already exists.' using errcode='42501'; end if;
        return;
    end if;
    if first_profile is not null and not exists(select from club_private.members where id=auth.uid()) then
        perform public.enroll_student(c::text,first_profile->>'name',first_profile->>'graduationTerm',
            (first_profile->>'graduationYear')::integer,first_profile->>'classStanding');
    else
        perform club_private.join_additional(c::text);
    end if;
    if not club_private.eligible_leader(c::text,auth.uid()) then
        raise exception 'Only a current student with a verified USC address can create a club.' using errcode='42501';
    end if;
    insert into club_private.club_owners(club_id,member_id) values(c::text,auth.uid());
end $$;

create or replace function club_private.claim_organizer(c text,invite text)
returns void language plpgsql security definer set search_path='' as $$
begin
    perform club_private.require_member(c);
    perform from club_private.clubs where id=c for update;
    delete from club_private.organizer_invites where club_id=c and digest=sha256(convert_to(trim(invite),'UTF8'));
    if not found then raise exception 'This organizer invitation is invalid or already used.'; end if;
    if not club_private.eligible_leader(c,auth.uid()) or exists(select from club_private.club_owners where club_id=c) then
        raise exception 'Only a current USC student can claim an unowned club.' using errcode='42501';
    end if;
    insert into club_private.club_owners(club_id,member_id) values(c,auth.uid());
end $$;

create function club_private.club_governance(c text) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare owner_id uuid; mine boolean;
begin
    perform club_private.require_member(c);
    select member_id into owner_id from club_private.club_owners where club_id=c;
    mine:=coalesce(owner_id=auth.uid(),false);
    return jsonb_build_object('ownerID',owner_id,'canManage',mine,'canClose',mine and not exists(
          select from club_private.members where club_id=c and id<>auth.uid()),
        'adminIDs',coalesce((select jsonb_agg(a.member_id order by a.slot) from club_private.club_admins a
          where a.club_id=c and club_private.eligible_leader(c,a.member_id)),'[]'::jsonb),
        'eligibleIDs',coalesce((select jsonb_agg(m.id order by m.name,m.id) from club_private.members m
          where mine and m.club_id=c and m.id<>owner_id and club_private.eligible_leader(c,m.id)),'[]'::jsonb),
        'pendingTransfer',(select jsonb_build_object('id',i.id,'fromID',i.sender,'toID',i.recipient)
          from club_private.ownership_invitations i where i.club_id=c and i.status='pending'
          and auth.uid() in(i.sender,i.recipient)));
end $$;

-- All changes lock the same parent row before reading ownership, invitations or seats.
create function club_private.lock_owner(c text) returns void language plpgsql security definer set search_path='' as $$
begin
    perform from club_private.clubs where id=c for update;
    perform club_private.require_member(c);
    if not club_private.is_club_owner(c) then raise exception 'Only the club owner can do that.' using errcode='42501'; end if;
end $$;

create function club_private.set_club_admin(c text,member_id uuid,enabled boolean) returns jsonb
language plpgsql security definer set search_path='' as $$
declare seat smallint;
begin
    perform club_private.lock_owner(c);
    if not club_private.eligible_leader(c,auth.uid()) then raise exception 'Choose a student successor to manage administrators.' using errcode='42501'; end if;
    if member_id is null or member_id=auth.uid() or enabled is null then raise exception 'Choose another member and a role.' using errcode='22023'; end if;
    -- A student who graduated since the last appointment no longer occupies a seat.
    delete from club_private.club_admins a where a.club_id=c and not club_private.eligible_leader(c,a.member_id);
    if enabled then
        perform from club_private.members m where m.club_id=c and m.id=set_club_admin.member_id for update;
        if not club_private.eligible_leader(c,member_id) then raise exception 'Choose a current student member with a verified USC address.' using errcode='42501'; end if;
        if not exists(select from club_private.club_admins a where a.club_id=c and a.member_id=set_club_admin.member_id) then
            select s into seat from generate_series(1,2) s where not exists(select from club_private.club_admins a where a.club_id=c and a.slot=s) order by s limit 1;
            if seat is null then raise exception 'A club can have up to two additional administrators.' using errcode='22023'; end if;
            insert into club_private.club_admins(club_id,slot,member_id) values(c,seat,member_id);
        end if;
    else
        delete from club_private.club_admins a where a.club_id=c and a.member_id=set_club_admin.member_id;
    end if;
    return club_private.club_governance(c);
end $$;

create function club_private.invite_club_owner(c text,successor uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
begin
    perform club_private.lock_owner(c);
    perform from club_private.members where club_id=c and id=successor for update;
    if successor=auth.uid() or not club_private.eligible_leader(c,successor) then
        raise exception 'Choose another current student member with a verified USC address.' using errcode='42501';
    end if;
    if not exists(select from club_private.ownership_invitations where club_id=c and status='pending' and recipient=successor) then
        update club_private.ownership_invitations set status='canceled' where club_id=c and status='pending';
        insert into club_private.ownership_invitations(club_id,sender,recipient) values(c,auth.uid(),successor);
    end if;
    return club_private.club_governance(c);
end $$;

create function club_private.cancel_owner_transfer(c text) returns jsonb language plpgsql security definer set search_path='' as $$
begin
    perform club_private.lock_owner(c);
    update club_private.ownership_invitations set status='canceled' where club_id=c and status='pending';
    return club_private.club_governance(c);
end $$;

create function club_private.respond_owner_transfer(c text,transfer_id uuid,accept boolean) returns jsonb
language plpgsql security definer set search_path='' as $$
declare invitation club_private.ownership_invitations%rowtype; decision text;
begin
    perform from club_private.clubs where id=c for update;
    perform club_private.require_member(c);
    select * into invitation from club_private.ownership_invitations where id=transfer_id and club_id=c and recipient=auth.uid();
    if not found then raise exception 'This invitation is unavailable.' using errcode='42501'; end if;
    if accept is null then raise exception 'Choose Accept or Decline.' using errcode='22023'; end if;
    decision:=case when accept then 'accepted' else 'declined' end;
    if invitation.status=decision then return club_private.club_governance(c); end if;
    if invitation.status<>'pending' then raise exception 'This invitation is no longer pending.' using errcode='22023'; end if;
    if accept then
        perform from club_private.members where club_id=c and id=auth.uid() for update;
        if not club_private.eligible_leader(c,auth.uid()) then raise exception 'Only a current USC student can accept ownership.' using errcode='42501'; end if;
        update club_private.club_owners set member_id=auth.uid() where club_id=c and member_id=invitation.sender;
        if not found then raise exception 'Club ownership has changed.' using errcode='22023'; end if;
        delete from club_private.club_admins where club_id=c and member_id=auth.uid();
    end if;
    update club_private.ownership_invitations set status=decision where id=transfer_id;
    return club_private.club_governance(c);
end $$;

create or replace function club_private.step_down(c text,successor uuid) returns void language plpgsql security definer set search_path='' as $$
begin
    perform from club_private.clubs where id=c for update;
    perform club_private.require_member(c);
    if club_private.is_club_owner(c) then
        if successor is null then raise exception 'Invite a successor. Ownership transfers after they accept.'; end if;
        perform club_private.invite_club_owner(c,successor);
    else
        if successor is not null then raise exception 'Only the owner may appoint club leaders.' using errcode='42501'; end if;
        delete from club_private.club_admins where club_id=c and member_id=auth.uid();
    end if;
end $$;

create function club_private.close_owned_club(c text) returns void language plpgsql security definer set search_path='' as $$
begin
    perform club_private.lock_owner(c);
    if exists(select from club_private.members where club_id=c and id<>auth.uid()) then
        raise exception 'Invite a successor before leaving a club with other members.' using errcode='22023';
    end if;
    delete from club_private.clubs where id=c;
end $$;

create or replace function club_private.delete_account() returns void language plpgsql security definer set search_path='' as $$
declare address text:=club_private.verified_email();
begin
    -- Lock the same club rows as offers, acceptance, and final-member closure.
    perform from club_private.clubs b join club_private.members m on m.club_id=b.id and m.id=auth.uid()
        order by b.id for update of b;
    if exists(select from club_private.club_owners where member_id=auth.uid()) then
        raise exception 'Transfer ownership and wait for acceptance, or close a club where you are the only member, before deleting your account.' using errcode='22023';
    end if;
    delete from club_private.alumni_invitations where email=address;
    delete from auth.users where id=auth.uid();
end $$;

create function club_private.leadership_graduation() returns trigger language plpgsql security definer set search_path='' as $$
declare former_kind text:=club_private.graduation_kind(old."graduationTerm",old."graduationYear");
    next_kind text:=club_private.graduation_kind(new."graduationTerm",new."graduationYear");
begin
    if former_kind='alumni' and next_kind='student' and exists(
        select from club_private.club_owners where member_id=old.id) then
        raise exception 'Complete the ownership handoff before changing a completed graduation term to a future term.' using errcode='22023';
    end if;
    if former_kind='alumni' or next_kind='alumni' then
        delete from club_private.club_admins where club_id=old.club_id and member_id=old.id;
    end if;
    return new;
end $$;
create trigger leadership_graduation before update of "graduationTerm","graduationYear" on club_private.members
    for each row execute function club_private.leadership_graduation();

create or replace function club_private.snapshot(c text) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
    perform club_private.require_member(c);
    return jsonb_build_object(
        'club',(select (to_jsonb(b)-'open_enrollment')||jsonb_build_object('admissionsOpen',b.open_enrollment) from club_private.clubs b where b.id=c),
        'members',coalesce((select jsonb_agg((to_jsonb(m)-'club_id'-'admin') ||
            jsonb_build_object('kind',coalesce(club_private.graduation_kind(m."graduationTerm",m."graduationYear"),m.kind))
            order by m.name,m.id) from club_private.members m where m.club_id=c),'[]'),
        'events',coalesce((select jsonb_agg(to_jsonb(e)-'club_id' order by e."startsAt",e.id) from club_private.events e where e.club_id=c),'[]'),
        'tickets',coalesce((select jsonb_agg(to_jsonb(t)-'club_id'-'owner') from club_private.tickets t where t.club_id=c and t.owner=auth.uid()),'[]'),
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

create function public.club_governance(c text) returns jsonb language sql stable set search_path='' as $$select club_private.club_governance(c)$$;
create function public.set_club_admin(c text,member_id uuid,enabled boolean) returns jsonb language sql set search_path='' as $$select club_private.set_club_admin(c,member_id,enabled)$$;
create function public.invite_club_owner(c text,successor uuid) returns jsonb language sql set search_path='' as $$select club_private.invite_club_owner(c,successor)$$;
create function public.cancel_owner_transfer(c text) returns jsonb language sql set search_path='' as $$select club_private.cancel_owner_transfer(c)$$;
create function public.respond_owner_transfer(c text,transfer_id uuid,accept boolean) returns jsonb language sql set search_path='' as $$select club_private.respond_owner_transfer(c,transfer_id,accept)$$;
create function public.close_owned_club(c text) returns void language sql set search_path='' as $$select club_private.close_owned_club(c)$$;

revoke all on function club_private.eligible_leader(text,uuid),club_private.is_club_owner(text),club_private.leadership_role(text),
    club_private.can_operate_club(text),club_private.lock_owner(text),club_private.leadership_graduation() from public,anon,authenticated;
do $$
declare signature text; ns text;
begin
    foreach signature in array array['club_governance(text)','set_club_admin(text,uuid,boolean)','invite_club_owner(text,uuid)',
        'cancel_owner_transfer(text)','respond_owner_transfer(text,uuid,boolean)','close_owned_club(text)'] loop
        foreach ns in array array['club_private','public'] loop
            execute format('revoke all on function %I.%s from public,anon',ns,signature);
            execute format('grant execute on function %I.%s to authenticated',ns,signature);
        end loop;
    end loop;
end $$;
