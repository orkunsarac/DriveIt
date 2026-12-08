export const verifiedExistingProdRef='arwnbogcswisfesayosy';
export const forbiddenRefs=['viqngnjfgknpxtoapzcg','jidyfemjzztlwjmijndx'];
export function assertNewTarget(ref:unknown,url:unknown,expected:unknown){
 if(typeof ref!=='string'||!/^[a-z]{20}$/.test(ref)||forbiddenRefs.includes(ref)||ref!==expected||url!==`https://${ref}.supabase.co`)throw Error('Missing/mismatched/DEV target');
}
export function assertOfflineTarget(t:any){
 if(t.environment!=='production'||t.p0PreparationOnly!==true||t.deploymentApproved!==false||t.applicationActivationApproved!==false||t.groupDriveRequiredDefault!==false||t.requiresEmptyDatabase!==true||t.allowDevDataImport!==false||t.signupRequiredDisabled!==true||t.workerSchedulingEnabled!==false)throw Error('Unsafe P0 requirements');
 if(t.projectRef===null){if(t.url!==null||t.creationExplicitlyApproved!==false)throw Error('Ambiguous unbound target');}
 else assertNewTarget(t.projectRef,t.url,t.projectRef);
}
export const localOnlyFence=`DO $$ BEGIN
 IF current_database() NOT LIKE 'driveit_p0_%' OR current_setting('driveit.p0_local_rehearsal',true) IS DISTINCT FROM 'enabled' THEN RAISE EXCEPTION 'P0 artifacts are local rehearsal only; P1 not authorized'; END IF;
END $$;`;
