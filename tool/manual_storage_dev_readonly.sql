-- DEV-only aggregate evidence. No user identifiers, paths or credentials.
BEGIN READ ONLY;
SELECT jsonb_build_object(
 'path_digest_prefix','11e6e97aee0640cb',
 'objects',(SELECT count(*) FROM storage.objects o WHERE o.bucket_id='phase8-drive-staging' AND left(encode(extensions.digest(o.name,'sha256'),'hex'),16)='11e6e97aee0640cb'),
 'finalized_exact_matches',(SELECT count(*) FROM public.phase8_drive_upload_intents i JOIN public.phase8_drive_manifests m ON m.owner_id=i.owner_id AND m.source_identity=i.source_identity JOIN storage.objects o ON o.bucket_id='phase8-drive-staging' AND o.name=i.staging_path WHERE left(encode(extensions.digest(o.name,'sha256'),'hex'),16)='11e6e97aee0640cb' AND i.state='finalized' AND m.object_path=i.staging_path AND m.object_sha256=i.object_sha256 AND m.payload_fingerprint=i.payload_fingerprint),
 'bucket_private',(SELECT NOT public FROM storage.buckets WHERE id='phase8-drive-staging'),
 'rls',(SELECT relrowsecurity FROM pg_class WHERE oid='storage.objects'::regclass),
 'policies',(SELECT jsonb_agg(jsonb_build_object('name',policyname,'command',cmd,'roles',roles,'using',qual,'check',with_check)) FROM pg_policies WHERE schemaname='storage' AND tablename='objects')
) AS evidence;
ROLLBACK;
