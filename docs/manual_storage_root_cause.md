# DEV Storage isolation investigation — 2026-11-03

No deployment, migration, permission expansion, account deletion, commit or push.

## Live DEV evidence

`tool/manual_storage_dev_readonly.sql` ran against only
`viqngnjfgknpxtoapzcg` through the existing authorized Management SQL connection.
Path SHA256 prefix `11e6e97aee0640cb` matched one storage.objects record and one
finalized intent/manifest. The staging and final object paths, object SHA256 and
payload fingerprint agree. Bucket is private and RLS enabled. Finalize and
official download use that same path; download checks physical bytes SHA256 and
canonical mutation before returning a complete page.

`tool/manual_storage_rls_probe.sql` also ran in BEGIN READ ONLY / ROLLBACK.
Privileged existing-object count: 1. Under the exact object's owner's
authenticated role: 0. Under a synthetic foreign authenticated principal: 0.
Privileged genuinely missing-object control: 0. No JWTs were minted. This is a
live database RLS probe, not real A/B Auth HTTP acceptance.

The only permissive storage policies are INSERT. The account-deletion ALL
policy is RESTRICTIVE and does not grant SELECT. Thus raw SELECT is denied even
to A. Existing-object HTTP 400/body 404 is compatible with hidden RLS rows.
Supabase explicitly documents legacy 404 not_found as missing **or** inaccessible:
https://supabase.com/docs/guides/storage/debugging/error-codes

The test's 403-only expectation was incorrect. A masked 404 is now accepted only
with A's verified official canonical download, bound identical path, distinct B
identity and a separate missing-path negative control. Generic 400, missing
positive proof, wrong path, same owner or invalid Auth never pass.

## Real HTTP automation and remaining access requirement

`tool/run_manual_storage_dev.ps1` prompts locally for a DEV publishable key and
A/B test credentials. Password/key input is hidden and passed only to a child
process environment. It never retrieves API keys, Android vaults or credentials
from caches. Run from a local terminal in this repository. Do not send secrets
in chat. `tool/manual_storage_dev_http.ts` refuses absent inputs: this refusal
was actually run and returned BLOCKED. The management connection cannot replace
two real Auth sessions.

With approved inputs it signs in A/B, creates one synthetic finalized drive,
verifies A canonical download before/after, B official-feed exclusion and raw
denial, a separate random missing-path denial, then checks live privileged
existence/absence and finalized hash through `verify_manual_storage_dev_result.ps1`.
Output contains hashes/statuses only. No account deletion, Planet publication
or raw authenticated SELECT grant is performed. The synthetic drive is retained
for evidence; no automatic deletion is performed, including on failure.

Until that credentialed run succeeds, real DEV HTTP A/B acceptance and new A55
behavior are BLOCKED/unverified. Prior user-reported A55 results remain evidence
of the earlier run, not the new acceptance.

## Executed local and device preparation

- Flutter targeted suite: 26 passed (real SDK with synthetic HTTP, not DEV Auth).
- Flutter analyze: no issues. Deno runner check: PASS. PowerShell parsers: PASS.
- Isolated debug APK build: PASS. aapt package identity checked before install.
- A55 R5CX42V8GSJ: `adb install -r` Success, isolated MainActivity launched.
- Normal package versionCode=1/versionName=1.0.0 and lastUpdateTime unchanged:
  base 2026-10-26 08:38:05; Play 2026-11-01 22:29:13.
- No live A/B HTTP success or post-change A55 isolation PASS claimed.
- No credentials supplied to runner; missing-input refusal was executed.

## Completed DEV HTTP verification after operator credentialed run

The operator then ran the secure runner successfully. Existing
`tmp/dev_storage_acceptance_result.json` records actual A/B Auth HTTP execution,
A official canonical/hash reads before and after the negative probes, B's
owner-bound official download exclusion, and masked denials for existing and
missing paths. No credentials were requested again or read during verification.

The remaining verifier failure was independently reproduced: Supabase CLI auto
agent mode returns `{rows:[...]}` inside Codex; `--agent no` in a normal terminal
returns `[{evidence:...}]`. The original brace slicing dropped the surrounding
array and the subsequent `.rows[0]` access failed. The corrected parser supports
both full JSON shapes and decorated stdout; the live command also pins
`--agent yes`. Incomplete/malformed data and wrong counts fail closed.

Executed results:

- Verifier regression: **33 assertions PASS** (both JSON forms, malformed/empty
  rows, wrong count/type, wrong project, missing/failed HTTP proofs and controls).
- Replayed verifier against existing HTTP result: **PASS**, no new login.
- Live privileged query: existing physical metadata record **1**, matching
  finalized manifest/object SHA256 **1**, separately generated missing path **0**.
- Live read-only RLS probe on the newly tested object (digest prefix
  `24b054ea4239cc1e`): privileged existing **1**, owner authenticated raw visibility
  **0**, synthetic outsider raw visibility **0**, privileged missing control **0**.
  Current permissive Storage policies remain INSERT only; deletion ALL fence is
  restrictive. This DB probe supplements the real A/B HTTP run, not replaces it.
- Sanitized final result: `tmp/dev_storage_verified_result.json`.

**Real DEV server A/B Storage acceptance PASS.** New A55 execution remains
unverified; the runner explicitly records `device=false` and the verifier
records `deviceAcceptance=NOT_RUN`. The one synthetic finalized test drive is
retained as evidence. No server policy, migration, Function or account changed
in this verifier-fix task. No commit/push.
