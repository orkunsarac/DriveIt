-- Run as postgres only on the independently initialized local test stack.
-- Clear only pending jobs from earlier runs of this synthetic A313 fixture.
delete from public.account_deletion_jobs j using auth.users u
where j.owner_id = u.id and j.state = 'pending'
  and j.receipt_hash = repeat('a', 64)
  and u.email ~ '^a313_[a-f0-9]{9}@example\.com$';

begin;
do $$
begin
  if to_regprocedure('public.account_deletion_active(uuid)') is not null
     or has_schema_privilege('authenticated', 'driveit_private', 'USAGE')
     or has_schema_privilege('anon', 'driveit_private', 'USAGE')
     or not has_function_privilege('authenticated', 'driveit_private.account_deletion_active(uuid)', 'EXECUTE')
     or has_function_privilege('anon', 'driveit_private.account_deletion_active(uuid)', 'EXECUTE') then
    raise exception 'Deletion fence schema and policy privileges are incorrect';
  end if;
  if has_function_privilege('anon', 'public.handle_new_user()', 'EXECUTE')
     or has_function_privilege('authenticated', 'public.handle_new_user()', 'EXECUTE') then
    raise exception 'Profile trigger function has unexpected client EXECUTE';
  end if;
end $$;

set local role authenticated;
do $$
begin
  begin
    perform driveit_private.account_deletion_active(null::uuid);
    raise exception 'Unexpected ability to resolve private function';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;

rollback;
