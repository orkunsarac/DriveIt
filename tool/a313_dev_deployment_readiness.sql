-- Read-only. Confirm the DEV project identity in the dashboard before running.
begin transaction read only;

select count(*) as migration_count,
       max(version) as latest_version,
       count(*) filter (where version = '202612090001') as candidate_rows
from supabase_migrations.schema_migrations;

-- Definitions and ACLs for preflight, postflight, and recovery evidence.
select n.nspname as schema_name, p.oid::regprocedure as signature,
       pg_get_userbyid(p.proowner) as owner, p.prosecdef as security_definer,
       p.proconfig, p.proacl,
       has_function_privilege('anon', p.oid, 'EXECUTE') as anon_exec,
       has_function_privilege('authenticated', p.oid, 'EXECUTE') as authenticated_exec,
       has_function_privilege('service_role', p.oid, 'EXECUTE') as service_role_exec,
       pg_get_functiondef(p.oid) as definition
from pg_proc p join pg_namespace n on n.oid = p.pronamespace
where n.nspname in ('public', 'driveit_private')
  and (p.proname in ('account_deletion_active', 'account_deletion_assert_active',
                     'phase8_group_topic_authorized', 'attach_world_publish_source',
                     'handle_new_user', 'rls_auto_enable')
       or p.prosrc like '%public.account_deletion_active(%')
order by n.nspname, p.oid::regprocedure::text;

select schemaname, tablename, policyname, permissive, roles, cmd, qual, with_check
from pg_policies
where policyname like 'account_deletion%'
   or (schemaname = 'realtime' and policyname like 'phase8_group%')
order by schemaname, tablename, policyname;

select nspname, nspacl,
       has_schema_privilege('anon', oid, 'USAGE') as anon_usage,
       has_schema_privilege('authenticated', oid, 'USAGE') as authenticated_usage,
       has_schema_privilege('service_role', oid, 'USAGE') as service_role_usage
from pg_namespace where nspname = 'driveit_private';

select tgname, tgenabled, pg_get_triggerdef(oid) as definition
from pg_trigger where tgrelid = 'auth.users'::regclass and not tgisinternal;

select evtname, evtenabled, evtfoid::regprocedure as handler
from pg_event_trigger where evtfoid = to_regprocedure('public.rls_auto_enable()');

rollback;
