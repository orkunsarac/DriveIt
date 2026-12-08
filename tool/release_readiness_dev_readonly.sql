BEGIN READ ONLY;
SELECT jsonb_build_object(
 'migrations',(SELECT count(*) FROM supabase_migrations.schema_migrations),
 'group_drive_enabled',public.phase8_group_enabled(),
 'staging_private',(SELECT NOT public FROM storage.buckets WHERE id='phase8-drive-staging'),
 'storage_rls',(SELECT relrowsecurity FROM pg_class WHERE oid='storage.objects'::regclass),
 'group_gate_authenticated_execute',has_function_privilege('authenticated','public.phase8_group_enabled()','EXECUTE'),
 'deletion_worker_claim',to_regprocedure('public.account_deletion_worker_claim(uuid)') IS NOT NULL
) AS evidence;
ROLLBACK;
