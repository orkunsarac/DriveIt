-- Disposable PostgreSQL fixture. The reviewed migration itself is applied
-- separately between this fixture and d4_profile_planet_acceptance.sql.
create schema if not exists auth;
create or replace function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid
$$;
do $$ begin
  if not exists (select from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists (select from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
  if not exists (select from pg_roles where rolname='service_role') then create role service_role nologin bypassrls; end if;
end $$;
grant usage on schema public,auth to anon,authenticated,service_role;
grant execute on function auth.uid() to anon,authenticated,service_role;
create table public.profiles (id uuid primary key, username text, display_name text, avatar_url text);
alter table public.profiles enable row level security;
create policy "Authenticated users can read profiles" on public.profiles for select to authenticated using(true);
create policy "Users can update own profile" on public.profiles for update to authenticated using(auth.uid()=id) with check(auth.uid()=id);
grant select on public.profiles to authenticated;
grant update(username,display_name,avatar_url) on public.profiles to authenticated;
create table public.world_active_world_state(singleton boolean primary key,current_generation bigint);
create table public.world_publishes(id uuid primary key,user_id uuid,local_drive_id text,source_path text,source_ready_at timestamptz,source_schema_version integer,telemetry_version integer,drive_score_algorithm_version integer,world_rules_version integer,raw_route_point_count integer,telemetry_point_count integer,status text);
create table public.world_active_world_traces(trace_id text,source_publish_id uuid,active_from_generation bigint,active_to_generation bigint,start_offset_meters double precision,end_offset_meters double precision);
insert into public.profiles values
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','alias_a','PRIVATE_A','private-a'),
 ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','alias_b','PRIVATE_B','private-b');
insert into public.world_active_world_state values(true,1);
insert into public.world_publishes values('cccccccc-cccc-4ccc-8ccc-cccccccccccc','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','drive_a','private/source',now(),1,1,1,1,2,2,'published');
insert into public.world_active_world_traces values('trace-a','cccccccc-cccc-4ccc-8ccc-cccccccccccc',1,null,0,100);
