-- Disposable database only, with the deployed complete/claim/residue functions.
\set ON_ERROR_STOP on
begin;
do $$begin
  if current_database() <> 'd5_audit_fixture' then raise exception 'fixture database required'; end if;
end$$;

do $test$
declare
  a uuid := gen_random_uuid(); b uuid := gen_random_uuid();
  job uuid := gen_random_uuid(); other_job uuid := gen_random_uuid(); ticket uuid := gen_random_uuid();
  own_log uuid := gen_random_uuid(); ref_log uuid := gen_random_uuid(); unrelated uuid := gen_random_uuid();
  other_target uuid := gen_random_uuid(); unknown_ref uuid := gen_random_uuid();
  before_b jsonb; before_unrelated jsonb; before_ref jsonb; before_claim jsonb;
  before_logs jsonb; after_logs jsonb; ack jsonb;
begin
  insert into public.account_deletion_jobs(id,owner_id,owner_email,state,lease,receipt_hash)
    values(job,a,'a@example.invalid','purged',ticket,repeat('a',64)),
          (other_job,null,null,'completed',null,repeat('b',64));
  insert into auth.audit_log_entries(id,payload,ip_address) values
    (own_log,json_build_object('actor_id',a,'action','login'),'192.0.2.1'),
    (ref_log,json_build_object('actor_id',b,'actor_username','b@example.invalid','action','user_modified',
      'traits',json_build_object('user_id',a,'user_email','old-a@example.invalid','user_phone','+100000000',
        'provider','email','context',json_build_object('operator','review'))),'192.0.2.2'),
    (unrelated,json_build_object('actor_id',b,'traits',json_build_object('user_id',b,'user_email','b@example.invalid')),'192.0.2.3'),
    (other_target,json_build_object('actor_id',a,'actor_username','a@example.invalid','traits',json_build_object('user_id',b)),'192.0.2.1');
  select to_jsonb(j) into before_b from public.account_deletion_jobs j where id=other_job;
  select to_jsonb(j) into before_claim from public.account_deletion_jobs j where id=job;
  select to_jsonb(e) into before_unrelated from auth.audit_log_entries e where id=unrelated;
  select to_jsonb(e) #- '{payload,traits,user_id}' #- '{payload,traits,user_email}' #- '{payload,traits,user_phone}'
    into before_ref from auth.audit_log_entries e where id=ref_log;

  -- Unclassified subject reference must abort even after the UPDATEs ran.
  insert into auth.audit_log_entries(id,payload,ip_address) values
    (unknown_ref,json_build_object('actor_id',b,'opaque_reference',a),'192.0.2.2');
  select jsonb_agg(to_jsonb(e) order by id) into before_logs from auth.audit_log_entries e;
  begin
    perform public.account_deletion_complete(job,ticket);
    raise exception 'expected privacy review failure';
  exception when raise_exception then
    if sqlerrm <> 'auth_audit_dependency_requires_review' then raise; end if;
  end;
  select jsonb_agg(to_jsonb(e) order by id) into after_logs from auth.audit_log_entries e;
  if before_logs is distinct from after_logs or before_claim is distinct from
      (select to_jsonb(j) from public.account_deletion_jobs j where id=job) then raise exception 'partial changes'; end if;
  delete from auth.audit_log_entries where id=unknown_ref;
  perform public.account_deletion_complete(job,ticket);
  if exists(select 1 from auth.audit_log_entries where id=own_log) or not exists(
    select 1 from auth.audit_log_entries where id=other_target and ip_address=''
    and payload->>'actor_id' is null and payload->'traits'->>'user_id'=b::text
  ) then raise exception 'actor redaction failed'; end if;
  if before_ref is distinct from (select to_jsonb(e) from auth.audit_log_entries e where id=ref_log)
    then raise exception 'unrelated traits of B changed'; end if;
  if before_unrelated is distinct from (select to_jsonb(e) from auth.audit_log_entries e where id=unrelated)
    then raise exception 'unrelated B record changed'; end if;
  -- The Edge run retry uses claim first and returns immediately on completed.
  select jsonb_agg(to_jsonb(e) order by id) into before_logs from auth.audit_log_entries e;
  ack := public.account_deletion_claim(job,repeat('a',64),gen_random_uuid());
  if ack is distinct from '{"state":"completed"}'::jsonb or before_logs is distinct from
    (select jsonb_agg(to_jsonb(e) order by id) from auth.audit_log_entries e) then raise exception 'receipt replay failed'; end if;
  if before_b is distinct from (select to_jsonb(j) from public.account_deletion_jobs j where id=other_job)
    then raise exception 'B receipt changed'; end if;
end;
$test$;
rollback;
