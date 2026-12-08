import {assertNewTarget,assertOfflineTarget,forbiddenRefs,localOnlyFence,verifiedExistingProdRef} from './prod_p0_target.ts';
import {build} from './build_prod_transaction.ts';
import {buildUpgrade,buildRoadCorrection} from './build_prod_upgrade.ts';
Deno.test('all 52 migration artifacts remain local-only and exclude DEV targets',async()=>{
 const artifacts=[await build(),await buildUpgrade(),await buildRoadCorrection()];
 for(const sql of artifacts){if(!sql.includes(localOnlyFence)||forbiddenRefs.some(ref=>sql.includes(ref)))throw Error('Unsafe artifact target/fence');}
 if(artifacts.reduce((n,sql)=>n+(sql.match(/INSERT INTO supabase_migrations.schema_migrations/g)||[]).length,0)!==52)throw Error('Incomplete chain');
 const config=await Deno.readTextFile('supabase/prod/config.toml');
 for(const proof of ['enable_signup = false','enable_anonymous_sign_ins = false','enabled = false'])if(!config.includes(proof))throw Error('Unsafe auth/seed configuration');
 const manifest=JSON.parse(await Deno.readTextFile('supabase/prod/preparation_manifest.json'));
 if(manifest.functions.length!==10||manifest.deploymentReady!==false||manifest.groupDriveDefault!=='FALSE')throw Error('Unsafe Function package');
});
Deno.test('verified existing PROD target is explicit and excludes DEV/invalid routes',()=>{
 const deny=(f:()=>void)=>{let failed=false;try{f()}catch{failed=true}if(!failed)throw Error('Unsafe target accepted');};
 for(const ref of [...forbiddenRefs,'',null,'A'.repeat(20),'a'.repeat(19)])deny(()=>assertNewTarget(ref,`https://${ref}.supabase.co`,ref));
 assertNewTarget(verifiedExistingProdRef,`https://${verifiedExistingProdRef}.supabase.co`,verifiedExistingProdRef);
 const ref='a'.repeat(20);assertNewTarget(ref,`https://${ref}.supabase.co`,ref);
 for(const url of [`http://${ref}.supabase.co`,`https://${ref}.supabase.co/`,`https://${ref}.supabase.co?key=bad`,`https://${ref}.supabase.co.evil.test`])deny(()=>assertNewTarget(ref,url,ref));
 deny(()=>assertNewTarget(ref,`https://${ref}.supabase.co`,'b'.repeat(20)));
});
Deno.test('unbound P0 is closed and all mandatory safety requirements remain enforced',async()=>{
 const t=JSON.parse(await Deno.readTextFile('supabase/prod/target.json'));assertOfflineTarget(t);
 if(t.projectRef!==verifiedExistingProdRef||t.url!==`https://${verifiedExistingProdRef}.supabase.co`||t.region!=='eu-central-1'||t.deploymentApproved!==false||t.applicationActivationApproved!==false)throw Error('Verified PROD binding or deployment lock drifted');
 assertOfflineTarget({...t,projectRef:null,url:null,creationExplicitlyApproved:false});
 for(const field of ['p0PreparationOnly','requiresEmptyDatabase','signupRequiredDisabled']){let fail=false;try{assertOfflineTarget({...t,[field]:false})}catch{fail=true}if(!fail)throw Error('Missing safety requirement');}
 for(const field of ['deploymentApproved','applicationActivationApproved','groupDriveRequiredDefault','allowDevDataImport','workerSchedulingEnabled']){let fail=false;try{assertOfflineTarget({...t,[field]:true})}catch{fail=true}if(!fail)throw Error('Unsafe activation');}
 if(!localOnlyFence.includes('driveit_p0_%')||!localOnlyFence.includes('P1 not authorized'))throw Error('Missing local fence');
});
Deno.test('Play bundle pins only the verified PROD ref without opening runtime gates',async()=>{
 const script=await Deno.readTextFile('tool/build_play_aab.ps1');
 for(const proof of [
  'DRIVEIT_APPROVED_PROD_PROJECT_REF',
  'deploymentApproved -ne $false',
  'applicationActivationApproved -ne $false',
  'groupDriveRequiredDefault -ne $false',
  'signupRequiredDisabled -ne $true',
  'workerSchedulingEnabled -ne $false',
  'DRIVEIT_LOCAL_OWNER_ACTIVATION=false',
  'DRIVEIT_ACCOUNT_SYNC_ENABLED=false',
  'DRIVEIT_ACCOUNT_DELETE_ENABLED=false',
  'DRIVEIT_GROUP_DRIVE_ENABLED=false',
 ])if(!script.includes(proof))throw Error('Play target binding or closed release gate drifted');
 if(script.includes('--dart-define=SUPABASE_URL=')||script.includes('--dart-define=SUPABASE_PUBLISHABLE_KEY='))throw Error('Play build must not embed unapproved Supabase client config');
});
