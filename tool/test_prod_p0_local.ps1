$ErrorActionPreference='Stop'
$container='driveit-p0-empty-20261103'
$identity=docker inspect --format '{{index .Config.Labels "driveit.test"}}|{{.HostConfig.NetworkMode}}' $container
if($identity -cne 'p0-empty|none'){throw 'Not the owned offline P0 container'}
$db='driveit_p0_rehearsal_b'
$proof=docker exec --user postgres $container psql -X -U supabase_admin -d $db -Atqc "select (select count(*) from supabase_migrations.schema_migrations),public.phase8_group_enabled(),(select count(*) from auth.users),(select count(*) from storage.objects),has_table_privilege('authenticated','public.account_deletion_jobs','SELECT'),(select relrowsecurity from pg_class where oid='storage.objects'::regclass);"
if($LASTEXITCODE -ne 0 -or $proof -cne '52|f|0|0|f|t'){throw 'Offline 52-migration security proof failed'}
Write-Output 'PASS local 52 migrations; Group=false; auth/storage data=0; jobs private; Storage RLS=true'
$negativeSql = @'
DO $$ BEGIN IF current_database() NOT LIKE 'driveit_p0_%' OR current_setting('driveit.p0_local_rehearsal',true) IS DISTINCT FROM 'enabled' THEN RAISE EXCEPTION 'P1 not authorized'; END IF; END $$;
'@
$negative=@(& docker exec --user postgres $container psql -X -U supabase_admin -d $db -v ON_ERROR_STOP=1 -c $negativeSql 2>&1)
if($LASTEXITCODE -eq 0 -or ($negative -join ' ') -notmatch 'P1 not authorized'){throw 'Local rehearsal opt-in fence did not reject'}
Write-Output 'PASS missing explicit rehearsal opt-in rejected'
exit 0
