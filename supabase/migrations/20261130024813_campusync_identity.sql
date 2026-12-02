-- Update the messages returned by existing installations as well as fresh databases.
create or replace function public.before_usc_signup(event jsonb) returns jsonb
language sql stable set search_path='' as $$
    select case when coalesce(event->'user'->'app_metadata'->>'provider','email')='email'
            and not coalesce((event->'user'->>'is_anonymous')::boolean,false)
            and club_private.signup_allowed(event->'user'->>'email')
        then '{}'::jsonb else jsonb_build_object('error',jsonb_build_object(
            'http_code',403,'message','Enter a valid email address to join CampuSync.')) end
$$;

create or replace function club_private.enroll(c text, display_name text)
returns void language plpgsql security definer set search_path='' as $$
begin
    perform club_private.require_usc();
    if not exists(select from club_private.members where club_id=c and id=auth.uid() and "graduationTerm" is not null) then
        raise exception 'Update CampuSync to enter your graduation details.' using errcode='22023';
    end if;
end $$;

-- Hosted Realtime supports creating and dropping policies on its managed table.
create policy campusync_own_mailbox on realtime.messages for select to authenticated
using (extension = 'broadcast' and (select club_private.can_listen_to_mailbox((select realtime.topic()))));
drop policy clubconnect_own_mailbox on realtime.messages;
