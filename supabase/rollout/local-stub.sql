-- The parts of a hosted Supabase database that the migrations depend on. Local rehearsal only.
-- Run by the bootstrap superuser. Migrations then run as "postgres", which is not a superuser on hosted either.
-- Not reproduced: ownership of realtime.messages, which hosted Supabase manages itself.
create role postgres login createrole createdb bypassrls;
create role anon nologin; create role authenticated nologin; create role service_role nologin bypassrls;
create role supabase_auth_admin nologin;
grant anon, authenticated, service_role to postgres;
alter database postgres owner to postgres;
grant usage on schema public to anon, authenticated, service_role;
-- Hosted projects grant new public functions to every API role, so a forgotten revoke shows up here too.
alter default privileges for role postgres in schema public grant all on functions to anon, authenticated, service_role;
alter default privileges for role postgres in schema public grant all on tables to anon, authenticated, service_role;

create schema auth authorization supabase_auth_admin;
create schema realtime;
grant usage on schema auth, realtime to postgres, anon, authenticated, service_role;
create table auth.users(id uuid primary key,email text,email_confirmed_at timestamptz,raw_app_meta_data jsonb default '{}',
    raw_user_meta_data jsonb default '{}',is_anonymous boolean default false,created_at timestamptz default now(),
    updated_at timestamptz default now(),aud text,role text,instance_id uuid,email_change text,
    email_change_token_new text,encrypted_password text);
create table auth.sessions(id uuid primary key,user_id uuid references auth.users on delete cascade,created_at timestamptz,
    updated_at timestamptz,not_after timestamptz);
create function auth.uid() returns uuid language sql stable as
$$ select nullif(nullif(current_setting('request.jwt.claims',true),'')::jsonb->>'sub','')::uuid $$;
alter table auth.users owner to supabase_auth_admin;
alter table auth.sessions owner to supabase_auth_admin;
grant all on auth.users, auth.sessions to postgres;

create table realtime.messages(id bigint generated always as identity,topic text,extension text,payload jsonb,event text,private boolean);
alter table realtime.messages owner to postgres;
alter table realtime.messages enable row level security;
grant select on realtime.messages to authenticated;
create function realtime.topic() returns text language sql stable as $$ select current_setting('realtime.topic',true) $$;
create function realtime.send(payload jsonb,event text,topic text,private boolean default true) returns void
language sql security definer as
$$ insert into realtime.messages(topic,extension,payload,event,private) values(topic,'broadcast',payload,event,private) $$;
