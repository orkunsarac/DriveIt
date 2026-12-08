begin;

-- Change only the verified target-redaction statement; retain the existing
-- definer, privileges, completion preconditions and final residue check.
do $migration$
declare
  fn text := pg_get_functiondef('public.account_deletion_erase_auth_residue(uuid,text)'::regprocedure);
  old_sql text := $old$update auth.audit_log_entries set payload=((payload::jsonb)-'traits')::json where payload->'traits'->>'user_id'=p_owner::text;$old$;
  new_sql text := $new$
 -- GoTrue admin user_modified/user_signedup/user_deleted events attribute
 -- these contact keys to the target user, including historical contacts.
 -- Unrecognized contact semantics must be reviewed before issuing an ACK.
 if exists (
   select 1 from auth.audit_log_entries
   where payload->'traits'->>'user_id'=p_owner::text
     and (payload::jsonb->'traits') ?| array['user_email','user_phone']
     and (coalesce(payload->>'action','') not in ('user_modified','user_signedup','user_deleted')
       or jsonb_typeof(payload::jsonb #> '{traits,user_email}') not in ('string','null')
       or jsonb_typeof(payload::jsonb #> '{traits,user_phone}') not in ('string','null'))
 ) then raise exception 'auth_audit_dependency_requires_review'; end if;
 update auth.audit_log_entries
 set payload=(payload::jsonb #- '{traits,user_id}' #- '{traits,user_email}' #- '{traits,user_phone}')::json
 where payload->'traits'->>'user_id'=p_owner::text;
$new$;
begin
  if (length(fn)-length(replace(fn,old_sql,''))) <> length(old_sql) then
    raise exception 'unexpected_auth_audit_redaction_contract';
  end if;
  execute replace(fn,old_sql,new_sql);
end;
$migration$;

commit;
