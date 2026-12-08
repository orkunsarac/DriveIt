# P3 — Onboarding page 4 read boundary

2026-11-04. Scope: legal onboarding UI only. No legal approval, server changes, signing change, account operation or GitHub operation.

## Proven cause

The A55's original accepted APK (SHA-256 `35db76dda0dde183ad3d85b51927787ec6af0707b544fc81630860cc78a51b0c`) embeds `assets/flutter_assets/assets/legal/legal_documents.json` with all four documents marked `pending_legal_review`, null versions and null approval references. The source asset matches that status. A55 page 4 also explicitly displays the legal-review warning.

`LegalDocumentContent.canBeAccepted` requires approved status, substantive body, version, approval reference and date. `_canContinue` requires the three mandatory documents to satisfy this condition, each read and explicitly acknowledged/accepted at the matching version, plus driving-safety acknowledgement. Reading cannot satisfy missing legal approval. This is the actual reason the installed page could never advance; it is not a release-only ScrollController threshold failure.

Two additional UI defects were identified: the document modal used an unscrollable Column, and it marked a document viewed before rendering any content. The page layout itself could also overflow on short screens with large text.

## Narrow fix

- Bounded, SafeArea-aware scrollable document sheet with end marker and read-state hint. Read state is granted only after actual laid-out content reaches the viewport end; a document that fits entirely is recognized after layout without requiring an impossible scroll.
- Opening/closing a long document before the end cannot enable its acceptance checkbox. Reaching the end enables only reading acknowledgement; it never automatically accepts a document.
- Page 4 itself scrolls on short/large-text displays. The final callback rechecks the complete gate, independently of pointer blocking.
- Missing approved mandatory documents now have an explicit explanation beside the final button.
- The bundled legal assets and their approval status are unchanged. No test fixture is included in the normal app's legal catalog.

## Verified tests

- Targeted Flutter tests: **8 PASS** (legal UI, onboarding navigation, install-wide completion persistence and release profile).
- Legal Android release instrumentation, existing isolated emulator: **4 PASS**, `OK (4 tests)`. Synthetic approved documents exercise long text, early dismissal, explicit acknowledgement, safety acknowledgement and transition to real ProfileOnboardingPage 5/6. Real bundled pending assets remain blocked. Evidence: `tmp/p3-legal-release-instrumentation.txt`.
- Static analysis of the changed Dart source and tests: **PASS**, no issues. Initial full analysis found one brace-style warning in the new callback; it was fixed and the changed files were checked again.
- Unfinished onboarding recreation does not retain acceptance. Existing InstallOnboardingStore test verifies completed installation state survives a new store instance. These are local tests, not proof of a completed legal onboarding on A55.

## Acceptance limit

The normal APK cannot legitimately reach page 5 until approved substantive KVKK/privacy/terms documents with version and approval provenance are supplied. The release test's synthetic approval is UI evidence only. Do not treat it as legal approval or physical end-to-end onboarding acceptance. No bypass or fabricated approval is implemented.

## A55 installation

Normal application entry APK built successfully through the existing `PLAY_CLOSED_BETA` isolated DEV builder. Eight 64-bit ELF libraries passed alignment checks. Preserved as `build/release-candidates/PLAY_CLOSED_BETA-dev-isolated-legal-read-fix.apk`, SHA-256 `d5a807b86baa650ef8c178f090f120aa32f4f36255b10a4fcef39fc335ca3a2c`.

Package and all three native profile/owner markers were verified before `adb install -r` on Samsung SM-A556E. Installation succeeded; cold launch returned `Status: ok`, with the real welcome screen 1/6 visible. No data clear/uninstall occurred. Normal packages' versions and update times remained unchanged. Incomplete onboarding restarts at page 1 under the existing behavior; it has not been silently marked completed. A55 page 4 reader interaction after this update is still pending the user; page 5 with real approved content remains blocked as explained above.
