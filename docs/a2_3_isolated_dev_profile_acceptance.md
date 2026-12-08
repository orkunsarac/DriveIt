# A2.3–A2.4 Isolated DEV Full-App Profile Acceptance

Date: 8 December 2026
Baseline checkpoint: `a2cc64d601ce677a0a6a5864a75ff3dda72d3bc8`

## Purpose and result

The isolated Android debug package now opens the existing six-page DriveIt
onboarding and, after its test-only completion, the existing application
screens. It uses a clearly labeled synthetic legal fixture and keeps its
onboarding completion marker separate from the real legal onboarding state.
No legal acceptance record is created by this path.

The developer reported the following A55 manual acceptance result:

| Area | Result |
| --- | ---: |
| Total | 25 PASS, 0 FAIL, 1 not verified |
| Onboarding | 5/6 |
| Home | 4/4 |
| My Drives | 6/6 |
| Other screens | 6/6 |
| Persistence | 4/4 |

Account creation and sign-in were not verified because the isolated DEV
profile intentionally refuses cloud account operations. No other error was
reported. These device results are user-reported; automated checks and package
verification are recorded separately below.

## Isolation behavior

- The interactive profile requires both `DRIVEIT_ISOLATED_ANDROID_TEST=true`
  and `DRIVEIT_ISOLATED_DEV_APP=true`, Android debug mode, package ID
  `com.example.driveit_project.isolated_test`, no Maps-only acceptance mode,
  and empty Supabase URL and publishable key. Native Android metadata, package
  identity, and the debuggable flag are checked at startup as a second guard.
- Gradle rejects the interactive profile for normal package builds, release
  tasks, Play release profiles, Supabase configuration, local owner/account
  sync/deletion options, Group Drive options, and Maps-only acceptance.
- The six-page existing onboarding is reused. The legal safety page receives
  six synthetic documents marked pending review. The page labels the content
  as a development test and requires reading the three displayed documents
  plus acknowledging the safety notice. It does not collect legal consent or
  write the actual onboarding completion bit.
- Test completion is stored under
  `isolated_dev_onboarding_completed_v1`; normal and Play packages do not
  satisfy the package/build/native guards for this profile.
- An empty isolated install receives one local synthetic drive with synthetic
  telemetry. Existing drive, score, telemetry, career, World, or lifecycle
  records prevent seeding. In this profile pending Mapbox World jobs are not
  drained, so local routes are not sent for road matching.
- Supabase initialization is disabled by the isolated Android test define;
  identity sync is not started. Account creation/sign-in and cloud operations
  therefore remain unavailable. Group Drive remains disabled.
- Google Maps uses the existing isolated DEV Maps setup. Standard Maps SDK
  tile/service requests require internet and are still sent to Google; no
  real route is included in the local synthetic fixture. This checkpoint does
  not make a claim about PROD Play distribution acceptance.

## Source and legal integrity

The implementation is limited to the existing Android/Flutter application,
its isolated profile guard, onboarding fixture, local sample-data seeding,
and focused tests. The legal catalog and legal acceptance implementation
remain unchanged from the baseline: `assets/legal/legal_documents.json`, the
legal catalog model/loader, and legal acceptance storage code have no diff.
No legal document status or decision was changed. No migration or Supabase
source is part of this change.

Account-deletion recovery is skipped only during isolated profile startup, so
this interactive profile does not inspect or mutate the D5 recovery state.
This does not change account-deletion behavior in normal or Play profiles.

## Verification

- Targeted Flutter tests passed for isolated-profile policy, six-page test
  onboarding, sample-data seeding eligibility, persisted separate completion,
  and legal-page behavior. In particular, the normal page still blocks
  pending legal documents.
- `tool/test_play_release_guards.ps1` passed the isolated-profile positive
  case and rejects for wrong package, Supabase target, cloud/group opt-in,
  release build, and Play profile.
- Debug APK built without ABI splits as
  `build/app/outputs/flutter-apk/app-debug.apk`. Verified package
  `com.example.driveit_project.isolated_test`, version `1.0.1` / code `2`,
  expected isolated DEV signing certificate, and DEV Maps manifest binding.
  The API key value is intentionally not recorded here.
- The APK was installed with `adb install -r` on A55. The normal DriveIt and
  Play package versions and update records were unchanged. The isolated app
  was launched to its onboarding flow. No app startup crash signal was found
  in the inspected log output.
- `git diff --check` reported no whitespace errors. No APK, AAB, key record,
  credential, local configuration, D5 artifact, or temporary file belongs to
  this checkpoint.

## Remaining limits

The A55 result leaves the account creation/sign-in flow unverified by design.
It does not establish real legal acceptance, online account behavior, Mapbox
road matching, PROD integration, or Play release acceptance. Those require
separate authorized environment and acceptance work.
