begin;

-- Existing policies store this function's OID. Moving it preserves those
-- references and permits policy execution without schema name lookup.
create schema driveit_private;
revoke all on schema driveit_private from public, anon, authenticated, service_role;
alter function public.account_deletion_active(uuid) set schema driveit_private;
revoke all on function driveit_private.account_deletion_active(uuid)
  from public, anon, authenticated, service_role;
grant execute on function driveit_private.account_deletion_active(uuid) to authenticated;

-- These two source bodies resolve names at execution time.
do $migration$
declare
  target regprocedure;
  definition text;
  old_call constant text := 'public.account_deletion_active(';
begin
  foreach target in array array[
    'public.account_deletion_assert_active(uuid)'::regprocedure,
    'public.phase8_group_topic_authorized()'::regprocedure
  ] loop
    definition := pg_catalog.pg_get_functiondef(target);
    if pg_catalog.strpos(definition, old_call) = 0 then
      raise exception 'Unexpected deletion fence definition for %', target;
    end if;
    execute pg_catalog.replace(definition, old_call, 'driveit_private.account_deletion_active(');
  end loop;
end;
$migration$;

-- Keep the advisory-lock fence, but acquire it for the authenticated actor.
-- The owner-filtered update below already makes the foreign and missing
-- publish cases equivalent. Do not inspect a foreign owner's deletion state.
do $migration$
declare
  definition text := pg_catalog.pg_get_functiondef(
    'public.attach_world_publish_source(uuid,integer,integer,integer,integer,integer)'::regprocedure
  );
  old_guard constant text := 'perform public.account_deletion_assert_active((select user_id from public.world_publishes where id=p_publish_id));';
begin
  if pg_catalog.strpos(definition, old_guard) = 0 then
    raise exception 'Unexpected publish source deletion fence definition';
  end if;
  execute pg_catalog.replace(definition, old_guard,
    'perform public.account_deletion_assert_active(auth.uid());');
end;
$migration$;

-- Runtime trigger invocation uses its registered OID. Keep owner rights.
revoke execute on function public.handle_new_user() from public, anon, authenticated;

notify pgrst, 'reload schema';
commit;
