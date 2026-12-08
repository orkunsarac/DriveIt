# Manual DEV Test 5 restore — 2026-11-03

## Cause and change

Installed GoTrue SDK 2.27.2 `signOut(scope: local)` first removes the local
session and then invokes `admin.signOut(accessToken, scope: local)` against the
Auth server. Thus the old Test 5 sequence saved a session, revoked that same
session and tried to restore it. `session_not_found` is the expected fail-closed
result for a revoked server session. SDK `dispose()` releases resources without
that server logout. The targeted SDK regression explicitly observes `/logout`
for local signOut and no such call during SDK recreation/restore.

The manual screen and Android probe now execute the same
`ManualDevSessionChecks.restoreVerified` function. It requires an empty SDK,
loads the existing OwnerSessionVault, checks expected owner before network
access, refreshes when needed, verifies user with Auth getUser, installs only
the verified identity, checks SDK session context and reads back saved rotated
credentials. The screen opens owner access only after the helper returns.
Failure closes owner access and recreates an empty SDK, without server logout.
The remaining restore-time conditional signOut was removed. The ordinary
explicit Logout action still revokes its session intentionally.

Test 5 records reauthentication, vault write/readback, SDK recreation, server
verification, optional refresh and saved-session readback separately. No new
owner architecture or SDK automatic refresh/persistence was introduced.

## Executed automated evidence

- Flutter analyze: no issues.
- 27 targeted SDK/restore/vault/owner tests PASS, including expired refresh,
  same-user rotation, revoked session, foreign server identity, wrong expected
  stored owner, offline failure, owner event ordering and GPS gates.
- SDK recreation is explicitly separate from actual Android process restart.
- A55 R5CX42V8GSJ synthetic probe used only the secure-storage key
  `driveit.manual.restore.synthetic.probe.v2`. It did not read/overwrite the
  normal manual DEV session vault key. No normal app was installed/cleared.
- First process: SAVED_EXPIRED. Verified process termination via force-stop
  (PID 17287 disappeared; new PID 17435), then ROTATED_OWNER_A with one refresh.
- Second force-stop/restart: RESTORED_OWNER_A with zero refresh requests.
- Both restarts used real Android Keystore/secure storage and the real SDK;
  HTTP was synthetic. This is not hosted DEV Auth/device acceptance.

## Live DEV acceptance

`tool/run_manual_session_dev.ps1` securely prompts for an approved DEV
publishable key and one temporary test account. It runs
`test/manual_session_dev_live_test.dart` against only
`viqngnjfgknpxtoapzcg`: fresh login, vault roundtrip/SDK recreation, server UID
verification, profile authorization, forced controlled refresh, rotated-session
restore, then explicit logout of only its newly-created session and rejection
of the revoked vault session. No user/account deletion or Storage operation.
Host-side live tests use a volatile test vault; Android persistence is covered
by the separate A55 process probe, not claimed by the host test.

Missing-credential refusal was run and reported BLOCKED rather than skipped or
PASS. The operator subsequently confirmed the credentialed automation result
`00:04 +1: All tests passed!` in the final DEV acceptance task. Live DEV SDK
recreation, controlled refresh, owner/profile verification and revoked-session
rejection are PASS with operator-supplied execution evidence. No credentials
were extracted or retained; login was not repeated. This host test does not
establish real DEV HTTP across A55 OS process death.

No PROD/Play gate changes, migration, deployment, commit or push.

Final manual DEV debug APK build PASS, verified package identity before
`adb install -r`: com.example.driveit_project.isolated_test, version 1.0.1+2.
Installation Success and MainActivity launched after replacing the probe.
Normal package version/name/update timestamps remained unchanged. The probe's
dedicated synthetic key/evidence remains, and the actual DEV vault was not
cleared or overwritten by that probe. SDK recreation acceptance does not imply
hosted DEV acceptance across real OS process termination.
