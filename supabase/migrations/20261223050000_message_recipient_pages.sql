-- message_recipients(c) stays for installed apps. It returns every member with their photo in one response.
-- Compare names the way the app's own search does: ignoring case and accents. ICU keeps this
-- independent of the database locale.
create function club_private.search_text(value text) returns text
language sql immutable parallel safe set search_path='' as $$
    select replace(lower(regexp_replace(normalize(value,NFD),'[\u0300-\u036f\u064b-\u0652]','','g') collate "und-x-icu"),'ß','ss')
$$;

-- "Member 9" sorts before "Member 10", as in the rest of the app.
create collation club_private.directory (provider=icu, locale='und-u-kn');

-- The cursor is the last delivered name and ID, so paging still works if that person has since left.
create function club_private.message_recipient_page(c text, search text, after_name text, after_id uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare term text := club_private.search_text(btrim(coalesce(search,'')));
begin
    perform club_private.require_member(c);
    if (after_name is null)<>(after_id is null) then
        raise exception 'List position is unavailable.' using errcode='22023';
    end if;
    return (
        with matches as (
            select m.id,m.name from club_private.members m where m.club_id=c and m.id<>auth.uid()
              and (term='' or strpos(club_private.search_text(m.name),term)>0 or strpos(club_private.search_text(m.major),term)>0)
        ), page as (
            select * from matches
            where after_id is null or (name collate club_private.directory,id)>(after_name collate club_private.directory,after_id)
            order by name collate club_private.directory,id limit 40
        )
        select jsonb_build_object('total',(select count(*) from matches),
            'members',coalesce(jsonb_agg(club_private.message_contact(m) order by p.name collate club_private.directory,p.id),'[]'::jsonb))
        from page p join club_private.members m on m.club_id=c and m.id=p.id
    );
end $$;
create function public.message_recipient_page(c text, search text default null, after_name text default null, after_id uuid default null)
returns jsonb language sql stable set search_path='' as $$
    select club_private.message_recipient_page(c,search,after_name,after_id)
$$;

revoke all on function club_private.search_text(text) from public,anon,authenticated;
revoke all on function club_private.message_recipient_page(text,text,text,uuid),
    public.message_recipient_page(text,text,text,uuid) from public,anon;
grant execute on function club_private.message_recipient_page(text,text,text,uuid),
    public.message_recipient_page(text,text,text,uuid) to authenticated;
