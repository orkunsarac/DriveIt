-- No persistent writes, no JWT/token creation, no user/path output.
BEGIN READ ONLY;
DO $$
DECLARE p text; a uuid; b uuid := gen_random_uuid(); n int; proof jsonb;
BEGIN
 SELECT o.name,i.owner_id INTO STRICT p,a FROM storage.objects o
 JOIN public.phase8_drive_upload_intents i ON i.staging_path=o.name
 WHERE o.bucket_id='phase8-drive-staging'
 AND left(encode(extensions.digest(o.name,'sha256'),'hex'),16)='11e6e97aee0640cb';
 IF b=a THEN RAISE EXCEPTION 'Probe principal collision'; END IF;
 proof := jsonb_build_object('admin_existing',1);
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',a,'role','authenticated')::text,true);
 EXECUTE 'SET LOCAL ROLE authenticated';
 SELECT count(*) INTO n FROM storage.objects WHERE bucket_id='phase8-drive-staging' AND name=p;
 IF n<>0 THEN RAISE EXCEPTION 'Owner raw SELECT unexpectedly allowed'; END IF;
 EXECUTE 'RESET ROLE';
 proof := proof || jsonb_build_object('owner_raw_select',n);
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',b,'role','authenticated')::text,true);
 EXECUTE 'SET LOCAL ROLE authenticated';
 SELECT count(*) INTO n FROM storage.objects WHERE bucket_id='phase8-drive-staging' AND name=p;
 IF n<>0 THEN RAISE EXCEPTION 'Foreign raw SELECT unexpectedly allowed'; END IF;
 EXECUTE 'RESET ROLE';
 proof := proof || jsonb_build_object('foreign_synthetic_principal_raw_select',n);
 SELECT count(*) INTO n FROM storage.objects WHERE bucket_id='phase8-drive-staging' AND name=b::text||'/missing/envelope.json';
 IF n<>0 THEN RAISE EXCEPTION 'Missing object control unexpectedly exists'; END IF;
 proof := proof || jsonb_build_object('admin_missing_control',n);
 PERFORM set_config('driveit.probe',proof::text,true);
END $$;
SELECT jsonb_build_object('visibility',current_setting('driveit.probe')::jsonb,
 'policies',(SELECT jsonb_agg(jsonb_build_object('name',policyname,'mode',permissive,'command',cmd))
 FROM pg_policies WHERE schemaname='storage' AND tablename='objects')) AS evidence;
ROLLBACK;
