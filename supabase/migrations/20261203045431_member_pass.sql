-- A reusable random credential belongs to the account, independent of its clubs and RSVPs.
create table club_private.member_passes (
    owner uuid primary key references auth.users(id) on delete cascade,
    code text unique not null default upper(substr(md5(gen_random_uuid()::text), 1, 16))
);
alter table club_private.member_passes enable row level security;
revoke all on club_private.member_passes from public, anon, authenticated;

create function club_private.my_member_pass() returns jsonb
language plpgsql security definer set search_path='' as $$
declare
    person uuid := auth.uid();
    address text := club_private.verified_email();
    display_name text;
    pass_code text;
begin
    select coalesce(
        (select p.name from club_private.alumni_profiles p where p.id=person),
        (select m.name from club_private.members m where m.id=person and club_private.is_usc_email(address)
         order by m.club_id limit 1)) into display_name;
    if display_name is null then raise exception 'Complete your profile to use your member pass.' using errcode='42501'; end if;
    select code into pass_code from club_private.member_passes where owner=person;
    if pass_code is null then
        insert into club_private.member_passes(owner) values(person) on conflict(owner) do nothing;
        select code into strict pass_code from club_private.member_passes where owner=person;
    end if;
    return jsonb_build_object('code',pass_code,'name',display_name);
end $$;

create function club_private.event_member_status(c text, eid uuid, member_code text, admit boolean) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
    attendee club_private.members;
    reservation club_private.tickets;
    result text;
begin
    perform club_private.require_member(c,true);
    perform from club_private.events e where e.id=eid and e.club_id=c
        and e."canceledAt" is null and e."endsAt">now() for share;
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

create function public.my_member_pass() returns jsonb language sql set search_path=''
as $$ select club_private.my_member_pass() $$;
create function public.event_member_status(c text,eid uuid,member_code text,admit boolean default false)
returns jsonb language sql set search_path='' as $$ select club_private.event_member_status(c,eid,member_code,admit) $$;
revoke all on function club_private.my_member_pass(), public.my_member_pass(),
    club_private.event_member_status(text,uuid,text,boolean), public.event_member_status(text,uuid,text,boolean) from public, anon;
grant execute on function club_private.my_member_pass(), public.my_member_pass(),
    club_private.event_member_status(text,uuid,text,boolean), public.event_member_status(text,uuid,text,boolean) to authenticated;

-- Keep the legacy JSON field decodable so a previous app can still open a club and its RSVPs.
-- Existing event codes are inert. New registrations never receive an event credential.
alter table club_private.tickets drop constraint tickets_code_key;
alter table club_private.tickets alter column code set default 'UPDATE-APP';
create or replace function club_private.check_in(c text, eid uuid, ticket_code text) returns text
language plpgsql set search_path='' as $$
begin
    perform club_private.require_member(c,true);
    raise exception 'Update CampuSync to scan a member pass for this event.';
end $$;
